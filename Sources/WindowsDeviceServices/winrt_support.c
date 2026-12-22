#ifdef _WIN32

#include "winrt_support.h"

typedef struct {
    HRESULT(WINAPI *initialize)(int type);
    void(WINAPI *uninitialize)(void);
    HRESULT(WINAPI *activationFactory)(SCUIString name, const IID *iid, void **out);
    HRESULT(WINAPI *createString)(const wchar_t *string, UINT32 length, SCUIString *out);
    HRESULT(WINAPI *deleteString)(SCUIString string);
    const wchar_t *(WINAPI *stringBuffer)(SCUIString string, UINT32 *length);
} WinRTCalls;

static WinRTCalls calls;
static INIT_ONCE once = INIT_ONCE_STATIC_INIT;

static BOOL CALLBACK load_calls(PINIT_ONCE initOnce, PVOID parameter, PVOID *context) {
    (void)initOnce;
    (void)parameter;
    (void)context;
    HMODULE library = LoadLibraryW(L"combase.dll");
    if (library != NULL) {
        calls.initialize = (void *)GetProcAddress(library, "RoInitialize");
        calls.uninitialize = (void *)GetProcAddress(library, "RoUninitialize");
        calls.activationFactory = (void *)GetProcAddress(library, "RoGetActivationFactory");
        calls.createString = (void *)GetProcAddress(library, "WindowsCreateString");
        calls.deleteString = (void *)GetProcAddress(library, "WindowsDeleteString");
        calls.stringBuffer = (void *)GetProcAddress(library, "WindowsGetStringRawBuffer");
    }
    return TRUE;
}

static BOOL have_calls(void) {
    InitOnceExecuteOnce(&once, load_calls, NULL, NULL);
    return calls.initialize && calls.uninitialize && calls.activationFactory &&
           calls.createString && calls.deleteString && calls.stringBuffer;
}

HRESULT scui_ro_initialize(void) { return have_calls() ? calls.initialize(1) : E_NOTIMPL; }

void scui_ro_uninitialize(void) { calls.uninitialize(); }

SCUIString scui_string_make(const wchar_t *string) {
    SCUIString result = NULL;
    if (string != NULL && have_calls()) {
        calls.createString(string, (UINT32)wcslen(string), &result);
    }
    return result;
}

void scui_string_delete(SCUIString string) {
    if (string != NULL) {
        calls.deleteString(string);
    }
}

const wchar_t *scui_string_buffer(SCUIString string) {
    return string != NULL ? calls.stringBuffer(string, NULL) : L"";
}

HRESULT scui_activation_factory(const wchar_t *name, const IID *iid, void **out) {
    *out = NULL;
    if (!have_calls()) {
        return E_NOTIMPL;
    }
    SCUIString string = scui_string_make(name);
    HRESULT result = calls.activationFactory(string, iid, out);
    scui_string_delete(string);
    return result;
}

#else
typedef int scui_winrt_support_is_windows_only;
#endif
