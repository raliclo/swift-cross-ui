#ifndef __GTK_UNIFIEDPUSH_H__
#define __GTK_UNIFIEDPUSH_H__

#include <gio/gio.h>

#ifdef __cplusplus
extern "C" {
#endif /* __cplusplus */

// UnifiedPush over D-Bus, the connector side (spec DBUS_0.3.0,
// https://unifiedpush.org/developers/spec/dbus/): GtkBackend's remote push on
// Linux, where the OS has no push service of its own. The distributor (for
// example KUnifiedPush) owns a name beginning `org.unifiedpush.Distributor.`
// and implements org.unifiedpush.Distributor2 (or the older Distributor1) at
// /org/unifiedpush/Distributor; the app implements org.unifiedpush.Connector2
// and Connector1 at /org/unifiedpush/Connector under its own bus name, the
// GApplication id. See GtkBackend+RemoteNotifications.swift.
//
// 經由 D-Bus 的 UnifiedPush 連接端(spec DBUS_0.3.0):Linux 上 GtkBackend 的遠端推播,Linux 沒有自己的推播
// 服務。distributor(例如 KUnifiedPush)擁有以 `org.unifiedpush.Distributor.` 開頭的名稱，在
// /org/unifiedpush/Distributor 實作 Distributor2(或舊的 Distributor1);app 以自己的 bus 名稱(GApplication id)
// 在 /org/unifiedpush/Connector 實作 Connector2 與 Connector1。見 GtkBackend+RemoteNotifications.swift。

enum {
    SCUI_UP_NEW_ENDPOINT = 0,
    SCUI_UP_MESSAGE = 1,
    SCUI_UP_UNREGISTERED = 2,
};

// A call from the distributor: `text` is the endpoint (NEW_ENDPOINT) or the
// message id (MESSAGE, may be empty); `bytes`/`length` the message.
// distributor 的呼叫:`text` 是端點(NEW_ENDPOINT)或訊息 id(MESSAGE,可為空);`bytes`/`length` 是訊息。
typedef void (*ScuiUnifiedPushHandler)(
    int event, const char *token, const char *text, const guint8 *bytes, gsize length);

// Exports the connector object once per connection. FALSE with `error_message`
// (free with g_free) when the bus refuses. / 每個連線匯出一次連接端物件。bus 拒絕時回傳 FALSE 與訊息。
gboolean scui_unifiedpush_export_connector(
    GDBusConnection *connection, ScuiUnifiedPushHandler handler, gchar **error_message);

// The distributor to use: `preferred` if it is on the bus, else the only one,
// else the first in sorted order. NULL with `error_message` naming what was
// looked for when there is none. Free the result with g_free.
// 要用的 distributor:`preferred` 在 bus 上就用它，否則唯一的那個，否則排序後第一個。沒有時回傳 NULL,
// `error_message` 說明找了什麼。結果以 g_free 釋放。
gchar *scui_unifiedpush_find_distributor(
    GDBusConnection *connection, const char *preferred, gchar **error_message);

// The answer to Register: `succeeded`, or the distributor's reason
// ("INTERNAL_ERROR", "NETWORK", "ACTION_REQUIRED", "VAPID_REQUIRED",
// "UNAUTHORIZED") or a D-Bus error. `version` is the interface that answered (2 or 1).
// Register 的回答:`succeeded`,或 distributor 給的原因，或 D-Bus 錯誤。`version` 是回答的介面版本(2 或 1)。
typedef void (*ScuiUnifiedPushRegistered)(gboolean succeeded, const char *reason, int version);

// Calls Register on Distributor2, and on Distributor1 when the distributor has
// only that. The endpoint itself comes later through NewEndpoint.
// 呼叫 Distributor2 的 Register;distributor 只有 Distributor1 時改用它。端點本身之後經 NewEndpoint 送來。
void scui_unifiedpush_register(
    GDBusConnection *connection,
    const char *distributor,
    const char *service,
    const char *token,
    const char *description,
    ScuiUnifiedPushRegistered done);

// Unregister on both interfaces (the one the distributor lacks fails quietly).
// 在兩個介面上 Unregister(distributor 沒有的那個安靜地失敗)。
void scui_unifiedpush_unregister(
    GDBusConnection *connection, const char *distributor, const char *token);

// A push that arrives while the app is not in front is shown with GNotification
// (the freedesktop notification server or the portal); its default action,
// `app.scui-push-open` with `target` as parameter, comes back to `opened`.
// app 不在前景時抵達的推播以 GNotification 顯示；其預設動作 `app.scui-push-open`(參數為 `target`)回到 `opened`。
typedef void (*ScuiUnifiedPushOpened)(const char *target);
void scui_unifiedpush_install_open_action(GApplication *application, ScuiUnifiedPushOpened opened);
void scui_unifiedpush_show_notification(
    GApplication *application,
    const char *id,
    const char *title,
    const char *body,
    const char *target);

#ifdef __cplusplus
}
#endif /* __cplusplus */

#endif /* __GTK_UNIFIEDPUSH_H__ */
