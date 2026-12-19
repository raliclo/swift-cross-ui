// WNS through the Windows App SDK over the raw WinRT ABI. See CWindowsPush.h.
// 經由 Windows App SDK、直接走 WinRT ABI 的 WNS。見 CWindowsPush.h。

#include "CWindowsPush.h"

#ifdef _WIN32

#include <stdio.h>
#include <string.h>
#include <windows.h>
#include <inspectable.h>
#include <eventtoken.h>  // EventRegistrationToken: not pulled in by inspectable.h in C / C 下 inspectable.h 不帶入
#include <roapi.h>
#include <winstring.h>

// {71329470-1b55-58dc-a00c-68c26f2d8bd9} IPushNotificationManagerStatics
static const IID scui_IID_IPushNotificationManagerStatics = {
    0x71329470, 0x1b55, 0x58dc, {0xa0, 0x0c, 0x68, 0xc2, 0x6f, 0x2d, 0x8b, 0xd9}};
// {902f4aba-ff63-5dfe-a88f-15cc6bed55ff} IPushNotificationManager (documented, not queried: get_Default returns it)
// {fbd4ec53-bb83-5495-8777-d3cf13e4299c} IPushNotificationReceivedEventArgs
// {4df3717f-5d33-56e9-b381-1b350c95722e} IPushNotificationCreateChannelResult
// {da28bbcb-7695-5d38-af82-f30b72fef1f6} IPushNotificationChannel
// {64f9e503-18cf-56bf-b85a-97fb8261e2d2} TypedEventHandler<PushNotificationManager, PushNotificationReceivedEventArgs>
static const IID scui_IID_PushReceivedHandler = {
    0x64f9e503, 0x18cf, 0x56bf, {0xb8, 0x5a, 0x97, 0xfb, 0x82, 0x61, 0xe2, 0xd2}};
// {00000036-0000-0000-c000-000000000046} IAsyncInfo
static const IID scui_IID_IAsyncInfo = {
    0x00000036, 0x0000, 0x0000, {0xc0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46}};
// {94ea2b94-e9cc-49e0-c0ff-ee64ca8f5b90} IAgileObject
static const IID scui_IID_IAgileObject = {
    0x94ea2b94, 0xe9cc, 0x49e0, {0xc0, 0xff, 0xee, 0x64, 0xca, 0x8f, 0x5b, 0x90}};
static const IID scui_IID_IUnknown = {
    0x00000000, 0x0000, 0x0000, {0xc0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46}};

// The vtables, in the order of Microsoft.Windows.PushNotifications.h (swift-winui CWinRT).
// vtable 依 Microsoft.Windows.PushNotifications.h(swift-winui CWinRT)的順序。
#define SCUI_INSPECTABLE_METHODS(T)                                              \
    HRESULT(STDMETHODCALLTYPE *QueryInterface)(T * This, REFIID riid, void **out); \
    ULONG(STDMETHODCALLTYPE *AddRef)(T * This);                                  \
    ULONG(STDMETHODCALLTYPE *Release)(T * This);                                 \
    HRESULT(STDMETHODCALLTYPE *GetIids)(T * This, ULONG * count, IID * *iids);   \
    HRESULT(STDMETHODCALLTYPE *GetRuntimeClassName)(T * This, HSTRING * name);   \
    HRESULT(STDMETHODCALLTYPE *GetTrustLevel)(T * This, TrustLevel * level);

typedef struct ScuiUri ScuiUri;
typedef struct { SCUI_INSPECTABLE_METHODS(ScuiUri)
    HRESULT(STDMETHODCALLTYPE *get_AbsoluteUri)(ScuiUri *This, HSTRING *value);
} ScuiUriVtbl;
struct ScuiUri { const ScuiUriVtbl *lpVtbl; };

