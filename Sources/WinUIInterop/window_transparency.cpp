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

#endif  // _WIN32
