// A real web view for GtkBackend on Windows: WebView2, hosted as a child of the
// GTK window's HWND and kept over a placeholder widget GTK lays out.
//
// WHY WebView2 AND NOT WebKitGTK. WebKitGTK has no Windows port -- nothing
// under C:/gtk4 and no gvsbuild recipe -- while WebView2 is the engine
// WinUIBackend already drives. GTK4 on Windows hands out its surface HWND, so
// the browser can be a child window of the GTK window. See
// GtkBackend+WebView.swift for the decision record.
//
// HOW IT IS BUILT, and why it degrades VISIBLY instead of failing to build:
//   - WebView2.h is needed at compile time. testapp/install_gtk4_windows.zsh
//     puts it under <prefix>/include/webview2, and compile.zsh adds that
//     include path. Without it this file compiles the stubs at the bottom and
//     scui_webview_unavailable_reason() says so -- a build machine missing an
//     optional SDK must still build GtkBackend.
//   - WebView2Loader.dll is loaded at RUNTIME with LoadLibraryW, from
//     <prefix>/bin next to GTK's own DLLs, rather than linked. A link-time
//     dependency would turn "no loader" into "the app does not start".
//
// THE ONE ORDERING RULE. The browser is created only once the placeholder is
// mapped and its native surface exists, because the controller needs a parent
// HWND. Until then navigate() just remembers the URI.
//
// GtkBackend 在 Windows 上真正的 web view:WebView2,以 GTK 視窗 HWND 的子視窗形式掛載,並保持
// 覆蓋在 GTK 所排版的佔位 widget 上。
//
// **為何用 WebView2 而非 WebKitGTK。** WebKitGTK 沒有 Windows 版本(C:/gtk4 下沒有,gvsbuild 也沒有
// 配方),而 WebView2 是 WinUIBackend 已在驅動的引擎。GTK4 在 Windows 上會交出 surface 的 HWND,
// 所以瀏覽器可以是 GTK 視窗的子視窗。決策紀錄見 GtkBackend+WebView.swift。
//
// **如何建置,以及為何「看得見地降級」而非建置失敗:**
//   - 編譯時需要 WebView2.h。testapp/install_gtk4_windows.zsh 把它放在 <prefix>/include/webview2,
//     compile.zsh 加入該 include 路徑。沒有它時,本檔編譯底部的 stub,並由
//     scui_webview_unavailable_reason() 說明原因——缺少選配 SDK 的建置機器仍必須建得出 GtkBackend。
//   - WebView2Loader.dll 在**執行期**以 LoadLibraryW 從 <prefix>/bin(與 GTK 自己的 DLL 同處)載入,
//     而不是連結進來。連結期相依會把「沒有 loader」變成「app 啟動不了」。
//
// **唯一的順序規則。** 只有在佔位 widget 已 map、且其 native surface 存在之後才建立瀏覽器,因為
// controller 需要父 HWND。在那之前 navigate() 只記住 URI。

#include "include/gtk_helpers.h"
#include "include/gtk_webpage.h"

#ifdef G_OS_WIN32
#include <gdk/win32/gdkwin32.h>
#include <windows.h>
#include <string.h>
#include <wchar.h>
#if __has_include(<WebView2.h>)
#define COBJMACROS
#include <WebView2.h>
#define SCUI_HAVE_WEBVIEW2 1
#endif
#endif

#ifdef SCUI_HAVE_WEBVIEW2

typedef enum {
    SCUI_WV_WAITING,   // no parent HWND yet
    SCUI_WV_CREATING,  // environment or controller requested
    SCUI_WV_READY,
    SCUI_WV_FAILED,
} ScuiWebViewState;

struct ScuiWebView {
    GtkWidget *host;
    // A child of `host`, empty unless the browser fails -- then it says why.
    // `host` 的子元件,平時為空,瀏覽器失敗時說明原因。
    GtkWidget *label;
    HWND parent;
    ScuiWebViewState state;
    char *failure;
    char *pending_uri;
    ICoreWebView2Controller *controller;
    ICoreWebView2 *webview;
    EventRegistrationToken source_token;
    EventRegistrationToken permission_token;
    ScuiWebViewPermissionFunc permission_callback;
    void *permission_user_data;
    GDestroyNotify destroy_permission_user_data;
    ScuiWebViewNavigatedFunc callback;
    void *user_data;
    GDestroyNotify destroy_user_data;
    // Set by scui_webview2_page_start for a WebPage. 由 scui_webview2_page_start 為 WebPage 設定。
    gboolean has_page;
    ScuiWebView2PageEvents page;
    void *page_data;
    RECT last_bounds;
    int last_visible;
    guint timer;
    int ref_count;  // the GTK side plus each in-flight COM handler
};

static void webview_retain(ScuiWebView *view) { view->ref_count++; }

static void webview_release(ScuiWebView *view) {
    if (--view->ref_count > 0) {
        return;
    }
    g_free(view->failure);
    g_free(view->pending_uri);
    g_free(view);
}

// Records the failure AND writes it into the host label at once. Failures
// arrive asynchronously, from completion handlers, so a caller that checked
// only when the view updated would usually never see them.
// 記錄失敗,**並且**立刻寫進 host label。失敗是從 completion handler 非同步抵達的,只在 view
// 更新時才檢查的呼叫端,通常永遠看不到它們。
static void show_failure(ScuiWebView *view) {
    if (view->host != NULL && view->has_page && view->failure != NULL) {
        view->page.unavailable(view->failure, view->page_data);
    }
    if (view->host != NULL && view->label != NULL && view->failure != NULL) {
        char *text = g_strdup_printf("WebView2 could not start: %s", view->failure);
        gtk_label_set_text(GTK_LABEL(view->label), text);
        g_free(text);
    }
}

static void webview_fail(ScuiWebView *view, const char *what, HRESULT hr) {
    view->state = SCUI_WV_FAILED;
    g_free(view->failure);
    view->failure = g_strdup_printf("%s failed, HRESULT 0x%08lx", what, (unsigned long)hr);
    g_warning("WebView2: %s", view->failure);
    show_failure(view);
}

// ---- A minimal COM handler: one vtable pointer, a count, and the owner. ----
// QueryInterface answers every IID with itself. WebView2 only ever asks a
// completion handler for IUnknown or its own interface, and comparing IIDs
// would need the IID definitions, which the NuGet package does not ship.
// ---- 最小的 COM handler:一個 vtable 指標、一個計數、以及擁有者。----
// QueryInterface 對任何 IID 都回傳自己。WebView2 只會向 completion handler 要 IUnknown 或它自己的
// 介面,而比對 IID 需要 IID 的定義,NuGet 套件並未附帶。