typedef struct ScuiChannel ScuiChannel;
typedef struct { SCUI_INSPECTABLE_METHODS(ScuiChannel)
    HRESULT(STDMETHODCALLTYPE *get_Uri)(ScuiChannel *This, ScuiUri **value);
    HRESULT(STDMETHODCALLTYPE *get_ExpirationTime)(ScuiChannel *This, INT64 *value);
    HRESULT(STDMETHODCALLTYPE *Close)(ScuiChannel *This);
} ScuiChannelVtbl;
struct ScuiChannel { const ScuiChannelVtbl *lpVtbl; };

typedef struct ScuiChannelResult ScuiChannelResult;
typedef struct { SCUI_INSPECTABLE_METHODS(ScuiChannelResult)
    HRESULT(STDMETHODCALLTYPE *get_Channel)(ScuiChannelResult *This, ScuiChannel **value);
    HRESULT(STDMETHODCALLTYPE *get_ExtendedError)(ScuiChannelResult *This, HRESULT *value);
    HRESULT(STDMETHODCALLTYPE *get_Status)(ScuiChannelResult *This, INT32 *value);
} ScuiChannelResultVtbl;
struct ScuiChannelResult { const ScuiChannelResultVtbl *lpVtbl; };

typedef struct ScuiAsyncOp ScuiAsyncOp;
typedef struct { SCUI_INSPECTABLE_METHODS(ScuiAsyncOp)
    HRESULT(STDMETHODCALLTYPE *put_Progress)(ScuiAsyncOp *This, void *handler);
    HRESULT(STDMETHODCALLTYPE *get_Progress)(ScuiAsyncOp *This, void **handler);
    HRESULT(STDMETHODCALLTYPE *put_Completed)(ScuiAsyncOp *This, void *handler);
    HRESULT(STDMETHODCALLTYPE *get_Completed)(ScuiAsyncOp *This, void **handler);
    HRESULT(STDMETHODCALLTYPE *GetResults)(ScuiAsyncOp *This, ScuiChannelResult **result);
} ScuiAsyncOpVtbl;
struct ScuiAsyncOp { const ScuiAsyncOpVtbl *lpVtbl; };

typedef struct ScuiAsyncInfo ScuiAsyncInfo;
typedef struct { SCUI_INSPECTABLE_METHODS(ScuiAsyncInfo)
    HRESULT(STDMETHODCALLTYPE *get_Id)(ScuiAsyncInfo *This, UINT32 *value);
    HRESULT(STDMETHODCALLTYPE *get_Status)(ScuiAsyncInfo *This, INT32 *value);
    HRESULT(STDMETHODCALLTYPE *get_ErrorCode)(ScuiAsyncInfo *This, HRESULT *value);
    HRESULT(STDMETHODCALLTYPE *Cancel)(ScuiAsyncInfo *This);
    HRESULT(STDMETHODCALLTYPE *Close)(ScuiAsyncInfo *This);
} ScuiAsyncInfoVtbl;
struct ScuiAsyncInfo { const ScuiAsyncInfoVtbl *lpVtbl; };

typedef struct ScuiReceivedArgs ScuiReceivedArgs;
typedef struct { SCUI_INSPECTABLE_METHODS(ScuiReceivedArgs)
    HRESULT(STDMETHODCALLTYPE *get_Payload)(ScuiReceivedArgs *This, UINT32 *length, BYTE **value);
} ScuiReceivedArgsVtbl;
struct ScuiReceivedArgs { const ScuiReceivedArgsVtbl *lpVtbl; };

typedef struct ScuiHandler ScuiHandler;

typedef struct ScuiManager ScuiManager;
typedef struct { SCUI_INSPECTABLE_METHODS(ScuiManager)
    HRESULT(STDMETHODCALLTYPE *Register)(ScuiManager *This);
    HRESULT(STDMETHODCALLTYPE *Unregister)(ScuiManager *This);
    HRESULT(STDMETHODCALLTYPE *UnregisterAll)(ScuiManager *This);
    HRESULT(STDMETHODCALLTYPE *CreateChannelAsync)(ScuiManager *This, GUID remoteId, ScuiAsyncOp **operation);
    HRESULT(STDMETHODCALLTYPE *add_PushReceived)(ScuiManager *This, ScuiHandler *handler, EventRegistrationToken *token);
    HRESULT(STDMETHODCALLTYPE *remove_PushReceived)(ScuiManager *This, EventRegistrationToken token);
} ScuiManagerVtbl;
struct ScuiManager { const ScuiManagerVtbl *lpVtbl; };

