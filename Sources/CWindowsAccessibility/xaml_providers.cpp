// The WinRT pattern providers and the peer constructor WinUIBackend needs; see the header.
// WinUIBackend 所需的 WinRT pattern provider 與 peer 建構函式；見標頭檔。

#ifdef _WIN32

#include "CWindowsAccessibility.h"

#include <windows.h>
#include <inspectable.h>
#include <roapi.h>
#include <winstring.h>
#include <wrl/client.h>
#include <wrl/wrappers/corewrappers.h>

#include <atomic>
#include <cstdlib>
#include <string>

using Microsoft::WRL::ComPtr;
using Microsoft::WRL::Wrappers::HStringReference;

// Microsoft.UI.Xaml.Automation.Provider and .Peers, from Microsoft.UI.Xaml.winmd of Windows App SDK 1.5. No SDK header
// has them; the ids and the method order were read off the winmd and swift-winui's generated ABI header (2026-12-30).
// 出自 Windows App SDK 1.5 的 Microsoft.UI.Xaml.winmd。沒有 SDK 標頭提供它們；編號與方法順序讀自該 winmd 與 swift-winui 產生的 ABI 標頭(2026-12-30)。
struct __declspec(uuid("02481105-3378-544d-b4e1-a1b368afbc02")) XamlInvoke : IInspectable {
    virtual HRESULT STDMETHODCALLTYPE Invoke() = 0;
};
struct __declspec(uuid("021080c2-30a9-52ef-bc32-2b79847b6ba7")) XamlToggle : IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_ToggleState(int32_t *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE Toggle() = 0;
};
struct __declspec(uuid("c9dfdd81-d4ac-5d31-be7f-24fab16060e4")) XamlSelectionItem : IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_IsSelected(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_SelectionContainer(IInspectable **value) = 0;
    virtual HRESULT STDMETHODCALLTYPE AddToSelection() = 0;
    virtual HRESULT STDMETHODCALLTYPE RemoveFromSelection() = 0;
    virtual HRESULT STDMETHODCALLTYPE Select() = 0;
};
struct __declspec(uuid("984f11cf-4611-588e-b52e-b96a12322c71")) XamlValue : IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_IsReadOnly(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Value(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE SetValue(HSTRING value) = 0;
};

namespace {

class PatternProvider final : public XamlInvoke, public XamlToggle, public XamlSelectionItem, public XamlValue {
  public:
    PatternProvider(void *context, void (*perform)(void *, int32_t), int32_t (*state)(void *),
                    char *(*value)(void *), void (*release)(void *))
        : context(context), perform(perform), state(state), value(value), release(release) {}

    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID iid, void **object) override {
        if (!object) return E_POINTER;
        *object = nullptr;
        if (iid == __uuidof(IUnknown) || iid == __uuidof(IInspectable) || iid == __uuidof(XamlInvoke)) {
            *object = static_cast<XamlInvoke *>(this);
        } else if (iid == __uuidof(XamlToggle)) {
            *object = static_cast<XamlToggle *>(this);
        } else if (iid == __uuidof(XamlSelectionItem)) {
            *object = static_cast<XamlSelectionItem *>(this);
        } else if (iid == __uuidof(XamlValue)) {
            *object = static_cast<XamlValue *>(this);
        } else {
            return E_NOINTERFACE;
        }
        AddRef();
        return S_OK;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++references; }
    ULONG STDMETHODCALLTYPE Release() override {
        ULONG left = --references;
        if (left == 0) delete this;
        return left;
    }

    HRESULT STDMETHODCALLTYPE GetIids(ULONG *count, IID **ids) override {
        *count = 0;
        *ids = nullptr;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE GetRuntimeClassName(HSTRING *name) override {
        *name = nullptr;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE GetTrustLevel(TrustLevel *level) override {
        *level = BaseTrust;
        return S_OK;
    }

    HRESULT STDMETHODCALLTYPE Invoke() override { return run(SCUI_AX_PRESS); }

    HRESULT STDMETHODCALLTYPE get_ToggleState(int32_t *result) override {
        *result = state(context) ? 1 : 0;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE Toggle() override { return run(SCUI_AX_PRESS); }

    HRESULT STDMETHODCALLTYPE get_IsSelected(boolean *result) override {
        *result = state(context) ? TRUE : FALSE;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE get_SelectionContainer(IInspectable **result) override {
        *result = nullptr;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE AddToSelection() override { return run(SCUI_AX_SELECT); }
    HRESULT STDMETHODCALLTYPE RemoveFromSelection() override { return run(SCUI_AX_SELECT); }
    HRESULT STDMETHODCALLTYPE Select() override { return run(SCUI_AX_SELECT); }

    HRESULT STDMETHODCALLTYPE get_IsReadOnly(boolean *result) override {
        *result = TRUE;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE get_Value(HSTRING *result) override {
        *result = nullptr;
        char *text = value(context);
        if (!text) return S_OK;
        int length = MultiByteToWideChar(CP_UTF8, 0, text, -1, nullptr, 0);
        std::wstring wide(length > 0 ? length - 1 : 0, L'\0');
        if (length > 1) MultiByteToWideChar(CP_UTF8, 0, text, -1, &wide[0], length);
        free(text);
        return WindowsCreateString(wide.c_str(), static_cast<UINT32>(wide.size()), result);
    }
    HRESULT STDMETHODCALLTYPE SetValue(HSTRING) override { return E_ACCESSDENIED; }

  private:
    ~PatternProvider() { release(context); }

    HRESULT run(int32_t what) {
        perform(context, what);
        return S_OK;
    }

    std::atomic<ULONG> references{1};
    void *context;
    void (*perform)(void *, int32_t);
    int32_t (*state)(void *);
    char *(*value)(void *);
    void (*release)(void *);
};

}  // namespace

extern "C" void *scui_pattern_provider_create(
    void *context, void (*perform)(void *, int32_t), int32_t (*state)(void *), char *(*value)(void *),
    void (*release)(void *)) {
    return static_cast<IInspectable *>(
        static_cast<XamlInvoke *>(new PatternProvider(context, perform, state, value, release)));
}

struct __declspec(uuid("1682c3f8-238d-5c7e-a5a5-08cc3c10ac7c")) XamlElementPeerFactory : IInspectable {
    virtual HRESULT STDMETHODCALLTYPE CreateInstanceWithOwner(
        IInspectable *owner, IInspectable *base, IInspectable **inner, IInspectable **value) = 0;
};

extern "C" int32_t scui_element_peer_create(void *owner, void *base, void **inner, void **value) {
    static ComPtr<XamlElementPeerFactory> factory;
    if (!factory) {
        HRESULT hr = RoGetActivationFactory(
            HStringReference(L"Microsoft.UI.Xaml.Automation.Peers.FrameworkElementAutomationPeer").Get(),
            __uuidof(XamlElementPeerFactory), reinterpret_cast<void **>(factory.GetAddressOf()));
        if (FAILED(hr)) return hr;
    }
    return factory->CreateInstanceWithOwner(
        static_cast<IInspectable *>(owner), static_cast<IInspectable *>(base), reinterpret_cast<IInspectable **>(inner),
        reinterpret_cast<IInspectable **>(value));
}

extern "C" int32_t scui_same_object(void *one, void *other) {
    if (!one || !other) return 0;
    ComPtr<IUnknown> first, second;
    if (FAILED(static_cast<IUnknown *>(one)->QueryInterface(IID_PPV_ARGS(&first)))) return 0;
    if (FAILED(static_cast<IUnknown *>(other)->QueryInterface(IID_PPV_ARGS(&second)))) return 0;
    return first.Get() == second.Get() ? 1 : 0;
}

#endif
