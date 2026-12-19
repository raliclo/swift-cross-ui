#ifndef CWINDOWSPUSH_H
#define CWINDOWSPUSH_H

// WNS through the Windows App SDK's Microsoft.Windows.PushNotifications, in C
// over the raw WinRT ABI, so WinUIBackend and GtkBackend on Windows share one
// implementation (device services follow the OS, not the UI toolkit;
// testapp/plan/plan-android-jni.md section 6). Empty off Windows.
//
// The interface IIDs below were read from Microsoft.Windows.PushNotifications.winmd
// in the Microsoft.WindowsAppSDK.Foundation 2.6.5 NuGet package (its
// GuidAttribute values), and the event handler's IID computed from them with
// the WinRT parameterized-type algorithm (UUIDv5 over the pinterface
// signature; the same algorithm gives IIterable<String> e2fcc7c1-..., checked).
//
// 經由 Windows App SDK 的 Microsoft.Windows.PushNotifications 使用 WNS,以 C 直接走 WinRT ABI,讓 WinUIBackend 與
// Windows 上的 GtkBackend 共用同一份實作(裝置服務跟著 OS,不跟 UI toolkit)。非 Windows 平台為空。下面的介面 IID
// 讀自 Microsoft.WindowsAppSDK.Foundation 2.6.5 NuGet 套件中 Microsoft.Windows.PushNotifications.winmd 的
// GuidAttribute;事件處理器的 IID 依 WinRT 參數化型別演算法由它們算出(同一演算法算出 IIterable<String> 為
// e2fcc7c1-...,已核對)。

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// A push's payload, on a thread-pool thread. / 推播的內容，在 thread pool 的執行緒上。
typedef void (*ScuiWnsReceived)(const uint8_t *bytes, uint32_t length);

// The result of a call: `hresult` (0 on success) and the step that failed.
// 呼叫結果:`hresult`(成功為 0)與失敗的步驟。
typedef struct {
    int32_t hresult;
    char step[160];
} ScuiWnsStatus;

// Makes the Windows App Runtime reachable (bootstrapping it from
// `bootstrap_dll`, a UTF-16 path, when the process has not), then asks
// PushNotificationManager.IsSupported. `*supported` is 0 or 1.
// 讓 Windows App Runtime 可用(行程尚未初始化時由 `bootstrap_dll` 啟動),然後詢問
// PushNotificationManager.IsSupported。
ScuiWnsStatus scui_wns_start(const uint16_t *bootstrap_dll, int *supported);

// Subscribes `received` to PushReceived, then calls Register().
// 把 `received` 訂閱到 PushReceived,然後呼叫 Register()。
ScuiWnsStatus scui_wns_register(ScuiWnsReceived received);

// Starts CreateChannelAsync(remote_id); `remote_id` is the 16 bytes of the
// Azure app's GUID in Windows' GUID layout. Poll with scui_wns_channel_poll.
// 開始 CreateChannelAsync(remote_id);`remote_id` 是 Azure app GUID 的 16 位元組(Windows GUID 排列)。
ScuiWnsStatus scui_wns_create_channel(const uint8_t remote_id[16]);

// 0 while the operation runs; 1 when it completed and the out values are set:
// `channel_status` (PushNotificationChannelStatus: 2 success, 3 failure),
// `extended_error`, the channel URI as UTF-8 and its expiry (100 ns ticks since
// 1601-01-01 UTC); -1 when the operation itself failed or was cancelled
// (`status.hresult` is its error code).
// 執行中回傳 0;完成時回傳 1 並設定輸出值;操作本身失敗或被取消時回傳 -1。
int scui_wns_channel_poll(
    ScuiWnsStatus *status,
    int32_t *channel_status,
    int32_t *extended_error,
    char *uri,
    int uri_size,
    int64_t *expiration);

// Closes the channel and calls Unregister(). / 關閉 channel 並呼叫 Unregister()。
void scui_wns_unregister(void);

#ifdef __cplusplus
}
#endif

#endif
