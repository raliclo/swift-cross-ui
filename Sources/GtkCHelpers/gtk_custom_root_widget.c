#include "gtk_custom_root_widget.h"
#include "gtk_helpers.h"

G_DEFINE_FINAL_TYPE(GtkCustomRootWidget, gtk_custom_root_widget, GTK_TYPE_WIDGET)

static void gtk_custom_root_widget_init(GtkCustomRootWidget *self) {}

// GTK leaves unparenting to the widget that called gtk_widget_set_parent. Without
// this the root was finalized with its child still attached: GTK warned "still has
// children left", and the child kept a parent pointer into freed memory, which the
// next style change could follow (SoftPCB-UI, access violation in
// gtk_widget_get_ancestor, 2026-11-18).
// GTK 把解除父子關係的責任留給呼叫 gtk_widget_set_parent 的 widget。少了這一步，root 被釋放時子元件仍掛在上面：
// GTK 警告「still has children left」，而子元件的 parent 指標指向已釋放的記憶體，下一次樣式變更可能沿著它走
// (SoftPCB-UI，gtk_widget_get_ancestor 存取違規，2026-11-18)。
static void gtk_custom_root_widget_dispose(GObject *object) {
    GtkCustomRootWidget *self = GTK_CUSTOM_ROOT_WIDGET(object);
    g_clear_pointer(&self->child, gtk_widget_unparent);
    g_clear_pointer(&self->window_background, gtk_widget_unparent);
    G_OBJECT_CLASS(gtk_custom_root_widget_parent_class)->dispose(object);
}

// A widget that only carries the window's background style -- CSS name "window" and class
// "background", as GtkWindow has -- for the rewrite blend, which draws the window background
// itself (see gtk_custom_root_widget_set_blending). Never shown, allocated or drawn.
// 只提供視窗背景樣式的 widget——CSS 名稱 "window" 與 class "background",與 GtkWindow 相同——供改寫式混合使用，
// 它自己畫出視窗背景(見 gtk_custom_root_widget_set_blending)。從不顯示、配置或繪製。
typedef struct {
    GtkWidget parent_instance;
} ScuiWindowBackground;
typedef struct {
    GtkWidgetClass parent_class;
} ScuiWindowBackgroundClass;
G_DEFINE_TYPE(ScuiWindowBackground, scui_window_background, GTK_TYPE_WIDGET)

static void scui_window_background_class_init(ScuiWindowBackgroundClass *klass) {
    gtk_widget_class_set_css_name(GTK_WIDGET_CLASS(klass), "window");
}

static void scui_window_background_init(ScuiWindowBackground *self) {
    gtk_widget_add_css_class(GTK_WIDGET(self), "background");
    gtk_widget_set_visible(GTK_WIDGET(self), FALSE);
}

// The window whose child this root is, or NULL. / 以此 root 為子元件的視窗，或 NULL。
static GtkWindow *scui_root_window(GtkCustomRootWidget *self) {
    GtkNative *native = gtk_widget_get_native(GTK_WIDGET(self));
    if (native != NULL && GTK_IS_WINDOW(native) &&
        gtk_window_get_child(GTK_WINDOW(native)) == GTK_WIDGET(self)) {
        return GTK_WINDOW(native);
    }
    return NULL;
}

// From an idle rather than from inside a snapshot: the window's own background off while the
// root draws it, and on again after.
// 在 idle 中而非 snapshot 裡執行：root 自己畫視窗背景時關掉視窗本身的背景，之後再打開。
static gboolean scui_root_apply_blending(gpointer data) {
    GtkCustomRootWidget *self = data;
    GtkWindow *window = scui_root_window(self);
    if (window != NULL) {
        static GtkCssProvider *provider = NULL;
        if (provider == NULL) {
            provider = gtk_css_provider_new();
            gtk_css_provider_load_from_string(provider, "window.scui-blend-backdrop { background: none; }");
            gtk_style_context_add_provider_for_display(
                gtk_widget_get_display(GTK_WIDGET(window)), GTK_STYLE_PROVIDER(provider),
                GTK_STYLE_PROVIDER_PRIORITY_APPLICATION + 1
            );
        }
        if (self->blending) {
            gtk_widget_add_css_class(GTK_WIDGET(window), "scui-blend-backdrop");
        } else {
            gtk_widget_remove_css_class(GTK_WIDGET(window), "scui-blend-backdrop");
        }
    }
    if (self->blending && self->window_background == NULL) {
        self->window_background = g_object_new(scui_window_background_get_type(), NULL);
        gtk_widget_set_parent(self->window_background, GTK_WIDGET(self));
    }
    gtk_widget_queue_draw(GTK_WIDGET(self));
    g_object_unref(self);
    return G_SOURCE_REMOVE;
}

