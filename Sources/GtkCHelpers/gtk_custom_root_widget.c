#include "gtk_custom_root_widget.h"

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
    G_OBJECT_CLASS(gtk_custom_root_widget_parent_class)->dispose(object);
}

// See isolates_backdrop in the header. The window's background is drawn inside the
// offscreen first, clipped to the root, so blends over it see it as before; the offscreen
// then replaces (SOURCE) what is under the root, so its alpha -- a destinationOut hole
// with no group -- reaches the window as it did when drawn directly.
// 見標頭中的 isolates_backdrop。視窗背景先畫進離屏畫面並裁到 root 範圍，讓其上的混合照舊看到它；離屏畫面再以 SOURCE
// 取代 root 下方的東西，讓它的 alpha——沒有群組的 destinationOut 洞——如同直接繪製時一樣抵達視窗。
static void gtk_custom_root_widget_snapshot(GtkWidget *widget, GtkSnapshot *snapshot) {
    GtkCustomRootWidget *self = GTK_CUSTOM_ROOT_WIDGET(widget);
    if (!self->isolates_backdrop) {
        GTK_WIDGET_CLASS(gtk_custom_root_widget_parent_class)->snapshot(widget, snapshot);
        return;
    }
    graphene_rect_t bounds = GRAPHENE_RECT_INIT(
        0, 0, (float)gtk_widget_get_width(widget), (float)gtk_widget_get_height(widget)
    );
    const GdkRGBA mask = {1, 1, 1, 1};
    gtk_snapshot_push_composite(snapshot, GSK_PORTER_DUFF_SOURCE);
    gtk_snapshot_append_color(snapshot, &mask, &bounds);
    gtk_snapshot_pop(snapshot);
    gtk_snapshot_push_isolation(snapshot, GSK_ISOLATION_ALL);
    GtkWidget *window = gtk_widget_get_ancestor(widget, GTK_TYPE_WINDOW);
    graphene_point_t origin = GRAPHENE_POINT_INIT(0, 0);
    if (window != NULL && gtk_widget_compute_point(window, widget, &origin, &origin)) {
        gtk_snapshot_push_clip(snapshot, &bounds);
        G_GNUC_BEGIN_IGNORE_DEPRECATIONS
        gtk_snapshot_render_background(
            snapshot, gtk_widget_get_style_context(window), origin.x, origin.y,
            gtk_widget_get_width(window), gtk_widget_get_height(window)
        );
        G_GNUC_END_IGNORE_DEPRECATIONS
        gtk_snapshot_pop(snapshot);
    }
    GTK_WIDGET_CLASS(gtk_custom_root_widget_parent_class)->snapshot(widget, snapshot);
    gtk_snapshot_pop(snapshot);
    gtk_snapshot_pop(snapshot);
}

GtkWidget *gtk_custom_root_widget_isolate_backdrop(GtkWidget *descendant) {
    GtkWidget *root = gtk_widget_get_ancestor(descendant, GTK_CUSTOM_ROOT_WIDGET_TYPE);
    if (root == NULL || GTK_CUSTOM_ROOT_WIDGET(root)->isolates_backdrop) {
        return NULL;
    }
    GTK_CUSTOM_ROOT_WIDGET(root)->isolates_backdrop = TRUE;
    return root;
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
