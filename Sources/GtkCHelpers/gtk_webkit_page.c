// A WebPage on WebKitGTK 6.0: loading, history, progress, scripts and navigation
// decisions, for the WebKitWebView gtk_webkit.c put in the host box. Declared in
// include/gtk_webpage.h. As there, the library is loaded at run time and every
// function is looked up by name; the signatures are those of WebKitGTK 6.0's API,
// which is stable.
//
// WebKitGTK 6.0 上的 WebPage:載入、歷史、進度、腳本與導覽決定，用於 gtk_webkit.c 放進 host box 的 WebKitWebView。宣告於
// include/gtk_webpage.h。與該檔相同，函式庫在執行期載入，每個函式依名稱查找；簽名即 WebKitGTK 6.0 穩定的 API。

#include "include/gtk_webpage.h"

#ifndef G_OS_WIN32

#include <dlfcn.h>

typedef struct {
    void (*load_uri)(GtkWidget *, const char *);
    void (*load_html)(GtkWidget *, const char *, const char *);
    void (*reload)(GtkWidget *);
    void (*reload_bypass_cache)(GtkWidget *);
    void (*stop_loading)(GtkWidget *);
    const char *(*get_uri)(GtkWidget *);
    const char *(*get_title)(GtkWidget *);
    double (*get_progress)(GtkWidget *);
    gboolean (*is_loading)(GtkWidget *);
    GObject *(*get_list)(GtkWidget *);
    GObject *(*list_nth_item)(GObject *, int);
    const char *(*item_title)(GObject *);
    const char *(*item_uri)(GObject *);
    const char *(*item_original_uri)(GObject *);
    void (*go_to_item)(GtkWidget *, GObject *);
    void (*call_async)(
        GtkWidget *, const char *, gssize, GVariant *, const char *, const char *, GCancellable *,
        GAsyncReadyCallback, gpointer
    );
    GObject *(*call_async_finish)(GtkWidget *, GAsyncResult *, GError **);
    char *(*value_to_string)(GObject *);
    void *(*decision_action)(GObject *);
    int (*action_type)(void *);
    GObject *(*action_request)(void *);
    const char *(*request_uri)(GObject *);
    void (*decision_use)(GObject *);
    void (*decision_ignore)(GObject *);
    GQuark (*network_error)(void);
    GQuark (*policy_error)(void);
} PageFunctions;

struct ScuiWebKitPage {
    GtkWidget *web_view;
    ScuiWebKitPageEvents events;
    void *user_data;
};

struct ScuiWebKitDecision {
    GObject *decision;
};

static PageFunctions webkit;

// NULL, or the name of what is missing. NULL,或缺少的函式名稱。
static const char *load_functions(void) {
    static const struct {
        const char *name;
        void **slot;
    } symbols[] = {
        {"webkit_web_view_load_uri", (void **)&webkit.load_uri},
        {"webkit_web_view_load_html", (void **)&webkit.load_html},
        {"webkit_web_view_reload", (void **)&webkit.reload},
        {"webkit_web_view_reload_bypass_cache", (void **)&webkit.reload_bypass_cache},
        {"webkit_web_view_stop_loading", (void **)&webkit.stop_loading},
        {"webkit_web_view_get_uri", (void **)&webkit.get_uri},
        {"webkit_web_view_get_title", (void **)&webkit.get_title},
        {"webkit_web_view_get_estimated_load_progress", (void **)&webkit.get_progress},
        {"webkit_web_view_is_loading", (void **)&webkit.is_loading},
        {"webkit_web_view_get_back_forward_list", (void **)&webkit.get_list},
        {"webkit_back_forward_list_get_nth_item", (void **)&webkit.list_nth_item},
        {"webkit_back_forward_list_item_get_title", (void **)&webkit.item_title},
        {"webkit_back_forward_list_item_get_uri", (void **)&webkit.item_uri},
        {"webkit_back_forward_list_item_get_original_uri", (void **)&webkit.item_original_uri},
        {"webkit_web_view_go_to_back_forward_list_item", (void **)&webkit.go_to_item},
        {"webkit_web_view_call_async_javascript_function", (void **)&webkit.call_async},
        {"webkit_web_view_call_async_javascript_function_finish", (void **)&webkit.call_async_finish},
        {"jsc_value_to_string", (void **)&webkit.value_to_string},
        {"webkit_navigation_policy_decision_get_navigation_action", (void **)&webkit.decision_action},
        {"webkit_navigation_action_get_navigation_type", (void **)&webkit.action_type},
        {"webkit_navigation_action_get_request", (void **)&webkit.action_request},
        {"webkit_uri_request_get_uri", (void **)&webkit.request_uri},
        {"webkit_policy_decision_use", (void **)&webkit.decision_use},
        {"webkit_policy_decision_ignore", (void **)&webkit.decision_ignore},
        {"webkit_network_error_quark", (void **)&webkit.network_error},
        {"webkit_policy_error_quark", (void **)&webkit.policy_error},
    };
    // Already loaded by gtk_webkit.c, or there would be no web view.
    // gtk_webkit.c 已載入它，否則不會有 web view。
    void *library = dlopen("libwebkitgtk-6.0.so.4", RTLD_NOW | RTLD_GLOBAL);
    if (library == NULL) {
        return "libwebkitgtk-6.0.so.4";
    }
    for (gsize index = 0; index < G_N_ELEMENTS(symbols); index++) {
        *symbols[index].slot = dlsym(library, symbols[index].name);
        if (*symbols[index].slot == NULL) {
            return symbols[index].name;
        }
    }
    return NULL;
}

