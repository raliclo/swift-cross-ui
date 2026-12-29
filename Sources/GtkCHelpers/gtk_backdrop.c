// Materials and Liquid Glass for a passthrough fixed: what is already drawn behind the
// widget, blurred, more saturated, with a fill over it and a line inside the edge, cut to a
// path. GTK has no widget or CSS property for this (backdrop-filter is not in its CSS); GSK
// 4.22's copy and paste nodes, which blendMode(_:) already uses, are what reach the pixels.
//
// passthrough fixed 的材質與 Liquid Glass:把 widget 後方已畫好的內容模糊、提高飽和度、覆上填色並在邊緣內側加一道線，再裁成
// 路徑。GTK 沒有對應的 widget 或 CSS 屬性(其 CSS 沒有 backdrop-filter);能取得那些像素的是 blendMode(_:) 已在使用的
// GSK 4.22 copy 與 paste 節點。
#include "gtk_helpers.h"

struct _ScuiBackdrop {
    GskPath *path;
    GskFillRule rule;
    float blur;
    float saturation;
    GdkRGBA fill;
    GdkRGBA pressed_fill;
    GdkRGBA edge;
    gboolean pressed;
};

static GskPath *scui_backdrop_path(
    const unsigned char *verbs, int verb_count, const double *coords, int coord_count
) {
    GskPathBuilder *builder = gsk_path_builder_new();
    int at = 0;
    for (int i = 0; i < verb_count; i++) {
        int need = verbs[i] == 2 ? 6 : (verbs[i] == 3 ? 0 : 2);
        if (at + need > coord_count) {
            break;
        }
        float c[6] = {0};
        for (int j = 0; j < need; j++) {
            c[j] = (float)coords[at + j];
        }
        switch (verbs[i]) {
            case 0: gsk_path_builder_move_to(builder, c[0], c[1]); break;
            case 1: gsk_path_builder_line_to(builder, c[0], c[1]); break;
            case 2: gsk_path_builder_cubic_to(builder, c[0], c[1], c[2], c[3], c[4], c[5]); break;
            default: gsk_path_builder_close(builder); break;
        }
        at += need;
    }
    return gsk_path_builder_free_to_path(builder);
}

ScuiBackdrop *scui_backdrop_new(
    const unsigned char *verbs, int verb_count, const double *coords, int coord_count,
    gboolean even_odd, float blur, float saturation, const float fill[4],
    const float pressed_fill[4], const float edge[4]
) {
    ScuiBackdrop *self = g_new0(ScuiBackdrop, 1);
    self->path = scui_backdrop_path(verbs, verb_count, coords, coord_count);
    self->rule = even_odd ? GSK_FILL_RULE_EVEN_ODD : GSK_FILL_RULE_WINDING;
    self->blur = blur;
    self->saturation = saturation;
    self->fill = (GdkRGBA){fill[0], fill[1], fill[2], fill[3]};
    self->pressed_fill =
        (GdkRGBA){pressed_fill[0], pressed_fill[1], pressed_fill[2], pressed_fill[3]};
    self->edge = (GdkRGBA){edge[0], edge[1], edge[2], edge[3]};
    return self;
}

void scui_backdrop_free(ScuiBackdrop *self) {
    gsk_path_unref(self->path);
    g_free(self);
}

gboolean scui_backdrop_get_pressed(const ScuiBackdrop *self) {
    return self->pressed;
}

void scui_backdrop_set_pressed(ScuiBackdrop *self, gboolean pressed) {
    self->pressed = pressed;
}