typedef struct {
    void *vtbl;
    LONG refs;
    ScuiWebView *owner;
} Handler;

static HRESULT STDMETHODCALLTYPE handler_query(void *self, REFIID riid, void **out) {
    (void)riid;
    *out = self;
    ((Handler *)self)->refs++;
    return S_OK;
}

static ULONG STDMETHODCALLTYPE handler_add_ref(void *self) {
    return (ULONG)++((Handler *)self)->refs;
}

static ULONG STDMETHODCALLTYPE handler_release(void *self) {
    Handler *handler = self;
    LONG refs = --handler->refs;
    if (refs == 0) {
        webview_release(handler->owner);
        g_free(handler);
    }
    return (ULONG)refs;
}

static Handler *handler_new(void *vtbl, ScuiWebView *owner) {
    Handler *handler = g_new0(Handler, 1);
    handler->vtbl = vtbl;
    handler->refs = 1;
    handler->owner = owner;
    webview_retain(owner);
    return handler;
}

static void apply_bounds(ScuiWebView *view);

// Source changed -> report the new top-level URI, which covers navigation the
// app asked for and navigation the user made inside the page.
// Source 改變 -> 回報新的頂層 URI,涵蓋 app 要求的導覽與使用者在頁面內所做的導覽。
static HRESULT STDMETHODCALLTYPE source_changed_invoke(
    void *self, ICoreWebView2 *sender, ICoreWebView2SourceChangedEventArgs *args
) {
    (void)args;
    ScuiWebView *view = ((Handler *)self)->owner;
    LPWSTR source = NULL;
    if (SUCCEEDED(ICoreWebView2_get_Source(sender, &source)) && source != NULL) {
        char *utf8 = g_utf16_to_utf8((gunichar2 *)source, -1, NULL, NULL, NULL);
        if (utf8 != NULL && view->callback != NULL) {
            view->callback(utf8, view->user_data);
        }
        g_free(utf8);
        CoTaskMemFree(source);
    }
    return S_OK;
}

static ICoreWebView2SourceChangedEventHandlerVtbl source_changed_vtbl = {
    (void *)handler_query, (void *)handler_add_ref, (void *)handler_release,
    (void *)source_changed_invoke,
};

// A camera/microphone request held for Swift: the event's arguments and a
// deferral, so an answer may come after the handler returns (LATER).
// 為 Swift 保留的相機/麥克風請求：事件參數與一個 deferral,讓回答可以在 handler 回傳之後才到(LATER)。
struct ScuiWebViewPermission {
    ICoreWebView2PermissionRequestedEventArgs *args;
    ICoreWebView2Deferral *deferral;
};

static void permission_complete(ScuiWebViewPermission *permission) {
    if (permission->deferral != NULL) {
        ICoreWebView2Deferral_Complete(permission->deferral);
        ICoreWebView2Deferral_Release(permission->deferral);
    }
    ICoreWebView2PermissionRequestedEventArgs_Release(permission->args);
    g_free(permission);
}

void scui_webview_permission_finish(ScuiWebViewPermission *permission, gboolean allow) {
    ICoreWebView2PermissionRequestedEventArgs_put_State(
        permission->args,
        allow ? COREWEBVIEW2_PERMISSION_STATE_ALLOW : COREWEBVIEW2_PERMISSION_STATE_DENY
    );
    permission_complete(permission);
}

// `PermissionRequested`, raised once per kind -- a page asking for camera and
// microphone together gets two. Kinds other than camera and microphone keep
// WebView2's default (State left at DEFAULT). The deferral is taken before Swift
// is asked, so every answer, LATER included, ends through permission_complete.
// `PermissionRequested`,每種各發一次——同時索取相機與麥克風的頁面會收到兩次。相機與麥克風以外的種類維持 WebView2
// 的預設(State 留在 DEFAULT)。在詢問 Swift 之前先取得 deferral,所以每種回答(包括 LATER)都經 permission_complete 結束。
static HRESULT STDMETHODCALLTYPE permission_requested_invoke(
    void *self, ICoreWebView2 *sender, ICoreWebView2PermissionRequestedEventArgs *args
) {
    (void)sender;
    ScuiWebView *view = ((Handler *)self)->owner;
    COREWEBVIEW2_PERMISSION_KIND kind = COREWEBVIEW2_PERMISSION_KIND_UNKNOWN_PERMISSION;
    if (FAILED(ICoreWebView2PermissionRequestedEventArgs_get_PermissionKind(args, &kind))) {
        return S_OK;
    }
    int kinds = kind == COREWEBVIEW2_PERMISSION_KIND_CAMERA       ? SCUI_WEBVIEW_MEDIA_CAMERA
                : kind == COREWEBVIEW2_PERMISSION_KIND_MICROPHONE ? SCUI_WEBVIEW_MEDIA_MICROPHONE
                                                                  : 0;
    if (kinds == 0 || view->permission_callback == NULL) {
        return S_OK;
    }
    char *uri = NULL;
    LPWSTR wide = NULL;
    if (SUCCEEDED(ICoreWebView2PermissionRequestedEventArgs_get_Uri(args, &wide)) && wide != NULL) {
        uri = g_utf16_to_utf8((gunichar2 *)wide, -1, NULL, NULL, NULL);
        CoTaskMemFree(wide);
    }
    ScuiWebViewPermission *permission = g_new0(ScuiWebViewPermission, 1);
    permission->args = args;
    ICoreWebView2PermissionRequestedEventArgs_AddRef(args);
    HRESULT hr = ICoreWebView2PermissionRequestedEventArgs_GetDeferral(args, &permission->deferral);
    if (FAILED(hr)) {
        g_warning("WebView2: PermissionRequested GetDeferral failed, HRESULT 0x%08lx", (unsigned long)hr);
        permission->deferral = NULL;
    }
    int answer = view->permission_callback(
        permission, uri != NULL ? uri : "", kinds, view->permission_user_data
    );
    g_free(uri);
    switch (answer) {
        case SCUI_WEBVIEW_PERMISSION_ALLOW:
        case SCUI_WEBVIEW_PERMISSION_DENY:
            scui_webview_permission_finish(permission, answer == SCUI_WEBVIEW_PERMISSION_ALLOW);
            break;
        case SCUI_WEBVIEW_PERMISSION_LATER:
            if (permission->deferral == NULL) {
                // No deferral: an answer after return would be ignored, so say no now
                // rather than leave the page waiting on a request nothing will settle.
                // 沒有 deferral:回傳之後的回答會被忽略，所以現在就拒絕，而不是讓頁面等一個不會有結果的請求。
                g_warning("WebView2: answering a deferred camera/microphone request now, with deny");
                ICoreWebView2PermissionRequestedEventArgs_put_State(
                    args, COREWEBVIEW2_PERMISSION_STATE_DENY
                );
            }
            break;  // scui_webview_permission_finish completes it
        default:  // SCUI_WEBVIEW_PERMISSION_DEFAULT: WebView2's own prompt
            permission_complete(permission);
            break;
    }
    return S_OK;
}

