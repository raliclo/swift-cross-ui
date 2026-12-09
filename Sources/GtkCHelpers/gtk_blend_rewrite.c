// blendMode(_:) without the copy, paste and composite nodes GTK has only since 4.22.
//
// A blended container (scui_snapshot_blended) sends its content out inside a debug node
// whose message names the mode: a marker. The window's root widget draws its tree into a
// node, and scui_blend_resolve rebuilds it: walking it in painting order, it keeps what
// has been drawn so far in the current scope as a list of nodes, and at a marker puts
// that list, as one node, under the content with the mode's node -- the backdrop the
// copy node would have read. Transforms and clips between the scope and the marker are
// carried down to the content, so both are in the scope's coordinates. A node that draws
// its children offscreen (opacity, colour matrix, blur, shadow, mask, blend, cross-fade,
// repeat, fill, stroke) starts a scope of its own, as an offscreen group bounds the copy
// on 4.22, and so does the marker's content, for a blend inside a blend.
//
// Each mode, S the content and D the backdrop, both premultiplied:
//   multiply ... luminosity   a blend node of the straight colours, both made opaque, put
//                             together with masks into the W3C result, alpha included.
//   destinationOut            D x (1 - Sa): a mask node, D masked by S's inverted alpha.
//   sourceAtop                S x Da + D x (1 - Sa): S masked by D's alpha, over D masked
//                             by S's inverted alpha.
//   destinationOver           D + S x (1 - Da): D drawn over S.
//   plusLighter, plusDarker   scui_plus_node with D as the backdrop.
// A mask node's inverted alpha has to reach past S, over all of D, so its mask carries a
// transparent rectangle over D's bounds.
//
// blendMode(_:):不用 GTK 4.22 才有的 copy、paste 與 composite 節點。
//
// 混合容器(scui_snapshot_blended)把內容包在一個 debug 節點裡送出，訊息寫明模式：即標記。視窗的 root widget 把它的樹畫成
// 節點，由 scui_blend_resolve 重建：依繪製順序走訪，把目前範圍內到此為止畫好的東西保存為節點清單，遇到標記時把這份清單當成一個
// 節點，以該模式的節點放在內容之下——也就是 copy 節點會讀到的背景。範圍與標記之間的變換與裁切會帶到內容上，讓兩者都在範圍的座標裡。
// 把子節點畫在離屏的節點(opacity、色彩矩陣、blur、shadow、mask、blend、cross-fade、repeat、fill、stroke)自成一個範圍，
// 如同 4.22 上離屏群組會限制 copy;標記的內容也是，以處理混合之中的混合。
//
// 各模式,S 為內容、D 為背景，皆為預乘：
//   multiply ... luminosity   以兩者皆轉為不透明的直接色彩做 blend 節點，再以遮罩組成 W3C 的完整結果(含 alpha)。
//   destinationOut            D x (1 - Sa):mask 節點,D 以 S 的反轉 alpha 遮罩。
//   sourceAtop                S x Da + D x (1 - Sa):S 以 D 的 alpha 遮罩，疊在以 S 反轉 alpha 遮罩的 D 之上。
//   destinationOver           D + S x (1 - Da):D 畫在 S 之上。
//   plusLighter、plusDarker   以 D 為背景的 scui_plus_node。
// mask 節點的反轉 alpha 必須超出 S、涵蓋整個 D,所以其遮罩帶有一個覆蓋 D 範圍的透明矩形。
#include "gtk_helpers.h"
#include "gtk_custom_root_widget.h"

#include <stdlib.h>
#include <string.h>

#define SCUI_BLEND_MARKER "scui-blend "

gboolean scui_blend_rewrite(void) {
#if GTK_CHECK_VERSION(4, 22, 0)
    static int enabled = -1;
    if (enabled < 0) {
        enabled = g_getenv("SCUI_GTK_BLEND_REWRITE") != NULL;
    }
    return enabled;
#else
    return TRUE;
#endif
}

