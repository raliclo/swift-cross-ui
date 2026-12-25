// What the user is doing, for Windows: Windows.ApplicationModel.UserActivities.
//
// An app without a package may use it: Windows then knows the app by the path of its executable (CI, 2026-12-25). An
// activity is a link the app registered for (ActivationUri), a title, and a web page for when no app opens the link. A
// session says that the user is at it now, for one window (IUserActivityInterop). Windows uses the activity on this PC:
// Recall opens the link again. It keeps no list an app can read, and since 2021 takes no activity to another PC for a
// Microsoft account.
//
// The way from a phone to a PC, Resume in the taskbar, is not a call an app can make: the app's own server sends a WNS raw
// notification (X-WNS-RawNotificationType: wns/raw/resume), or an Android app uses the Continuity SDK, both after
// Microsoft's approval. Either ends in the same link here.
// https://learn.microsoft.com/windows/apps/develop/windows-integration/cross-device-resume-overview
//
// Windows 對「使用者正在做什麼」的服務:Windows.ApplicationModel.UserActivities。沒有 package 的 app 也可使用:Windows 以執行檔的路徑認得它(CI,2026-12-25)。
// 活動是 app 所登記的連結(ActivationUri)、標題，以及沒有 app 能開啟連結時的網頁。session 表示使用者現在正在做它，屬於一個視窗(IUserActivityInterop)。
// Windows 在這台 PC 上使用活動:Recall 會再次開啟該連結。它不保存 app 讀得到的清單，且自 2021 年起不再為 Microsoft 帳號把活動帶到另一台 PC。
// 從手機到 PC 的途徑，也就是工作列的 Resume,不是 app 能呼叫的：要由 app 自己的伺服器送出 WNS raw notification,或由 Android app 使用 Continuity SDK,
// 兩者都需要 Microsoft 核准。無論哪一種，最後在這裡都是同一個連結。

#ifdef _WIN32

#include "include/WindowsDeviceServices.h"
#include "winrt_support.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// From Windows.ApplicationModel.UserActivities.h and useractivityinterop.h. / 取自這兩個標頭。
static const IID channelStaticsID = {
    0xC8C005AB, 0x198D, 0x4D80, {0xAB, 0xB2, 0xC9, 0x77, 0x5E, 0xC4, 0xA7, 0x29}};
static const IID activityInteropID = {
    0x1ADE314D, 0x0E0A, 0x40D9, {0x82, 0x4C, 0x9A, 0x08, 0x8A, 0x50, 0x05, 0x9F}};
static const IID sessionID = {
    0xAE434D78, 0x24FA, 0x44A3, {0xAD, 0x48, 0x6E, 0xDA, 0x61, 0xAA, 0x19, 0x24}};
static const IID closableID = {
    0x30D5A829, 0x7FA4, 0x4026, {0x83, 0xBB, 0xD7, 0x5B, 0xAE, 0x4E, 0xA9, 0x9E}};
static const IID uriFactoryID = {
    0x44A9796F, 0x723E, 0x4FDF, {0xA2, 0x18, 0x03, 0x3E, 0x75, 0xB0, 0xC0, 0x84}};

typedef struct {
    wchar_t *identifier, *title, *link, *webpage;
    scui_win_activity_saved saved;
    void *context;
} SaveRequest;

static wchar_t *copy(const uint16_t *string) {
    return string != NULL ? _wcsdup((const wchar_t *)string) : NULL;
}

static HRESULT put_uri(void *activity, int slot, const wchar_t *address) {
    void *factory = NULL, *uri = NULL;
    HRESULT result = scui_activation_factory(L"Windows.Foundation.Uri", &uriFactoryID, &factory);
    SCUIString string = scui_string_make(address);
    if (SUCCEEDED(result)) {
        result = SCUI_CALL(factory, 6, (void *, SCUIString, void **))(factory, string, &uri);
    }
    if (SUCCEEDED(result)) {
        result = SCUI_CALL(activity, slot, (void *, void *))(activity, uri);
    }
    scui_string_delete(string);
    scui_object_release(uri);
    scui_object_release(factory);
    return result;
}