static void property_changed(GObject *object, GParamSpec *pspec, gpointer data) {
    (void)object;
    (void)pspec;
    ScuiWebKitPage *page = data;
    page->events.changed(page->user_data);
}

static void list_changed(GObject *list, GObject *added, gpointer removed, gpointer data) {
    (void)list;
    (void)added;
    (void)removed;
    ScuiWebKitPage *page = g_object_get_data(G_OBJECT(data), "scui-web-page");
    if (page != NULL) {
        page->events.changed(page->user_data);
    }
}

static void load_changed(GtkWidget *web_view, int event, gpointer data) {
    (void)web_view;
    ScuiWebKitPage *page = data;
    page->events.load(event, NULL, page->user_data);
}

// TRUE: WebKitGTK's own error page would otherwise replace the document, and would be
// one more navigation. 回傳 TRUE:否則 WebKitGTK 自己的錯誤頁會取代文件，並成為另一次導覽。
static gboolean load_failed(
    GtkWidget *web_view, int event, const char *uri, GError *error, gpointer data
) {
    (void)web_view;
    (void)event;
    ScuiWebKitPage *page = data;
    // WEBKIT_NETWORK_ERROR_CANCELLED, WEBKIT_POLICY_ERROR_FRAME_LOAD_INTERRUPTED_BY_POLICY_CHANGE
    gboolean cancelled = g_error_matches(error, webkit.network_error(), 302)
                         || g_error_matches(error, webkit.policy_error(), 102);
    char *message = g_strdup_printf("%s: %s", uri != NULL ? uri : "", error->message);
    page->events.load(
        cancelled ? SCUI_WEBKIT_CANCELLED : SCUI_WEBKIT_FAILED, message, page->user_data
    );
    g_free(message);
    return TRUE;
}

static void process_terminated(GtkWidget *web_view, int reason, gpointer data) {
    (void)web_view;
    (void)reason;
    ScuiWebKitPage *page = data;
    page->events.load(SCUI_WEBKIT_TERMINATED, NULL, page->user_data);
}

static gboolean decide_policy(GtkWidget *web_view, GObject *decision, int type, gpointer data) {
    (void)web_view;
    ScuiWebKitPage *page = data;
    if (type != 0) {  // WEBKIT_POLICY_DECISION_TYPE_NAVIGATION_ACTION
        return FALSE;
    }
    void *action = webkit.decision_action(decision);
    GObject *request = action != NULL ? webkit.action_request(action) : NULL;
    const char *uri = request != NULL ? webkit.request_uri(request) : NULL;
    if (uri == NULL) {
        return FALSE;
    }
    ScuiWebKitDecision *held = g_new0(ScuiWebKitDecision, 1);
    held->decision = g_object_ref(decision);
    page->events.decide(held, uri, webkit.action_type(action), page->user_data);
    return TRUE;
}

void scui_webkit_decision_finish(ScuiWebKitDecision *decision, gboolean allow) {
    if (allow) {
        webkit.decision_use(decision->decision);
    } else {
        webkit.decision_ignore(decision->decision);
    }
    g_object_unref(decision->decision);
    g_free(decision);
}

// With the web view's data, which GObject frees after its signal handlers.
// 隨網頁視圖的 data 釋放;GObject 在釋放其訊號 handler 之後才釋放它。
static void page_free(gpointer data) {
    ScuiWebKitPage *page = data;
    page->events.destroy(page->user_data);
    g_free(page);
}