// The outermost custom root between the widget and its native (window or popover): the
// one whose tree holds everything drawn behind the widget.
// 介於 widget 與其 native(視窗或 popover)之間最外層的 custom root:它的樹包含 widget 後方畫好的一切。
static GtkCustomRootWidget *scui_blend_root(GtkWidget *widget) {
    GtkWidget *native = GTK_WIDGET(gtk_widget_get_native(widget));
    GtkCustomRootWidget *root = NULL;
    for (GtkWidget *w = widget; w != NULL && w != native; w = gtk_widget_get_parent(w)) {
        if (GTK_IS_CUSTOM_ROOT_WIDGET(w)) {
            root = GTK_CUSTOM_ROOT_WIDGET(w);
        }
    }
    return root;
}

void scui_blend_note(GtkWidget *widget) {
    GtkCustomRootWidget *root = scui_blend_root(widget);
    if (root != NULL && !root->blending) {
        gtk_custom_root_widget_set_blending(root, TRUE);
    }
}

GskRenderNode *scui_blend_marker_new(GtkWidget *widget, GskRenderNode *content, int mode) {
    scui_blend_note(widget);
    return gsk_debug_node_new(content, g_strdup_printf(SCUI_BLEND_MARKER "%d", mode));
}

static gboolean scui_marker_mode(GskRenderNode *node, int *mode) {
    if (gsk_render_node_get_node_type(node) != GSK_DEBUG_NODE) {
        return FALSE;
    }
    const char *message = gsk_debug_node_get_message(node);
    if (message == NULL || !g_str_has_prefix(message, SCUI_BLEND_MARKER)) {
        return FALSE;
    }
    *mode = atoi(message + strlen(SCUI_BLEND_MARKER));
    return TRUE;
}

static guint scui_child_count(GskRenderNode *node) {
    switch (gsk_render_node_get_node_type(node)) {
    case GSK_CONTAINER_NODE:
        return gsk_container_node_get_n_children(node);
    case GSK_BLEND_NODE:
    case GSK_CROSS_FADE_NODE:
    case GSK_MASK_NODE:
        return 2;
    case GSK_TRANSFORM_NODE:
    case GSK_OPACITY_NODE:
    case GSK_COLOR_MATRIX_NODE:
    case GSK_REPEAT_NODE:
    case GSK_CLIP_NODE:
    case GSK_ROUNDED_CLIP_NODE:
    case GSK_SHADOW_NODE:
    case GSK_BLUR_NODE:
    case GSK_DEBUG_NODE:
    case GSK_FILL_NODE:
    case GSK_STROKE_NODE:
        return 1;
    default:
        return 0;
    }
}

static GskRenderNode *scui_child(GskRenderNode *node, guint i) {
    switch (gsk_render_node_get_node_type(node)) {
    case GSK_CONTAINER_NODE:
        return gsk_container_node_get_child(node, i);
    case GSK_BLEND_NODE:
        return i == 0 ? gsk_blend_node_get_bottom_child(node) : gsk_blend_node_get_top_child(node);
    case GSK_CROSS_FADE_NODE:
        return i == 0 ? gsk_cross_fade_node_get_start_child(node)
                      : gsk_cross_fade_node_get_end_child(node);
    case GSK_MASK_NODE:
        return i == 0 ? gsk_mask_node_get_source(node) : gsk_mask_node_get_mask(node);
    case GSK_TRANSFORM_NODE:
        return gsk_transform_node_get_child(node);
    case GSK_OPACITY_NODE:
        return gsk_opacity_node_get_child(node);
    case GSK_COLOR_MATRIX_NODE:
        return gsk_color_matrix_node_get_child(node);
    case GSK_REPEAT_NODE:
        return gsk_repeat_node_get_child(node);
    case GSK_CLIP_NODE:
        return gsk_clip_node_get_child(node);
    case GSK_ROUNDED_CLIP_NODE:
        return gsk_rounded_clip_node_get_child(node);
    case GSK_SHADOW_NODE:
        return gsk_shadow_node_get_child(node);
    case GSK_BLUR_NODE:
        return gsk_blur_node_get_child(node);
    case GSK_DEBUG_NODE:
        return gsk_debug_node_get_child(node);
    case GSK_FILL_NODE:
        return gsk_fill_node_get_child(node);
    case GSK_STROKE_NODE:
        return gsk_stroke_node_get_child(node);
    default:
        return NULL;
    }
}