static HRESULT save(SaveRequest *request, void **activity, const char **call) {
    void *statics = NULL, *channel = NULL, *operation = NULL, *visual = NULL;
    *call = "RoGetActivationFactory(UserActivityChannel)";
    HRESULT result = scui_activation_factory(
        L"Windows.ApplicationModel.UserActivities.UserActivityChannel", &channelStaticsID, &statics);
    if (SUCCEEDED(result)) {
        *call = "UserActivityChannel.GetDefault";
        result = SCUI_CALL(statics, 6, (void *, void **))(statics, &channel);
    }
    if (SUCCEEDED(result)) {
        *call = "GetOrCreateUserActivityAsync";
        SCUIString identifier = scui_string_make(request->identifier);
        result = SCUI_CALL(channel, 6, (void *, SCUIString, void **))(channel, identifier, &operation);
        scui_string_delete(identifier);
    }
    if (SUCCEEDED(result) && SUCCEEDED(result = scui_await(operation, 10000))) {
        result = SCUI_CALL(operation, 8, (void *, void **))(operation, activity);
        if (SUCCEEDED(result) && *activity == NULL) {
            result = E_POINTER;
        }
    }
    scui_object_release(operation);
    operation = NULL;
    if (SUCCEEDED(result)) {
        *call = "VisualElements.DisplayText";
        result = SCUI_CALL(*activity, 8, (void *, void **))(*activity, &visual);
    }
    if (SUCCEEDED(result)) {
        SCUIString title = scui_string_make(request->title);
        result = SCUI_CALL(visual, 7, (void *, SCUIString))(visual, title);
        scui_string_delete(title);
    }
    if (SUCCEEDED(result)) {
        *call = "ActivationUri";
        result = put_uri(*activity, 16, request->link);
    }
    if (SUCCEEDED(result) && request->webpage != NULL) {
        *call = "FallbackUri";
        result = put_uri(*activity, 14, request->webpage);
    }
    if (SUCCEEDED(result)) {
        *call = "UserActivity.SaveAsync";
        result = SCUI_CALL(*activity, 19, (void *, void **))(*activity, &operation);
    }
    if (SUCCEEDED(result)) {
        result = scui_await(operation, 10000);
    }
    scui_object_release(operation);
    scui_object_release(visual);
    scui_object_release(channel);
    scui_object_release(statics);
    if (FAILED(result)) {
        scui_object_release(*activity);
        *activity = NULL;
    }
    return result;
}

static DWORD WINAPI save_thread(LPVOID parameter) {
    SaveRequest *request = parameter;
    HRESULT initialized = scui_ro_initialize();
    void *activity = NULL;
    const char *call = "";
    HRESULT result = save(request, &activity, &call);
    char answer[256];
    if (SUCCEEDED(result)) {
        int state = -1;
        SCUI_CALL(activity, 6, (void *, int *))(activity, &state);
        snprintf(answer, sizeof answer, "S_OK, State %s",
                 state == 0 ? "New" : state == 1 ? "Published" : "unknown");
    } else {
        snprintf(answer, sizeof answer, "0x%08lX", (unsigned long)result);
    }
    request->saved(request->context, activity, call, answer);
    if (SUCCEEDED(initialized)) {
        scui_ro_uninitialize();
    }
    free(request->identifier);
    free(request->title);
    free(request->link);
    free(request->webpage);
    free(request);
    return 0;
}

void scui_win_activity_save(const uint16_t *identifier, const uint16_t *title, const uint16_t *link,
                            const uint16_t *webpage, scui_win_activity_saved saved, void *context) {
    SaveRequest *request = calloc(1, sizeof *request);
    request->identifier = copy(identifier);
    request->title = copy(title);
    request->link = copy(link);
    request->webpage = copy(webpage);
    request->saved = saved;
    request->context = context;
    HANDLE thread = CreateThread(NULL, 0, save_thread, request, 0, NULL);
    if (thread != NULL) {
        CloseHandle(thread);
    }
}

void *scui_win_activity_begin(void *activity, void *window, char *answer, int size) {
    void *interop = NULL, *session = NULL;
    HRESULT result = scui_object_query(activity, &activityInteropID, &interop);
    if (SUCCEEDED(result)) {
        result = SCUI_CALL(interop, 6, (void *, HWND, const IID *, void **))(interop, (HWND)window,
                                                                             &sessionID, &session);
    }
    snprintf(answer, (size_t)size, "CreateSessionForWindow 0x%08lX", (unsigned long)result);
    scui_object_release(interop);
    return SUCCEEDED(result) ? session : NULL;
}

void scui_win_activity_end(void *activity, void *session) {
    void *closable = NULL;
    if (session != NULL && SUCCEEDED(scui_object_query(session, &closableID, &closable))) {
        SCUI_CALL(closable, 6, (void *))(closable);
        scui_object_release(closable);
    }
    scui_object_release(session);
    scui_object_release(activity);
}

#else
typedef int scui_user_activity_is_windows_only;
#endif
