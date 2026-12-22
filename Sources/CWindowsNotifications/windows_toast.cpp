// Windows toast notifications for WinUIBackend and GtkBackend on Windows; see
// include/CWindowsNotifications.h for what each function does and why the
// registry keys are written.
//
// WRL rather than C++/WinRT: WRL ships in the Windows SDK every Windows build
// here already uses, while C++/WinRT would need its generated headers
// (WinUIInterop's composition_surface.cpp records the same constraint).
//
// WinUIBackend 與 Windows 上 GtkBackend 共用的 Windows toast 通知；各函式的作用與為何寫入登錄機碼見
// include/CWindowsNotifications.h。用 WRL 而非 C++/WinRT:WRL 隨這裡每次 Windows 建置都已使用的 Windows SDK
// 提供，C++/WinRT 則需要另外產生的標頭(WinUIInterop 的 composition_surface.cpp 記錄了同樣的限制)。

#ifdef _WIN32

#include "CWindowsNotifications.h"

#include <windows.h>
#include <appmodel.h>
#include <notificationactivationcallback.h>
#include <roapi.h>
#include <shellapi.h>
#include <shobjidl.h>
#include <windows.data.xml.dom.h>
#include <windows.ui.notifications.h>
#include <wrl.h>
#include <wrl/wrappers/corewrappers.h>

#include <mutex>
#include <cstdio>
#include <string>

using Microsoft::WRL::ClassicCom;
using Microsoft::WRL::ComPtr;
using Microsoft::WRL::Make;
using Microsoft::WRL::RuntimeClass;
using Microsoft::WRL::RuntimeClassFlags;
using Microsoft::WRL::Wrappers::HString;
using Microsoft::WRL::Wrappers::HStringReference;
namespace Notif = ABI::Windows::UI::Notifications;
namespace Dom = ABI::Windows::Data::Xml::Dom;
namespace WF = ABI::Windows::Foundation;
namespace WFC = ABI::Windows::Foundation::Collections;