static ICoreWebView2PermissionRequestedEventHandlerVtbl permission_requested_vtbl = {
    (void *)handler_query, (void *)handler_add_ref, (void *)handler_release,
    (void *)permission_requested_invoke,
};

void scui_webview_set_permission_callback(
    ScuiWebView *view, ScuiWebViewPermissionFunc callback, void *user_data,
    GDestroyNotify destroy
) {
    if (view->destroy_permission_user_data != NULL) {
        view->destroy_permission_user_data(view->permission_user_data);
    }
    view->permission_callback = callback;
    view->permission_user_data = user_data;
    view->destroy_permission_user_data = destroy;
}

// ---- A WebPage: what WebView2 reports, and its DevTools protocol. The rules are in
// WebView2PageDriver.swift; this passes values across. A page's handlers check
// `host`, which is NULL once the widget is gone. ----
// ---- WebPage:WebView2 的回報與其 DevTools 協定。規則在 WebView2PageDriver.swift,這裡只傳遞值。頁面的 handler
// 會檢查 `host`;widget 消失後它為 NULL。 ----

static char *utf8_from(LPWSTR wide) {
    if (wide == NULL) {
        return NULL;
    }
    char *utf8 = g_utf16_to_utf8((gunichar2 *)wide, -1, NULL, NULL, NULL);
    CoTaskMemFree(wide);
    return utf8;
}

static wchar_t *wide_from(const char *utf8) {
    return (wchar_t *)g_utf8_to_utf16(utf8, -1, NULL, NULL, NULL);
}

static ScuiWebView *page_view(void *self) {
    ScuiWebView *view = ((Handler *)self)->owner;
    return view->host != NULL && view->has_page ? view : NULL;
}

// ICoreWebView2NavigationStartingEventArgs3, which has NavigationKind. The IID is the
// MIDL_INTERFACE uuid in WebView2.h. 具有 NavigationKind 的介面;IID 即 WebView2.h 中的 MIDL_INTERFACE uuid。
static const GUID scui_iid_navigation_starting_args3 =
    {0xddffe494, 0x4942, 0x4bd2, {0xab, 0x73, 0x35, 0xb8, 0xff, 0x40, 0xe1, 0x9f}};