typedef struct ScuiStatics ScuiStatics;
typedef struct { SCUI_INSPECTABLE_METHODS(ScuiStatics)
    HRESULT(STDMETHODCALLTYPE *IsSupported)(ScuiStatics *This, boolean *result);
    HRESULT(STDMETHODCALLTYPE *get_Default)(ScuiStatics *This, ScuiManager **value);
} ScuiStaticsVtbl;
struct ScuiStatics { const ScuiStaticsVtbl *lpVtbl; };

// The PushReceived handler: a static COM object. Agile (it only copies the
// payload and calls back), so the event source invokes it on its own thread.
// PushReceived 處理器：一個靜態 COM 物件。它是 agile 的(只複製內容並回呼),所以事件來源在自己的執行緒上呼叫它。
typedef struct { HRESULT(STDMETHODCALLTYPE *QueryInterface)(ScuiHandler *, REFIID, void **);
    ULONG(STDMETHODCALLTYPE *AddRef)(ScuiHandler *);
    ULONG(STDMETHODCALLTYPE *Release)(ScuiHandler *);
    HRESULT(STDMETHODCALLTYPE *Invoke)(ScuiHandler *, ScuiManager *, ScuiReceivedArgs *);
} ScuiHandlerVtbl;
struct ScuiHandler { const ScuiHandlerVtbl *lpVtbl; };

static ScuiManager *scui_manager = NULL;
static ScuiAsyncOp *scui_operation = NULL;
static ScuiChannel *scui_channel = NULL;
static ScuiWnsReceived scui_received = NULL;
static EventRegistrationToken scui_token;
static int scui_subscribed = 0;

static HRESULT STDMETHODCALLTYPE scui_handler_qi(ScuiHandler *This, REFIID riid, void **out) {
    if (IsEqualIID(riid, &scui_IID_IUnknown) || IsEqualIID(riid, &scui_IID_IAgileObject)
        || IsEqualIID(riid, &scui_IID_PushReceivedHandler)) {
        *out = This;
        return S_OK;
    }
    *out = NULL;
    return E_NOINTERFACE;
}
static ULONG STDMETHODCALLTYPE scui_handler_addref(ScuiHandler *This) { (void)This; return 2; }
static ULONG STDMETHODCALLTYPE scui_handler_release(ScuiHandler *This) { (void)This; return 1; }
static HRESULT STDMETHODCALLTYPE scui_handler_invoke(
    ScuiHandler *This, ScuiManager *sender, ScuiReceivedArgs *args) {
    (void)This; (void)sender;
    UINT32 length = 0;
    BYTE *bytes = NULL;
    HRESULT hr = args->lpVtbl->get_Payload(args, &length, &bytes);
    if (SUCCEEDED(hr)) {
        if (scui_received) scui_received(bytes, length);
        CoTaskMemFree(bytes);
    }
    return S_OK;
}
static const ScuiHandlerVtbl scui_handler_vtbl = {
    scui_handler_qi, scui_handler_addref, scui_handler_release, scui_handler_invoke};
static ScuiHandler scui_handler = {&scui_handler_vtbl};

static ScuiWnsStatus scui_status(HRESULT hr, const char *step) {
    ScuiWnsStatus status;
    status.hresult = (int32_t)hr;
    snprintf(status.step, sizeof status.step, "%s", step ? step : "");
    return status;
}

static HRESULT scui_statics(ScuiStatics **out) {
    static const WCHAR name[] = L"Microsoft.Windows.PushNotifications.PushNotificationManager";
    HSTRING_HEADER header;
    HSTRING hname = NULL;
    HRESULT hr = WindowsCreateStringReference(name, (UINT32)(sizeof name / sizeof name[0] - 1), &header, &hname);
    if (FAILED(hr)) return hr;
    return RoGetActivationFactory(hname, &scui_IID_IPushNotificationManagerStatics, (void **)out);
}

