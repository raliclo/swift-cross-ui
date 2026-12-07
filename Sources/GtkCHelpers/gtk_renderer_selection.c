#include "gtk_helpers.h"
#ifdef __APPLE__
#include <epoxy/gl.h>
#endif

void scui_gtk_configure_renderer(void) {
#ifdef __APPLE__
    // Apple software GL misrenders window blends; Cairo preserves all blend modes.
    // Apple 軟體 GL 會畫錯視窗混色；Cairo 可正確保留所有混色模式。
    // Respect explicit renderer choices and retain GL on hardware drivers.
    // 尊重明確指定的 renderer，硬體驅動仍使用 GL。
    const char *requested = g_getenv("GSK_RENDERER");
    if (requested && *requested) return;
    if (!gtk_init_check()) return;
    GdkSurface *surface = gdk_surface_new_toplevel(gdk_display_get_default());
    GdkGLContext *previous = gdk_gl_context_get_current();
    if (previous) g_object_ref(previous);
    GError *error = NULL;
    GdkGLContext *context = gdk_surface_create_gl_context(surface, &error);
    gboolean software = FALSE;
    if (context && gdk_gl_context_realize(context, &error)) {
        gdk_gl_context_make_current(context);
        software = g_strcmp0((const char *)glGetString(GL_RENDERER), "Apple Software Renderer") == 0;
    }
    if (previous) gdk_gl_context_make_current(previous);
    else gdk_gl_context_clear_current();
    g_clear_object(&previous);
    g_clear_object(&context);
    g_clear_error(&error);
    gdk_surface_destroy(surface);
    if (software) g_setenv("GSK_RENDERER", "cairo", TRUE);
#endif
}