// Every node with a marker at or below it, so the walk only takes apart what it must.
// 自身或其下有標記的每個節點，讓走訪只拆開必須拆的部分。
static gboolean scui_mark(GskRenderNode *node, GHashTable *marked) {
    int mode;
    gboolean has = scui_marker_mode(node, &mode);
    guint n = scui_child_count(node);
    for (guint i = 0; i < n; i++) {
        has |= scui_mark(scui_child(node, i), marked);
    }
    if (has) {
        g_hash_table_add(marked, node);
    }
    return has;
}

// The node again with new children, for the nodes that draw them offscreen.
// 以新的子節點重建節點，用於把子節點畫在離屏的那些節點。
static GskRenderNode *scui_rebuild(GskRenderNode *node, GskRenderNode **c) {
    switch (gsk_render_node_get_node_type(node)) {
    case GSK_OPACITY_NODE:
        return gsk_opacity_node_new(c[0], gsk_opacity_node_get_opacity(node));
    case GSK_COLOR_MATRIX_NODE:
        return gsk_color_matrix_node_new(
            c[0], gsk_color_matrix_node_get_color_matrix(node),
            gsk_color_matrix_node_get_color_offset(node)
        );
    case GSK_REPEAT_NODE: {
        graphene_rect_t bounds;
        gsk_render_node_get_bounds(node, &bounds);
        return gsk_repeat_node_new(&bounds, c[0], gsk_repeat_node_get_child_bounds(node));
    }
    case GSK_SHADOW_NODE: {
        gsize n = gsk_shadow_node_get_n_shadows(node);
        GskShadow *shadows = g_new(GskShadow, n);
        for (gsize i = 0; i < n; i++) {
            shadows[i] = *gsk_shadow_node_get_shadow(node, i);
        }
        GskRenderNode *result = gsk_shadow_node_new(c[0], shadows, n);
        g_free(shadows);
        return result;
    }
    case GSK_BLUR_NODE:
        return gsk_blur_node_new(c[0], gsk_blur_node_get_radius(node));
    case GSK_BLEND_NODE:
        return gsk_blend_node_new(c[0], c[1], gsk_blend_node_get_blend_mode(node));
    case GSK_CROSS_FADE_NODE:
        return gsk_cross_fade_node_new(c[0], c[1], gsk_cross_fade_node_get_progress(node));
    case GSK_MASK_NODE:
        return gsk_mask_node_new(c[0], c[1], gsk_mask_node_get_mask_mode(node));
    case GSK_FILL_NODE:
        return gsk_fill_node_new(
            c[0], gsk_fill_node_get_path(node), gsk_fill_node_get_fill_rule(node)
        );
    case GSK_STROKE_NODE:
        return gsk_stroke_node_new(
            c[0], gsk_stroke_node_get_path(node), gsk_stroke_node_get_stroke(node)
        );
    default:
        return gsk_render_node_ref(node);
    }
}