void gtk_custom_root_widget_set_blending(GtkCustomRootWidget *self, gboolean blending) {
    if (self->blending != blending) {
        self->blending = blending;
        g_idle_add(scui_root_apply_blending, g_object_ref(self));
    }
}

// While blending: the window background, then the children, as one node, with the blend
// markers in it resolved (gtk_blend_rewrite.c). A frame with no marker left ends it.
// 混合期間：視窗背景，再加上子元件，成為一個節點，並解開其中的混合標記(gtk_blend_rewrite.c)。某一幀已沒有標記時結束。
static void gtk_custom_root_widget_snapshot(GtkWidget *widget, GtkSnapshot *snapshot) {
    GtkCustomRootWidget *self = GTK_CUSTOM_ROOT_WIDGET(widget);
    if (!self->blending) {
        GTK_WIDGET_CLASS(gtk_custom_root_widget_parent_class)->snapshot(widget, snapshot);
        return;
    }
    GtkSnapshot *inner = gtk_snapshot_new();
    if (self->window_background != NULL && scui_root_window(self) != NULL) {
        G_GNUC_BEGIN_IGNORE_DEPRECATIONS
        gtk_snapshot_render_background(
            inner, gtk_widget_get_style_context(self->window_background), 0, 0,
            gtk_widget_get_width(widget), gtk_widget_get_height(widget)
        );
        G_GNUC_END_IGNORE_DEPRECATIONS
    }
    GTK_WIDGET_CLASS(gtk_custom_root_widget_parent_class)->snapshot(widget, inner);
    GskRenderNode *tree = gtk_snapshot_free_to_node(inner);
    gboolean found = FALSE;
    if (tree != NULL) {
        GskRenderNode *resolved = scui_blend_resolve(tree, &found);
        gtk_snapshot_append_node(snapshot, resolved);
        gsk_render_node_unref(resolved);
        gsk_render_node_unref(tree);
    }
    if (!found) {
        gtk_custom_root_widget_set_blending(self, FALSE);
    }
}

static void gtk_custom_root_widget_class_init(GtkCustomRootWidgetClass *klass) {
    GtkWidgetClass *widget_class = GTK_WIDGET_CLASS (klass);
    G_OBJECT_CLASS(klass)->dispose = gtk_custom_root_widget_dispose;
    widget_class->measure = gtk_custom_root_widget_measure;
    widget_class->size_allocate = gtk_custom_root_widget_allocate;
    widget_class->get_request_mode = gtk_custom_root_widget_size_request_mode;
    widget_class->snapshot = gtk_custom_root_widget_snapshot;
}

GtkSizeRequestMode gtk_custom_root_widget_size_request_mode(GtkWidget *widget) {
    return GTK_SIZE_REQUEST_HEIGHT_FOR_WIDTH;
}

void gtk_custom_root_widget_measure(
    GtkWidget *widget,
    GtkOrientation orientation,
    int for_size,
    int *minimum,
    int *natural,
    int *minimum_baseline,
    int *natural_baseline
) {
    GtkCustomRootWidget *root_widget = GTK_CUSTOM_ROOT_WIDGET(widget);
    // Natural must be >= minimum, or GTK warns on every measure pass. It used to
    // be safe to report 0 because the minimum was also 0; now that the minimum
    // carries the window's content minimum (so the window cannot be shrunk into
    // its content), the natural size has to match it. SwiftCrossUI decides the
    // real allocation separately via preempt_allocated_size, so the value here
    // only needs to satisfy the invariant.
    switch (orientation) {
        case GTK_ORIENTATION_HORIZONTAL:
            *minimum = root_widget->minimum_width;
            *natural = root_widget->minimum_width;
            break;
        case GTK_ORIENTATION_VERTICAL:
            *minimum = root_widget->minimum_height;
            *natural = root_widget->minimum_height;
            break;
    }
}

