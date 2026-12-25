#ifndef SCUI_WINRT_SUPPORT_H
#define SCUI_WINRT_SUPPORT_H

// Calling WinRT without its headers, which need a separate include directory: an object is a
// pointer to a table of functions, IUnknown's three first, IInspectable's three next, the
// interface's own from slot 6. Slots and IIDs were read from swift-winui's CWinRT headers and
// Windows.Foundation.UniversalApiContract.winmd (SDK 10.0.28000.3231).
// 不使用 WinRT 標頭(它們需要另一個 include 目錄)呼叫 WinRT:物件是指向函式表的指標，先是 IUnknown 的三個、再是
// IInspectable 的三個，介面自己的從第 6 格開始。格號與 IID 取自 swift-winui 的 CWinRT 標頭與
// Windows.Foundation.UniversalApiContract.winmd(SDK 10.0.28000.3231)。

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <objbase.h>

typedef struct {
    void **vtable;
} WinRTObject;

// combase.dll's string and activation calls, looked up rather than linked: roapi.h and
// winstring.h are in the WinRT include directory, and RuntimeObject.lib would be one more
// library for every app to link. See winrt_support.c.
// combase.dll 的字串與 activation 呼叫，以查找取得而非連結:roapi.h 與 winstring.h 在 WinRT 的 include 目錄裡，
// 而 RuntimeObject.lib 會是每個 app 多連結的一個函式庫。見 winrt_support.c。
typedef struct scui_hstring *SCUIString; // HSTRING; NULL is the empty string / NULL 是空字串

HRESULT scui_ro_initialize(void); // multithreaded / 多執行緒
void scui_ro_uninitialize(void);
HRESULT scui_activation_factory(const wchar_t *name, const IID *iid, void **out);
SCUIString scui_string_make(const wchar_t *string); // NULL for NULL / 傳入 NULL 時為 NULL
void scui_string_delete(SCUIString string);
const wchar_t *scui_string_buffer(SCUIString string);

// AppCapability(name).CheckAccess() as SCUI_WIN_ACCESS_, with Windows' word for it in `answer`. See location.c.
// 以 SCUI_WIN_ACCESS_ 表示的 AppCapability(name).CheckAccess(),`answer` 是 Windows 的用詞。見 location.c。
int scui_capability_access(const wchar_t *capabilityName, char *answer, int size);

// A call of slot `i` with the argument types in parentheses. / 呼叫第 `i` 格，括號中是引數型別。
#define SCUI_CALL(object, i, types) \
    ((HRESULT(STDMETHODCALLTYPE *) types)((WinRTObject *)(object))->vtable[i])

static inline void scui_object_release(void *object) {
    if (object != NULL) {
        ((ULONG(STDMETHODCALLTYPE *)(void *))((WinRTObject *)object)->vtable[2])(object);
    }
}

static inline HRESULT scui_object_query(void *object, const IID *iid, void **out) {
    *out = NULL;
    return SCUI_CALL(object, 0, (void *, const IID *, void **))(object, iid, out);
}


// Waits for an IAsyncOperation by polling IAsyncInfo.Status; call it off the UI thread.
// 以輪詢 IAsyncInfo.Status 等待 IAsyncOperation;請在 UI 執行緒之外呼叫。
static inline HRESULT scui_await(void *operation, DWORD timeout) {
    static const IID asyncInfoID = {
        0x00000036, 0, 0, {0xC0, 0, 0, 0, 0, 0, 0, 0x46}};
    void *info = NULL;
    HRESULT result = scui_object_query(operation, &asyncInfoID, &info);
    if (FAILED(result)) {
        return result;
    }
    int status = 0; // AsyncStatus: 0 started, 1 completed, 2 canceled, 3 error
    ULONGLONG deadline = GetTickCount64() + timeout;
    while (SUCCEEDED(result = SCUI_CALL(info, 7, (void *, int *))(info, &status)) && status == 0) {
        if (GetTickCount64() > deadline) {
            result = HRESULT_FROM_WIN32(ERROR_TIMEOUT);
            break;
        }
        Sleep(5);
    }
    if (SUCCEEDED(result) && status != 1) {
        HRESULT code = E_ABORT;
        if (status == 3) {
            SCUI_CALL(info, 8, (void *, HRESULT *))(info, &code);
        }
        result = FAILED(code) ? code : E_FAIL;
    }
    scui_object_release(info);
    return result;
}

#endif