namespace {

std::mutex g_lock;
std::wstring g_aumid;
bool g_packaged = false;
bool g_initialized = false;
scui_toast_activated_callback g_callback = nullptr;
void *g_context = nullptr;
DWORD g_cookie = 0;
// How notifier() names the AUMID (0: HStringReference, 1: HString, 2: the process's explicit
// AUMID), chosen by scui_toast_initialize; and what each answered. / notifier() 指名 AUMID 的方式與各方式的回答。
int g_mode = 1;
HString g_aumidString;
std::string g_diagnostics;

std::string hexOf(HRESULT hr) {
    char text[16];
    snprintf(text, sizeof(text), "0x%08lX", (unsigned long)hr);
    return text;
}

const wchar_t kGroup[] = L"scui";

std::wstring widen(const char *utf8) {
    if (!utf8 || !*utf8) return std::wstring();
    int length = MultiByteToWideChar(CP_UTF8, 0, utf8, -1, nullptr, 0);
    std::wstring result(length > 0 ? length - 1 : 0, L'\0');
    if (length > 1) MultiByteToWideChar(CP_UTF8, 0, utf8, -1, &result[0], length);
    return result;
}

std::string narrow(const wchar_t *wide, UINT32 count) {
    if (!wide || count == 0) return std::string();
    int length = WideCharToMultiByte(CP_UTF8, 0, wide, (int)count, nullptr, 0, nullptr, nullptr);
    std::string result(length > 0 ? length : 0, '\0');
    if (length > 0)
        WideCharToMultiByte(CP_UTF8, 0, wide, (int)count, &result[0], length, nullptr, nullptr);
    return result;
}

std::string narrow(HSTRING string) {
    UINT32 count = 0;
    const wchar_t *raw = WindowsGetStringRawBuffer(string, &count);
    return narrow(raw, count);
}

// 100 ns ticks since 1601-01-01 (Windows.Foundation.DateTime) from Unix seconds.
// 由 Unix 秒換成自 1601-01-01 起的 100 ns tick(Windows.Foundation.DateTime)。
INT64 ticksFromUnix(double seconds) {
    return (INT64)((seconds + 11644473600.0) * 10000000.0);
}

double unixFromTicks(INT64 ticks) {
    return (double)ticks / 10000000.0 - 11644473600.0;
}

void ensureRuntime() {
    // Either may already be initialised by the UI toolkit, in another mode;
    // that answer (RPC_E_CHANGED_MODE) is fine, the apartment exists.
    // 兩者都可能已由 UI toolkit 以另一種模式初始化；那個回答(RPC_E_CHANGED_MODE)沒問題，apartment 已存在。
    RoInitialize(RO_INIT_SINGLETHREADED);
}

class Activator
    : public RuntimeClass<RuntimeClassFlags<ClassicCom>, INotificationActivationCallback> {
public:
    HRESULT STDMETHODCALLTYPE Activate(
        LPCWSTR, LPCWSTR invokedArgs, const NOTIFICATION_USER_INPUT_DATA *, ULONG) override {
        scui_toast_activated_callback callback;
        void *context;
        {
            std::lock_guard<std::mutex> guard(g_lock);
            callback = g_callback;
            context = g_context;
        }
        if (callback) {
            std::string arguments =
                narrow(invokedArgs, invokedArgs ? (UINT32)wcslen(invokedArgs) : 0);
            callback(arguments.c_str(), context);
        }
        return S_OK;
    }
};

class ActivatorFactory : public RuntimeClass<RuntimeClassFlags<ClassicCom>, IClassFactory> {
public:
    HRESULT STDMETHODCALLTYPE CreateInstance(IUnknown *outer, REFIID riid, void **object) override {
        if (outer) return CLASS_E_NOAGGREGATION;
        ComPtr<Activator> activator = Make<Activator>();
        if (!activator) return E_OUTOFMEMORY;
        return activator.CopyTo(riid, object);
    }
    HRESULT STDMETHODCALLTYPE LockServer(BOOL) override { return S_OK; }
};

HRESULT setString(const std::wstring &key, const wchar_t *name, const std::wstring &value) {
    // Left alone when it already holds the value: a launch rewrites nothing, so the platform
    // has no reason to look at the AUMID again (CI runs 50953066472, 50973827644 saw Setting
    // answer ELEMENT_NOT_FOUND right after every launch's rewrite). / 已是同一值時不動：啟動不重寫任何東西，
    // 平台就沒有理由重新查看 AUMID(兩次 CI 都在每次啟動重寫後立刻讀到 ELEMENT_NOT_FOUND)。
    wchar_t current[1024];
    DWORD size = sizeof(current);
    if (RegGetValueW(HKEY_CURRENT_USER, key.c_str(), name, RRF_RT_REG_SZ, nullptr, current, &size)
            == ERROR_SUCCESS
        && value == current)
        return S_OK;
    LSTATUS status = RegSetKeyValueW(
        HKEY_CURRENT_USER, key.c_str(), name, REG_SZ, value.c_str(),
        (DWORD)((value.size() + 1) * sizeof(wchar_t)));
    return HRESULT_FROM_WIN32(status);
}

HRESULT notifier(ComPtr<Notif::IToastNotifier> &result) {
    ensureRuntime();
    ComPtr<Notif::IToastNotificationManagerStatics> statics;
    HRESULT hr = WF::GetActivationFactory(
        HStringReference(RuntimeClass_Windows_UI_Notifications_ToastNotificationManager).Get(),
        &statics);
    if (FAILED(hr)) return hr;
    if (g_packaged || g_mode == 2) return statics->CreateToastNotifier(&result);
    if (g_mode == 1) return statics->CreateToastNotifierWithId(g_aumidString.Get(), &result);
    return statics->CreateToastNotifierWithId(HStringReference(g_aumid.c_str()).Get(), &result);
}

HRESULT xmlOf(Dom::IXmlDocument *document, std::string &out) {
    ComPtr<Dom::IXmlNodeSerializer> serializer;
    HRESULT hr = document->QueryInterface(IID_PPV_ARGS(&serializer));
    if (FAILED(hr)) return hr;
    HString xml;
    hr = serializer->GetXml(xml.GetAddressOf());
    if (FAILED(hr)) return hr;
    out = narrow(xml.Get());
    return S_OK;
}

HRESULT documentFrom(const char *xml, ComPtr<Dom::IXmlDocument> &document) {
    ensureRuntime();
    ComPtr<IInspectable> instance;
    HRESULT hr = RoActivateInstance(
        HStringReference(RuntimeClass_Windows_Data_Xml_Dom_XmlDocument).Get(), &instance);
    if (FAILED(hr)) return hr;
    hr = instance.As(&document);
    if (FAILED(hr)) return hr;
    ComPtr<Dom::IXmlDocumentIO> io;
    hr = document.As(&io);
    if (FAILED(hr)) return hr;
    std::wstring wide = widen(xml);
    return io->LoadXml(HStringReference(wide.c_str()).Get());
}

} // namespace