void gtk_custom_root_widget_allocate(
    GtkWidget *widget,
    int width,
    int height,
    int baseline
) {
    GtkCustomRootWidget *root_widget = GTK_CUSTOM_ROOT_WIDGET(widget);

    // GTK 4 requires a container to measure a child before allocating it, and
    // this went straight to gtk_widget_allocate. The result was a warning on
    // every single layout pass:
    //
    //   Allocating size to GtkFixed without calling gtk_widget_measure().
    //   How does the code know the size to allocate?
    //
    // The measurements are discarded here on purpose. SwiftCrossUI has already
    // decided the layout and this widget's job is to hand that decision down;
    // the call exists because GTK caches the result and refuses to allocate
    // sensibly without it, not because the numbers are wanted.
    // (Superseded 2026-11-07: the minimums are now used; see the comment above
    // gtk_widget_allocate below. / 2026-11-07 起不再成立：最小值現在會被使用，見下方
    // gtk_widget_allocate 上方的說明。)
    //
    // GTK 4 要求容器在配置子元件之前必須先量測它，而此處先前直接呼叫了
    // gtk_widget_allocate。結果是每一次 layout pass 都會產生警告（如上）。
    //
    // 此處刻意捨棄量測結果。SwiftCrossUI 早已決定好版面，本 widget 的職責只是把該決定往下
    // 傳遞；這次呼叫的存在是因為 GTK 會快取其結果、且少了它便無法正常配置，而非因為需要
    // 這些數值。
    // `child` starts NULL in gtk_custom_root_widget_new, and gtk_widget_measure
    // asserts on NULL rather than returning, so the two measure calls above are
    // unsafe until a child is set. The original gtk_widget_allocate had the same
    // exposure and had simply never been reached that way.
    //
    // Added on a theory that this was killing P11 at startup. It was not -- P11
    // turned out to be an assertionFailure over an unsupported picker style, and
    // this guard changed nothing about it. Kept because the hazard is real on
    // its own terms, not because it was observed to fire.
    //
    // `child` 在 gtk_custom_root_widget_new 中被初始化為 NULL，而 gtk_widget_measure 對 NULL 會
    // 觸發 assert 而非直接返回，因此在子元件設定之前，上方的兩次 measure 呼叫並不安全。原本的
    // gtk_widget_allocate 有相同的暴露面，只是從未以那種方式被觸及。
    //
    // 此防護最初是基於「它導致 P11 在啟動時死亡」的假設而加入。事實並非如此——P11 的真正成因是
    // 對不支援的 picker 樣式所觸發的 assertionFailure，而本防護對它毫無影響。保留的理由是該風險
    // 本身確實存在，而非因為曾觀察到它被觸發。
    if (root_widget->child == NULL) {
        root_widget->has_been_allocated = true;
        return;
    }

    // The minimums are kept, not discarded: the child is allocated at least its
    // minimum, which is the size request SwiftCrossUI set on it. When the content's
    // minimum is larger than the window -- as in SwiftUI, a VStack whose children's
    // minimums add up to more than it is offered overflows -- allocating only the
    // window size made GTK print "Allocation height too small ... GtkPassthroughFixed
    // needs at least" and a "Trying to measure" warning on every frame (SoftPCB-UI
    // tab 8 on Windows, 844 vs 847; a temporary repro, 660 vs 797, printed 622 in
    // 8 s, 2026-11-07). The window clips the overflow, which is SwiftUI's behaviour
    // too. The resize callback below still reports the window's own size.
    // 量測結果保留而非捨棄：子元件至少被配置到它的最小值，也就是 SwiftCrossUI 設在它上面的 size request。
    // 內容的最小尺寸大於視窗時(與 SwiftUI 相同，子元件最小值加總超過可用空間的 VStack 會溢出),只配置視窗大小
    // 會讓 GTK 每一幀都印出「Allocation height too small ... GtkPassthroughFixed needs at least」與
    // 「Trying to measure」警告(Windows 上 SoftPCB-UI 的 tab 8,844 對 847;暫時的重現程式 660 對 797,8 秒印出
    // 622 則,2026-11-07)。溢出的部分由視窗裁掉，SwiftUI 也是如此。下方的 resize callback 回報的仍是視窗本身的大小。
    int min_width, min_height, ignored_natural, ignored_min_baseline, ignored_nat_baseline;
    gtk_widget_measure(
        root_widget->child, GTK_ORIENTATION_HORIZONTAL, -1,
        &min_width, &ignored_natural,
        &ignored_min_baseline, &ignored_nat_baseline
    );
    int child_width = MAX(width, min_width);
    gtk_widget_measure(
        root_widget->child, GTK_ORIENTATION_VERTICAL, child_width,
        &min_height, &ignored_natural,
        &ignored_min_baseline, &ignored_nat_baseline
    );

    gtk_widget_allocate(root_widget->child, child_width, MAX(height, min_height), 0, NULL);

    root_widget->has_been_allocated = true;

    if (width == root_widget->allocated_width && height == root_widget->allocated_height) {
        return;
    }

    root_widget->allocated_width = width;
    root_widget->allocated_height = height;

    if (root_widget->resize_callback != NULL) {
        CustomWidgetSize size = { .width = width, .height = height };
        root_widget->resize_callback(root_widget->resize_callback_data, size);
    }
}

