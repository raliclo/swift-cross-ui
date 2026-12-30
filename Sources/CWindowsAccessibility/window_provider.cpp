// A UI Automation provider tree over a window GTK drew; see the header. Every provider asks for its calls on the thread
// that made it (UseComThreading), which is the window's, so the callbacks need no locking.
// 蓋在 GTK 所繪視窗上的 UI Automation provider 樹；見標頭檔。每個 provider 都要求在建立它的執行緒上被呼叫(UseComThreading),也就是視窗的執行緒，因此 callback 不需要鎖。

#ifdef _WIN32

#include "CWindowsAccessibility.h"

#include <windows.h>
#include <ole2.h>
#include <uiautomation.h>
#include <wrl/client.h>

#include <atomic>
#include <cstdlib>
#include <map>
#include <memory>
#include <string>
#include <vector>

using Microsoft::WRL::ComPtr;

namespace {

struct Window {
    HWND hwnd;
    void *context;
    scui_uia_source source;
    WNDPROC previous;
    bool gone = false;
};

std::map<HWND, std::shared_ptr<Window>> g_windows;

// A described node that frees its strings. 會釋放其字串的節點描述。
struct Description {
    scui_uia_node node = {};
    bool exists = false;
    Description(const Window &window, uint64_t id) {
        exists = !window.gone && window.source.describe(window.context, id, &node) != 0;
    }
    Description(const Description &) = delete;
    ~Description() {
        free(node.name);
        free(node.value);
        free(node.help);
        free(node.automation_id);
    }
};

BSTR bstr(const char *text) {
    int length = text ? MultiByteToWideChar(CP_UTF8, 0, text, -1, nullptr, 0) : 0;
    if (length <= 0) return SysAllocString(L"");
    BSTR result = SysAllocStringLen(nullptr, length - 1);
    if (result) MultiByteToWideChar(CP_UTF8, 0, text, -1, result, length);
    return result;
}

void setString(VARIANT *variant, const char *text) {
    if (!text) return;
    variant->vt = VT_BSTR;
    variant->bstrVal = bstr(text);
}

void setInt(VARIANT *variant, LONG value) {
    variant->vt = VT_I4;
    variant->lVal = value;
}

void setBool(VARIANT *variant, bool value) {
    variant->vt = VT_BOOL;
    variant->boolVal = value ? VARIANT_TRUE : VARIANT_FALSE;
}

class Provider final : public IRawElementProviderSimple,
                       public IRawElementProviderFragment,
                       public IRawElementProviderFragmentRoot,
                       public IInvokeProvider,
                       public IToggleProvider,
                       public ISelectionItemProvider,
                       public IValueProvider {
  public:
    Provider(std::shared_ptr<Window> window, uint64_t id, Provider *parent) : window(window), id(id), parent(parent) {}

    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID iid, void **object) override {
        if (!object) return E_POINTER;
        *object = nullptr;
        if (iid == __uuidof(IUnknown) || iid == __uuidof(IRawElementProviderSimple)) {
            *object = static_cast<IRawElementProviderSimple *>(this);
        } else if (iid == __uuidof(IRawElementProviderFragment)) {
            *object = static_cast<IRawElementProviderFragment *>(this);
        } else if (iid == __uuidof(IRawElementProviderFragmentRoot) && id == 0) {
            *object = static_cast<IRawElementProviderFragmentRoot *>(this);
        } else if (iid == __uuidof(IInvokeProvider)) {
            *object = static_cast<IInvokeProvider *>(this);
        } else if (iid == __uuidof(IToggleProvider)) {
            *object = static_cast<IToggleProvider *>(this);
        } else if (iid == __uuidof(ISelectionItemProvider)) {
            *object = static_cast<ISelectionItemProvider *>(this);
        } else if (iid == __uuidof(IValueProvider)) {
            *object = static_cast<IValueProvider *>(this);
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

    // IRawElementProviderSimple

    HRESULT STDMETHODCALLTYPE get_ProviderOptions(ProviderOptions *options) override {
        *options = static_cast<ProviderOptions>(ProviderOptions_ServerSideProvider | ProviderOptions_UseComThreading);
        return S_OK;
    }

    HRESULT STDMETHODCALLTYPE GetPatternProvider(PATTERNID pattern, IUnknown **provider) override {
        *provider = nullptr;
        if (id == 0) return S_OK;
        Description about(*window, id);
        if (!about.exists) return UIA_E_ELEMENTNOTAVAILABLE;
        const scui_uia_node &node = about.node;
        bool has = (pattern == UIA_InvokePatternId && node.can_press && node.toggle < 0) ||
                   (pattern == UIA_TogglePatternId && node.toggle >= 0) ||
                   (pattern == UIA_SelectionItemPatternId && node.selected == 1) ||
                   (pattern == UIA_ValuePatternId && node.value != nullptr);
        if (has) {
            *provider = static_cast<IRawElementProviderSimple *>(this);
            AddRef();
        }
        return S_OK;
    }

    HRESULT STDMETHODCALLTYPE GetPropertyValue(PROPERTYID property, VARIANT *value) override {
        value->vt = VT_EMPTY;
        if (id == 0) {
            if (property == UIA_ControlTypePropertyId) setInt(value, UIA_WindowControlTypeId);
            return S_OK;
        }
        Description about(*window, id);
        if (!about.exists) return UIA_E_ELEMENTNOTAVAILABLE;
        const scui_uia_node &node = about.node;
        switch (property) {
            case UIA_ControlTypePropertyId: setInt(value, node.control_type); break;
            case UIA_NamePropertyId: setString(value, node.name); break;
            case UIA_HelpTextPropertyId: setString(value, node.help); break;
            case UIA_ItemStatusPropertyId: setString(value, node.value); break;
            case UIA_AutomationIdPropertyId: setString(value, node.automation_id); break;
            case UIA_IsEnabledPropertyId: setBool(value, node.is_enabled != 0); break;
            case UIA_HasKeyboardFocusPropertyId: setBool(value, node.has_focus != 0 && ::GetFocus() == window->hwnd); break;
            case UIA_IsKeyboardFocusablePropertyId: setBool(value, node.can_focus != 0); break;
            case UIA_IsControlElementPropertyId:
            case UIA_IsContentElementPropertyId: setBool(value, true); break;
            case UIA_HeadingLevelPropertyId:
                setInt(value, node.heading_level > 0 ? HeadingLevel1 + node.heading_level - 1 : HeadingLevel_None);
                break;
            case UIA_IsDialogPropertyId: setBool(value, node.is_dialog != 0); break;
            case UIA_LiveSettingPropertyId: setInt(value, node.is_live ? Polite : Off); break;
            case UIA_FrameworkIdPropertyId: setString(value, "GTK"); break;
            default: break;
        }
        return S_OK;
    }

    HRESULT STDMETHODCALLTYPE get_HostRawElementProvider(IRawElementProviderSimple **provider) override {
        *provider = nullptr;
        return id == 0 ? UiaHostProviderFromHwnd(window->hwnd, provider) : S_OK;
    }

    // IRawElementProviderFragment

    HRESULT STDMETHODCALLTYPE Navigate(NavigateDirection direction, IRawElementProviderFragment **fragment) override {
        *fragment = nullptr;
        if (window->gone) return UIA_E_ELEMENTNOTAVAILABLE;
        if (direction == NavigateDirection_Parent) {
            if (parent) {
                *fragment = static_cast<IRawElementProviderFragment *>(parent.Get());
                parent->AddRef();
            }
            return S_OK;
        }
        bool down = direction == NavigateDirection_FirstChild || direction == NavigateDirection_LastChild;
        if (!down && !parent) return S_OK;
        std::vector<uint64_t> nodes = childrenOf(down ? id : parent->id);
        if (nodes.empty()) return S_OK;
        size_t index = 0;
        if (direction == NavigateDirection_LastChild) {
            index = nodes.size() - 1;
        } else if (!down) {
            while (index < nodes.size() && nodes[index] != id) ++index;
            if (index == nodes.size()) return S_OK;
            if (direction == NavigateDirection_NextSibling) {
                if (++index == nodes.size()) return S_OK;
            } else {
                if (index == 0) return S_OK;
                --index;
            }
        }
        *fragment = new Provider(window, nodes[index], down ? this : parent.Get());
        return S_OK;
    }

    HRESULT STDMETHODCALLTYPE GetRuntimeId(SAFEARRAY **result) override {
        *result = nullptr;
        if (id == 0) return S_OK;
        LONG parts[] = {UiaAppendRuntimeId, static_cast<LONG>(id >> 32), static_cast<LONG>(id & 0xFFFFFFFF)};
        SAFEARRAY *array = SafeArrayCreateVector(VT_I4, 0, 3);
        if (!array) return E_OUTOFMEMORY;
        for (LONG index = 0; index < 3; ++index) SafeArrayPutElement(array, &index, &parts[index]);
        *result = array;
        return S_OK;
    }

    HRESULT STDMETHODCALLTYPE get_BoundingRectangle(UiaRect *rect) override {
        *rect = {};
        if (id == 0) return S_OK;
        Description about(*window, id);
        if (!about.exists) return UIA_E_ELEMENTNOTAVAILABLE;
        POINT origin = {0, 0};
        ClientToScreen(window->hwnd, &origin);
        rect->left = origin.x + about.node.x;
        rect->top = origin.y + about.node.y;
        rect->width = about.node.width;
        rect->height = about.node.height;
        return S_OK;
    }

    HRESULT STDMETHODCALLTYPE GetEmbeddedFragmentRoots(SAFEARRAY **roots) override {
        *roots = nullptr;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE SetFocus() override { return id == 0 ? S_OK : perform(SCUI_AX_FOCUS); }
    HRESULT STDMETHODCALLTYPE get_FragmentRoot(IRawElementProviderFragmentRoot **root) override {
        ComPtr<Provider> top = this;
        while (top->parent) top = top->parent;
        *root = static_cast<IRawElementProviderFragmentRoot *>(top.Detach());
        return S_OK;
    }

    // IRawElementProviderFragmentRoot

    HRESULT STDMETHODCALLTYPE ElementProviderFromPoint(double x, double y, IRawElementProviderFragment **fragment) override {
        ComPtr<Provider> found = this;
        for (bool deeper = true; deeper;) {
            deeper = false;
            std::vector<uint64_t> nodes = childrenOf(found->id);
            for (size_t index = nodes.size(); index-- > 0;) {
                ComPtr<Provider> child;
                child.Attach(new Provider(window, nodes[index], found.Get()));
                UiaRect rect;
                if (FAILED(child->get_BoundingRectangle(&rect))) continue;
                if (x >= rect.left && x < rect.left + rect.width && y >= rect.top && y < rect.top + rect.height) {
                    found = child;
                    deeper = true;
                    break;
                }
            }
        }
        *fragment = static_cast<IRawElementProviderFragment *>(found.Detach());
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE GetFocus(IRawElementProviderFragment **fragment) override {
        ComPtr<Provider> focus = focused();
        *fragment = focus ? static_cast<IRawElementProviderFragment *>(focus.Detach()) : nullptr;
        return S_OK;
    }

    // The provider of the focused node, for the window's; null when nothing in it has the focus. 持有焦點的節點的 provider,由視窗的 provider 呼叫；其中沒有焦點時為 null。
    ComPtr<Provider> focused() {
        if (window->gone) return nullptr;
        int32_t count = 0;
        uint64_t *path = window->source.focus(window->context, &count);
        ComPtr<Provider> found = count > 0 ? this : nullptr;
        for (int32_t index = 0; path && index < count; ++index) {
            ComPtr<Provider> child;
            child.Attach(new Provider(window, path[index], found.Get()));
            found = child;
        }
        free(path);
        return found;
    }

    // Patterns

    HRESULT STDMETHODCALLTYPE Invoke() override { return perform(SCUI_AX_PRESS); }
    HRESULT STDMETHODCALLTYPE Toggle() override { return perform(SCUI_AX_PRESS); }
    HRESULT STDMETHODCALLTYPE get_ToggleState(ToggleState *state) override {
        Description about(*window, id);
        *state = about.exists && about.node.toggle == 1 ? ToggleState_On : ToggleState_Off;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE Select() override { return perform(SCUI_AX_SELECT); }
    HRESULT STDMETHODCALLTYPE AddToSelection() override { return perform(SCUI_AX_SELECT); }
    HRESULT STDMETHODCALLTYPE RemoveFromSelection() override { return perform(SCUI_AX_SELECT); }
    HRESULT STDMETHODCALLTYPE get_IsSelected(BOOL *selected) override {
        Description about(*window, id);
        *selected = about.exists && about.node.selected == 1;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE get_SelectionContainer(IRawElementProviderSimple **container) override {
        *container = nullptr;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE SetValue(LPCWSTR) override { return UIA_E_NOTSUPPORTED; }
    HRESULT STDMETHODCALLTYPE get_Value(BSTR *value) override {
        Description about(*window, id);
        *value = bstr(about.exists ? about.node.value : nullptr);
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE get_IsReadOnly(BOOL *readOnly) override {
        *readOnly = TRUE;
        return S_OK;
    }

  private:
    ~Provider() = default;

    std::vector<uint64_t> childrenOf(uint64_t node) const {
        if (window->gone) return {};
        int32_t count = 0;
        uint64_t *nodes = window->source.children(window->context, node, &count);
        std::vector<uint64_t> result(nodes, nodes + (nodes ? count : 0));
        free(nodes);
        return result;
    }

    HRESULT perform(int32_t what) {
        if (window->gone) return UIA_E_ELEMENTNOTAVAILABLE;
        return window->source.perform(window->context, id, what) ? S_OK : UIA_E_INVALIDOPERATION;
    }

    std::atomic<ULONG> references{1};
    std::shared_ptr<Window> window;
    uint64_t id;
    ComPtr<Provider> parent;
};

LRESULT CALLBACK windowProcedure(HWND hwnd, UINT message, WPARAM wParam, LPARAM lParam) {
    auto found = g_windows.find(hwnd);
    if (found == g_windows.end()) return DefWindowProcW(hwnd, message, wParam, lParam);
    std::shared_ptr<Window> window = found->second;
    if (message == WM_GETOBJECT && static_cast<LONG>(lParam) == static_cast<LONG>(UiaRootObjectId)) {
        ComPtr<Provider> root;
        root.Attach(new Provider(window, 0, nullptr));
        return UiaReturnRawElementProvider(hwnd, wParam, lParam, root.Get());
    }
    if (message == WM_NCDESTROY) {
        window->gone = true;
        g_windows.erase(hwnd);
        UiaReturnRawElementProvider(hwnd, 0, 0, nullptr);
        SetWindowLongPtrW(hwnd, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(window->previous));
    }
    return CallWindowProcW(window->previous, hwnd, message, wParam, lParam);
}

}  // namespace

extern "C" int32_t scui_uia_provide(void *handle, void *context, scui_uia_source source) {
    HWND hwnd = static_cast<HWND>(handle);
    if (g_windows.count(hwnd)) return S_OK;
    auto window = std::make_shared<Window>();
    window->hwnd = hwnd;
    window->context = context;
    window->source = source;
    window->previous = reinterpret_cast<WNDPROC>(GetWindowLongPtrW(hwnd, GWLP_WNDPROC));
    g_windows[hwnd] = window;
    SetLastError(0);
    if (!SetWindowLongPtrW(hwnd, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(&windowProcedure)) && GetLastError() != 0) {
        g_windows.erase(hwnd);
        return HRESULT_FROM_WIN32(GetLastError());
    }
    return S_OK;
}

extern "C" void scui_uia_focus_changed(void *handle) {
    auto found = g_windows.find(static_cast<HWND>(handle));
    if (found == g_windows.end() || !UiaClientsAreListening()) return;
    ComPtr<Provider> root;
    root.Attach(new Provider(found->second, 0, nullptr));
    ComPtr<Provider> focus = root->focused();
    if (focus) UiaRaiseAutomationEvent(focus.Get(), UIA_AutomationFocusChangedEventId);
}

extern "C" void scui_uia_live_changed(void *handle, uint64_t node) {
    auto found = g_windows.find(static_cast<HWND>(handle));
    if (found == g_windows.end() || !UiaClientsAreListening()) return;
    ComPtr<Provider> root, provider;
    root.Attach(new Provider(found->second, 0, nullptr));
    provider.Attach(new Provider(found->second, node, root.Get()));
    UiaRaiseAutomationEvent(provider.Get(), UIA_LiveRegionChangedEventId);
}

#endif
