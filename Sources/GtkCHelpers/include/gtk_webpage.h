#pragma once

#include "gtk_helpers.h"

// The engine half of a WebPage (Sources/SwiftCrossUI/Views/WebPage), on top of the
// ScuiWebView that scui_webview_new made. Everything here runs on GTK's thread, and
// every string is UTF-8. The two engines differ too much for one interface:
// WebKitGTK has the whole of what a WebPage needs, WebView2 needs its DevTools
// protocol, whose rules are in WebView2PageDriver.swift.
//
// WebPage(Sources/SwiftCrossUI/Views/WebPage)中屬於引擎的那一半，建立在 scui_webview_new 產生的
// ScuiWebView 之上。這裡的一切都在 GTK 的執行緒上執行，字串皆為 UTF-8。兩個引擎差異太大，無法共用一個介面:
// WebKitGTK 具備 WebPage 所需的全部;WebView2 則需要 DevTools 協定，其規則在 WebView2PageDriver.swift。

// Called once with the answer, or with NULL and what went wrong.
// 以回答呼叫一次；或以 NULL 與錯誤原因呼叫。
typedef void (*ScuiWebPageAnswerFunc)(const char *answer, const char *error, void *user_data);

// ---- WebKitGTK (gtk_webkit_page.c); not on Windows. 不含 Windows。 ----

// WebKitLoadEvent, and what it has no value for. WebKitLoadEvent,以及它沒有對應值的情形。
#define SCUI_WEBKIT_STARTED 0
#define SCUI_WEBKIT_REDIRECTED 1
#define SCUI_WEBKIT_COMMITTED 2
#define SCUI_WEBKIT_FINISHED 3
#define SCUI_WEBKIT_FAILED 4
#define SCUI_WEBKIT_CANCELLED 5
#define SCUI_WEBKIT_TERMINATED 6

typedef struct ScuiWebKitPage ScuiWebKitPage;
// A WebKitPolicyDecision held open. 保持開啟的 WebKitPolicyDecision。
typedef struct ScuiWebKitDecision ScuiWebKitDecision;

typedef struct {
    // A property or the back-forward list changed. 某個屬性或前後清單改變了。
    void (*changed)(void *user_data);
    // `message` is the error's for FAILED, otherwise NULL. FAILED 時 `message` 為錯誤訊息，其餘為 NULL。
    void (*load)(int event, const char *message, void *user_data);
    // Must end in scui_webkit_decision_finish. `type` is a WebKitNavigationType. NULL when the app does not decide.
    // 最後必須呼叫 scui_webkit_decision_finish。`type` 為 WebKitNavigationType。app 不做決定時為 NULL。
    void (*decide)(ScuiWebKitDecision *decision, const char *uri, int type, void *user_data);
    void (*destroy)(void *user_data);
} ScuiWebKitPageEvents;

// NULL when WebKitGTK could not start (scui_webview_unavailable_reason) or lacks a
// function; then `why` is set, to be freed with g_free. The page lives as long as the view.
// WebKitGTK 無法啟動(scui_webview_unavailable_reason)或缺少某個函式時為 NULL,並設定 `why`,以 g_free 釋放。
// 頁面與 view 同壽。
ScuiWebKitPage *scui_webkit_page_new(
    ScuiWebView *view, ScuiWebKitPageEvents events, void *user_data, char **why
);
const char *scui_webkit_page_uri(ScuiWebKitPage *page);
const char *scui_webkit_page_title(ScuiWebKitPage *page);
double scui_webkit_page_progress(ScuiWebKitPage *page);
gboolean scui_webkit_page_is_loading(ScuiWebKitPage *page);
// The entry `offset` steps from the current one: its own number, or 0 when there is none.
// 距目前項目 `offset` 步的項目：回傳它自己的號碼；不存在時為 0。
int scui_webkit_page_history_item(
    ScuiWebKitPage *page, int offset, const char **title, const char **uri, const char **original_uri
);
void scui_webkit_page_load_uri(ScuiWebKitPage *page, const char *uri);
void scui_webkit_page_load_html(ScuiWebKitPage *page, const char *html, const char *base_uri);
void scui_webkit_page_go(ScuiWebKitPage *page, int offset);
void scui_webkit_page_reload(ScuiWebKitPage *page, gboolean bypass_cache);
void scui_webkit_page_stop(ScuiWebKitPage *page);
// Runs `body` as an async function and answers with its value as a string.
// 把 `body` 當成 async 函式執行，並以其值的字串回答。
void scui_webkit_page_call(
    ScuiWebKitPage *page, const char *body, ScuiWebPageAnswerFunc answer, void *user_data
);
void scui_webkit_decision_finish(ScuiWebKitDecision *decision, gboolean allow);
// The WebKitWebView in the view, or NULL. view 中的 WebKitWebView,或 NULL。
GtkWidget *scui_webview_browser_widget(ScuiWebView *view);

// ---- WebView2 (gtk_webview2.c); Windows only. 僅限 Windows。 ----

typedef struct {
    // The browser is there and the functions below work. 瀏覽器已就緒，以下函式可用。
    void (*ready)(void *user_data);
    // The browser will not come. 瀏覽器不會出現了。
    void (*unavailable)(const char *why, void *user_data);
    // Returns whether to cancel. `kind` is a COREWEBVIEW2_NAVIGATION_KIND.
    // 回傳是否取消。`kind` 為 COREWEBVIEW2_NAVIGATION_KIND。
    gboolean (*starting)(
        guint64 id, const char *uri, int kind, gboolean is_redirected, gboolean is_user_initiated,
        gboolean has_body, void *user_data
    );
    void (*content_loading)(guint64 id, gboolean is_error_page, void *user_data);
    // `status` is a COREWEBVIEW2_WEB_ERROR_STATUS. `status` 為 COREWEBVIEW2_WEB_ERROR_STATUS。
    void (*completed)(
        guint64 id, gboolean is_success, gboolean is_cancelled, int status, void *user_data
    );
    void (*history_changed)(void *user_data);
    void (*source_or_title_changed)(void *user_data);
    void (*process_failed)(void *user_data);
    void (*destroy)(void *user_data);
} ScuiWebView2PageEvents;

// Once, straight after scui_webview_new. 只呼叫一次，緊接在 scui_webview_new 之後。
void scui_webview2_page_start(ScuiWebView *view, ScuiWebView2PageEvents events, void *user_data);
// To be freed with g_free. 以 g_free 釋放。
char *scui_webview2_source(ScuiWebView *view);
char *scui_webview2_title(ScuiWebView *view);
void scui_webview2_navigate_to_string(ScuiWebView *view, const char *html);
void scui_webview2_stop(ScuiWebView *view);
void scui_webview2_call_devtools(
    ScuiWebView *view, const char *method, const char *parameters, ScuiWebPageAnswerFunc answer,
    void *user_data
);
// `event` gets the event's parameters as JSON, for as long as the browser lives.
// `event` 收到事件參數(JSON),與瀏覽器同壽。
void scui_webview2_listen_devtools(
    ScuiWebView *view, const char *name, void (*event)(const char *parameters, void *user_data),
    void *user_data, GDestroyNotify destroy
);