typedef HRESULT(WINAPI *ScuiMddBootstrapInitialize2)(UINT32, PCWSTR, UINT64, UINT32);

ScuiWnsStatus scui_wns_start(const uint16_t *bootstrap_dll, int *supported) {
    *supported = 0;
    HRESULT hr = RoInitialize(RO_INIT_SINGLETHREADED);
    if (FAILED(hr) && hr != RPC_E_CHANGED_MODE) return scui_status(hr, "RoInitialize");

    ScuiStatics *statics = NULL;
    hr = scui_statics(&statics);
    if (hr == REGDB_E_CLASSNOTREG && bootstrap_dll) {
        // Not reachable yet: an unpackaged process that has not bootstrapped
        // the runtime (GtkBackend; WinUIBackend already has, in
        // WindowsAppRuntimeInitializer). Same call and version as swift-winui:
        // Windows App SDK 2.6 (0x00020006), any version tag, no minimum.
        // 尚不可用：尚未啟動 runtime 的 unpackaged 行程(GtkBackend;WinUIBackend 已在
        // WindowsAppRuntimeInitializer 啟動過)。呼叫與版本同 swift-winui:Windows App SDK 2.6。
        HMODULE module = LoadLibraryW((LPCWSTR)bootstrap_dll);
        if (!module) return scui_status(HRESULT_FROM_WIN32(GetLastError()), "LoadLibrary(Microsoft.WindowsAppRuntime.Bootstrap.dll)");
        ScuiMddBootstrapInitialize2 initialize =
            (ScuiMddBootstrapInitialize2)(void *)GetProcAddress(module, "MddBootstrapInitialize2");
        if (!initialize) return scui_status(HRESULT_FROM_WIN32(GetLastError()), "GetProcAddress(MddBootstrapInitialize2)");
        hr = initialize(0x00020006, L"", 0, 0);
        if (FAILED(hr)) return scui_status(hr, "MddBootstrapInitialize2(2.6)");
        hr = scui_statics(&statics);
    }
    if (FAILED(hr)) return scui_status(hr, "RoGetActivationFactory(PushNotificationManager)");

    boolean result = 0;
    hr = statics->lpVtbl->IsSupported(statics, &result);
    if (FAILED(hr)) {
        statics->lpVtbl->Release(statics);
        return scui_status(hr, "PushNotificationManager.IsSupported");
    }
    *supported = result ? 1 : 0;
    if (!scui_manager) {
        hr = statics->lpVtbl->get_Default(statics, &scui_manager);
        if (FAILED(hr)) {
            statics->lpVtbl->Release(statics);
            return scui_status(hr, "PushNotificationManager.Default");
        }
    }
    statics->lpVtbl->Release(statics);
    return scui_status(S_OK, "");
}

ScuiWnsStatus scui_wns_register(ScuiWnsReceived received) {
    if (!scui_manager) return scui_status(E_ILLEGAL_METHOD_CALL, "scui_wns_start was not called");
    scui_received = received;
    if (!scui_subscribed) {
        HRESULT hr = scui_manager->lpVtbl->add_PushReceived(scui_manager, &scui_handler, &scui_token);
        if (FAILED(hr)) return scui_status(hr, "PushNotificationManager.PushReceived +=");
        scui_subscribed = 1;
    }
    HRESULT hr = scui_manager->lpVtbl->Register(scui_manager);
    if (FAILED(hr)) return scui_status(hr, "PushNotificationManager.Register");
    return scui_status(S_OK, "");
}

ScuiWnsStatus scui_wns_create_channel(const uint8_t remote_id[16]) {
    if (!scui_manager) return scui_status(E_ILLEGAL_METHOD_CALL, "scui_wns_start was not called");
    if (scui_operation) {
        scui_operation->lpVtbl->Release(scui_operation);
        scui_operation = NULL;
    }
    GUID guid;
    memcpy(&guid, remote_id, sizeof guid);
    HRESULT hr = scui_manager->lpVtbl->CreateChannelAsync(scui_manager, guid, &scui_operation);
    if (FAILED(hr)) return scui_status(hr, "PushNotificationManager.CreateChannelAsync");
    return scui_status(S_OK, "");
}