void scui_backdrop_snapshot(
    const ScuiBackdrop *self, GtkSnapshot *snapshot, int group_depth,
    const graphene_matrix_t *to_group
) {
    graphene_rect_t bounds;
    if (!gsk_path_get_bounds(self->path, &bounds)) {
        return;
    }
    // The blur at an edge needs the pixels three standard deviations past it.
    // 邊緣處的模糊需要其外三個標準差以內的像素。
    graphene_rect_t sampled;
    graphene_rect_inset_r(&bounds, -3.0f * self->blur, -3.0f * self->blur, &sampled);

    gboolean own_copy = group_depth < 0;
    if (own_copy) {
        gtk_snapshot_push_copy(snapshot);
    }
    gtk_snapshot_push_fill(snapshot, self->path, self->rule);

    // Saturation as in gtk_passthrough_fixed.c. The alpha is scaled up because beside the
    // window's edge the blur averages in the nothing outside it: left translucent there, the
    // sharp backdrop would show through. The matrix works on un-premultiplied colour, so
    // only the alpha changes.
    // 飽和度同 gtk_passthrough_fixed.c。放大 alpha,是因為在視窗邊緣旁，模糊會把視窗外的「空無」平均進來：若讓它保持半透明，
    // 清晰的背景就會透出來。矩陣作用於未預乘的顏色，因此只有 alpha 改變。
    float s = self->saturation;
    const float m[16] = {
        0.213f + 0.787f * s, 0.213f - 0.213f * s, 0.213f - 0.213f * s, 0,
        0.715f - 0.715f * s, 0.715f + 0.285f * s, 0.715f - 0.715f * s, 0,
        0.072f - 0.072f * s, 0.072f - 0.072f * s, 0.072f + 0.928f * s, 0,
        0, 0, 0, 16,
    };
    graphene_matrix_t matrix;
    graphene_vec4_t offset;
    graphene_matrix_init_from_float(&matrix, m);
    graphene_vec4_init(&offset, 0, 0, 0, 0);
    gtk_snapshot_push_color_matrix(snapshot, &matrix, &offset);
    // GSK's radius is twice the standard deviation. / GSK 的半徑是標準差的兩倍。
    gtk_snapshot_push_blur(snapshot, 2.0f * self->blur);
    // GSK lays a paste out in the coordinates its copy was taken in, not in those here.
    // GSK 以取得 copy 時的座標放置 paste,而不是此處的座標。
    gboolean moved = !own_copy && !graphene_matrix_is_identity(to_group);
    if (moved) {
        graphene_matrix_t from_group;
        double xx, yx, xy, yy, x0, y0;
        gtk_snapshot_save(snapshot);
        // As a 2D transform: GSK calls a plain matrix's kind unknown, and its Cairo renderer
        // draws pink in place of such a node (run 52463355426, Windows).
        // 以 2D 變換表示:GSK 把一般矩陣的種類視為未知，其 Cairo renderer 會把這種節點畫成粉紅色(run 52463355426,Windows)。
        if (graphene_matrix_inverse(to_group, &from_group) &&
            graphene_matrix_to_2d(&from_group, &xx, &yx, &xy, &yy, &x0, &y0)) {
            GskTransform *transform = gsk_transform_matrix_2d(
                NULL, (float)xx, (float)yx, (float)xy, (float)yy, (float)x0, (float)y0
            );
            gtk_snapshot_transform(snapshot, transform);
            gsk_transform_unref(transform);
        }
        graphene_rect_t here = sampled;
        graphene_matrix_transform_bounds(to_group, &here, &sampled);
    }
    GskRenderNode *paste = gsk_paste_node_new(&sampled, own_copy ? 0 : (gsize)group_depth);
    gtk_snapshot_append_node(snapshot, paste);
    gsk_render_node_unref(paste);
    if (moved) {
        gtk_snapshot_restore(snapshot);
    }
    gtk_snapshot_pop(snapshot);
    gtk_snapshot_pop(snapshot);

    gtk_snapshot_append_color(snapshot, self->pressed ? &self->pressed_fill : &self->fill, &bounds);
    if (self->edge.alpha > 0) {
        // Two points wide on the outline, of which the clip keeps the inner one.
        // 沿外框兩點寬，裁切後保留內側的一點。
        GskStroke *line = gsk_stroke_new(2.0f);
        gtk_snapshot_append_stroke(snapshot, self->path, line, &self->edge);
        gsk_stroke_free(line);
    }
    gtk_snapshot_pop(snapshot);
    if (own_copy) {
        gtk_snapshot_pop(snapshot);
    }
}
