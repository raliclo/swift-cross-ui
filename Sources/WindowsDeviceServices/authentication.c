// Authentication on Windows.
//
// Windows Hello (UserConsentVerifier) takes a finger, a face or the Hello PIN. Its dialog always
// offers the PIN beside the biometrics, and an app cannot turn that off. It needs a window, so the
// request goes through IUserConsentVerifierInterop.
//
// A user without Hello has the account's password: Windows' own credential dialog asks for it and
// LogonUser checks it. The dialog lets another name be typed, so the token it gives must be the
// user this process runs as.
//
// The biometrics a machine has come from the Windows Biometric Framework. winbio.dll is not on
// every edition (Windows Server without that feature), so it is looked up and not linked.
//
// Windows 上的驗證。Windows Hello(UserConsentVerifier)接受指紋、臉部或 Hello PIN。它的對話框總是在生物辨識旁提供 PIN,app 無法關閉。
// 它需要視窗，所以要求經由 IUserConsentVerifierInterop。沒有 Hello 的使用者有帳號密碼：由 Windows 自己的認證對話框詢問，以 LogonUser
// 檢查。該對話框允許輸入別的名稱，因此得到的 token 必須是執行此行程的使用者。機器具有的生物辨識取自 Windows Biometric Framework。
// 並非每個版本都有 winbio.dll(未安裝該功能的 Windows Server 就沒有),所以是查找而不是連結。

#ifdef _WIN32

#include "include/WindowsDeviceServices.h"
#include "winrt_support.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wincred.h>

#define VERIFIER L"Windows.Security.Credentials.UI.UserConsentVerifier"
#define TRIES 3

static const IID verifierStaticsID = {
    0xAF4F3F91, 0x564C, 0x4DDC, {0xB8, 0xB5, 0x97, 0x34, 0x47, 0x62, 0x7C, 0x65}};
static const IID verifierInteropID = {
    0x39E050C3, 0x4E74, 0x441A, {0x8D, 0xC0, 0xB8, 0x11, 0x04, 0xDF, 0x94, 0x9C}};
static const IID resultOperationID = { // IAsyncOperation<UserConsentVerificationResult>
    0xFD596FFD, 0x2318, 0x558F, {0x9D, 0xBE, 0xD2, 0x1D, 0xF4, 0x37, 0x64, 0xA5}};
static const IID asyncInfoID = {0x00000036, 0, 0, {0xC0, 0, 0, 0, 0, 0, 0, 0x46}};

// The user of this process, to be freed; NULL when it cannot be read.
// 此行程的使用者，須釋放；無法讀取時為 NULL。
static TOKEN_USER *token_user(HANDLE token) {
    DWORD size = 0;
    GetTokenInformation(token, TokenUser, NULL, 0, &size);
    TOKEN_USER *user = size > 0 ? malloc(size) : NULL;
    if (user != NULL && !GetTokenInformation(token, TokenUser, user, size, &size)) {
        free(user);
        user = NULL;
    }
    return user;
}

static TOKEN_USER *process_user(void) {
    HANDLE token = NULL;
    if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) {
        return NULL;
    }
    TOKEN_USER *user = token_user(token);
    CloseHandle(token);
    return user;
}

// ------------------------------------------------------------------------- what can be used

typedef struct { // WINBIO_IDENTITY
    ULONG type;  // 3: a SID
    struct {
        ULONG size;
        BYTE data[68];
    } sid;
} BiometricIdentity;

