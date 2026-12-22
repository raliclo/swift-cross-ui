// See include/CWindowsInputPane.h. WRL rather than C++/WinRT, for the reason
// CWindowsNotifications gives: the SDK already has everything it needs.
// 見 include/CWindowsInputPane.h。用 WRL 而非 C++/WinRT,理由見 CWindowsNotifications:SDK 已具備所需的一切。

#ifdef _WIN32

#include "CWindowsInputPane.h"

#include <windows.h>
#include <inputpaneinterop.h>
#include <roapi.h>
#include <windows.foundation.h>
#include <windows.ui.viewmanagement.h>
#include <wrl.h>
#include <wrl/wrappers/corewrappers.h>

#include <map>

using Microsoft::WRL::Callback;
using Microsoft::WRL::ComPtr;
using Microsoft::WRL::Wrappers::HStringReference;
namespace View = ABI::Windows::UI::ViewManagement;
namespace WF = ABI::Windows::Foundation;

namespace {

using VisibilityHandler =
    WF::ITypedEventHandler<View::InputPane *, View::InputPaneVisibilityEventArgs *>;

// One pane per window; used on the UI thread only. / 每個視窗一個，只在 UI 執行緒使用。
std::map<HWND, ComPtr<View::IInputPane>> g_panes;

HRESULT paneFor(HWND hwnd, ComPtr<View::IInputPane> &pane) {
    auto found = g_panes.find(hwnd);
    if (found != g_panes.end()) {
        pane = found->second;
        return S_OK;
    }
    ComPtr<IInputPaneInterop> interop;
    HRESULT hr = RoGetActivationFactory(
        HStringReference(RuntimeClass_Windows_UI_ViewManagement_InputPane).Get(),
        IID_PPV_ARGS(&interop));
    if (FAILED(hr)) return hr;
    hr = interop->GetForWindow(hwnd, IID_PPV_ARGS(&pane));
    if (SUCCEEDED(hr)) g_panes[hwnd] = pane;
    return hr;
}

}  // namespace

extern "C" int32_t scui_input_pane_watch(
    void *window, scui_input_pane_callback callback, void *context) {
    ComPtr<View::IInputPane> pane;
    HRESULT hr = paneFor(static_cast<HWND>(window), pane);
    if (FAILED(hr)) return hr;
    auto handler = Callback<VisibilityHandler>(
        [callback, context](View::IInputPane *, View::IInputPaneVisibilityEventArgs *args) -> HRESULT {
            // Without this Windows moves the window itself to show the caret.
            // 沒有這行,Windows 會自行移動視窗以顯示插入點。
            if (args) args->put_EnsuredFocusedElementInView(TRUE);
            callback(context);
            return S_OK;
        });
    EventRegistrationToken token;
    hr = pane->add_Showing(handler.Get(), &token);
    if (FAILED(hr)) return hr;
    return pane->add_Hiding(handler.Get(), &token);
}

extern "C" int32_t scui_input_pane_overlap(void *window) {
    HWND hwnd = static_cast<HWND>(window);
    ComPtr<View::IInputPane> pane;
    if (FAILED(paneFor(hwnd, pane))) return 0;
    // In the window's client coordinates, in physical pixels for a desktop
    // window; empty while the keyboard is hidden.
    // 以視窗 client 座標表示，桌面視窗為實體像素；鍵盤隱藏時為空。
    WF::Rect occluded = {};
    if (FAILED(pane->get_OccludedRect(&occluded)) || occluded.Height <= 0) return 0;
    RECT client;
    if (!GetClientRect(hwnd, &client)) return 0;
    if (occluded.X >= client.right || occluded.X + occluded.Width <= 0) return 0;
    LONG overlap = client.bottom - static_cast<LONG>(occluded.Y);
    if (overlap <= 0) return 0;
    return overlap < client.bottom ? overlap : client.bottom;
}

extern "C" int32_t scui_input_pane_try_show(void *window) {
    ComPtr<View::IInputPane> pane;
    if (FAILED(paneFor(static_cast<HWND>(window), pane))) return 0;
    ComPtr<View::IInputPane2> pane2;
    if (FAILED(pane.As(&pane2))) return 0;
    boolean shown = FALSE;
    if (FAILED(pane2->TryShow(&shown))) return 0;
    return shown ? 1 : 0;
}

#endif
