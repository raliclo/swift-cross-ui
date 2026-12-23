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

// Where each window's keyboard is, on the screen in physical pixels, from the last
// Showing or Hiding. Never asked for with IInputPane::get_OccludedRect: that starts
// Windows' input host with a blocking call to another process, and it sometimes
// does not return. P2 hung there at launch, its window still hidden, in 1 launch
// of 70 (CI run 51323360246, stack: get_OccludedRect > GetInputHostManagerBroker >
// CoCreateInstance), and layout asks for this value every time.
//
// 每個視窗的鍵盤位置，以螢幕實體像素表示，來自最近一次 Showing 或 Hiding。絕不以 IInputPane::get_OccludedRect 詢問：那會以阻塞式的跨行程呼叫啟動
// Windows 的輸入主機，而且有時不會返回。P2 曾在啟動時停在那裡、視窗仍未顯示，70 次啟動中有 1 次(CI run 51323360246,堆疊:
// get_OccludedRect > GetInputHostManagerBroker > CoCreateInstance),而每次排版都會需要這個值。
std::map<HWND, RECT> g_keyboards;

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
    HWND hwnd = static_cast<HWND>(window);
    auto shown = Callback<VisibilityHandler>(
        [hwnd, callback, context](View::IInputPane *, View::IInputPaneVisibilityEventArgs *args) -> HRESULT {
            // In the window's client coordinates, in physical pixels for a desktop
            // window; kept on the screen, where it stays when the window is resized.
            // 以視窗 client 座標表示，桌面視窗為實體像素；改以螢幕座標保存，視窗改變大小時它仍在原處。
            WF::Rect area = {};
            POINT origin = {0, 0};
            if (args && SUCCEEDED(args->get_OccludedRect(&area)) && area.Height > 0 &&
                ClientToScreen(hwnd, &origin)) {
                RECT keyboard;
                keyboard.left = origin.x + static_cast<LONG>(area.X);
                keyboard.top = origin.y + static_cast<LONG>(area.Y);
                keyboard.right = keyboard.left + static_cast<LONG>(area.Width);
                keyboard.bottom = keyboard.top + static_cast<LONG>(area.Height);
                g_keyboards[hwnd] = keyboard;
            } else {
                g_keyboards.erase(hwnd);
            }
            // Without this Windows moves the window itself to show the caret.
            // 沒有這行,Windows 會自行移動視窗以顯示插入點。
            if (args) args->put_EnsuredFocusedElementInView(TRUE);
            callback(context);
            return S_OK;
        });
    auto hidden = Callback<VisibilityHandler>(
        [hwnd, callback, context](View::IInputPane *, View::IInputPaneVisibilityEventArgs *) -> HRESULT {
            g_keyboards.erase(hwnd);
            callback(context);
            return S_OK;
        });
    EventRegistrationToken token;
    hr = pane->add_Showing(shown.Get(), &token);
    if (FAILED(hr)) return hr;
    return pane->add_Hiding(hidden.Get(), &token);
}

extern "C" int32_t scui_input_pane_overlap(void *window) {
    HWND hwnd = static_cast<HWND>(window);
    auto found = g_keyboards.find(hwnd);
    if (found == g_keyboards.end()) return 0;
    RECT client;
    POINT origin = {0, 0};
    if (!GetClientRect(hwnd, &client) || !ClientToScreen(hwnd, &origin)) return 0;
    const RECT &keyboard = found->second;
    if (keyboard.left >= origin.x + client.right || keyboard.right <= origin.x) return 0;
    // Above the window, or below it. 在視窗上方或下方。
    if (keyboard.bottom < origin.y + client.bottom) return 0;
    LONG overlap = origin.y + client.bottom - keyboard.top;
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