// The node under the transforms and clips between the scope and it, outermost first in
// `wraps`. Takes the node.
// 把節點放進範圍與它之間的變換與裁切之下(`wraps` 由外而內)。接管該節點。
static GskRenderNode *scui_wrap(GskRenderNode *node, GPtrArray *wraps) {
    for (guint i = wraps->len; i-- > 0;) {
        GskRenderNode *wrap = g_ptr_array_index(wraps, i);
        GskRenderNode *next;
        switch (gsk_render_node_get_node_type(wrap)) {
        case GSK_TRANSFORM_NODE:
            next = gsk_transform_node_new(node, gsk_transform_node_get_transform(wrap));
            break;
        case GSK_CLIP_NODE:
            next = gsk_clip_node_new(node, gsk_clip_node_get_clip(wrap));
            break;
        default:
            next = gsk_rounded_clip_node_new(node, gsk_rounded_clip_node_get_clip(wrap));
            break;
        }
        gsk_render_node_unref(node);
        node = next;
    }
    return node;
}

// The node with a transparent rectangle over `bounds`, so its own bounds cover them: both
// inputs are padded to the union of their bounds, so every mask and colour matrix built from
// them covers the whole area either one draws in.
// 節點加上一個覆蓋 `bounds` 的透明矩形，讓它自己的範圍涵蓋該處：兩個輸入都補到兩者範圍的聯集，讓由它們建出的每個
// 遮罩與色彩矩陣都涵蓋任一者會畫到的整個區域。
static GskRenderNode *scui_padded(GskRenderNode *node, const graphene_rect_t *bounds) {
    const GdkRGBA clear = {0, 0, 0, 0};
    GskRenderNode *pad = gsk_color_node_new(&clear, bounds);
    GskRenderNode *nodes[2] = {pad, node};
    GskRenderNode *result = gsk_container_node_new(nodes, 2);
    gsk_render_node_unref(pad);
    return result;
}

static GskRenderNode *scui_pair(GskRenderNode *below, GskRenderNode *above) {
    GskRenderNode *nodes[2] = {below, above};
    return gsk_container_node_new(nodes, 2);
}

// D and S padded to the same bounds. / D 與 S 已補到相同範圍。
static GskRenderNode *scui_blend_apply_padded(
    GskRenderNode *d, GskRenderNode *s, int mode, const graphene_rect_t *bounds
) {
    switch (mode) {
    case SCUI_BLEND_DESTINATION_OUT:
        return gsk_mask_node_new(d, s, GSK_MASK_MODE_INVERTED_ALPHA);
    case SCUI_BLEND_SOURCE_ATOP: {
        GskRenderNode *kept = gsk_mask_node_new(d, s, GSK_MASK_MODE_INVERTED_ALPHA);
        GskRenderNode *inside = gsk_mask_node_new(s, d, GSK_MASK_MODE_ALPHA);
        GskRenderNode *result = scui_pair(kept, inside);
        gsk_render_node_unref(kept);
        gsk_render_node_unref(inside);
        return result;
    }
    case SCUI_BLEND_DESTINATION_OVER:
        return scui_pair(s, d);
    case SCUI_BLEND_PLUS_LIGHTER:
    case SCUI_BLEND_PLUS_DARKER:
        return scui_plus_node(d, s, bounds, mode == SCUI_BLEND_PLUS_LIGHTER);
    default: {
        // GTK 4.14's GL renderer gets the blend node wrong over a translucent bottom: P132's
        // "½ multiply" read (112, 87, 125) on Ubuntu 24.04, where the same tree drawn by Cairo
        // gives the expected (144, 102, 170) (CI 48222748657); over an opaque bottom it is right.
        // So the blend node only ever sees opaque inputs, and the W3C compositing is done
        // with masks: with cs and cb the straight colours, the result is
        //   Sa x X + D x (1 - Sa),   X = Da x B(cb, cs) + (1 - Da) x cs (opaque)
        // which is S x (1 - Da) + D x (1 - Sa) + Sa x Da x B, the formula itself.
        // GTK 4.14 的 GL renderer 在下層半透明時把 blend 節點算錯:P132 的「½ multiply」在 Ubuntu 24.04 上讀到
        // (112, 87, 125),同一棵樹用 Cairo 畫則是預期的 (144, 102, 170)(CI 48222748657);下層不透明時是對的。
        // 因此 blend 節點只拿到不透明的輸入，W3C 的合成改用遮罩完成：cs 與 cb 為直接色彩時，結果為
        //   Sa x X + D x (1 - Sa),   X = Da x B(cb, cs) + (1 - Da) x cs(不透明)
        // 即 S x (1 - Da) + D x (1 - Sa) + Sa x Da x B,也就是公式本身。
        const float keep_colour[16] = {1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0};
        graphene_matrix_t matrix;
        graphene_vec4_t opaque;
        graphene_matrix_init_from_float(&matrix, keep_colour);
        graphene_vec4_init(&opaque, 0, 0, 0, 1);
        GskRenderNode *cb = gsk_color_matrix_node_new(d, &matrix, &opaque);
        GskRenderNode *cs = gsk_color_matrix_node_new(s, &matrix, &opaque);
        GskRenderNode *mixed = gsk_blend_node_new(cb, cs, scui_gsk_blend_mode(mode));
        GskRenderNode *mixed_in_d = gsk_mask_node_new(mixed, d, GSK_MASK_MODE_ALPHA);
        GskRenderNode *x = scui_pair(cs, mixed_in_d);
        GskRenderNode *x_in_s = gsk_mask_node_new(x, s, GSK_MASK_MODE_ALPHA);
        GskRenderNode *result = scui_pair(d, x_in_s);
        gsk_render_node_unref(cb);
        gsk_render_node_unref(cs);
        gsk_render_node_unref(mixed);
        gsk_render_node_unref(mixed_in_d);
        gsk_render_node_unref(x);
        gsk_render_node_unref(x_in_s);
        return result;
    }
    }
}

