// UI Automation for the two Windows backends, behind a C interface; empty off Windows. Three parts:
//
// - scui_pattern_*: what a control can do (invoke, toggle, be selected, hold a value) as the WinRT provider objects a
//   Microsoft.UI.Xaml AutomationPeer returns. swift-winui projects none of those interfaces.
// - scui_uia_*: a whole provider tree over a window, for a GTK built without AccessKit (the gvsbuild one is), whose
//   windows are empty to a screen reader. The tree itself is GtkBackend's, asked for through callbacks.
// - scui_uia_read: a UI Automation CLIENT that reads a window as a screen reader does. For tests (P161).
//
// 兩個 Windows backend 的 UI Automation,以 C 介面包裝；非 Windows 平台為空。分三部分：`scui_pattern_*` 是控制項的能力(叫用、切換、被選取、
// 帶有值),即 Microsoft.UI.Xaml AutomationPeer 所回傳的 WinRT provider 物件;swift-winui 沒有投影任何一個這類介面。`scui_uia_*` 是蓋在一個視窗上的整棵
// provider 樹，供建置時沒有 AccessKit 的 GTK(gvsbuild 版即是)使用，否則其視窗對螢幕閱讀器是空的；樹本身屬於 GtkBackend,經由 callback 詢問。
// `scui_uia_read` 是 UI Automation 的**用戶端**，如同螢幕閱讀器般讀取視窗，供測試使用(P161)。

#ifndef SCUI_C_WINDOWS_ACCESSIBILITY_H
#define SCUI_C_WINDOWS_ACCESSIBILITY_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// What a node can be told to do. 可以要求一個節點做的事。
enum {
    SCUI_AX_PRESS = 0,
    SCUI_AX_INCREMENT = 1,
    SCUI_AX_DECREMENT = 2,
    SCUI_AX_SELECT = 3,
    SCUI_AX_FOCUS = 4,
};

// `state` answers 1 for on or selected; `value` returns a malloc'ed UTF-8 string or NULL. `release` ends the use of
// `context`. The object is an IInspectable with one reference, for the caller.
// `state` 在開啟或選取時回答 1;`value` 回傳以 malloc 配置的 UTF-8 字串或 NULL。`release` 結束對 `context` 的使用。回傳的物件是帶有一個參考的 IInspectable,歸呼叫者所有。
void *scui_pattern_provider_create(
    void *context,
    void (*perform)(void *context, int32_t what),
    int32_t (*state)(void *context),
    char *(*value)(void *context),
    void (*release)(void *context));

// FrameworkElementAutomationPeer::CreateInstanceWithOwner, for a Swift subclass: `owner` an IFrameworkElement, `base` the
// outer IInspectable; `inner` and `value` (an IUnknown) come back with one reference each. An HRESULT.
// 供 Swift 子類別使用的 FrameworkElementAutomationPeer::CreateInstanceWithOwner:`owner` 為 IFrameworkElement,`base` 為外層 IInspectable;`inner` 與
// `value`(IUnknown)各帶一個參考回傳。回傳 HRESULT。
int32_t scui_element_peer_create(void *owner, void *base, void **inner, void **value);

// Whether two COM pointers are one object: 1 or 0. 兩個 COM 指標是否為同一個物件：1 或 0。
int32_t scui_same_object(void *one, void *other);

// One node of a GTK window's tree. Strings are malloc'ed UTF-8 or NULL and are freed by the caller of `describe`; the
// frame is in physical pixels from the client area's top left. toggle and selected: -1 not applicable, else 0 or 1.
// GTK 視窗樹上的一個節點。字串為 malloc 配置的 UTF-8 或 NULL,由 `describe` 的呼叫者釋放；frame 為從 client 區左上角起算的實體像素。toggle 與
// selected:-1 為不適用，否則為 0 或 1。
typedef struct {
    int32_t control_type;
    char *name;
    char *value;
    char *help;
    char *automation_id;
    int32_t heading_level;
    int32_t toggle;
    int32_t selected;
    int32_t is_dialog;
    int32_t is_enabled;
    int32_t is_live;
    int32_t can_press;
    int32_t has_focus;
    int32_t can_focus;
    double x, y, width, height;
} scui_uia_node;

typedef struct {
    // The children of `node`, 0 being the window; a malloc'ed array of `*count`. `node` 的子節點，0 為視窗；回傳以 malloc 配置、長度為 `*count` 的陣列。
    uint64_t *(*children)(void *window, uint64_t node, int32_t *count);
    // 0 when the node is gone. 節點已不存在時為 0。
    int32_t (*describe)(void *window, uint64_t node, scui_uia_node *into);
    int32_t (*perform)(void *window, uint64_t node, int32_t what);
    // The nodes from the window down to the one with the focus, as `children` returns them. 從視窗往下到持有焦點的節點，回傳方式同 `children`。
    uint64_t *(*focus)(void *window, int32_t *count);
} scui_uia_source;

// Answers WM_GETOBJECT for `hwnd` from `source`, called on the window's thread with `window`. An HRESULT.
// 以 `source` 回答 `hwnd` 的 WM_GETOBJECT,在視窗的執行緒上以 `window` 呼叫。回傳 HRESULT。
int32_t scui_uia_provide(void *hwnd, void *window, scui_uia_source source);

// The focus is at another node, which `focus` answers. 焦點移到另一個節點，由 `focus` 回答。
void scui_uia_focus_changed(void *hwnd);

// The text of a node with updatesFrequently changed. 帶有 updatesFrequently 的節點的文字改變了。
void scui_uia_live_changed(void *hwnd, uint64_t node);

// Walks the window's control view and hands over a line per element, its fields separated by U+001F:
// depth, control type, name, value, item status, help, heading level, dialog, selected, toggle, live, invoke, frame,
// enabled, focused.
// Call it on a thread that is not the window's, which has to answer meanwhile. An HRESULT.
// 走訪視窗的 control view,每個元素交出一行，欄位以 U+001F 分隔：深度、控制項類型、名稱、值、item status、說明、標題層級、對話框、選取、切換、live、可叫用、
// frame、啟用、焦點。必須在視窗執行緒以外的執行緒上呼叫，因為視窗執行緒在此期間要回答。回傳 HRESULT。
int32_t scui_uia_read(void *hwnd, void (*line)(void *context, const char *text), void *context);

// Invokes the first element called `name` through its Invoke pattern, or selects it: in the elements called `inside`, or in the window when there is none. An HRESULT.
// 透過 Invoke pattern 叫用第一個名稱為 `name` 的元素，或選取它：在名稱為 `inside` 的元素之內尋找，沒有這種元素時在整個視窗內尋找。回傳 HRESULT。
int32_t scui_uia_invoke(void *hwnd, const char *name, const char *inside);

#ifdef __cplusplus
}
#endif

#endif