static void read_sensors(scui_win_auth_facts *facts) {
    static const uint32_t factors[] = {2, 8, 16};
    HRESULT(WINAPI * enumerate)(ULONG factor, void **units, SIZE_T *count) = NULL;
    HRESULT(WINAPI * enrolled)(const BiometricIdentity *owner, ULONG *factors) = NULL;
    HRESULT(WINAPI * release)(void *address) = NULL;
    HMODULE library = LoadLibraryExW(L"winbio.dll", NULL, LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (library != NULL) {
        enumerate = (void *)GetProcAddress(library, "WinBioEnumBiometricUnits");
        enrolled = (void *)GetProcAddress(library, "WinBioGetEnrolledFactors");
        release = (void *)GetProcAddress(library, "WinBioFree");
    }
    if (enumerate == NULL || enrolled == NULL || release == NULL) {
        snprintf(facts->sensorAnswer, sizeof facts->sensorAnswer,
                 "winbio.dll: %s", library == NULL ? "not on this Windows" : "incomplete");
        return;
    }
    char *text = facts->sensorAnswer;
    size_t used = (size_t)snprintf(text, sizeof facts->sensorAnswer, "WinBioEnumBiometricUnits");
    for (int i = 0; i < 3 && used < sizeof facts->sensorAnswer; i++) {
        void *units = NULL;
        SIZE_T count = 0;
        HRESULT result = enumerate(factors[i], &units, &count);
        if (SUCCEEDED(result) && count > 0) {
            facts->sensors |= factors[i];
        }
        if (units != NULL) {
            release(units);
        }
        used += (size_t)snprintf(text + used, sizeof facts->sensorAnswer - used, " %u: %lu (0x%08lX)",
                                 factors[i], (unsigned long)count, (unsigned long)result);
    }
    TOKEN_USER *user = process_user();
    if (user != NULL && used < sizeof facts->sensorAnswer) {
        BiometricIdentity identity = {.type = 3};
        ULONG mask = 0;
        identity.sid.size = GetLengthSid(user->User.Sid);
        CopySid(sizeof identity.sid.data, identity.sid.data, user->User.Sid);
        HRESULT result = enrolled(&identity, &mask);
        if (SUCCEEDED(result)) {
            facts->enrolled = mask;
        }
        snprintf(text + used, sizeof facts->sensorAnswer - used, ", enrolled 0x%lX (0x%08lX)", mask,
                 (unsigned long)result);
    }
    free(user);
}

typedef struct {
    scui_win_auth_known known;
    void *context;
} Query;

static DWORD WINAPI query_thread(LPVOID parameter) {
    static const char *const names[] = {"Available", "DeviceNotPresent", "NotConfiguredForUser",
                                        "DisabledByPolicy", "DeviceBusy"};
    Query *query = parameter;
    scui_win_auth_facts facts;
    memset(&facts, 0, sizeof facts);
    facts.hello = -1;
    HRESULT apartment = scui_ro_initialize();
    void *statics = NULL, *operation = NULL;
    HRESULT result = scui_activation_factory(VERIFIER, &verifierStaticsID, &statics);
    if (SUCCEEDED(result)) {
        result = SCUI_CALL(statics, 6, (void *, void **))(statics, &operation);
    }
    if (SUCCEEDED(result)) {
        result = scui_await(operation, 10000);
    }
    if (SUCCEEDED(result)) {
        result = SCUI_CALL(operation, 8, (void *, int *))(operation, &facts.hello);
    }
    snprintf(facts.helloAnswer, sizeof facts.helloAnswer,
             "UserConsentVerifier.CheckAvailabilityAsync: %s (0x%08lX)",
             facts.hello >= 0 && facts.hello < 5 ? names[facts.hello] : "no answer",
             (unsigned long)result);
    scui_object_release(operation);
    scui_object_release(statics);
    read_sensors(&facts);
    if (SUCCEEDED(apartment)) {
        scui_ro_uninitialize();
    }
    query->known(query->context, &facts);
    free(query);
    return 0;
}

void scui_win_auth_query(scui_win_auth_known known, void *context) {
    Query *query = calloc(1, sizeof *query);
    query->known = known;
    query->context = context;
    HANDLE thread = CreateThread(NULL, 0, query_thread, query, 0, NULL);
    if (thread == NULL) {
        scui_win_auth_facts facts = {.hello = -1, .helloAnswer = "CreateThread failed"};
        known(context, &facts);
        free(query);
        return;
    }
    CloseHandle(thread);
}

// --------------------------------------------------------------------------------- asking

struct scui_win_auth {
    volatile LONG references;
    volatile LONG isFinished;
    volatile LONG isCancelled;
    HWND window;
    wchar_t *reason;
    void *operation; // Windows Hello's / Windows Hello 的
    scui_win_auth_finished finished;
    void *context;
};

static void finish(scui_win_auth *auth, int status, const char *call, const char *answer) {
    if (InterlockedExchange(&auth->isFinished, 1) == 0) {
        auth->finished(auth->context, status, call, answer);
    }
}

void scui_win_auth_release(scui_win_auth *auth) {
    if (auth != NULL && InterlockedDecrement(&auth->references) == 0) {
        scui_object_release(auth->operation);
        free(auth->reason);
        free(auth);
    }
}

static DWORD WINAPI wait_for_hello(LPVOID parameter) {
    static const char *const names[] = {
        "Verified",   "DeviceNotPresent", "NotConfiguredForUser", "DisabledByPolicy",
        "DeviceBusy", "RetriesExhausted", "Canceled"};
    scui_win_auth *auth = parameter;
    HRESULT apartment = scui_ro_initialize();
    int answer = -1;
    char text[96];
    HRESULT result = scui_await(auth->operation, 24 * 3600 * 1000);
    if (SUCCEEDED(result)) {
        result = SCUI_CALL(auth->operation, 8, (void *, int *))(auth->operation, &answer);
    }
    snprintf(text, sizeof text, "%s (0x%08lX)", answer >= 0 && answer < 7 ? names[answer] : "no answer",
             (unsigned long)result);
    finish(auth,
           answer == 0                                       ? SCUI_WIN_AUTH_HELLO
           : answer == 5                                     ? SCUI_WIN_AUTH_REJECTED
           : answer == 6 || (answer < 0 && result == E_ABORT) ? SCUI_WIN_AUTH_CANCELLED
                                                             : SCUI_WIN_AUTH_FAILED,
           "UserConsentVerifier.RequestVerificationForWindowAsync", text);
    if (SUCCEEDED(apartment)) {
        scui_ro_uninitialize();
    }
    scui_win_auth_release(auth);
    return 0;
}

// ERROR_SUCCESS when `password` is that of the user this process runs as.
// `password` 是執行此行程之使用者的密碼時為 ERROR_SUCCESS。
static DWORD check_password(wchar_t *account, wchar_t *password) {
    wchar_t *user = account, *domain = NULL, *slash = wcschr(account, L'\\');
    if (slash != NULL) {
        *slash = 0;
        domain = account;
        user = slash + 1;
    } else if (wcschr(account, L'@') == NULL) {
        domain = L"."; // this machine / 本機
    }
    HANDLE token = NULL;
    DWORD error = ERROR_SUCCESS;
    if (!LogonUserW(user, domain, password, LOGON32_LOGON_NETWORK, LOGON32_PROVIDER_DEFAULT, &token)) {
        error = GetLastError();
    }
    if (error == ERROR_LOGON_TYPE_NOT_GRANTED) {
        error = LogonUserW(user, domain, password, LOGON32_LOGON_INTERACTIVE,
                           LOGON32_PROVIDER_DEFAULT, &token)
                    ? ERROR_SUCCESS
                    : GetLastError();
    }
    if (token != NULL) {
        TOKEN_USER *typed = token_user(token), *own = process_user();
        if (typed == NULL || own == NULL || !EqualSid(typed->User.Sid, own->User.Sid)) {
            error = ERROR_LOGON_FAILURE; // someone else's, however right / 即使正確，也是別人的
        }
        free(typed);
        free(own);
        CloseHandle(token);
    }
    return error;
}

static DWORD WINAPI ask_password(LPVOID parameter) {
    scui_win_auth *auth = parameter;
    const char *call = "CredUIPromptForWindowsCredentials";
    wchar_t account[CREDUI_MAX_USERNAME_LENGTH + 1] = L"";
    wchar_t machine[MAX_COMPUTERNAME_LENGTH + 1] = L"";
    DWORD machineSize = MAX_COMPUTERNAME_LENGTH + 1;
    TOKEN_USER *own = process_user();
    if (own != NULL) {
        wchar_t name[256] = L"", domain[256] = L"";
        DWORD nameSize = 256, domainSize = 256;
        SID_NAME_USE use;
        if (LookupAccountSidW(NULL, own->User.Sid, name, &nameSize, domain, &domainSize, &use)) {
            _snwprintf_s(account, CREDUI_MAX_USERNAME_LENGTH + 1, _TRUNCATE, L"%ls\\%ls", domain, name);
        }
        free(own);
    }
    GetComputerNameW(machine, &machineSize);

    BYTE prefilled[1024];
    DWORD prefilledSize = sizeof prefilled;
    if (!CredPackAuthenticationBufferW(CRED_PACK_GENERIC_CREDENTIALS, account, L"", prefilled,
                                       &prefilledSize)) {
        prefilledSize = 0;
    }
    CREDUI_INFOW info = {.cbSize = sizeof info,
                         .hwndParent = auth->window,
                         .pszMessageText = auth->reason,
                         .pszCaptionText = L"Enter your Windows password"};
    DWORD error = ERROR_SUCCESS;
    char answer[96] = "";
    for (int attempt = 0; attempt < TRIES && !auth->isCancelled; attempt++) {
        ULONG package = 0, size = 0;
        void *buffer = NULL;
        BOOL save = FALSE;
        DWORD result = CredUIPromptForWindowsCredentialsW(
            &info, error, &package, prefilledSize > 0 ? prefilled : NULL, prefilledSize, &buffer,
            &size, &save, CREDUIWIN_GENERIC);
        if (result != ERROR_SUCCESS) {
            snprintf(answer, sizeof answer, "%lu", (unsigned long)result);
            finish(auth, result == ERROR_CANCELLED ? SCUI_WIN_AUTH_CANCELLED : SCUI_WIN_AUTH_FAILED, call,
                   answer);
            scui_win_auth_release(auth);
            return 0;
        }
        wchar_t user[CREDUI_MAX_USERNAME_LENGTH + 1] = L"", domain[CREDUI_MAX_USERNAME_LENGTH + 1] = L"";
        wchar_t password[CREDUI_MAX_PASSWORD_LENGTH + 1] = L"";
        DWORD userSize = CREDUI_MAX_USERNAME_LENGTH + 1, domainSize = CREDUI_MAX_USERNAME_LENGTH + 1;
        DWORD passwordSize = CREDUI_MAX_PASSWORD_LENGTH + 1;
        BOOL unpacked = CredUnPackAuthenticationBufferW(0, buffer, size,
                                                        user, &userSize, domain, &domainSize, password,
                                                        &passwordSize);
        error = unpacked ? check_password(user, password) : GetLastError();
        SecureZeroMemory(password, sizeof password);
        SecureZeroMemory(buffer, size);
        CoTaskMemFree(buffer);
        call = unpacked ? "LogonUser" : "CredUnPackAuthenticationBuffer";
        snprintf(answer, sizeof answer, "%lu, try %d", (unsigned long)error, attempt + 1);
        if (error == ERROR_SUCCESS) {
            finish(auth, SCUI_WIN_AUTH_PASSWORD, call, answer);
            scui_win_auth_release(auth);
            return 0;
        }
        if (error == ERROR_ACCOUNT_LOCKED_OUT) {
            finish(auth, SCUI_WIN_AUTH_LOCKED_OUT, call, answer);
            break;
        }
    }
    finish(auth, auth->isCancelled ? SCUI_WIN_AUTH_CANCELLED : SCUI_WIN_AUTH_REJECTED, call, answer);
    scui_win_auth_release(auth);
    return 0;
}

scui_win_auth *scui_win_auth_start(void *window, const uint16_t *reason, int hello,
                                   scui_win_auth_finished finished, void *context) {
    scui_win_auth *auth = calloc(1, sizeof *auth);
    auth->references = 2; // the caller's and the thread's / 呼叫者與執行緒各一
    auth->window = window;
    auth->reason = _wcsdup((const wchar_t *)reason);
    auth->finished = finished;
    auth->context = context;
    if (hello) {
        void *interop = NULL;
        const char *call = "RoGetActivationFactory(IUserConsentVerifierInterop)";
        HRESULT result = scui_activation_factory(VERIFIER, &verifierInteropID, &interop);
        if (SUCCEEDED(result)) {
            call = "UserConsentVerifier.RequestVerificationForWindowAsync";
            SCUIString message = scui_string_make(auth->reason);
            result = SCUI_CALL(interop, 6, (void *, HWND, SCUIString, const IID *, void **))(
                interop, auth->window, message, &resultOperationID, &auth->operation);
            scui_string_delete(message);
            scui_object_release(interop);
        }
        if (FAILED(result)) {
            char answer[32];
            snprintf(answer, sizeof answer, "0x%08lX", (unsigned long)result);
            finish(auth, SCUI_WIN_AUTH_FAILED, call, answer);
            scui_win_auth_release(auth);
            return auth;
        }
    }
    HANDLE thread = CreateThread(NULL, 0, hello ? wait_for_hello : ask_password, auth, 0, NULL);
    if (thread == NULL) {
        finish(auth, SCUI_WIN_AUTH_FAILED, "CreateThread", "no thread");
        scui_win_auth_release(auth);
    } else {
        CloseHandle(thread);
    }
    return auth;
}

// The credential dialog has no call that closes it: it is a window that this app's window owns.
// 認證對話框沒有關閉它的呼叫：它是由此 app 的視窗所擁有的一個視窗。
static BOOL CALLBACK close_dialog(HWND window, LPARAM owner) {
    wchar_t name[128] = L"";
    GetClassNameW(window, name, 128);
    if (GetWindow(window, GW_OWNER) == (HWND)owner && IsWindowVisible(window) &&
        (wcsstr(name, L"Credential Dialog") != NULL || wcscmp(name, L"#32770") == 0)) {
        PostMessageW(window, WM_CLOSE, 0, 0);
    }
    return TRUE;
}

void scui_win_auth_cancel(scui_win_auth *auth) {
    InterlockedExchange(&auth->isCancelled, 1);
    void *info = NULL;
    if (auth->operation != NULL) {
        if (SUCCEEDED(scui_object_query(auth->operation, &asyncInfoID, &info))) {
            SCUI_CALL(info, 9, (void *))(info);
            scui_object_release(info);
        }
        finish(auth, SCUI_WIN_AUTH_CANCELLED, "IAsyncInfo.Cancel", "cancelled by the app");
    } else {
        EnumWindows(close_dialog, (LPARAM)auth->window);
        finish(auth, SCUI_WIN_AUTH_CANCELLED, "WM_CLOSE", "cancelled by the app");
    }
}

#else
typedef int scui_win_auth_is_windows_only;
#endif