extern "C" int scui_toast_initialize(
    const char *aumid, const char *display_name, const char *icon_path, const char *clsid,
    scui_toast_activated_callback callback, void *context) {
    ensureRuntime();
    CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    {
        std::lock_guard<std::mutex> guard(g_lock);
        g_callback = callback;
        g_context = context;
        if (g_initialized) return S_OK;
    }

    UINT32 length = 0;
    g_packaged = GetCurrentPackageFullName(&length, nullptr) != APPMODEL_ERROR_NO_PACKAGE;
    g_aumid = widen(aumid);
    g_aumidString.Set(g_aumid.c_str(), (unsigned)g_aumid.size());

    std::wstring clsidString = widen(clsid);
    CLSID classID;
    HRESULT hr = CLSIDFromString(clsidString.c_str(), &classID);
    if (FAILED(hr)) return hr;

    if (!g_packaged) {
        wchar_t exe[MAX_PATH * 2];
        DWORD exeLength = GetModuleFileNameW(nullptr, exe, (DWORD)(sizeof(exe) / sizeof(exe[0])));
        if (exeLength == 0) return HRESULT_FROM_WIN32(GetLastError());

        std::wstring aumidKey = L"Software\\Classes\\AppUserModelId\\" + g_aumid;
        hr = setString(aumidKey, L"DisplayName", widen(display_name));
        if (FAILED(hr)) return hr;
        std::wstring icon = widen(icon_path);
        if (!icon.empty()) setString(aumidKey, L"IconUri", icon);
        hr = setString(aumidKey, L"CustomActivator", clsidString);
        if (FAILED(hr)) return hr;

        std::wstring serverKey = L"Software\\Classes\\CLSID\\" + clsidString + L"\\LocalServer32";
        hr = setString(serverKey, nullptr, L"\"" + std::wstring(exe, exeLength) + L"\"");
        if (FAILED(hr)) return hr;

        // **Which way of naming the AUMID the platform answers to, from inside this process.**
        // CI run 50953066472: every app's ToastNotifier.Setting answered ELEMENT_NOT_FOUND for the
        // whole of a 5 s wait, even P114 on its fourth launch with the AUMID long registered, while
        // PowerShell under the same AUMID got Setting 0 and an immediate, a scheduled and a toast
        // shaped like P137's all in the history. So it is not the registration's timing; the way this
        // process names the AUMID is the suspect. Three are probed once, and the first whose Setting
        // answers is used from here on; scui_toast_diagnostics() says what each answered.
        // **從本行程內部，平台認得哪一種 AUMID 的指名方式。**CI run 50953066472:每支 app 的 ToastNotifier.Setting 在整整 5 秒
        // 的等待裡都回 ELEMENT_NOT_FOUND,連 AUMID 早已註冊、第四次啟動的 P114 也是；而 PowerShell 以同一 AUMID 得到 Setting 0,
        // 立即、排程與仿 P137 的 toast 都進了歷程。所以不是註冊的時機，而是本行程指名 AUMID 的方式。三種各探測一次，
        // 第一個讓 Setting 回答的就此沿用；scui_toast_diagnostics() 說出每一種的回答。
        HRESULT explicitHr = SetCurrentProcessExplicitAppUserModelID(g_aumid.c_str());
        g_diagnostics = "explicit AUMID " + hexOf(explicitHr);
        int chosen = -1;
        for (int mode = 0; mode < 3; mode++) {
            g_mode = mode;
            ComPtr<Notif::IToastNotifier> probe;
            Notif::NotificationSetting setting;
            HRESULT probeHr = notifier(probe);
            if (SUCCEEDED(probeHr)) probeHr = probe->get_Setting(&setting);
            g_diagnostics += "; mode " + std::to_string(mode) + " Setting " + hexOf(probeHr);
            if (SUCCEEDED(probeHr)) {
                chosen = mode;
                break;
            }
        }
        g_mode = chosen < 0 ? 1 : chosen;
        g_diagnostics += "; using mode " + std::to_string(g_mode);
    }

    ComPtr<ActivatorFactory> factory = Make<ActivatorFactory>();
    if (!factory) return E_OUTOFMEMORY;
    hr = CoRegisterClassObject(
        classID, factory.Get(), CLSCTX_LOCAL_SERVER, REGCLS_MULTIPLEUSE, &g_cookie);
    if (FAILED(hr)) return hr;

    std::lock_guard<std::mutex> guard(g_lock);
    g_initialized = true;
    return S_OK;
}