// The content composited onto the backdrop with the mode (NULL: nothing is left).
// 以該模式把內容合成到背景上(NULL:什麼都不剩)。
static GskRenderNode *scui_blend_apply(GskRenderNode *backdrop, GskRenderNode *content, int mode) {
    if (backdrop == NULL) {
        // Over nothing every mode gives the content, except the two that keep only the backdrop's area.
        // 在空白之上，每種模式都得到內容本身，只有兩種只保留背景範圍的模式例外。
        if (mode == SCUI_BLEND_DESTINATION_OUT || mode == SCUI_BLEND_SOURCE_ATOP) {
            return NULL;
        }
        return gsk_render_node_ref(content);
    }
    graphene_rect_t bounds, content_bounds;
    gsk_render_node_get_bounds(backdrop, &bounds);
    gsk_render_node_get_bounds(content, &content_bounds);
    graphene_rect_union(&bounds, &content_bounds, &bounds);
    GskRenderNode *d = scui_padded(backdrop, &bounds);
    GskRenderNode *s = scui_padded(content, &bounds);
    GskRenderNode *result = scui_blend_apply_padded(d, s, mode, &bounds);
    gsk_render_node_unref(d);
    gsk_render_node_unref(s);
    return result;
}

typedef struct {
    GHashTable *marked;
    gboolean *found;
} ScuiResolve;

