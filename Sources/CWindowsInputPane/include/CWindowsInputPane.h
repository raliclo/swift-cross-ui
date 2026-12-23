// The Windows touch keyboard, as one window sees it, for WinUIBackend and for
// GtkBackend on Windows.
//
// Windows.UI.ViewManagement.InputPane reports where the touch keyboard is. In a
// desktop app InputPane.GetForCurrentView() has no view to return one for;
// IInputPaneInterop::GetForWindow (inputpaneinterop.h) gives it for a window
// handle. Empty off Windows.
//
// Windows 觸控鍵盤在某個視窗上的狀態，供 WinUIBackend 與 Windows 上的 GtkBackend 使用。Windows.UI.ViewManagement.InputPane 會回報觸控
// 鍵盤的位置。桌面 app 中 InputPane.GetForCurrentView() 沒有 view 可用；改由 IInputPaneInterop::GetForWindow(inputpaneinterop.h)以視窗
// handle 取得。非 Windows 平台為空。

#ifndef SCUI_C_WINDOWS_INPUT_PANE_H
#define SCUI_C_WINDOWS_INPUT_PANE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Called on the thread that owns the window when the keyboard shows or hides.
/// 鍵盤顯示或隱藏時，在擁有該視窗的執行緒上呼叫。
typedef void (*scui_input_pane_callback)(void *context);

/// Watches the touch keyboard for `hwnd`. Returns 0, or the HRESULT that failed;
/// with REGDB_E_CLASSNOTREG or E_NOTIMPL the machine has no InputPane at all.
/// `context` is kept for as long as the process runs. Call it once a text input
/// has the focus, not while the app launches: it talks to other processes.
///
/// 為 `hwnd` 監看觸控鍵盤。回傳 0,或失敗的 HRESULT。`context` 會保留到行程結束。請在文字輸入取得焦點後呼叫，不要在 app 啟動期間：它會與其他行程通訊。
int32_t scui_input_pane_watch(void *hwnd, scui_input_pane_callback callback, void *context);

/// The bottom part of `hwnd`'s client area the keyboard covers, in physical
/// pixels; 0 when it is hidden or elsewhere, and before the window is watched.
/// Answers from what the last event said, so it never waits.
/// 鍵盤遮住 `hwnd` client 區域下方的高度(實體像素);隱藏、位於別處或尚未監看時為 0。依最近一次事件回答，因此永遠不會等待。
int32_t scui_input_pane_overlap(void *hwnd);

/// Asks for the keyboard, as a touch on a WinUI text box does. Returns 1 when
/// Windows showed it; without a touch screen it does not.
/// 要求顯示鍵盤，如同觸碰 WinUI 文字框。Windows 顯示鍵盤時回傳 1;沒有觸控螢幕時不會顯示。
int32_t scui_input_pane_try_show(void *hwnd);

#ifdef __cplusplus
}
#endif

#endif