ScuiWebKitPage *scui_webkit_page_new(
    ScuiWebView *view, ScuiWebKitPageEvents events, void *user_data, char **why
) {
    GtkWidget *web_view = scui_webview_browser_widget(view);
    if (web_view == NULL) {
        const char *reason = scui_webview_unavailable_reason(view);
        *why = g_strdup(reason != NULL ? reason : "no web view");
        return NULL;
    }
    const char *missing = load_functions();
    if (missing != NULL) {
        *why = g_strdup_printf("WebKitGTK: %s is missing", missing);
        return NULL;
    }
    ScuiWebKitPage *page = g_new0(ScuiWebKitPage, 1);
    page->web_view = web_view;
    page->events = events;
    page->user_data = user_data;
    static const char *const properties[] = {
        "notify::uri", "notify::title", "notify::is-loading", "notify::estimated-load-progress",
    };
    for (gsize index = 0; index < G_N_ELEMENTS(properties); index++) {
        g_signal_connect(web_view, properties[index], G_CALLBACK(property_changed), page);
    }
    g_signal_connect_object(
        webkit.get_list(web_view), "changed", G_CALLBACK(list_changed), web_view, (GConnectFlags)0
    );
    g_object_set_data_full(G_OBJECT(web_view), "scui-web-page", page, page_free);
    g_signal_connect(web_view, "load-changed", G_CALLBACK(load_changed), page);
    g_signal_connect(web_view, "load-failed", G_CALLBACK(load_failed), page);
    g_signal_connect(web_view, "web-process-terminated", G_CALLBACK(process_terminated), page);
    if (events.decide != NULL) {
        g_signal_connect(web_view, "decide-policy", G_CALLBACK(decide_policy), page);
    }
    return page;
}

const char *scui_webkit_page_uri(ScuiWebKitPage *page) {
    return webkit.get_uri(page->web_view);
}

const char *scui_webkit_page_title(ScuiWebKitPage *page) {
    return webkit.get_title(page->web_view);
}

double scui_webkit_page_progress(ScuiWebKitPage *page) {
    return webkit.get_progress(page->web_view);
}

gboolean scui_webkit_page_is_loading(ScuiWebKitPage *page) {
    return webkit.is_loading(page->web_view);
}

int scui_webkit_page_history_item(
    ScuiWebKitPage *page, int offset, const char **title, const char **uri, const char **original_uri
) {
    static int last_number = 0;
    GObject *item = webkit.list_nth_item(webkit.get_list(page->web_view), offset);
    if (item == NULL) {
        return 0;
    }
    *title = webkit.item_title(item);
    *uri = webkit.item_uri(item);
    *original_uri = webkit.item_original_uri(item);
    // The list keeps one object for each entry, so the number stays with the entry.
    // 清單為每個項目保留同一個物件，所以號碼跟著項目。
    int number = GPOINTER_TO_INT(g_object_get_data(item, "scui-number"));
    if (number == 0) {
        number = ++last_number;
        g_object_set_data(item, "scui-number", GINT_TO_POINTER(number));
    }
    return number;
}

void scui_webkit_page_load_uri(ScuiWebKitPage *page, const char *uri) {
    webkit.load_uri(page->web_view, uri);
}

void scui_webkit_page_load_html(ScuiWebKitPage *page, const char *html, const char *base_uri) {
    webkit.load_html(page->web_view, html, base_uri);
}

void scui_webkit_page_go(ScuiWebKitPage *page, int offset) {
    GObject *item = webkit.list_nth_item(webkit.get_list(page->web_view), offset);
    if (item != NULL) {
        webkit.go_to_item(page->web_view, item);
    }
}

void scui_webkit_page_reload(ScuiWebKitPage *page, gboolean bypass_cache) {
    if (bypass_cache) {
        webkit.reload_bypass_cache(page->web_view);
    } else {
        webkit.reload(page->web_view);
    }
}

void scui_webkit_page_stop(ScuiWebKitPage *page) {
    webkit.stop_loading(page->web_view);
}

typedef struct {
    ScuiWebPageAnswerFunc answer;
    void *user_data;
} Call;

static void call_finished(GObject *web_view, GAsyncResult *result, gpointer data) {
    Call *call = data;
    GError *error = NULL;
    GObject *value = webkit.call_async_finish(GTK_WIDGET(web_view), result, &error);
    if (value != NULL) {
        char *text = webkit.value_to_string(value);
        call->answer(text, NULL, call->user_data);
        g_free(text);
        g_object_unref(value);
    } else {
        call->answer(NULL, error != NULL ? error->message : "no value", call->user_data);
        g_clear_error(&error);
    }
    g_free(call);
}

void scui_webkit_page_call(
    ScuiWebKitPage *page, const char *body, ScuiWebPageAnswerFunc answer, void *user_data
) {
    Call *call = g_new0(Call, 1);
    call->answer = answer;
    call->user_data = user_data;
    webkit.call_async(page->web_view, body, -1, NULL, NULL, NULL, NULL, call_finished, call);
}

#endif