// The switches the Settings app writes, read when ToastNotifier.Setting cannot answer.
//
// For an unpackaged process whose AUMID exists only in the registry (no Start menu shortcut),
// get_Setting fails with 0x80070490 ELEMENT_NOT_FOUND -- measured on windows-latest, CI run
// 50432324922 -- while showing and scheduling toasts under that AUMID work. Settings > System >
// Notifications keeps its switches here: PushNotifications\ToastEnabled for all apps, and
// Notifications\Settings\<AUMID>\Enabled per app; a missing value means on.
// 設定 app 寫下的開關，在 ToastNotifier.Setting 回答不了時讀取。AUMID 只存在於登錄(沒有開始功能表捷徑)
// 的未封裝行程，get_Setting 會以 0x80070490 失敗(windows-latest、CI run 50432324922 實測),但以該 AUMID 顯示與
// 排程 toast 都可運作。設定 > 系統 > 通知把開關放在這裡：全部 app 一個、每個 app 一個；值不存在表示開啟。
static DWORD readDword(const std::wstring &key, const wchar_t *name, DWORD fallback) {
    DWORD value = 0, size = sizeof(value);
    if (RegGetValueW(HKEY_CURRENT_USER, key.c_str(), name, RRF_RT_REG_DWORD, nullptr, &value, &size)
        != ERROR_SUCCESS)
        return fallback;
    return value;
}

static int settingFromRegistry() {
    const std::wstring base = L"Software\\Microsoft\\Windows\\CurrentVersion\\";
    if (readDword(base + L"PushNotifications", L"ToastEnabled", 1) == 0)
        return 2;  // NotificationSetting_DisabledForUser
    if (readDword(base + L"Notifications\\Settings\\" + g_aumid, L"Enabled", 1) == 0)
        return 1;  // NotificationSetting_DisabledForApplication
    return 0;  // NotificationSetting_Enabled
}

extern "C" int scui_toast_setting(void) {
    ComPtr<Notif::IToastNotifier> toastNotifier;
    HRESULT hr = notifier(toastNotifier);
    if (FAILED(hr)) return hr;
    Notif::NotificationSetting setting;
    hr = toastNotifier->get_Setting(&setting);
    if (hr == HRESULT_FROM_WIN32(ERROR_NOT_FOUND) && !g_packaged) return settingFromRegistry();
    if (FAILED(hr)) return hr;
    return (int)setting;
}

extern "C" int scui_toast_schedule(const char *tag, const char *xml, double unix_seconds) {
    ComPtr<Dom::IXmlDocument> document;
    HRESULT hr = documentFrom(xml, document);
    if (FAILED(hr)) return hr;

    ComPtr<Notif::IScheduledToastNotificationFactory> factory;
    hr = WF::GetActivationFactory(
        HStringReference(RuntimeClass_Windows_UI_Notifications_ScheduledToastNotification).Get(),
        &factory);
    if (FAILED(hr)) return hr;

    WF::DateTime when;
    when.UniversalTime = ticksFromUnix(unix_seconds);
    ComPtr<Notif::IScheduledToastNotification> scheduled;
    hr = factory->CreateScheduledToastNotification(document.Get(), when, &scheduled);
    if (FAILED(hr)) return hr;

    std::wstring wideTag = widen(tag);
    hr = scheduled->put_Id(HStringReference(wideTag.c_str()).Get());
    if (FAILED(hr)) return hr;
    ComPtr<Notif::IScheduledToastNotification2> scheduled2;
    if (SUCCEEDED(scheduled.As(&scheduled2))) {
        scheduled2->put_Tag(HStringReference(wideTag.c_str()).Get());
        scheduled2->put_Group(HStringReference(kGroup).Get());
    }

    // Replace, as every other OS here does for a repeated id.
    // 取代，與這裡其他每個 OS 對重複 id 的做法相同。
    scui_toast_cancel(tag);

    ComPtr<Notif::IToastNotifier> toastNotifier;
    hr = notifier(toastNotifier);
    if (FAILED(hr)) return hr;
    return toastNotifier->AddToSchedule(scheduled.Get());
}

