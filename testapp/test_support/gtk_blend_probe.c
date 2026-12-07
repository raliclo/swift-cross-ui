// Exercise the production blend nodes and record the active driver.
// 測試正式混色節點，並記錄實際使用的驅動程式。
#include "../../Sources/GtkCHelpers/gtk_passthrough_fixed.c"
#include "../../Sources/GtkCHelpers/gtk_renderer_selection.c"
#include <epoxy/gl.h>
#include <stdio.h>

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    setvbuf(stdout, NULL, _IONBF, 0);
    const char *requested = g_getenv("GSK_RENDERER");
    gboolean explicit_renderer = requested && *requested;
    scui_gtk_configure_renderer();
    gtk_init();
    GdkDisplay *display = gdk_display_get_default();
    GdkSurface *surface = gdk_surface_new_toplevel(display);
    int failed = 0;
    GskRenderer *renderer = gsk_renderer_new_for_surface(surface);
    printf("GTK %u.%u.%u; renderer=%s; display=%s\n", gtk_get_major_version(),
           gtk_get_minor_version(), gtk_get_micro_version(), G_OBJECT_TYPE_NAME(renderer),
           G_OBJECT_TYPE_NAME(display));
    GError *error = NULL;
    GdkGLContext *context = gdk_surface_create_gl_context(surface, &error);
    if (context && gdk_gl_context_realize(context, &error)) {
        gdk_gl_context_make_current(context);
        printf("GL vendor=%s; renderer=%s; version=%s\n", glGetString(GL_VENDOR),
               glGetString(GL_RENDERER), glGetString(GL_VERSION));
        // The VM driver must select Cairo unless the caller chose a renderer.
        // VM 軟體驅動必須選用 Cairo，除非呼叫端已明確指定。
        if (!explicit_renderer && g_strcmp0((const char *)glGetString(GL_RENDERER), "Apple Software Renderer") == 0)
            failed |= !GSK_IS_CAIRO_RENDERER(renderer);
        gdk_gl_context_clear_current();
    } else {
        printf("GL unavailable: %s\n", error ? error->message : "no context");
    }
    g_clear_error(&error);
    g_clear_object(&context);
    const graphene_rect_t bounds = GRAPHENE_RECT_INIT(0, 0, 16, 16);
    GdkRGBA d = {0.3, 0.42, 0.72, 1};
    const GdkRGBA s = {0.9, 0.2, 0.5, 1}, white = {1, 1, 1, 1};
    const char *names[] = {"plusDarker", "plusLighter", "opacityMultiply"};
    const double source_rgb[] = {0.9, 0.2, 0.5}, backdrop_rgb[] = {0.3, 0.42, 0.72};
    /* Accumulate selection and blend failures. / 累計 renderer 選擇與混色錯誤。 */
    for (int sample = 0; sample < 6; sample++) {
        int i = sample % 3;
        d.alpha = sample < 3 ? 1.0f : 0.5f;
        GskRenderNode *back = gsk_color_node_new(&d, &bounds);
        GskRenderNode *source = gsk_color_node_new(&s, &bounds);
        GskRenderNode *result;
        if (i < 2) {
            result = scui_plus_node(source, &bounds, i == 1);
        } else {
            GskRenderNode *faded = gsk_opacity_node_new(source, 0.5f);
            GskRenderNode *paste = gsk_paste_node_new(&bounds, 0);
            result = gsk_blend_node_new(paste, faded, GSK_BLEND_MODE_MULTIPLY);
            gsk_render_node_unref(paste);
            gsk_render_node_unref(faded);
        }
        GskRenderNode *mask = gsk_color_node_new(&white, &bounds);
        GskRenderNode *replace = gsk_composite_node_new(result, mask, GSK_PORTER_DUFF_SOURCE);
        GskRenderNode *copy = gsk_copy_node_new(replace);
        GskRenderNode *foreground = gsk_render_node_ref(copy);
        GskRenderNode *children[] = {back, foreground};
        GskRenderNode *root = gsk_container_node_new(children, 2);
        GdkTexture *texture = gsk_renderer_render_texture(renderer, root, &bounds);
        unsigned char pixels[16 * 16 * 4];
        gdk_texture_download(texture, pixels, 16 * 4);
        int expected[3];
        for (int c = 0; c < 3; c++) {
            double a = i == 2 ? 0.5 : 1.0, b = d.alpha;
            double x = source_rgb[c], y = backdrop_rgb[c];
            double value = i == 0 ? fmax(0, fmin(1, a + b) - a * (1 - x) - b * (1 - y))
                         : i == 1 ? fmin(1, a * x + b * y)
                                  : a * (1 - b) * x + a * b * x * y + (1 - a) * b * y;
            expected[c] = (int)lround(value * 255);
        }
        printf("%s alpha=%.1f RGB=(%u,%u,%u), expected=(%d,%d,%d)\n", names[i], d.alpha,
               pixels[2], pixels[1], pixels[0], expected[0], expected[1], expected[2]);
        for (int c = 0; c < 3; c++) failed |= abs(pixels[2 - c] - expected[c]) > 8;
        int expected_alpha = (int)lround(255 * (i == 2 ? 0.5 + 0.5 * d.alpha : 1.0));
        failed |= abs(pixels[3] - expected_alpha) > 2;
        char *png = g_strdup_printf("%s-%s-%d.png", argv[1], names[i], sample);
        char *node = g_strdup_printf("%s-%s-%d.node", argv[1], names[i], sample);
        if (!gdk_texture_save_to_png(texture, png) || !gsk_render_node_write_to_file(root, node, NULL)) failed = 1;
        g_free(png);
        g_free(node);
        g_object_unref(texture);
        gsk_render_node_unref(root);
        gsk_render_node_unref(foreground);
        gsk_render_node_unref(copy);
        gsk_render_node_unref(replace);
        gsk_render_node_unref(mask);
        gsk_render_node_unref(result);
        gsk_render_node_unref(source);
        gsk_render_node_unref(back);
    }
    gsk_renderer_unrealize(renderer);
    g_object_unref(renderer);
    gdk_surface_destroy(surface);
    return failed;
}
