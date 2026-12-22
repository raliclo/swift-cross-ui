// The HWND under a GTK window, for Win32 calls made outside this module.
// GTK 視窗底下的 HWND,供本模組之外的 Win32 呼叫使用。

#include "include/gtk_helpers.h"

#ifdef G_OS_WIN32
#include <gdk/win32/gdkwin32.h>
#endif

void *scui_window_hwnd(GtkWidget *window) {
#ifdef G_OS_WIN32
    if (!GTK_IS_NATIVE(window)) return NULL;
    GdkSurface *surface = gtk_native_get_surface(GTK_NATIVE(window));
    return surface == NULL ? NULL : gdk_win32_surface_get_handle(surface);
#else
    (void)window;
    return NULL;
#endif
}