// What was drawn, without `area`: each node that reaches into it is replaced by up to four
// clips of it, the bands above, below, left and right of the area. A clip of a clip is taken
// as one clip of the inner node, so the pieces never nest.
// 先前畫好的東西，去掉 `area`:伸進該範圍的每個節點，都換成至多四個裁切——範圍上、下、左、右的條帶。對裁切再裁切時，
// 取為對內層節點的單一裁切，因此碎片永不巢狀。
static void scui_keep_outside(GPtrArray *old, const graphene_rect_t *area, GPtrArray *drawn) {
    for (guint i = 0; i < old->len; i++) {
        GskRenderNode *node = g_ptr_array_index(old, i);
        graphene_rect_t bounds;
        gsk_render_node_get_bounds(node, &bounds);
        if (!graphene_rect_intersection(&bounds, area, NULL)) {
            g_ptr_array_add(drawn, gsk_render_node_ref(node));
            continue;
        }
        GskRenderNode *base = node;
        if (gsk_render_node_get_node_type(node) == GSK_CLIP_NODE) {
            base = gsk_clip_node_get_child(node);
            graphene_rect_intersection(&bounds, gsk_clip_node_get_clip(node), &bounds);
        }
        graphene_rect_round_extents(&bounds, &bounds);
        float left = bounds.origin.x, top = bounds.origin.y;
        float right = left + bounds.size.width, bottom = top + bounds.size.height;
        float a_left = area->origin.x, a_top = area->origin.y;
        float a_right = a_left + area->size.width, a_bottom = a_top + area->size.height;
        float mid_top = MAX(top, a_top), mid_bottom = MIN(bottom, a_bottom);
        graphene_rect_t bands[4] = {
            GRAPHENE_RECT_INIT(left, top, right - left, MIN(bottom, a_top) - top),
            GRAPHENE_RECT_INIT(left, MAX(top, a_bottom), right - left, bottom - MAX(top, a_bottom)),
            GRAPHENE_RECT_INIT(left, mid_top, MIN(right, a_left) - left, mid_bottom - mid_top),
            GRAPHENE_RECT_INIT(MAX(left, a_right), mid_top, right - MAX(left, a_right), mid_bottom - mid_top),
        };
        for (int b = 0; b < 4; b++) {
            if (bands[b].size.width > 0 && bands[b].size.height > 0) {
                g_ptr_array_add(drawn, gsk_clip_node_new(base, &bands[b]));
            }
        }
    }
}

static GskRenderNode *scui_resolve_scope(ScuiResolve *r, GskRenderNode *node);

