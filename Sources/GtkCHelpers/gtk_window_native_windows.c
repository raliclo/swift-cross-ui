// The HWND behind a GTK window, for GtkAccessibilityWindows.swift, which needs the window itself: UI Automation asks an
// HWND for its tree. NULL off Windows and before the window is shown.
// GTK 視窗背後的 HWND,供 GtkAccessibilityWindows.swift 使用，它需要視窗本身:UI Automation 向 HWND 要求其樹。非 Windows 以及視窗顯示之前為 NULL。

#include "include/gtk_helpers.h"

#ifdef G_OS_WIN32
#include <gdk/win32/gdkwin32.h>
#endif

void *scui_window_native_windows(GtkWidget *window) {
#ifdef G_OS_WIN32
    GdkSurface *surface = GTK_IS_NATIVE(window) ? gtk_native_get_surface(GTK_NATIVE(window)) : NULL;
    return surface != NULL ? gdk_win32_surface_get_handle(surface) : NULL;
#else
    (void)window;
    return NULL;
#endif
}