static HRESULT STDMETHODCALLTYPE page_starting_invoke(
    void *self, ICoreWebView2 *sender, ICoreWebView2NavigationStartingEventArgs *args
) {
    (void)sender;
    ScuiWebView *view = page_view(self);
    if (view == NULL) {
        return S_OK;
    }
    UINT64 id = 0;
    LPWSTR wide = NULL;
    BOOL redirected = FALSE, user = FALSE, has_body = FALSE;
    ICoreWebView2NavigationStartingEventArgs_get_NavigationId(args, &id);
    ICoreWebView2NavigationStartingEventArgs_get_Uri(args, &wide);
    ICoreWebView2NavigationStartingEventArgs_get_IsRedirected(args, &redirected);
    ICoreWebView2NavigationStartingEventArgs_get_IsUserInitiated(args, &user);
    ICoreWebView2HttpRequestHeaders *headers = NULL;
    if (SUCCEEDED(ICoreWebView2NavigationStartingEventArgs_get_RequestHeaders(args, &headers))
        && headers != NULL)
    {
        // Only a request with a body names the type of one. 只有帶主體的請求才會寫明主體的型別。
        ICoreWebView2HttpRequestHeaders_Contains(headers, L"Content-Type", &has_body);
        ICoreWebView2HttpRequestHeaders_Release(headers);
    }
    COREWEBVIEW2_NAVIGATION_KIND kind = COREWEBVIEW2_NAVIGATION_KIND_NEW_DOCUMENT;
    ICoreWebView2NavigationStartingEventArgs3 *args3 = NULL;
    if (SUCCEEDED(ICoreWebView2NavigationStartingEventArgs_QueryInterface(
            args, &scui_iid_navigation_starting_args3, (void **)&args3
        ))
        && args3 != NULL)
    {
        ICoreWebView2NavigationStartingEventArgs3_get_NavigationKind(args3, &kind);
        ICoreWebView2NavigationStartingEventArgs3_Release(args3);
    }
    char *uri = utf8_from(wide);
    if (view->page.starting(
            id, uri != NULL ? uri : "", (int)kind, redirected, user, has_body, view->page_data
        ))
    {
        ICoreWebView2NavigationStartingEventArgs_put_Cancel(args, TRUE);
    }
    g_free(uri);
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE page_content_loading_invoke(
    void *self, ICoreWebView2 *sender, ICoreWebView2ContentLoadingEventArgs *args
) {
    (void)sender;
    ScuiWebView *view = page_view(self);
    if (view != NULL) {
        UINT64 id = 0;
        BOOL is_error = FALSE;
        ICoreWebView2ContentLoadingEventArgs_get_NavigationId(args, &id);
        ICoreWebView2ContentLoadingEventArgs_get_IsErrorPage(args, &is_error);
        view->page.content_loading(id, is_error, view->page_data);
    }
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE page_completed_invoke(
    void *self, ICoreWebView2 *sender, ICoreWebView2NavigationCompletedEventArgs *args
) {
    (void)sender;
    ScuiWebView *view = page_view(self);
    if (view != NULL) {
        UINT64 id = 0;
        BOOL is_success = FALSE;
        COREWEBVIEW2_WEB_ERROR_STATUS status = COREWEBVIEW2_WEB_ERROR_STATUS_UNKNOWN;
        ICoreWebView2NavigationCompletedEventArgs_get_NavigationId(args, &id);
        ICoreWebView2NavigationCompletedEventArgs_get_IsSuccess(args, &is_success);
        ICoreWebView2NavigationCompletedEventArgs_get_WebErrorStatus(args, &status);
        gboolean cancelled = status == COREWEBVIEW2_WEB_ERROR_STATUS_OPERATION_CANCELED
                             || status == COREWEBVIEW2_WEB_ERROR_STATUS_CONNECTION_ABORTED;
        view->page.completed(id, is_success, cancelled, (int)status, view->page_data);
    }
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE page_history_invoke(void *self, ICoreWebView2 *sender, IUnknown *args) {
    (void)sender;
    (void)args;
    ScuiWebView *view = page_view(self);
    if (view != NULL) {
        view->page.history_changed(view->page_data);
    }
    return S_OK;
}

// SourceChanged and DocumentTitleChanged. SourceChanged 與 DocumentTitleChanged。
static HRESULT STDMETHODCALLTYPE page_title_invoke(void *self, ICoreWebView2 *sender, IUnknown *args) {
    (void)sender;
    (void)args;
    ScuiWebView *view = page_view(self);
    if (view != NULL) {
        view->page.source_or_title_changed(view->page_data);
    }
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE page_process_failed_invoke(
    void *self, ICoreWebView2 *sender, ICoreWebView2ProcessFailedEventArgs *args
) {
    (void)sender;
    ScuiWebView *view = page_view(self);
    COREWEBVIEW2_PROCESS_FAILED_KIND kind = COREWEBVIEW2_PROCESS_FAILED_KIND_UNKNOWN_PROCESS_EXITED;
    if (view != NULL && SUCCEEDED(ICoreWebView2ProcessFailedEventArgs_get_ProcessFailedKind(args, &kind))
        && (kind == COREWEBVIEW2_PROCESS_FAILED_KIND_BROWSER_PROCESS_EXITED
            || kind == COREWEBVIEW2_PROCESS_FAILED_KIND_RENDER_PROCESS_EXITED))
    {
        view->page.process_failed(view->page_data);
    }
    return S_OK;
}

// Every handler interface is IUnknown and one Invoke, so they share this layout.
// 每個 handler 介面都是 IUnknown 加一個 Invoke,因此共用這個佈局。
typedef struct {
    void *query, *add_ref, *release, *invoke;
} HandlerVtbl;

#define SCUI_PAGE_VTBL(name) \
    static HandlerVtbl name##_vtbl = { \
        (void *)handler_query, (void *)handler_add_ref, (void *)handler_release, (void *)name##_invoke, \
    }

SCUI_PAGE_VTBL(page_starting);
SCUI_PAGE_VTBL(page_content_loading);
SCUI_PAGE_VTBL(page_completed);
SCUI_PAGE_VTBL(page_history);
SCUI_PAGE_VTBL(page_title);
SCUI_PAGE_VTBL(page_process_failed);

// The registrations go with the ICoreWebView2; page_view covers what comes after the widget.
// 註冊隨 ICoreWebView2 一起消失;widget 之後才到的事件由 page_view 處理。
static void page_listen(ScuiWebView *view) {
    EventRegistrationToken token;
#define SCUI_PAGE_LISTEN(event, name) \
    do { \
        Handler *handler = handler_new(&name##_vtbl, view); \
        HRESULT hr = ICoreWebView2_add_##event(view->webview, (void *)handler, &token); \
        if (FAILED(hr)) { \
            g_warning("WebView2: add_" #event " failed, HRESULT 0x%08lx", (unsigned long)hr); \
        } \
        handler_release(handler); \
    } while (0)
    SCUI_PAGE_LISTEN(NavigationStarting, page_starting);
    SCUI_PAGE_LISTEN(ContentLoading, page_content_loading);
    SCUI_PAGE_LISTEN(NavigationCompleted, page_completed);
    SCUI_PAGE_LISTEN(HistoryChanged, page_history);
    SCUI_PAGE_LISTEN(SourceChanged, page_title);
    SCUI_PAGE_LISTEN(DocumentTitleChanged, page_title);
    SCUI_PAGE_LISTEN(ProcessFailed, page_process_failed);
#undef SCUI_PAGE_LISTEN
}

void scui_webview2_page_start(ScuiWebView *view, ScuiWebView2PageEvents events, void *user_data) {
    view->page = events;
    view->page_data = user_data;
    view->has_page = TRUE;
}

char *scui_webview2_source(ScuiWebView *view) {
    LPWSTR wide = NULL;
    if (view->webview != NULL) {
        ICoreWebView2_get_Source(view->webview, &wide);
    }
    return utf8_from(wide);
}

char *scui_webview2_title(ScuiWebView *view) {
    LPWSTR wide = NULL;
    if (view->webview != NULL) {
        ICoreWebView2_get_DocumentTitle(view->webview, &wide);
    }
    return utf8_from(wide);
}

void scui_webview2_navigate_to_string(ScuiWebView *view, const char *html) {
    wchar_t *wide = wide_from(html);
    if (wide != NULL && view->webview != NULL) {
        HRESULT hr = ICoreWebView2_NavigateToString(view->webview, wide);
        if (FAILED(hr)) {
            g_warning("WebView2: NavigateToString failed, HRESULT 0x%08lx", (unsigned long)hr);
        }
    }
    g_free(wide);
}

void scui_webview2_stop(ScuiWebView *view) {
    if (view->webview != NULL) {
        ICoreWebView2_Stop(view->webview);
    }
}

// A DevTools call. Its answer is always given: a browser that closes releases the
// handler without calling it, and then it is NULL.
// 一次 DevTools 呼叫，必定會有回答：瀏覽器關閉時會直接釋放 handler 而不呼叫它，此時回答為 NULL。
typedef struct {
    Handler base;
    ScuiWebPageAnswerFunc answer;
    void *user_data;
} DevToolsCall;

static void devtools_answer(DevToolsCall *call, const char *answer, const char *error) {
    ScuiWebPageAnswerFunc function = call->answer;
    call->answer = NULL;
    if (function != NULL) {
        function(answer, error, call->user_data);
    }
}

static ULONG STDMETHODCALLTYPE devtools_call_release(void *self) {
    if (((Handler *)self)->refs == 1) {
        devtools_answer(self, NULL, "the browser closed");
    }
    return handler_release(self);
}

static HRESULT STDMETHODCALLTYPE devtools_call_invoke(void *self, HRESULT result, LPCWSTR json) {
    char *text = json != NULL ? g_utf16_to_utf8((const gunichar2 *)json, -1, NULL, NULL, NULL) : NULL;
    if (SUCCEEDED(result) && text != NULL) {
        devtools_answer(self, text, NULL);
    } else {
        devtools_answer(self, NULL, text != NULL ? text : "the DevTools call failed");
    }
    g_free(text);
    return S_OK;
}

static HandlerVtbl devtools_call_vtbl = {
    (void *)handler_query, (void *)handler_add_ref, (void *)devtools_call_release,
    (void *)devtools_call_invoke,
};

void scui_webview2_call_devtools(
    ScuiWebView *view, const char *method, const char *parameters, ScuiWebPageAnswerFunc answer,
    void *user_data
) {
    if (view->webview == NULL) {
        answer(NULL, "the browser closed", user_data);
        return;
    }
    DevToolsCall *call = g_new0(DevToolsCall, 1);
    call->base.vtbl = &devtools_call_vtbl;
    call->base.refs = 1;
    call->base.owner = view;
    webview_retain(view);
    call->answer = answer;
    call->user_data = user_data;
    wchar_t *wide_method = wide_from(method);
    wchar_t *wide_parameters = wide_from(parameters);
    HRESULT hr = ICoreWebView2_CallDevToolsProtocolMethod(
        view->webview, wide_method, wide_parameters, (void *)call
    );
    if (FAILED(hr)) {
        g_warning("WebView2: %s failed, HRESULT 0x%08lx", method, (unsigned long)hr);
    }
    g_free(wide_method);
    g_free(wide_parameters);
    devtools_call_release(call);
}

typedef struct {
    Handler base;
    void (*event)(const char *parameters, void *user_data);
    void *user_data;
    GDestroyNotify destroy;
} DevToolsListener;

static ULONG STDMETHODCALLTYPE devtools_listener_release(void *self) {
    DevToolsListener *listener = self;
    if (listener->base.refs == 1) {
        listener->destroy(listener->user_data);
    }
    return handler_release(self);
}

static HRESULT STDMETHODCALLTYPE devtools_listener_invoke(
    void *self, ICoreWebView2 *sender, ICoreWebView2DevToolsProtocolEventReceivedEventArgs *args
) {
    (void)sender;
    DevToolsListener *listener = self;
    LPWSTR wide = NULL;
    ICoreWebView2DevToolsProtocolEventReceivedEventArgs_get_ParameterObjectAsJson(args, &wide);
    char *json = utf8_from(wide);
    if (page_view(self) != NULL) {
        listener->event(json != NULL ? json : "{}", listener->user_data);
    }
    g_free(json);
    return S_OK;
}

static HandlerVtbl devtools_listener_vtbl = {
    (void *)handler_query, (void *)handler_add_ref, (void *)devtools_listener_release,
    (void *)devtools_listener_invoke,
};

void scui_webview2_listen_devtools(
    ScuiWebView *view, const char *name, void (*event)(const char *parameters, void *user_data),
    void *user_data, GDestroyNotify destroy
) {
    DevToolsListener *listener = g_new0(DevToolsListener, 1);
    listener->base.vtbl = &devtools_listener_vtbl;
    listener->base.refs = 1;
    listener->base.owner = view;
    webview_retain(view);
    listener->event = event;
    listener->user_data = user_data;
    listener->destroy = destroy;
    ICoreWebView2DevToolsProtocolEventReceiver *receiver = NULL;
    wchar_t *wide = wide_from(name);
    if (view->webview != NULL
        && SUCCEEDED(ICoreWebView2_GetDevToolsProtocolEventReceiver(view->webview, wide, &receiver))
        && receiver != NULL)
    {
        EventRegistrationToken token;
        ICoreWebView2DevToolsProtocolEventReceiver_add_DevToolsProtocolEventReceived(
            receiver, (void *)listener, &token
        );
        ICoreWebView2DevToolsProtocolEventReceiver_Release(receiver);
    } else {
        g_warning("WebView2: no receiver for %s", name);
    }
    g_free(wide);
    devtools_listener_release(listener);
}

static void navigate_now(ScuiWebView *view, const char *uri) {
    wchar_t *wide = (wchar_t *)g_utf8_to_utf16(uri, -1, NULL, NULL, NULL);
    if (wide == NULL) {
        return;
    }
    HRESULT hr = ICoreWebView2_Navigate(view->webview, wide);
    if (FAILED(hr)) {
        g_warning("WebView2: Navigate(%s) failed, HRESULT 0x%08lx", uri, (unsigned long)hr);
    }
    g_free(wide);
}

static HRESULT STDMETHODCALLTYPE controller_completed_invoke(
    void *self, HRESULT result, ICoreWebView2Controller *controller
) {
    ScuiWebView *view = ((Handler *)self)->owner;
    if (FAILED(result) || controller == NULL) {
        webview_fail(view, "CreateCoreWebView2Controller", result);
        return S_OK;
    }
    // The GTK side may have gone while the browser was starting.
    // 瀏覽器啟動期間,GTK 那一側可能已經消失。
    if (view->host == NULL) {
        ICoreWebView2Controller_Close(controller);
        return S_OK;
    }

    ICoreWebView2Controller_AddRef(controller);
    view->controller = controller;
    HRESULT hr = ICoreWebView2Controller_get_CoreWebView2(controller, &view->webview);
    if (FAILED(hr) || view->webview == NULL) {
        webview_fail(view, "get_CoreWebView2", hr);
        return S_OK;
    }

    Handler *source_handler = handler_new(&source_changed_vtbl, view);
    ICoreWebView2_add_SourceChanged(
        view->webview,
        (ICoreWebView2SourceChangedEventHandler *)source_handler,
        &view->source_token
    );
    handler_release(source_handler);

    Handler *permission_handler = handler_new(&permission_requested_vtbl, view);
    ICoreWebView2_add_PermissionRequested(
        view->webview,
        (ICoreWebView2PermissionRequestedEventHandler *)permission_handler,
        &view->permission_token
    );
    handler_release(permission_handler);

    view->state = SCUI_WV_READY;
    view->last_visible = -1;
    apply_bounds(view);

    if (view->has_page) {
        page_listen(view);
        view->page.ready(view->page_data);
    }
    if (view->pending_uri != NULL) {
        navigate_now(view, view->pending_uri);
        g_clear_pointer(&view->pending_uri, g_free);
    }
    return S_OK;
}

static ICoreWebView2CreateCoreWebView2ControllerCompletedHandlerVtbl controller_completed_vtbl = {
    (void *)handler_query, (void *)handler_add_ref, (void *)handler_release,
    (void *)controller_completed_invoke,
};

static HRESULT STDMETHODCALLTYPE environment_completed_invoke(
    void *self, HRESULT result, ICoreWebView2Environment *environment
) {
    ScuiWebView *view = ((Handler *)self)->owner;
    if (FAILED(result) || environment == NULL) {
        webview_fail(view, "CreateCoreWebView2EnvironmentWithOptions", result);
        return S_OK;
    }
    if (view->host == NULL) {
        return S_OK;
    }
    Handler *handler = handler_new(&controller_completed_vtbl, view);
    HRESULT hr = ICoreWebView2Environment_CreateCoreWebView2Controller(
        environment, view->parent,
        (ICoreWebView2CreateCoreWebView2ControllerCompletedHandler *)handler
    );
    handler_release(handler);
    if (FAILED(hr)) {
        webview_fail(view, "CreateCoreWebView2Controller", hr);
    }
    return S_OK;
}

static ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandlerVtbl environment_completed_vtbl = {
    (void *)handler_query, (void *)handler_add_ref, (void *)handler_release,
    (void *)environment_completed_invoke,
};

typedef HRESULT(STDAPICALLTYPE *CreateEnvironmentFunc)(
    PCWSTR, PCWSTR, ICoreWebView2EnvironmentOptions *,
    ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler *
);

static CreateEnvironmentFunc load_loader(char **why) {
    static HMODULE module = NULL;
    static CreateEnvironmentFunc function = NULL;
    if (function != NULL) {
        return function;
    }
    if (module == NULL) {
        module = LoadLibraryW(L"WebView2Loader.dll");
    }
    if (module == NULL) {
        *why = g_strdup_printf(
            "WebView2Loader.dll could not be loaded (error %lu); run testapp/install_gtk4_windows.zsh",
            GetLastError()
        );
        return NULL;
    }
    function = (CreateEnvironmentFunc)(void *)GetProcAddress(
        module, "CreateCoreWebView2EnvironmentWithOptions"
    );
    if (function == NULL) {
        *why = g_strdup("WebView2Loader.dll has no CreateCoreWebView2EnvironmentWithOptions");
    }
    return function;
}

// ---- Environment options for the media test aid ----
// SCUI_WEBVIEW_MOCK_MEDIA_DEVICES=1 (BackendFeatures.WebViewMediaCapture) starts the
// browser with Chromium's fake camera and microphone, passed as
// AdditionalBrowserArguments on the options object rather than through the
// WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS variable: with only the variable set,
// windows-gtk4 on CI runs 50435526941 and 50448011241 logged the variable present
// and the page still found no device (nodevices,error=NotFoundError).
// --use-fake-ui-for-media-stream is left out on purpose: it answers capture
// requests itself, so PermissionRequested -- the thing under test -- would not be
// the one deciding.
//
// Unlike the completion handlers above, QueryInterface compares IIDs here: the
// loader asks for ICoreWebView2EnvironmentOptions2 and later, and answering those
// with this four-property vtable would be called past its end. The IID is the
// MIDL_INTERFACE uuid in WebView2.h.
//
// ---- 媒體測試輔助用的 environment options ----
// SCUI_WEBVIEW_MOCK_MEDIA_DEVICES=1 時以 Chromium 的假相機與麥克風啟動瀏覽器，經由 options 物件的
// AdditionalBrowserArguments 傳入，而不是 WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS 變數：只設變數時,CI run
// 50435526941 與 50448011241 的 windows-gtk4 記下變數存在，頁面卻仍找不到裝置(nodevices,error=NotFoundError)。
// 刻意不加 --use-fake-ui-for-media-stream:它會自己回答擷取請求，受測的 PermissionRequested 就不再是做決定的那一方。
// 與上方的 completion handler 不同，這裡的 QueryInterface 會比對 IID:loader 會要 ICoreWebView2EnvironmentOptions2
// 及更新的介面，若以這個只有四個屬性的 vtable 回應，會被呼叫到超出結尾。IID 即 WebView2.h 中的 MIDL_INTERFACE uuid。

static const GUID scui_iid_unknown =
    {0x00000000, 0x0000, 0x0000, {0xc0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46}};
static const GUID scui_iid_environment_options =
    {0x2fde08a8, 0x1e9a, 0x4766, {0x8c, 0x05, 0x95, 0xa9, 0xce, 0xb9, 0xd1, 0xc5}};

typedef struct {
    ICoreWebView2EnvironmentOptionsVtbl *vtbl;
    LONG refs;
    const wchar_t *arguments;
} MediaTestOptions;

static HRESULT STDMETHODCALLTYPE options_query(ICoreWebView2EnvironmentOptions *self, REFIID riid, void **out) {
    if (IsEqualGUID(riid, &scui_iid_unknown) || IsEqualGUID(riid, &scui_iid_environment_options)) {
        *out = self;
        ((MediaTestOptions *)self)->refs++;
        return S_OK;
    }
    *out = NULL;
    return E_NOINTERFACE;
}

static ULONG STDMETHODCALLTYPE options_add_ref(ICoreWebView2EnvironmentOptions *self) {
    return (ULONG)++((MediaTestOptions *)self)->refs;
}

static ULONG STDMETHODCALLTYPE options_release(ICoreWebView2EnvironmentOptions *self) {
    MediaTestOptions *options = (MediaTestOptions *)self;
    LONG refs = --options->refs;
    if (refs == 0) {
        g_free(options);
    }
    return (ULONG)refs;
}

// Getters hand out CoTaskMemAlloc'd copies, which the caller frees.
// getter 交出以 CoTaskMemAlloc 配置的副本，由呼叫端釋放。
static HRESULT options_string(const wchar_t *value, LPWSTR *out) {
    size_t bytes = (wcslen(value) + 1) * sizeof(wchar_t);
    *out = CoTaskMemAlloc(bytes);
    if (*out == NULL) {
        return E_OUTOFMEMORY;
    }
    memcpy(*out, value, bytes);
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE options_get_arguments(ICoreWebView2EnvironmentOptions *self, LPWSTR *value) {
    return options_string(((MediaTestOptions *)self)->arguments, value);
}

static HRESULT STDMETHODCALLTYPE options_get_language(ICoreWebView2EnvironmentOptions *self, LPWSTR *value) {
    (void)self;
    return options_string(L"", value);
}

// The oldest runtime that has PermissionRequested (WebView2 1.0.622, Edge 86);
// a lower bound, so any installed runtime newer than it is accepted.
// 有 PermissionRequested 的最舊 runtime(WebView2 1.0.622、Edge 86);這是下限，比它新的已安裝 runtime 都接受。
static HRESULT STDMETHODCALLTYPE options_get_version(ICoreWebView2EnvironmentOptions *self, LPWSTR *value) {
    (void)self;
    return options_string(L"86.0.616.0", value);
}

static HRESULT STDMETHODCALLTYPE options_get_sso(ICoreWebView2EnvironmentOptions *self, BOOL *value) {
    (void)self;
    *value = FALSE;
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE options_put_string(ICoreWebView2EnvironmentOptions *self, LPCWSTR value) {
    (void)self;
    (void)value;
    return E_NOTIMPL;
}

static HRESULT STDMETHODCALLTYPE options_put_sso(ICoreWebView2EnvironmentOptions *self, BOOL value) {
    (void)self;
    (void)value;
    return E_NOTIMPL;
}

static ICoreWebView2EnvironmentOptionsVtbl media_test_options_vtbl = {
    options_query, options_add_ref, options_release,
    options_get_arguments, options_put_string,
    options_get_language, options_put_string,
    options_get_version, options_put_string,
    options_get_sso, options_put_sso,
};

static ICoreWebView2EnvironmentOptions *media_test_options_new(void) {
    MediaTestOptions *options = g_new0(MediaTestOptions, 1);
    options->vtbl = &media_test_options_vtbl;
    options->refs = 1;
    options->arguments = L"--use-fake-device-for-media-stream";
    return (ICoreWebView2EnvironmentOptions *)options;
}

static void start_browser(ScuiWebView *view) {
    // WebView2 completes into the calling thread's apartment, which has to be
    // single-threaded with a message loop -- the lesson of P38 on WinUIBackend.
    // GTK's main thread pumps Win32 messages; this makes sure it is STA.
    // WebView2 會把完成通知送回呼叫端執行緒的 apartment,而它必須是有訊息迴圈的單執行緒 apartment
    // ——這正是 WinUIBackend 上 P38 的教訓。GTK 主執行緒會抽取 Win32 訊息;這裡確保它是 STA。
    HRESULT apartment = CoInitializeEx(NULL, COINIT_APARTMENTTHREADED);
    if (apartment == RPC_E_CHANGED_MODE) {
        webview_fail(view, "CoInitializeEx(STA) -- the GTK thread is multi-threaded", apartment);
        return;
    }

    char *why = NULL;
    CreateEnvironmentFunc create = load_loader(&why);
    if (create == NULL) {
        view->state = SCUI_WV_FAILED;
        g_free(view->failure);
        view->failure = why;
        g_warning("WebView2: %s", why);
        show_failure(view);
        return;
    }

    // The test aid (see media_test_options_new): fake devices through the options,
    // in a user-data folder of this process's own, so a browser an earlier run left
    // on the default folder cannot be reused with other arguments.
    // 測試輔助(見 media_test_options_new):假裝置經 options 傳入，並使用本行程自己的 user-data 資料夾，
    // 讓先前執行留在預設資料夾的瀏覽器不會以別的參數被重用。
    ICoreWebView2EnvironmentOptions *options = NULL;
    wchar_t *user_data = NULL;
    if (g_strcmp0(g_getenv("SCUI_WEBVIEW_MOCK_MEDIA_DEVICES"), "1") == 0) {
        options = media_test_options_new();
        char *folder = g_strdup_printf(
            "%s\\scui-webview2-media-test-%lu", g_get_tmp_dir(), (unsigned long)GetCurrentProcessId()
        );
        user_data = (wchar_t *)g_utf8_to_utf16(folder, -1, NULL, NULL, NULL);
        g_message("WebView2: media test aid --use-fake-device-for-media-stream, user data %s", folder);
        g_free(folder);
    }

    view->state = SCUI_WV_CREATING;
    Handler *handler = handler_new(&environment_completed_vtbl, view);
    HRESULT hr = create(
        NULL, user_data, options, (ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler *)handler
    );
    handler_release(handler);
    if (options != NULL) {
        ICoreWebView2EnvironmentOptions_Release(options);
    }
    g_free(user_data);
    if (FAILED(hr)) {
        webview_fail(view, "CreateCoreWebView2EnvironmentWithOptions", hr);
    }
}

// Places the browser over the placeholder. Bounds are in the parent HWND's
// client pixels: the widget's position in its root, plus the root's offset
// inside the surface (GTK's client-side shadow), times the surface scale.
// 把瀏覽器放到佔位 widget 上方。bounds 是父 HWND 的 client 像素:widget 在 root 中的位置,加上 root
// 在 surface 內的偏移(GTK 的 client-side 陰影),再乘以 surface scale。
static void apply_bounds(ScuiWebView *view) {
    if (view->controller == NULL || view->host == NULL) {
        return;
    }
    int visible = gtk_widget_is_drawable(view->host) ? 1 : 0;
    RECT bounds = {0, 0, 0, 0};
    if (visible) {
        GtkRoot *root = gtk_widget_get_root(view->host);
        GtkNative *native = gtk_widget_get_native(view->host);
        graphene_rect_t rect;
        if (root != NULL && native != NULL
            && gtk_widget_compute_bounds(view->host, GTK_WIDGET(root), &rect))
        {
            double surface_x = 0, surface_y = 0;
            gtk_native_get_surface_transform(native, &surface_x, &surface_y);
            GdkSurface *surface = gtk_native_get_surface(native);
            double scale = surface != NULL ? gdk_surface_get_scale(surface) : 1.0;
            bounds.left = (LONG)((rect.origin.x + surface_x) * scale + 0.5);
            bounds.top = (LONG)((rect.origin.y + surface_y) * scale + 0.5);
            bounds.right = bounds.left + (LONG)(rect.size.width * scale + 0.5);
            bounds.bottom = bounds.top + (LONG)(rect.size.height * scale + 0.5);
        } else {
            visible = 0;
        }
    }

    if (visible != view->last_visible) {
        ICoreWebView2Controller_put_IsVisible(view->controller, visible ? TRUE : FALSE);
        view->last_visible = visible;
    }
    if (visible && !EqualRect(&bounds, &view->last_bounds)) {
        ICoreWebView2Controller_put_Bounds(view->controller, bounds);
        view->last_bounds = bounds;
    }
}

static gboolean tick(gpointer data) {
    ScuiWebView *view = data;
    if (view->host == NULL) {
        return G_SOURCE_REMOVE;
    }
    if (view->state == SCUI_WV_WAITING && gtk_widget_get_mapped(view->host)) {
        GtkNative *native = gtk_widget_get_native(view->host);
        GdkSurface *surface = native != NULL ? gtk_native_get_surface(native) : NULL;
        HWND hwnd = surface != NULL ? gdk_win32_surface_get_handle(surface) : NULL;
        if (hwnd != NULL) {
            view->parent = hwnd;
            start_browser(view);
        }
    }
    if (view->state == SCUI_WV_READY) {
        // A WebPage may be shown again in another window. WebPage 可能會在另一個視窗再次顯示。
        if (view->has_page && gtk_widget_get_mapped(view->host)) {
            GtkNative *native = gtk_widget_get_native(view->host);
            GdkSurface *surface = native != NULL ? gtk_native_get_surface(native) : NULL;
            HWND hwnd = surface != NULL ? gdk_win32_surface_get_handle(surface) : NULL;
            if (hwnd != NULL && hwnd != view->parent
                && SUCCEEDED(ICoreWebView2Controller_put_ParentWindow(view->controller, hwnd)))
            {
                view->parent = hwnd;
                SetRectEmpty(&view->last_bounds);
            }
        }
        apply_bounds(view);
    }
    return G_SOURCE_CONTINUE;
}

static void host_destroyed(GtkWidget *widget, gpointer data) {
    (void)widget;
    ScuiWebView *view = data;
    view->host = NULL;
    view->label = NULL;
    if (view->timer != 0) {
        g_source_remove(view->timer);
        view->timer = 0;
    }
    if (view->webview != NULL) {
        ICoreWebView2_remove_SourceChanged(view->webview, view->source_token);
        ICoreWebView2_remove_PermissionRequested(view->webview, view->permission_token);
        ICoreWebView2_Release(view->webview);
        view->webview = NULL;
    }
    if (view->controller != NULL) {
        ICoreWebView2Controller_Close(view->controller);
        ICoreWebView2Controller_Release(view->controller);
        view->controller = NULL;
    }
    if (view->destroy_user_data != NULL) {
        view->destroy_user_data(view->user_data);
    }
    if (view->destroy_permission_user_data != NULL) {
        view->destroy_permission_user_data(view->permission_user_data);
    }
    if (view->has_page) {
        view->has_page = FALSE;
        view->page.destroy(view->page_data);
    }
    view->permission_callback = NULL;
    view->permission_user_data = NULL;
    view->destroy_permission_user_data = NULL;
    view->callback = NULL;
    view->user_data = NULL;
    view->destroy_user_data = NULL;
    webview_release(view);
}

ScuiWebView *scui_webview_new(GtkWidget *host) {
    ScuiWebView *view = g_new0(ScuiWebView, 1);
    view->host = host;
    view->label = gtk_label_new("");
    gtk_label_set_wrap(GTK_LABEL(view->label), TRUE);
    gtk_widget_set_hexpand(view->label, TRUE);
    gtk_widget_set_vexpand(view->label, TRUE);
    gtk_box_append(GTK_BOX(host), view->label);
    view->ref_count = 1;
    view->last_visible = -1;
    view->timer = g_timeout_add(50, tick, view);
    g_signal_connect(host, "destroy", G_CALLBACK(host_destroyed), view);
    return view;
}

void scui_webview_set_navigated_callback(
    ScuiWebView *view, ScuiWebViewNavigatedFunc callback, void *user_data,
    GDestroyNotify destroy
) {
    if (view->destroy_user_data != NULL) {
        view->destroy_user_data(view->user_data);
    }
    view->callback = callback;
    view->user_data = user_data;
    view->destroy_user_data = destroy;
}

void scui_webview_navigate(ScuiWebView *view, const char *uri) {
    if (view->state == SCUI_WV_READY && view->webview != NULL) {
        navigate_now(view, uri);
    } else {
        g_free(view->pending_uri);
        view->pending_uri = g_strdup(uri);
    }
}

const char *scui_webview_unavailable_reason(ScuiWebView *view) {
    return view->state == SCUI_WV_FAILED ? view->failure : NULL;
}

gboolean scui_webview_is_compiled_in(void) {
    return TRUE;
}

#elif defined(G_OS_WIN32)  // Windows without WebView2.h; Linux is gtk_webkit.c

struct ScuiWebView {
    int unused;
};

ScuiWebView *scui_webview_new(GtkWidget *host) {
    (void)host;
    return NULL;
}

void scui_webview_set_navigated_callback(
    ScuiWebView *view, ScuiWebViewNavigatedFunc callback, void *user_data,
    GDestroyNotify destroy
) {
    (void)view;
    (void)callback;
    if (destroy != NULL) {
        destroy(user_data);
    }
}

void scui_webview_navigate(ScuiWebView *view, const char *uri) {
    (void)view;
    (void)uri;
}

const char *scui_webview_unavailable_reason(ScuiWebView *view) {
    (void)view;
    return NULL;
}

void scui_webview_set_permission_callback(
    ScuiWebView *view, ScuiWebViewPermissionFunc callback, void *user_data,
    GDestroyNotify destroy
) {
    (void)view;
    (void)callback;
    if (destroy != NULL) {
        destroy(user_data);
    }
}

void scui_webview_permission_finish(ScuiWebViewPermission *request, gboolean allow) {
    (void)request;
    (void)allow;
}

gboolean scui_webview_is_compiled_in(void) {
    return FALSE;
}

// Never called: without a web view there is no page (GtkBackend+WebPage.swift).
// 永遠不會被呼叫：沒有網頁視圖就沒有頁面(GtkBackend+WebPage.swift)。
void scui_webview2_page_start(ScuiWebView *view, ScuiWebView2PageEvents events, void *user_data) {
    (void)view;
    events.destroy(user_data);
}

char *scui_webview2_source(ScuiWebView *view) {
    (void)view;
    return NULL;
}

char *scui_webview2_title(ScuiWebView *view) {
    (void)view;
    return NULL;
}

void scui_webview2_navigate_to_string(ScuiWebView *view, const char *html) {
    (void)view;
    (void)html;
}

void scui_webview2_stop(ScuiWebView *view) {
    (void)view;
}

void scui_webview2_call_devtools(
    ScuiWebView *view, const char *method, const char *parameters, ScuiWebPageAnswerFunc answer,
    void *user_data
) {
    (void)view;
    (void)method;
    (void)parameters;
    answer(NULL, "this build has no WebView2", user_data);
}

void scui_webview2_listen_devtools(
    ScuiWebView *view, const char *name, void (*event)(const char *parameters, void *user_data),
    void *user_data, GDestroyNotify destroy
) {
    (void)view;
    (void)name;
    (void)event;
    destroy(user_data);
}

#endif