static void scui_resolve_into(
    ScuiResolve *r, GskRenderNode *node, GPtrArray *wraps, GPtrArray *drawn
) {
    if (!g_hash_table_contains(r->marked, node)) {
        g_ptr_array_add(drawn, scui_wrap(gsk_render_node_ref(node), wraps));
        return;
    }
    int mode;
    if (scui_marker_mode(node, &mode)) {
        *r->found = TRUE;
        GskRenderNode *content = scui_wrap(scui_resolve_scope(r, gsk_debug_node_get_child(node)), wraps);
        GskRenderNode *backdrop = NULL;
        if (drawn->len == 1) {
            backdrop = gsk_render_node_ref(g_ptr_array_index(drawn, 0));
        } else if (drawn->len > 1) {
            backdrop = gsk_container_node_new((GskRenderNode **)drawn->pdata, drawn->len);
        }
        GPtrArray *old = g_ptr_array_copy(drawn, (GCopyFunc)(void (*)(void))gsk_render_node_ref, NULL);
        g_ptr_array_set_free_func(old, (GDestroyNotify)gsk_render_node_unref);
        g_ptr_array_set_size(drawn, 0);
        if (backdrop == NULL) {
            GskRenderNode *result = scui_blend_apply(NULL, content, mode);
            if (result != NULL) {
                g_ptr_array_add(drawn, result);
            }
            g_ptr_array_unref(old);
            gsk_render_node_unref(content);
            return;
        }
        // Only the content's area changes: there the blend, clipped to it, and around it what was
        // drawn, cut into bands that leave the area out (scui_keep_outside). Blending over the whole
        // backdrop instead nested every earlier result in the next, and masking the area out of it
        // chained a mask per cell: P132's twenty cells never drew (CI 48226303324).
        // 只有內容的範圍會改變：那裡是裁到該範圍的混合結果，周圍則是先前畫好的東西，切成避開該範圍的條帶(scui_keep_outside)。
        // 改成對整個背景混合時，每個先前的結果都會被包進下一個；用遮罩把該範圍挖掉則會每格串起一層遮罩:P132 的二十格始終畫不出來
        // (CI 48226303324)。
        graphene_rect_t area;
        gsk_render_node_get_bounds(content, &area);
        graphene_rect_round_extents(&area, &area);
        // The backdrop inside the area: only the pieces that reach into it. / 範圍內的背景：只取伸進該範圍的部分。
        GPtrArray *under = g_ptr_array_new();
        for (guint i = 0; i < old->len; i++) {
            graphene_rect_t piece;
            gsk_render_node_get_bounds(g_ptr_array_index(old, i), &piece);
            if (graphene_rect_intersection(&piece, &area, NULL)) {
                g_ptr_array_add(under, g_ptr_array_index(old, i));
            }
        }
        GskRenderNode *under_node = gsk_container_node_new((GskRenderNode **)under->pdata, under->len);
        GskRenderNode *inside = gsk_clip_node_new(under_node, &area);
        gsk_render_node_unref(under_node);
        g_ptr_array_unref(under);
        GskRenderNode *blended = scui_blend_apply(inside, content, mode);
        scui_keep_outside(old, &area, drawn);
        if (blended != NULL) {
            g_ptr_array_add(drawn, gsk_clip_node_new(blended, &area));
            gsk_render_node_unref(blended);
        }
        g_ptr_array_unref(old);
        gsk_render_node_unref(inside);
        gsk_render_node_unref(backdrop);
        gsk_render_node_unref(content);
        return;
    }
    switch (gsk_render_node_get_node_type(node)) {
    case GSK_CONTAINER_NODE:
    case GSK_DEBUG_NODE: {
        guint n = scui_child_count(node);
        for (guint i = 0; i < n; i++) {
            scui_resolve_into(r, scui_child(node, i), wraps, drawn);
        }
        break;
    }
    case GSK_TRANSFORM_NODE:
    case GSK_CLIP_NODE:
    case GSK_ROUNDED_CLIP_NODE:
        g_ptr_array_add(wraps, node);
        scui_resolve_into(r, scui_child(node, 0), wraps, drawn);
        g_ptr_array_remove_index(wraps, wraps->len - 1);
        break;
    default: {
        GskRenderNode *children[2] = {NULL, NULL};
        guint n = scui_child_count(node);
        for (guint i = 0; i < n && i < 2; i++) {
            children[i] = scui_resolve_scope(r, scui_child(node, i));
        }
        g_ptr_array_add(drawn, scui_wrap(scui_rebuild(node, children), wraps));
        for (guint i = 0; i < 2; i++) {
            g_clear_pointer(&children[i], gsk_render_node_unref);
        }
        break;
    }
    }
}

// The node as a scope of its own: what it draws, with its markers resolved, as one node.
// 把節點當成自己的範圍：它畫出的東西(標記已解開)成為一個節點。
static GskRenderNode *scui_resolve_scope(ScuiResolve *r, GskRenderNode *node) {
    GPtrArray *drawn = g_ptr_array_new_with_free_func((GDestroyNotify)gsk_render_node_unref);
    GPtrArray *wraps = g_ptr_array_new();
    scui_resolve_into(r, node, wraps, drawn);
    GskRenderNode *result = drawn->len == 1
                                ? gsk_render_node_ref(g_ptr_array_index(drawn, 0))
                                : gsk_container_node_new((GskRenderNode **)drawn->pdata, drawn->len);
    g_ptr_array_unref(drawn);
    g_ptr_array_unref(wraps);
    return result;
}

GskRenderNode *scui_blend_resolve(GskRenderNode *tree, gboolean *found) {
    *found = FALSE;
    GHashTable *marked = g_hash_table_new(NULL, NULL);
    GskRenderNode *result;
    if (scui_mark(tree, marked)) {
        ScuiResolve r = {marked, found};
        result = scui_resolve_scope(&r, tree);
    } else {
        result = gsk_render_node_ref(tree);
    }
    g_hash_table_unref(marked);
    return result;
}