extern "C" int scui_toast_cancel(const char *tag) {
    ComPtr<Notif::IToastNotifier> toastNotifier;
    HRESULT hr = notifier(toastNotifier);
    if (FAILED(hr)) return hr;
    std::string wanted = tag ? tag : "";

    ComPtr<WFC::IVectorView<Notif::ScheduledToastNotification *>> list;
    hr = toastNotifier->GetScheduledToastNotifications(&list);
    if (SUCCEEDED(hr)) {
        unsigned count = 0;
        list->get_Size(&count);
        for (unsigned index = 0; index < count; index++) {
            ComPtr<Notif::IScheduledToastNotification> item;
            if (FAILED(list->GetAt(index, &item))) continue;
            HString id;
            if (SUCCEEDED(item->get_Id(id.GetAddressOf())) && narrow(id.Get()) == wanted)
                toastNotifier->RemoveFromSchedule(item.Get());
        }
    }

    ComPtr<Notif::IToastNotificationManagerStatics2> statics2;
    hr = WF::GetActivationFactory(
        HStringReference(RuntimeClass_Windows_UI_Notifications_ToastNotificationManager).Get(),
        &statics2);
    if (FAILED(hr)) return hr;
    ComPtr<Notif::IToastNotificationHistory> history;
    hr = statics2->get_History(&history);
    if (FAILED(hr)) return hr;
    std::wstring wideTag = widen(tag);
    if (g_packaged)
        return history->RemoveGroupedTag(
            HStringReference(wideTag.c_str()).Get(), HStringReference(kGroup).Get());
    return history->RemoveGroupedTagWithId(
        HStringReference(wideTag.c_str()).Get(), HStringReference(kGroup).Get(),
        g_aumidString.Get());
}

extern "C" int scui_toast_list_scheduled(scui_toast_entry_callback callback, void *context) {
    ComPtr<Notif::IToastNotifier> toastNotifier;
    HRESULT hr = notifier(toastNotifier);
    if (FAILED(hr)) return hr;
    ComPtr<WFC::IVectorView<Notif::ScheduledToastNotification *>> list;
    hr = toastNotifier->GetScheduledToastNotifications(&list);
    if (FAILED(hr)) return hr;
    unsigned count = 0;
    list->get_Size(&count);
    for (unsigned index = 0; index < count; index++) {
        ComPtr<Notif::IScheduledToastNotification> item;
        if (FAILED(list->GetAt(index, &item))) continue;
        HString id;
        item->get_Id(id.GetAddressOf());
        ComPtr<Dom::IXmlDocument> document;
        std::string xml;
        if (SUCCEEDED(item->get_Content(&document))) xmlOf(document.Get(), xml);
        WF::DateTime when = {};
        item->get_DeliveryTime(&when);
        callback(narrow(id.Get()).c_str(), xml.c_str(), unixFromTicks(when.UniversalTime), context);
    }
    return S_OK;
}

extern "C" int scui_toast_list_history(scui_toast_entry_callback callback, void *context) {
    ensureRuntime();
    ComPtr<Notif::IToastNotificationManagerStatics2> statics2;
    HRESULT hr = WF::GetActivationFactory(
        HStringReference(RuntimeClass_Windows_UI_Notifications_ToastNotificationManager).Get(),
        &statics2);
    if (FAILED(hr)) return hr;
    ComPtr<Notif::IToastNotificationHistory> history;
    hr = statics2->get_History(&history);
    if (FAILED(hr)) return hr;
    ComPtr<Notif::IToastNotificationHistory2> history2;
    hr = history.As(&history2);
    if (FAILED(hr)) return hr;
    ComPtr<WFC::IVectorView<Notif::ToastNotification *>> list;
    hr = g_packaged ? history2->GetHistory(&list)
                    : history2->GetHistoryWithId(g_aumidString.Get(), &list);
    if (FAILED(hr)) return hr;
    unsigned count = 0;
    list->get_Size(&count);
    for (unsigned index = 0; index < count; index++) {
        ComPtr<Notif::IToastNotification> item;
        if (FAILED(list->GetAt(index, &item))) continue;
        std::string tag;
        ComPtr<Notif::IToastNotification2> item2;
        if (SUCCEEDED(item.As(&item2))) {
            HString value;
            if (SUCCEEDED(item2->get_Tag(value.GetAddressOf()))) tag = narrow(value.Get());
        }
        ComPtr<Dom::IXmlDocument> document;
        std::string xml;
        if (SUCCEEDED(item->get_Content(&document))) xmlOf(document.Get(), xml);
        callback(tag.c_str(), xml.c_str(), 0, context);
    }
    return S_OK;
}

extern "C" const char *scui_toast_diagnostics(void) { return g_diagnostics.c_str(); }

extern "C" int scui_toast_launched_by_activation(void) {
    int count = 0;
    LPWSTR *arguments = CommandLineToArgvW(GetCommandLineW(), &count);
    int found = 0;
    for (int index = 1; arguments && index < count; index++) {
        if (_wcsicmp(arguments[index], L"-Embedding") == 0) found = 1;
    }
    if (arguments) LocalFree(arguments);
    return found;
}

#endif // _WIN32
