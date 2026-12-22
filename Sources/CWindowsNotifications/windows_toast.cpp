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
// Set once the platform knows the AUMID; see ensureRegistered. / 平台認得 AUMID 之後設定；見 ensureRegistered。
bool g_registered = false;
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
    // Left alone when it already holds the value, so a launch rewrites nothing.
    // 已是同一值時不動，所以啟動不重寫任何東西。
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
    if (g_packaged) return statics->CreateToastNotifier(&result);
    return statics->CreateToastNotifierWithId(g_aumidString.Get(), &result);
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

// **The first toast registers the app; until then the platform drops scheduled ones.**
//
// Writing the AUMID to the registry is not enough. On a Windows 11 machine whose P137 AUMID had
// been in the registry for seven launches, ToastNotifier.Setting still answered 0x80070490
// ELEMENT_NOT_FOUND and the platform logged every scheduled toast as received (event 2416) and
// then dropped (2417, "Element not found") -- 2026-12-22. On windows-latest the same exe failed in
// the sweep and passed once a diagnostic had shown one toast under its AUMID (CI run 51003024195).
// Microsoft's own compat library does the same thing for the same reason
// (ToastNotificationManagerCompat.PreRegisterIdentityLessApp: "we first have to have send a toast
// notification once before using scheduled toasts").
//
// So when Setting answers ELEMENT_NOT_FOUND, one toast is shown without a popup, set to expire,
// and removed again. Done on the first use of notifications, not at launch: an app that never
// notifies shows nothing. Setting is asked again afterwards, and its failure is returned.
//
// **第一則 toast 才會完成註冊；在那之前，平台會丟棄排程的 toast。**只把 AUMID 寫進登錄不夠:Windows 11 上 P137 的 AUMID 已在
// 登錄中七次啟動，Setting 仍回 ELEMENT_NOT_FOUND,平台把每一則排程 toast 記為收到(事件 2416)後丟棄(2417)。windows-latest 上
// 同一支 exe 在 sweep 中失敗，在診斷以它的 AUMID 顯示過一則 toast 之後就通過(CI run 51003024195)。微軟自己的相容函式庫因同一理由
// 做同一件事。所以 Setting 回 ELEMENT_NOT_FOUND 時，顯示一則不彈出、會過期的 toast 再移除。只在第一次使用通知時做，不在啟動時做。
// 之後重問 Setting,失敗就如實回傳。
HRESULT readSetting(Notif::NotificationSetting &setting) {
    ComPtr<Notif::IToastNotifier> toastNotifier;
    HRESULT hr = notifier(toastNotifier);
    if (FAILED(hr)) return hr;
    return toastNotifier->get_Setting(&setting);
}

HRESULT showRegisteringToast(const wchar_t *tag) {
    ComPtr<Dom::IXmlDocument> document;
    HRESULT hr = documentFrom(
        "<toast><visual><binding template=\"ToastGeneric\"><text>New notification</text>"
        "</binding></visual></toast>", document);
    if (FAILED(hr)) return hr;
    ComPtr<Notif::IToastNotificationFactory> factory;
    hr = WF::GetActivationFactory(
        HStringReference(RuntimeClass_Windows_UI_Notifications_ToastNotification).Get(), &factory);
    if (FAILED(hr)) return hr;
    ComPtr<Notif::IToastNotification> toast;
    hr = factory->CreateToastNotification(document.Get(), &toast);
    if (FAILED(hr)) return hr;

    // Without this it would pop up, so its failure stops here. / 沒有這一步它會彈出，所以失敗就停在這裡。
    ComPtr<Notif::IToastNotification2> toast2;
    hr = toast.As(&toast2);
    if (SUCCEEDED(hr)) hr = toast2->put_SuppressPopup(true);
    if (SUCCEEDED(hr)) hr = toast2->put_Tag(HStringReference(tag).Get());
    if (SUCCEEDED(hr)) hr = toast2->put_Group(HStringReference(kGroup).Get());
    if (FAILED(hr)) return hr;

    // In case the removal below misses it: it leaves the notification centre by itself.
    // 萬一下面的移除沒移掉它：它會自己離開通知中心。
    ComPtr<WF::IPropertyValueStatics> values;
    if (SUCCEEDED(WF::GetActivationFactory(
            HStringReference(RuntimeClass_Windows_Foundation_PropertyValue).Get(), &values))) {
        FILETIME now;
        GetSystemTimeAsFileTime(&now);
        WF::DateTime expiry;
        expiry.UniversalTime =
            (((INT64)now.dwHighDateTime << 32) | now.dwLowDateTime) + 15 * 10000000LL;
        ComPtr<IInspectable> boxed;
        ComPtr<WF::IReference<WF::DateTime>> reference;
        if (SUCCEEDED(values->CreateDateTime(expiry, &boxed)) && SUCCEEDED(boxed.As(&reference)))
            toast->put_ExpirationTime(reference.Get());
    }

    ComPtr<Notif::IToastNotifier> toastNotifier;
    hr = notifier(toastNotifier);
    if (FAILED(hr)) return hr;
    return toastNotifier->Show(toast.Get());
}

HRESULT ensureRegistered() {
    if (g_packaged || g_registered) return S_OK;
    Notif::NotificationSetting setting;
    HRESULT hr = readSetting(setting);
    if (hr == HRESULT_FROM_WIN32(ERROR_NOT_FOUND)) {
        const wchar_t tag[] = L"scui-register";
        g_diagnostics += "; Setting " + hexOf(hr);
        HRESULT showHr = showRegisteringToast(tag);
        g_diagnostics += "; registering toast " + hexOf(showHr);
        if (FAILED(showHr)) return showHr;
        // The platform registers the app on another process's thread; 2 s is only reached when it does not.
        // 平台在另一個行程中完成註冊；只有它沒完成時才會等滿 2 秒。
        int waited = 0;
        while ((hr = readSetting(setting)) == HRESULT_FROM_WIN32(ERROR_NOT_FOUND) && waited < 2000) {
            Sleep(50);
            waited += 50;
        }
        g_diagnostics += "; Setting " + hexOf(hr) + " after " + std::to_string(waited) + " ms";

        ComPtr<Notif::IToastNotificationManagerStatics2> statics2;
        ComPtr<Notif::IToastNotificationHistory> history;
        if (SUCCEEDED(WF::GetActivationFactory(
                HStringReference(
                    RuntimeClass_Windows_UI_Notifications_ToastNotificationManager).Get(),
                &statics2))
            && SUCCEEDED(statics2->get_History(&history)))
            history->RemoveGroupedTagWithId(
                HStringReference(tag).Get(), HStringReference(kGroup).Get(), g_aumidString.Get());
    }
    if (SUCCEEDED(hr)) g_registered = true;
    return hr;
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

        HRESULT explicitHr = SetCurrentProcessExplicitAppUserModelID(g_aumid.c_str());
        g_diagnostics = "explicit AUMID " + hexOf(explicitHr);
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

extern "C" int scui_toast_setting(void) {
    HRESULT hr = ensureRegistered();
    if (FAILED(hr)) return hr;
    Notif::NotificationSetting setting;
    hr = readSetting(setting);
    if (FAILED(hr)) return hr;
    return (int)setting;
}

extern "C" int scui_toast_schedule(const char *tag, const char *xml, double unix_seconds) {
    HRESULT hr = ensureRegistered();
    if (FAILED(hr)) return hr;
    ComPtr<Dom::IXmlDocument> document;
    hr = documentFrom(xml, document);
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