GtkWidget *gtk_custom_root_widget_new(void) {
    GtkCustomRootWidget *widget = g_object_new(GTK_CUSTOM_ROOT_WIDGET_TYPE, NULL);
    widget->child = NULL;
    widget->resize_callback = NULL;
    widget->resize_callback_data = NULL;
    widget->minimum_width = 0;
    widget->minimum_height = 0;
    widget->allocated_width = 0;
    widget->allocated_height = 0;
    widget->has_been_allocated = false;

    return GTK_WIDGET(widget);
}

void gtk_custom_root_widget_set_child(GtkCustomRootWidget *self, GtkWidget *child) {
    // A replaced child has to leave this parent, or GTK refuses the new one.
    // 被取代的子元件必須先離開這個 parent，否則 GTK 會拒絕新的子元件。
    g_clear_pointer(&self->child, gtk_widget_unparent);
    self->child = child;
    gtk_widget_set_parent(child, GTK_WIDGET(self));
}

void gtk_custom_root_widget_get_size(GtkCustomRootWidget *widget, gint *width, gint *height) {
    if (widget->has_been_allocated) {
        *width = widget->allocated_width;
        *height = widget->allocated_height;
    } else {
        *width = 0;
        *height = 0;
    }
}

void gtk_custom_root_widget_set_minimum_size(
    GtkCustomRootWidget *self,
    gint minimum_width,
    gint minimum_height
) {
    self->minimum_width = minimum_width;
    self->minimum_height = minimum_height;
    gtk_widget_queue_resize(GTK_WIDGET(self));
}

// A preempted size must be READABLE, which is the whole point of preempting it.
//
// This wrote the two numbers and left `has_been_allocated` false, so
// `gtk_custom_root_widget_get_size` kept answering 0x0 until GTK's own
// allocation arrived. `GtkBackend.size(ofWindow:)` reads exactly that, and
// `WindowReference` proposes it as the window size on every update triggered
// before the first allocation.
//
// Measured 2026-09-18 with `SCUI_DEBUG_WINDOW_SIZE=1` on P52, whose benchmark
// updates the window immediately: pass 1 proposed 1000x900 (its `.defaultSize`),
// pass 2 proposed **0x0**, and the window settled at `max(minimum 724x0, 0x0)`
// -- 752x68 on screen, a title bar with nothing under it. Resized by hand the
// content drew correctly, so only the size was ever wrong. P51 and P54, which
// have the same ScrollView root but no early update, were unaffected, and WinUI
// proposed 1000x900 on all three passes.
//
// 被預先設定的尺寸必須讀得到,那正是「預先設定」的全部用意。
//
// 此處原本只寫入兩個數字、卻讓 `has_been_allocated` 維持 false,於是在 GTK 自己的配置抵達之前,
// `gtk_custom_root_widget_get_size` 一直回答 0x0。`GtkBackend.size(ofWindow:)` 讀的正是它,而
// `WindowReference` 會把它當成視窗尺寸提議出去——只要有任何一次更新發生在第一次配置之前。
//
// 2026-09-18 以 `SCUI_DEBUG_WINDOW_SIZE=1` 在 P52 上量到(它的基準測試會立刻觸發視窗更新):第一趟提議
// 1000x900(它的 `.defaultSize`),第二趟提議 **0x0**,視窗於是停在 `max(最小 724x0, 0x0)`——畫面上是
// 752x68,一條標題列、底下什麼都沒有。手動放大後內容繪製完全正常,錯的自始至終只有尺寸。P51 與 P54 有同樣的
// ScrollView root 但沒有那麼早的更新,因此不受影響;WinUI 三趟都提議 1000x900。
void gtk_custom_root_widget_preempt_allocated_size(
    GtkCustomRootWidget *self,
    gint allocated_width,
    gint allocated_height
) {
    self->allocated_width = allocated_width;
    self->allocated_height = allocated_height;
    self->has_been_allocated = true;
}

void gtk_custom_root_widget_set_resize_callback(
    GtkCustomRootWidget *self,
    void (*callback)(void*, CustomWidgetSize),
    void *data
) {
    self->resize_callback = callback;
    self->resize_callback_data = data;
}
