// A WinUI window whose unpainted pixels show what is behind it: the two pieces
// Composition needs that XAML does not do.
// 讓 WinUI 視窗未繪製的像素露出其後方:Composition 需要、而 XAML 不會做的兩件事。

#ifdef _WIN32

#include "WinUIInterop.h"

namespace {

struct QueueOptions {
    DWORD size;
    int threadType;
    int apartmentType;
};
using CreateQueueController = HRESULT(WINAPI *)(QueueOptions, void **);

struct BlurBehind {
    DWORD flags;
    BOOL enable;
    HRGN region;
    BOOL transitionOnMaximized;
};
using EnableBlurBehind = HRESULT(WINAPI *)(HWND, const BlurBehind *);
using SetWindowAttribute = HRESULT(WINAPI *)(HWND, DWORD, const void *, DWORD);

}  // namespace

// A system backdrop brush comes from a Windows.UI.Composition compositor, which
// needs a Windows.System.DispatcherQueue on its thread; WinUI's own queue is a
// different class. Kept for the life of the process. Returns the HRESULT.
// 系統背景筆刷來自 Windows.UI.Composition 的 compositor,它需要所在執行緒上有 Windows.System.DispatcherQueue;
// WinUI 自己的佇列是另一個類別。在行程存續期間保留。回傳 HRESULT。
int scui_ensure_system_dispatcher_queue(void) {
    static thread_local void *controller = nullptr;
    if (controller) return S_OK;
    HMODULE library = LoadLibraryW(L"CoreMessaging.dll");
    auto create = library ? reinterpret_cast<CreateQueueController>(
                                GetProcAddress(library, "CreateDispatcherQueueController"))
                          : nullptr;
    if (!create) return E_NOTIMPL;
    // DQTYPE_THREAD_CURRENT, DQTAT_COM_NONE
    return create({sizeof(QueueOptions), 2, 0}, &controller);
}

// DWM blends the window with what is behind it once blur-behind is on; the empty
// region keeps it from blurring anything. Returns the HRESULT.
// 開啟 blur-behind 之後,DWM 才會把視窗與其後方混合；空的區域讓它不模糊任何東西。回傳 HRESULT。
int scui_window_enable_alpha(void *window) {
    HMODULE library = LoadLibraryW(L"dwmapi.dll");
    auto enable = library ? reinterpret_cast<EnableBlurBehind>(
                                GetProcAddress(library, "DwmEnableBlurBehindWindow"))
                          : nullptr;
    if (!enable) return E_NOTIMPL;
    HRGN region = CreateRectRgn(-2, -2, -1, -1);
    BlurBehind blur = {3, TRUE, region, FALSE};  // DWM_BB_ENABLE | DWM_BB_BLURREGION
    HRESULT result = enable(static_cast<HWND>(window), &blur);
    DeleteObject(region);
    return result;
}

// The native title bar in dark or light. XAML's requestedTheme does not reach it, and
// without this it follows the system. 20 is DWMWA_USE_IMMERSIVE_DARK_MODE, 19 the same
// before Windows 10 2004. With `redraw`, a visible window's frame is painted again: the
// attribute alone does not do that on every build. GtkBackend does the same in
// gtk_titlebar_theme.c. Returns the HRESULT.
// 深色或淺色的原生標題列。XAML 的 requestedTheme 影響不到它，不設定時它跟隨系統。20 是 DWMWA_USE_IMMERSIVE_DARK_MODE,
// 19 是 Windows 10 2004 之前的同一項。`redraw` 時重畫可見視窗的外框：並非每個版本都會因屬性改變而重畫。
// GtkBackend 在 gtk_titlebar_theme.c 做同樣的事。回傳 HRESULT。
int scui_window_set_dark_title_bar(void *window, int dark, int redraw) {
    static HMODULE library = LoadLibraryW(L"dwmapi.dll");  // called on every window update / 每次視窗更新都會呼叫
    auto set = library ? reinterpret_cast<SetWindowAttribute>(
                             GetProcAddress(library, "DwmSetWindowAttribute"))
                       : nullptr;
    if (!set) return E_NOTIMPL;
    HWND handle = static_cast<HWND>(window);
    BOOL value = dark ? TRUE : FALSE;
    HRESULT result = set(handle, 20, &value, sizeof(value));
    if (FAILED(result)) result = set(handle, 19, &value, sizeof(value));
    if (SUCCEEDED(result) && redraw && IsWindowVisible(handle)) {
        SetWindowPos(handle, nullptr, 0, 0, 0, 0,
                     SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
    }
    return result;
}

#endif  // _WIN32
