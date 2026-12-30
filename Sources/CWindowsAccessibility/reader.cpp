// The UI Automation client P161 reads its own window with; see the header. P161 用來讀取自己視窗的 UI Automation 用戶端；見標頭檔。

#ifdef _WIN32

#include "CWindowsAccessibility.h"

#include <windows.h>
#include <ole2.h>
#include <uiautomation.h>
#include <wrl/client.h>

#include <string>
#include <vector>

using Microsoft::WRL::ComPtr;

namespace {

std::string utf8(const wchar_t *text, int length) {
    int size = WideCharToMultiByte(CP_UTF8, 0, text, length, nullptr, 0, nullptr, nullptr);
    std::string result(size, '\0');
    if (size > 0) WideCharToMultiByte(CP_UTF8, 0, text, length, &result[0], size, nullptr, nullptr);
    return result;
}

std::string text(BSTR value) {
    std::string result = value ? utf8(value, static_cast<int>(SysStringLen(value))) : "";
    SysFreeString(value);
    return result;
}

LONG number(IUIAutomationElement *element, PROPERTYID property) {
    VARIANT value;
    VariantInit(&value);
    if (FAILED(element->GetCurrentPropertyValue(property, &value))) return -1;
    LONG result = value.vt == VT_I4 ? value.lVal : value.vt == VT_BOOL ? (value.boolVal ? 1 : 0) : -1;
    VariantClear(&value);
    return result;
}

template <typename Pattern>
ComPtr<Pattern> pattern(IUIAutomationElement *element, PATTERNID id) {
    ComPtr<Pattern> result;
    element->GetCurrentPatternAs(id, IID_PPV_ARGS(&result));
    return result;
}

void read(IUIAutomationTreeWalker *walker, IUIAutomationElement *element, int depth, void (*line)(void *, const char *),
          void *context) {
    if (depth > 40) return;
    const std::string separator = "\x1f";
    BSTR name = nullptr, help = nullptr, status = nullptr, value = nullptr;
    element->get_CurrentName(&name);
    element->get_CurrentHelpText(&help);
    element->get_CurrentItemStatus(&status);
    CONTROLTYPEID type = 0;
    element->get_CurrentControlType(&type);
    if (auto pattern_ = pattern<IUIAutomationValuePattern>(element, UIA_ValuePatternId)) pattern_->get_CurrentValue(&value);
    LONG heading = number(element, UIA_HeadingLevelPropertyId);
    heading = heading > HeadingLevel_None ? heading - HeadingLevel_None : 0;
    LONG selected = -1, toggle = -1;
    if (auto pattern_ = pattern<IUIAutomationSelectionItemPattern>(element, UIA_SelectionItemPatternId)) {
        BOOL on = FALSE;
        pattern_->get_CurrentIsSelected(&on);
        selected = on ? 1 : 0;
    }
    if (auto pattern_ = pattern<IUIAutomationTogglePattern>(element, UIA_TogglePatternId)) {
        ToggleState on = ToggleState_Off;
        pattern_->get_CurrentToggleState(&on);
        toggle = on;
    }
    bool invoke = pattern<IUIAutomationInvokePattern>(element, UIA_InvokePatternId) != nullptr;
    RECT frame = {};
    element->get_CurrentBoundingRectangle(&frame);
    std::string result = std::to_string(depth) + separator + std::to_string(type) + separator + text(name) + separator +
                         text(value) + separator + text(status) + separator + text(help) + separator +
                         std::to_string(heading) + separator + std::to_string(number(element, UIA_IsDialogPropertyId)) +
                         separator + std::to_string(selected) + separator + std::to_string(toggle) + separator +
                         std::to_string(number(element, UIA_LiveSettingPropertyId)) + separator + (invoke ? "1" : "0") +
                         separator + std::to_string(frame.left) + "," + std::to_string(frame.top) + "," +
                         std::to_string(frame.right - frame.left) + "," + std::to_string(frame.bottom - frame.top) + separator +
                         std::to_string(number(element, UIA_IsEnabledPropertyId)) + separator +
                         std::to_string(number(element, UIA_HasKeyboardFocusPropertyId));
    line(context, result.c_str());
    ComPtr<IUIAutomationElement> child;
    walker->GetFirstChildElement(element, &child);
    while (child) {
        read(walker, child.Get(), depth + 1, line, context);
        ComPtr<IUIAutomationElement> next;
        walker->GetNextSiblingElement(child.Get(), &next);
        child = next;
    }
}

// Runs `body` with an automation object in a multithreaded apartment, which a UIA client should be in.
// 在多執行緒 apartment 中以一個 automation 物件執行 `body`;UIA 用戶端應位於其中。
template <typename Body>
HRESULT withWindow(void *hwnd, Body body) {
    HRESULT entered = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    HRESULT hr;
    {
        ComPtr<IUIAutomation> automation;
        ComPtr<IUIAutomationElement> window;
        hr = CoCreateInstance(CLSID_CUIAutomation, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&automation));
        if (SUCCEEDED(hr)) hr = automation->ElementFromHandle(static_cast<UIA_HWND>(hwnd), &window);
        if (SUCCEEDED(hr)) hr = body(automation.Get(), window.Get());
    }
    if (SUCCEEDED(entered)) CoUninitialize();
    return hr;
}

}  // namespace