int scui_wns_channel_poll(
    ScuiWnsStatus *status,
    int32_t *channel_status,
    int32_t *extended_error,
    char *uri,
    int uri_size,
    int64_t *expiration) {
    *status = scui_status(S_OK, "");
    if (uri_size > 0) uri[0] = 0;
    if (!scui_operation) {
        *status = scui_status(E_ILLEGAL_METHOD_CALL, "no CreateChannelAsync in progress");
        return -1;
    }
    ScuiAsyncInfo *info = NULL;
    HRESULT hr = scui_operation->lpVtbl->QueryInterface(scui_operation, &scui_IID_IAsyncInfo, (void **)&info);
    if (FAILED(hr)) {
        *status = scui_status(hr, "IAsyncInfo");
        return -1;
    }
    INT32 async_status = 0;
    hr = info->lpVtbl->get_Status(info, &async_status);
    if (FAILED(hr) || async_status == 0 /* Started */) {
        info->lpVtbl->Release(info);
        if (FAILED(hr)) {
            *status = scui_status(hr, "IAsyncInfo.Status");
            return -1;
        }
        return 0;
    }
    if (async_status != 1 /* Completed */) {
        HRESULT code = E_FAIL;
        info->lpVtbl->get_ErrorCode(info, &code);
        info->lpVtbl->Release(info);
        *status = scui_status(code, async_status == 2 ? "CreateChannelAsync was cancelled" : "CreateChannelAsync failed");
        return -1;
    }
    info->lpVtbl->Release(info);

    ScuiChannelResult *result = NULL;
    hr = scui_operation->lpVtbl->GetResults(scui_operation, &result);
    if (FAILED(hr)) {
        *status = scui_status(hr, "CreateChannelAsync.GetResults");
        return -1;
    }
    INT32 value = 0;
    HRESULT extended = S_OK;
    result->lpVtbl->get_Status(result, &value);
    result->lpVtbl->get_ExtendedError(result, &extended);
    *channel_status = value;
    *extended_error = (int32_t)extended;
    if (value == 2 /* CompletedSuccess */) {
        ScuiChannel *channel = NULL;
        if (SUCCEEDED(result->lpVtbl->get_Channel(result, &channel)) && channel) {
            ScuiUri *address = NULL;
            INT64 expires = 0;
            channel->lpVtbl->get_ExpirationTime(channel, &expires);
            *expiration = expires;
            if (SUCCEEDED(channel->lpVtbl->get_Uri(channel, &address)) && address) {
                HSTRING text = NULL;
                if (SUCCEEDED(address->lpVtbl->get_AbsoluteUri(address, &text))) {
                    UINT32 length = 0;
                    PCWSTR raw = WindowsGetStringRawBuffer(text, &length);
                    int written = WideCharToMultiByte(
                        CP_UTF8, 0, raw, (int)length, uri, uri_size - 1, NULL, NULL);
                    uri[written > 0 ? written : 0] = 0;
                    WindowsDeleteString(text);
                }
                address->lpVtbl->Release(address);
            }
            if (scui_channel) scui_channel->lpVtbl->Release(scui_channel);
            scui_channel = channel;
        }
    }
    result->lpVtbl->Release(result);
    scui_operation->lpVtbl->Release(scui_operation);
    scui_operation = NULL;
    return 1;
}

void scui_wns_unregister(void) {
    if (scui_channel) {
        scui_channel->lpVtbl->Close(scui_channel);
        scui_channel->lpVtbl->Release(scui_channel);
        scui_channel = NULL;
    }
    if (scui_manager) scui_manager->lpVtbl->Unregister(scui_manager);
}

#else

// Off Windows the target is empty: WNS exists only there.
// 非 Windows 平台此 target 為空:WNS 只存在於 Windows。
typedef int scui_windows_push_empty;

#endif
