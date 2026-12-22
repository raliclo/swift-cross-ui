// Windows toast notifications for both Windows backends (WinUIBackend and
// GtkBackend on Windows): device services follow the OS, not the UI toolkit
// (testapp/plan/plan-android-jni.md section 6). A plain C interface so Swift
// imports it without C++ interop; the implementation is C++ with WRL
// (windows_toast.cpp), against Windows.UI.Notifications, which has the
// scheduled toast the Windows App SDK's AppNotificationManager does not.
//
// Empty off Windows: SwiftPM cannot make a target conditional, only a
// dependency on one, so this header is compiled on every platform.
//
// 兩個 Windows backend(WinUIBackend 與 Windows 上的 GtkBackend)共用的 Windows toast 通知：裝置服務跟著 OS,
// 不跟 UI toolkit。純 C 介面，讓 Swift 不需 C++ interop 就能 import;實作是 C++ 加 WRL(windows_toast.cpp),
// 使用 Windows.UI.Notifications——它有 Windows App SDK 的 AppNotificationManager 沒有的排程 toast。
// 非 Windows 平台為空：SwiftPM 不能讓 target 本身有條件，只能讓對它的依賴有條件，所以每個平台都會編譯此標頭。
#ifndef SCUI_CWINDOWSNOTIFICATIONS_H
#define SCUI_CWINDOWSNOTIFICATIONS_H

#ifdef _WIN32

#ifdef __cplusplus
extern "C" {
#endif

/// Called on a COM thread with the toast's `launch` attribute when the user
/// activates one of this app's toasts. / 使用者點擊本 app 的 toast 時，在 COM 執行緒上以其 `launch` 屬性呼叫。
typedef void (*scui_toast_activated_callback)(const char *arguments, void *context);

/// One toast: its tag, its XML, and (scheduled ones) its delivery time in Unix
/// seconds, else 0. / 一則 toast:tag、XML,以及(排程者)以 Unix 秒表示的送達時間，否則為 0。
typedef void (*scui_toast_entry_callback)(
    const char *tag, const char *xml, double unix_seconds, void *context);

/// Gives an unpackaged process a notification identity and an activator, then
/// starts listening for activations:
///
/// - `HKCU\Software\Classes\AppUserModelId\<aumid>`: DisplayName, IconUri (when
///   `icon_path` is not empty) and CustomActivator = `clsid`. Without this key
///   `CreateToastNotifierWithId` fails for an unpackaged app (0x80070490,
///   element not found): an AUMID is not something a process can just claim.
/// - `HKCU\Software\Classes\CLSID\<clsid>\LocalServer32` = this executable, so a
///   toast clicked while the app is not running starts it (with `-Embedding`).
/// - `CoRegisterClassObject(clsid)`, so a click while it runs reaches `callback`.
///
/// A packaged process (one with package identity) has its AUMID already; the
/// registry is left alone. `clsid` is in registry form, `{...}`. Returns an
/// HRESULT.
///
/// 給未封裝的行程一個通知身分與 activator,並開始接收啟動：註冊 AUMID(DisplayName、IconUri、CustomActivator)、
/// COM LocalServer32(app 未執行時點擊會以 `-Embedding` 啟動它),以及 `CoRegisterClassObject`(執行中點擊送到
/// `callback`)。沒有 AUMID 機碼時，未封裝 app 的 `CreateToastNotifierWithId` 會失敗(0x80070490)。已封裝的行程
/// 本來就有 AUMID,不動登錄。回傳 HRESULT。
int scui_toast_initialize(
    const char *aumid, const char *display_name, const char *icon_path, const char *clsid,
    scui_toast_activated_callback callback, void *context);

/// `ToastNotifier.Setting`: 0 enabled, 1 disabled for the app, 2 for the user,
/// 3 by group policy, 4 by manifest; a negative HRESULT when it could not be read.
/// 0 啟用、1 對本 app 停用、2 使用者停用、3 群組原則停用、4 manifest 停用；讀不到時為負的 HRESULT。
int scui_toast_setting(void);

/// Schedules `xml` at `unix_seconds` with tag and id `tag` (12 characters from the provider:
/// a 16-character Id was refused with 0x803E0120 WPN_E_DEV_ID_SIZE). HRESULT.
/// 以 tag 與 id `tag`(provider 給 12 字元:16 字元的 Id 曾被以 0x803E0120 拒絕)於 `unix_seconds` 排程 `xml`。回傳 HRESULT。
int scui_toast_schedule(const char *tag, const char *xml, double unix_seconds);

/// Removes the scheduled and the shown toasts tagged `tag`. HRESULT.
/// 移除 tag 為 `tag` 的排程與已顯示 toast。回傳 HRESULT。
int scui_toast_cancel(const char *tag);

/// Calls `callback` for each scheduled toast. HRESULT.
/// 對每一則排程 toast 呼叫 `callback`。回傳 HRESULT。
int scui_toast_list_scheduled(scui_toast_entry_callback callback, void *context);

/// Calls `callback` for each toast in the action centre (the history). HRESULT.
/// 對控制中心(history)裡的每一則 toast 呼叫 `callback`。回傳 HRESULT。
int scui_toast_list_history(scui_toast_entry_callback callback, void *context);

/// Whether this process was started by COM to deliver a toast activation
/// (`-Embedding` on the command line). / 本行程是否由 COM 啟動以送達 toast 點擊(命令列帶 `-Embedding`)。
int scui_toast_launched_by_activation(void);

/// How the platform took the AUMID: the explicit-AUMID call and, when ToastNotifier.Setting did not
/// know it on the first `scui_toast_setting` or `scui_toast_schedule`, the toast that registered it
/// and what Setting answered afterwards. / 平台如何接受 AUMID:明確設定 AUMID 的呼叫，以及第一次查詢或排程時若
/// ToastNotifier.Setting 還不認得它，用來註冊的那則 toast 與之後 Setting 的回答。
const char *scui_toast_diagnostics(void);

#ifdef __cplusplus
}
#endif

#endif // _WIN32
#endif // SCUI_CWINDOWSNOTIFICATIONS_H
