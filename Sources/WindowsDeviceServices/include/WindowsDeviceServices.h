#ifndef WINDOWS_DEVICE_SERVICES_H
#define WINDOWS_DEVICE_SERVICES_H

// Device services of Windows that WinUIBackend and GtkBackend share: a service follows the OS,
// not the UI toolkit (testapp/plan/plan-android-jni.md, section 6). WinRT called through its C
// ABI, so a GTK app on Windows needs no swift-winui. Empty on every other platform.
// The callbacks may arrive on any thread.
//
// WinUIBackend 與 GtkBackend 共用的 Windows 裝置服務：服務跟著作業系統，不跟 UI toolkit(plan-android-jni.md 第 6 節)。
// 經由 WinRT 的 C ABI 呼叫，所以 Windows 上的 GTK app 不需要 swift-winui。在其他平台上是空的。callback 可能在任何執行緒上到達。

#ifdef _WIN32

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// `status`: 1 played, 0 no haptic device, -1 a device is there but refused or failed. `call` is the
// WinRT call that decided it and `answer` what it said; both are valid during the callback only.
// `status`:1 已播放,0 沒有觸覺裝置,-1 有裝置但拒絕或失敗。`call` 是決定結果的 WinRT 呼叫,`answer` 是它的回答；
// 兩者只在 callback 期間有效。
typedef void (*scui_win_haptics_done)(void *context, int status, const char *call,
                                      const char *answer);

// Plays `waveform` (a HID haptics usage, 0x1003 = click), or `fallback` where the device lacks it.
// Call on the UI thread: InputHapticsManager is per thread. / 在 UI 執行緒上呼叫:InputHapticsManager 是每執行緒一份。
void scui_win_haptics_play(uint16_t waveform, uint16_t fallback, double intensity,
                           scui_win_haptics_done done, void *context);

typedef struct scui_win_share scui_win_share;

enum {
    SCUI_WIN_SHARE_COMPLETED = 1, // `text`: the target's name, may be empty / 目標名稱，可能為空
    SCUI_WIN_SHARE_CANCELED = 0,
    SCUI_WIN_SHARE_FAILED = -1,      // `text`: the call and its HRESULT / 呼叫與其 HRESULT
    SCUI_WIN_SHARE_UNSUPPORTED = -2, // DataTransferManager.IsSupported() is false, or the class is absent
};

// The share UI took the content: DataRequested was raised and the package filled.
// 分享 UI 取走了內容：引發了 DataRequested,且已填好 package。
typedef void (*scui_win_share_presented)(void *context, const char *evidence);
typedef void (*scui_win_share_finished)(void *context, int status, const char *text);

// Opens the Windows share UI for `window` (an HWND), on the UI thread. Strings are UTF-16 and
// copied. `finished` is called once; NULL is returned when it was called already.
// 在 UI 執行緒上為 `window`(HWND)開啟 Windows 分享 UI。字串為 UTF-16,會複製一份。`finished` 只呼叫一次；
// 已經呼叫過時回傳 NULL。
scui_win_share *scui_win_share_present(void *window, const uint16_t *title,
                                       const uint16_t *description, const uint16_t *text,
                                       const uint16_t *link, const uint16_t *const *files,
                                       int fileCount, scui_win_share_presented presented,
                                       scui_win_share_finished finished, void *context);
// Asks for the share UI again, for a request it swallowed. / 再次要求分享 UI,用於它吞掉的要求。
void scui_win_share_show_again(scui_win_share *share);
// 1 when a window of another process is in front, with "class (process.exe)" in `name`; else 0.
// 前景是其他行程的視窗時為 1,`name` 為「class (process.exe)」;否則為 0。
int scui_win_share_foreground(scui_win_share *share, char *name, int size);
// Windows has no call that closes the share UI. This presses Escape in the window in front, when that
// is another process's, and activates the window the UI was opened for.
// Windows 沒有關閉分享 UI 的呼叫。前景是其他行程的視窗時，這裡在其中按 Escape,並啟用當初開啟 UI 的那個視窗。
void scui_win_share_dismiss(scui_win_share *share);
// Drops the caller's reference. / 釋放呼叫者的參考。
void scui_win_share_release(scui_win_share *share);

#ifdef __cplusplus
}
#endif

#endif // _WIN32

#endif