extern "C" int32_t scui_uia_read(void *hwnd, void (*line)(void *, const char *), void *context) {
    return withWindow(hwnd, [=](IUIAutomation *automation, IUIAutomationElement *window) -> HRESULT {
        ComPtr<IUIAutomationTreeWalker> walker;
        HRESULT hr = automation->get_ControlViewWalker(&walker);
        if (FAILED(hr)) return hr;
        read(walker.Get(), window, 0, line, context);
        return S_OK;
    });
}

extern "C" int32_t scui_uia_invoke(void *hwnd, const char *name, const char *inside) {
    return withWindow(hwnd, [&](IUIAutomation *automation, IUIAutomationElement *window) -> HRESULT {
        // Every element below `top` called `text`. `top` 之下每個名稱為 `text` 的元素。
        auto called = [&](IUIAutomationElement *top, const char *text) {
            int length = MultiByteToWideChar(CP_UTF8, 0, text, -1, nullptr, 0);
            std::wstring wide(length, L'\0');
            MultiByteToWideChar(CP_UTF8, 0, text, -1, &wide[0], length);
            VARIANT value;
            value.vt = VT_BSTR;
            value.bstrVal = SysAllocString(wide.c_str());
            std::vector<ComPtr<IUIAutomationElement>> found;
            ComPtr<IUIAutomationCondition> condition;
            ComPtr<IUIAutomationElementArray> elements;
            int count = 0;
            if (SUCCEEDED(automation->CreatePropertyCondition(UIA_NamePropertyId, value, &condition)) &&
                SUCCEEDED(top->FindAll(TreeScope_Descendants, condition.Get(), &elements)) && elements)
                elements->get_Length(&count);
            SysFreeString(value.bstrVal);
            for (int index = 0; index < count; ++index) {
                ComPtr<IUIAutomationElement> element;
                if (SUCCEEDED(elements->GetElement(index, &element))) found.push_back(element);
            }
            return found;
        };
        std::vector<ComPtr<IUIAutomationElement>> places;
        if (inside && *inside) places = called(window, inside);
        if (places.empty()) places.push_back(window);
        for (auto &place : places) {
            for (auto &element : called(place.Get(), name)) {
                if (auto invoke = pattern<IUIAutomationInvokePattern>(element.Get(), UIA_InvokePatternId)) return invoke->Invoke();
                if (auto item = pattern<IUIAutomationSelectionItemPattern>(element.Get(), UIA_SelectionItemPatternId))
                    return item->Select();
            }
        }
        return UIA_E_ELEMENTNOTAVAILABLE;
    });
}

#endif
