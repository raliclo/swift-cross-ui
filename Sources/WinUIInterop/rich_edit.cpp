// The text editor of WinUIBackend's attributed TextEditor: a RichEditBox.
//
// swift-winui does not project RichEditBox or Microsoft.UI.Text, so their interfaces are declared by hand here, as
// graphics_effect.cpp does; the slots are in the order of the Windows App SDK 2.6 headers, and one this file does not
// call is only named. The box is made with a Swift object around it (`outer`), so the backend's class is a Control like
// any other and can override what a Control can.
//
// WinUIBackend 帶屬性 TextEditor 的文字編輯器:RichEditBox。swift-winui 沒有投影 RichEditBox 與 Microsoft.UI.Text,所以與
// graphics_effect.cpp 一樣在此手寫宣告介面;各 slot 依 Windows App SDK 2.6 標頭的順序，本檔不呼叫的只列出名稱。建立時外層包著一個 Swift 物件
// (`outer`),因此 backend 的類別與其他 Control 一樣，可以覆寫 Control 能覆寫的東西。

#ifdef _WIN32

#include "WinUIInterop.h"
#include <new>
#include <stdlib.h>
#include <string.h>

// From roapi.h and winstring.h, whose directory is not on the include path; an HSTRING is a pointer.
// 取自 roapi.h 與 winstring.h,其目錄不在 include 路徑上;HSTRING 是一個指標。
extern "C" {
HRESULT __stdcall RoGetActivationFactory(void *classId, REFIID iid, void **factory);
HRESULT __stdcall WindowsCreateString(const wchar_t *source, UINT32 length, void **string);
HRESULT __stdcall WindowsDeleteString(void *string);
const wchar_t *__stdcall WindowsGetStringRawBuffer(void *string, UINT32 *length);
}

namespace {

const IID kInspectable = {0xAF86E2E0, 0xB12D, 0x4C6A, {0x9C, 0x5A, 0xD7, 0xAA, 0x65, 0x10, 0x1E, 0x90}};
const IID kAgileObject = {0x94EA2B94, 0xE9CC, 0x49E0, {0xC0, 0xFF, 0xEE, 0x64, 0xCA, 0x8F, 0x5B, 0x90}};
const IID kRichEditBoxFactory = {0x7C993C60, 0xF5B6, 0x589F, {0xBB, 0xA8, 0xB6, 0x8B, 0x97, 0x13, 0xE4, 0xAE}};
const IID kRichEditBox = {0x699163DB, 0x723D, 0x5514, {0xA8, 0xC9, 0x2C, 0x64, 0xD9, 0x9E, 0x1E, 0xA6}};
const IID kTextRange = {0x06D4ABCF, 0x0C06, 0x5D12, {0xA7, 0x43, 0x85, 0x53, 0x7E, 0xFD, 0x09, 0xEA}};
const IID kTextConstantsStatics = {0xCD353B3C, 0xAF63, 0x5CFB, {0x91, 0x8C, 0x0F, 0x9C, 0x89, 0x31, 0xA1, 0x61}};
const IID kPasteEventArgs = {0xFC5E567E, 0x3AA9, 0x5C57, {0x88, 0xD4, 0x83, 0x4A, 0xD3, 0xB6, 0x2E, 0x9E}};
const IID kPasteEventHandler = {0xDDF3A6C0, 0x5AB1, 0x5D74, {0x82, 0x89, 0x89, 0x2C, 0x06, 0x14, 0x65, 0x8F}};
const IID kRoutedEventHandler = {0xDAE23D85, 0x69CA, 0x5BDF, {0x80, 0x5B, 0x61, 0x61, 0xA3, 0xA2, 0x15, 0xCC}};
// TypedEventHandler<RichEditBox, ...>: a UUIDv5 of the type's signature. The same calculation gives the TextBox one that
// swift-winui generated. / TypedEventHandler<RichEditBox, …>:型別簽章的 UUIDv5。同一計算會得出 swift-winui 為 TextBox 產生的值。
const IID kCompositionStartedHandler = {0x26EB5376, 0xEDA7, 0x52E4, {0x8B, 0xDF, 0x34, 0x82, 0x3E, 0x0D, 0x77, 0x28}};
const IID kCompositionEndedHandler = {0xBC259913, 0x43F6, 0x5B60, {0x96, 0xED, 0xD5, 0xF4, 0xE4, 0xC2, 0x1B, 0x3D}};

struct Color {
    BYTE a, r, g, b;
};
struct Point {
    float x, y;
};

struct Inspectable : public IUnknown {
    virtual HRESULT STDMETHODCALLTYPE GetIids(ULONG *count, IID **iids) = 0;
    virtual HRESULT STDMETHODCALLTYPE GetRuntimeClassName(void **className) = 0;
    virtual HRESULT STDMETHODCALLTYPE GetTrustLevel(int *trustLevel) = 0;
};

struct RichEditBoxFactory : public Inspectable {
    virtual HRESULT STDMETHODCALLTYPE CreateInstance(void *outer, IUnknown **inner, IUnknown **value) = 0;
};
struct TextConstantsStatics : public Inspectable {
    virtual HRESULT STDMETHODCALLTYPE get_AutoColor(Color *value) = 0;
};
struct PasteEventArgs : public Inspectable {
    virtual HRESULT STDMETHODCALLTYPE get_Handled(BYTE *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Handled(BYTE value) = 0;
};

struct TextCharacterFormat : public Inspectable {
    virtual HRESULT STDMETHODCALLTYPE get_AllCaps_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_AllCaps_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_BackgroundColor(Color *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_BackgroundColor(Color value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Bold_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Bold_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_FontStretch_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_FontStretch_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_FontStyle_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_FontStyle_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_ForegroundColor(Color *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_ForegroundColor(Color value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Hidden_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Hidden_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Italic(int *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Italic(int value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Kerning_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Kerning_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_LanguageTag_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_LanguageTag_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_LinkType_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Name(void **value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Name(void *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Outline_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Outline_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Position_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Position_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_ProtectedText_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_ProtectedText_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Size(float *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Size(float value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_SmallCaps_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_SmallCaps_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Spacing_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Spacing_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Strikethrough(int *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Strikethrough(int value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Subscript_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Subscript_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Superscript_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Superscript_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_TextScript_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_TextScript_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Underline(int *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Underline(int value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Weight(INT32 *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Weight(INT32 value) = 0;
    virtual HRESULT STDMETHODCALLTYPE SetClone_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE GetClone_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE IsEqual_unused() = 0;
};
struct TextRange : public Inspectable {
    virtual HRESULT STDMETHODCALLTYPE get_Character_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Character_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_CharacterFormat(TextCharacterFormat **value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_CharacterFormat_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_FormattedText_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_FormattedText_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_EndPosition(INT32 *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_EndPosition_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Gravity_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Gravity_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Length_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Link_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Link_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_ParagraphFormat_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_ParagraphFormat_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_StartPosition(INT32 *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_StartPosition_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_StoryLength_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Text_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Text_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE CanPaste_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE ChangeCase_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE Collapse_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE Copy() = 0;
    virtual HRESULT STDMETHODCALLTYPE Cut() = 0;
    virtual HRESULT STDMETHODCALLTYPE Delete_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE EndOf_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE Expand_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE FindText_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE GetCharacterUtf32_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE GetClone_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE GetIndex_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE GetPoint_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE GetRect_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE GetText(unsigned options, void **value) = 0;
    virtual HRESULT STDMETHODCALLTYPE GetTextViaStream_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE InRange_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE InsertImage_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE InStory_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE IsEqual_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE Move_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE MoveEnd(int unit, INT32 count, INT32 *result) = 0;
    virtual HRESULT STDMETHODCALLTYPE MoveStart_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE Paste(INT32 format) = 0;
    virtual HRESULT STDMETHODCALLTYPE ScrollIntoView_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE MatchSelection_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE SetIndex_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE SetPoint_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE SetRange(INT32 start, INT32 end) = 0;
    virtual HRESULT STDMETHODCALLTYPE SetText(unsigned options, void *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE SetTextViaStream_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE StartOf_unused() = 0;
};
struct TextDocument : public Inspectable {
    virtual HRESULT STDMETHODCALLTYPE get_CaretType_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_CaretType_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_DefaultTabStop_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_DefaultTabStop_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Selection(IUnknown **value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_UndoLimit_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_UndoLimit(UINT32 value) = 0;
    virtual HRESULT STDMETHODCALLTYPE CanCopy_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE CanPaste_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE CanRedo_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE CanUndo_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE ApplyDisplayUpdates(INT32 *result) = 0;
    virtual HRESULT STDMETHODCALLTYPE BatchDisplayUpdates(INT32 *result) = 0;
    virtual HRESULT STDMETHODCALLTYPE BeginUndoGroup_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE EndUndoGroup_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE GetDefaultCharacterFormat(TextCharacterFormat **result) = 0;
    virtual HRESULT STDMETHODCALLTYPE GetDefaultParagraphFormat_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE GetRange(INT32 start, INT32 end, TextRange **result) = 0;
    virtual HRESULT STDMETHODCALLTYPE GetRangeFromPoint(Point point, unsigned options, TextRange **result) = 0;
    virtual HRESULT STDMETHODCALLTYPE GetText_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE LoadFromStream_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE Redo_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE SaveToStream_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE SetDefaultCharacterFormat_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE SetDefaultParagraphFormat_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE SetText_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE Undo_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_AlignmentIncludesTrailingWhitespace_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_AlignmentIncludesTrailingWhitespace_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IgnoreTrailingCharacterSpacing_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IgnoreTrailingCharacterSpacing_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE ClearUndoRedoHistory_unused() = 0;
};
struct RichEditBox : public Inspectable {
    virtual HRESULT STDMETHODCALLTYPE get_IsReadOnly_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsReadOnly_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_AcceptsReturn_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_AcceptsReturn_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_TextAlignment_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_TextAlignment_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_TextWrapping_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_TextWrapping_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsSpellCheckEnabled_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsSpellCheckEnabled_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsTextPredictionEnabled_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsTextPredictionEnabled_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Document_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_InputScope_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_InputScope(IUnknown *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Header_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Header_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_HeaderTemplate_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_HeaderTemplate_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_PlaceholderText_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_PlaceholderText_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_SelectionHighlightColor_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_SelectionHighlightColor_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_PreventKeyboardDisplayOnProgrammaticFocus_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_PreventKeyboardDisplayOnProgrammaticFocus_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsColorFontEnabled_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsColorFontEnabled_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_SelectionHighlightColorWhenNotFocused_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_SelectionHighlightColorWhenNotFocused_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_MaxLength_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_MaxLength_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_HorizontalTextAlignment_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_HorizontalTextAlignment_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_CharacterCasing_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_CharacterCasing_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_DisabledFormattingAccelerators_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_DisabledFormattingAccelerators(unsigned value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_TextDocument(TextDocument **value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_SelectionFlyout_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_SelectionFlyout_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_ProofingMenuFlyout_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Description_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Description_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE add_TextChanged(IUnknown *handler, INT64 *token) = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_TextChanged_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE add_SelectionChanged(IUnknown *handler, INT64 *token) = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_SelectionChanged_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE add_ContextMenuOpening_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_ContextMenuOpening_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE add_Paste(IUnknown *handler, INT64 *token) = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_Paste_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE add_TextCompositionStarted(IUnknown *handler, INT64 *token) = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_TextCompositionStarted_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE add_TextCompositionChanged_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_TextCompositionChanged_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE add_TextCompositionEnded(IUnknown *handler, INT64 *token) = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_TextCompositionEnded_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE add_CopyingToClipboard_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_CopyingToClipboard_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE add_CuttingToClipboard_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_CuttingToClipboard_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE add_SelectionChanging_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_SelectionChanging_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE GetLinguisticAlternativesAsync_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_TextReadingOrder_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_TextReadingOrder_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_ClipboardCopyFormat_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_ClipboardCopyFormat_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE get_DesiredCandidateWindowAlignment_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE put_DesiredCandidateWindowAlignment_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE add_CandidateWindowBoundsChanged_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_CandidateWindowBoundsChanged_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE add_TextChanging_unused() = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_TextChanging_unused() = 0;
};

template <class T> struct Ref {
    T *pointer = nullptr;
    Ref() = default;
    Ref(const Ref &) = delete;
    Ref &operator=(const Ref &) = delete;
    ~Ref() {
        if (pointer) pointer->Release();
    }
    T *operator->() const { return pointer; }
    explicit operator bool() const { return pointer != nullptr; }
};

struct String {
    void *value = nullptr;
    String() = default;
    String(const wchar_t *text, UINT32 length) { WindowsCreateString(text, length, &value); }
    String(const String &) = delete;
    String &operator=(const String &) = delete;
    ~String() { WindowsDeleteString(value); }
};

template <class T> HRESULT factory(const wchar_t *className, const IID &iid, Ref<T> &out) {
    String name(className, static_cast<UINT32>(wcslen(className)));
    return RoGetActivationFactory(name.value, iid, reinterpret_cast<void **>(&out.pointer));
}

// The colour that stands for "none" as a background. / 作為背景時代表「無」的顏色。
Color autoColor() {
    static const Color color = [] {
        Color value = {0, 0, 0, 0};
        Ref<TextConstantsStatics> constants;
        if (SUCCEEDED(factory(L"Microsoft.UI.Text.TextConstants", kTextConstantsStatics, constants))) {
            constants->get_AutoColor(&value);
        }
        return value;
    }();
    return color;
}

unsigned packed(Color color) { return static_cast<unsigned>(color.a) << 24 | color.r << 16 | color.g << 8 | color.b; }
Color unpacked(unsigned color) {
    return {static_cast<BYTE>(color >> 24), static_cast<BYTE>(color >> 16), static_cast<BYTE>(color >> 8),
            static_cast<BYTE>(color)};
}

struct Handlers {
    volatile LONG references = 1;
    scui_rich_edit_event changed;
    void (*release)(void *context);
    void *context;
};

// Any of the box's event delegates: each is an IUnknown with Invoke(sender, args).
// box 的任一事件 delegate:都是帶 Invoke(sender, args) 的 IUnknown。
class Delegate final : public IUnknown {
  public:
    Delegate(const IID &iid, int event, Handlers *handlers) : iid_(iid), event_(event), handlers_(handlers) {
        InterlockedIncrement(&handlers_->references);
    }

    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID iid, void **out) override {
        if (!out) return E_POINTER;
        *out = nullptr;
        if (!IsEqualIID(iid, __uuidof(IUnknown)) && !IsEqualIID(iid, kAgileObject) && !IsEqualIID(iid, iid_)) {
            return E_NOINTERFACE;
        }
        *out = this;
        AddRef();
        return S_OK;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return InterlockedIncrement(&references_); }
    ULONG STDMETHODCALLTYPE Release() override {
        LONG left = InterlockedDecrement(&references_);
        if (left == 0) {
            drop(handlers_);
            delete this;
        }
        return left;
    }
    virtual HRESULT STDMETHODCALLTYPE Invoke(IUnknown *, IUnknown *args) {
        if (event_ == SCUI_RICH_EDIT_PASTE) {
            // Pasted as plain text; the look is the text's around it. / 以純文字貼上;外觀取自周圍文字。
            Ref<PasteEventArgs> paste;
            if (!args || FAILED(args->QueryInterface(kPasteEventArgs, reinterpret_cast<void **>(&paste.pointer)))) {
                return S_OK;
            }
            paste->put_Handled(1);
        }
        handlers_->changed(handlers_->context, event_);
        return S_OK;
    }

    static void drop(Handlers *handlers) {
        if (InterlockedDecrement(&handlers->references) == 0) {
            handlers->release(handlers->context);
            delete handlers;
        }
    }

  private:
    volatile LONG references_ = 1;
    IID iid_;
    int event_;
    Handlers *handlers_;
};

HRESULT document(void *box, Ref<TextDocument> &out) {
    HRESULT result = static_cast<RichEditBox *>(box)->get_TextDocument(&out.pointer);
    return SUCCEEDED(result) && !out ? E_POINTER : result;
}

HRESULT selection(void *box, Ref<TextRange> &out) {
    Ref<TextDocument> text;
    HRESULT result = document(box, text);
    if (FAILED(result)) return result;
    Ref<IUnknown> selected;
    result = text->get_Selection(&selected.pointer);
    if (FAILED(result)) return result;
    if (!selected) return E_POINTER;
    return selected->QueryInterface(kTextRange, reinterpret_cast<void **>(&out.pointer));
}

HRESULT range(void *box, INT32 start, INT32 end, Ref<TextRange> &out) {
    Ref<TextDocument> text;
    HRESULT result = document(box, text);
    return FAILED(result) ? result : text->GetRange(start, end, &out.pointer);
}

// RichEdit counts sizes in points, 3 for every 4 pixels of XAML. / RichEdit 以點計大小，XAML 的 4 像素為 3 點。
constexpr float kPointsPerPixel = 0.75f;

bool isMonospaced(void *name) {
    UINT32 length = 0;
    const wchar_t *text = WindowsGetStringRawBuffer(name, &length);
    return length > 0 && (wcscmp(text, L"Consolas") == 0 || wcsstr(text, L"Mono") != nullptr);
}

HRESULT write(void *box, TextCharacterFormat *format, const scui_rich_text_style *style) {
    Ref<TextDocument> text;
    HRESULT result = document(box, text);
    if (FAILED(result)) return result;
    if (style->monospaced) {
        String name(L"Consolas", 8);
        format->put_Name(name.value);
    } else {
        Ref<TextCharacterFormat> standard;
        String name;
        if (SUCCEEDED(text->GetDefaultCharacterFormat(&standard.pointer)) && standard) standard->get_Name(&name.value);
        if (!name.value || isMonospaced(name.value)) {
            String fallback(L"Segoe UI Variable", 17);
            format->put_Name(fallback.value);
        } else {
            format->put_Name(name.value);
        }
    }
    result = format->put_Size(style->size * kPointsPerPixel);
    if (FAILED(result)) return result;
    format->put_Weight(style->weight);
    format->put_Italic(style->italic ? 1 : 0);
    format->put_Underline(style->underline);
    format->put_Strikethrough(style->strikethrough ? 1 : 0);
    format->put_ForegroundColor(unpacked(style->foreground));
    return format->put_BackgroundColor(style->has_background ? unpacked(style->background) : autoColor());
}

} // namespace

extern "C" int scui_rich_edit_create(void *outer, void **inner, void **box) {
    *inner = nullptr;
    *box = nullptr;
    Ref<RichEditBoxFactory> boxes;
    HRESULT result = factory(L"Microsoft.UI.Xaml.Controls.RichEditBox", kRichEditBoxFactory, boxes);
    if (FAILED(result)) return result;
    IUnknown *made = nullptr;
    Ref<IUnknown> value;
    result = boxes->CreateInstance(outer, &made, &value.pointer);
    if (FAILED(result)) return result;
    *inner = made;
    // Not counted: a counted one would keep `outer`, which owns `inner`, alive for good.
    // 不計數：計數會讓擁有 `inner` 的 `outer` 永遠存活。
    IUnknown *typed = nullptr;
    result = made->QueryInterface(kRichEditBox, reinterpret_cast<void **>(&typed));
    if (FAILED(result)) return result;
    typed->Release();
    *box = typed;
    return S_OK;
}

extern "C" int scui_rich_edit_prepare(void *box, scui_rich_edit_event event, void (*release)(void *), void *context) {
    RichEditBox *self = static_cast<RichEditBox *>(box);
    self->put_DisabledFormattingAccelerators(0xFFFFFFFF);
    Ref<TextDocument> text;
    HRESULT result = document(box, text);
    // Its history takes a change of look as a step, and there is no way to leave one out.
    // 它的歷史會把外觀變更當成一步，而且無法排除。
    if (SUCCEEDED(result)) result = text->put_UndoLimit(0);

    Handlers *handlers = new Handlers{1, event, release, context};
    INT64 token = 0;
    auto add = [&](const IID &iid, int kind, auto method) {
        Delegate *handler = new Delegate(iid, kind, handlers);
        HRESULT added = (self->*method)(handler, &token);
        handler->Release();
        if (FAILED(added)) result = added;
    };
    add(kRoutedEventHandler, SCUI_RICH_EDIT_TEXT, &RichEditBox::add_TextChanged);
    add(kRoutedEventHandler, SCUI_RICH_EDIT_SELECTION, &RichEditBox::add_SelectionChanged);
    add(kPasteEventHandler, SCUI_RICH_EDIT_PASTE, &RichEditBox::add_Paste);
    add(kCompositionStartedHandler, SCUI_RICH_EDIT_COMPOSITION_STARTED, &RichEditBox::add_TextCompositionStarted);
    add(kCompositionEndedHandler, SCUI_RICH_EDIT_COMPOSITION_ENDED, &RichEditBox::add_TextCompositionEnded);
    Delegate::drop(handlers);
    return result;
}

extern "C" int scui_rich_edit_get_text(void *box, wchar_t **text, int *length) {
    *text = nullptr;
    *length = 0;
    Ref<TextRange> all;
    HRESULT result = range(box, 0, 0x3FFFFFFF, all);
    if (FAILED(result)) return result;
    String value;
    result = all->GetText(0, &value.value);
    if (FAILED(result)) return result;
    UINT32 count = 0;
    const wchar_t *characters = WindowsGetStringRawBuffer(value.value, &count);
    // The last paragraph has an end mark too, which is not text. / 最後一段也有結尾標記，那不是文字。
    if (count > 0 && characters[count - 1] == L'\r') count -= 1;
    *text = static_cast<wchar_t *>(malloc((count + 1) * sizeof(wchar_t)));
    if (!*text) return E_OUTOFMEMORY;
    for (UINT32 index = 0; index < count; index++) {
        wchar_t character = characters[index];
        (*text)[index] = character == L'\r' || character == L'\v' ? L'\n' : character;
    }
    (*text)[count] = 0;
    *length = static_cast<int>(count);
    return S_OK;
}

extern "C" int scui_rich_edit_replace(void *box, int start, int end, const wchar_t *text, int length) {
    wchar_t *lines = static_cast<wchar_t *>(malloc((length + 1) * sizeof(wchar_t)));
    if (!lines) return E_OUTOFMEMORY;
    for (int index = 0; index < length; index++) lines[index] = text[index] == L'\n' ? L'\r' : text[index];
    String value(lines, static_cast<UINT32>(length));
    free(lines);
    Ref<TextRange> place;
    HRESULT result = range(box, start, end, place);
    return FAILED(result) ? result : place->SetText(0, value.value);
}

extern "C" int scui_rich_edit_set_style(void *box, int start, int end, const scui_rich_text_style *style) {
    Ref<TextRange> place;
    HRESULT result = range(box, start, end, place);
    if (FAILED(result)) return result;
    Ref<TextCharacterFormat> format;
    result = place->get_CharacterFormat(&format.pointer);
    return FAILED(result) ? result : write(box, format.pointer, style);
}

extern "C" int scui_rich_edit_set_typing_style(void *box, const scui_rich_text_style *style) {
    Ref<TextRange> selected;
    HRESULT result = selection(box, selected);
    if (FAILED(result)) return result;
    INT32 start = 0, end = 0;
    selected->get_StartPosition(&start);
    selected->get_EndPosition(&end);
    // With text selected this would change that text. / 有選取文字時，這會改到那段文字。
    if (start != end) return S_OK;
    Ref<TextCharacterFormat> format;
    result = selected->get_CharacterFormat(&format.pointer);
    return FAILED(result) ? result : write(box, format.pointer, style);
}

extern "C" int scui_rich_edit_each_style(void *box, int length, scui_rich_edit_run run, void *context) {
    for (INT32 start = 0; start < length;) {
        Ref<TextRange> place;
        // From an empty range: the end of a range that already ends with a run would move over the next one.
        // 從空的範圍開始：若範圍的結尾已是一段的結尾，移動它會越過下一段。
        HRESULT result = range(box, start, start, place);
        if (FAILED(result)) return result;
        INT32 moved = 0;
        INT32 end = 0;
        place->MoveEnd(9, 1, &moved); // CharacterFormat
        place->get_EndPosition(&end);
        if (end <= start) end = start + 1;
        if (end > length) end = length;
        place->SetRange(start, end);
        Ref<TextCharacterFormat> format;
        result = place->get_CharacterFormat(&format.pointer);
        if (FAILED(result)) return result;
        scui_rich_text_style style = {};
        String name;
        Color color = {0, 0, 0, 0};
        format->get_Name(&name.value);
        style.monospaced = isMonospaced(name.value);
        format->get_Size(&style.size);
        style.size /= kPointsPerPixel;
        format->get_Weight(&style.weight);
        format->get_Italic(&style.italic);
        format->get_Underline(&style.underline);
        format->get_Strikethrough(&style.strikethrough);
        format->get_ForegroundColor(&color);
        style.foreground = packed(color);
        format->get_BackgroundColor(&color);
        style.background = packed(color);
        style.has_background = color.a != 0 && style.background != packed(autoColor());
        run(context, start, end, &style);
        start = end;
    }
    return S_OK;
}

extern "C" int scui_rich_edit_get_selection(void *box, int *start, int *end) {
    Ref<TextRange> selected;
    HRESULT result = selection(box, selected);
    if (FAILED(result)) return result;
    INT32 from = 0, to = 0;
    selected->get_StartPosition(&from);
    selected->get_EndPosition(&to);
    *start = from;
    *end = to;
    return S_OK;
}

extern "C" int scui_rich_edit_set_selection(void *box, int start, int end) {
    Ref<TextRange> selected;
    HRESULT result = selection(box, selected);
    return FAILED(result) ? result : selected->SetRange(start, end);
}

extern "C" int scui_rich_edit_index_at(void *box, float x, float y) {
    Ref<TextDocument> text;
    if (FAILED(document(box, text))) return -1;
    Ref<TextRange> place;
    // Client coordinates, a point outside allowed. / client 座標，允許外部的點。
    if (FAILED(text->GetRangeFromPoint({x, y}, 0x100 | 0x200, &place.pointer)) || !place) return -1;
    INT32 start = 0;
    return FAILED(place->get_StartPosition(&start)) ? -1 : start;
}

extern "C" int scui_rich_edit_clipboard(void *box, int command) {
    Ref<TextRange> selected;
    HRESULT result = selection(box, selected);
    if (FAILED(result)) return result;
    switch (command) {
        case SCUI_RICH_EDIT_CUT: return selected->Cut();
        case SCUI_RICH_EDIT_COPY: return selected->Copy();
        default: return selected->Paste(13); // CF_UNICODETEXT
    }
}

extern "C" int scui_rich_edit_begin_updates(void *box) {
    Ref<TextDocument> text;
    INT32 count = 0;
    HRESULT result = document(box, text);
    return FAILED(result) ? result : text->BatchDisplayUpdates(&count);
}

extern "C" int scui_rich_edit_end_updates(void *box) {
    Ref<TextDocument> text;
    INT32 count = 0;
    HRESULT result = document(box, text);
    return FAILED(result) ? result : text->ApplyDisplayUpdates(&count);
}

extern "C" int scui_rich_edit_set_input_scope(void *box, void *scope) {
    return static_cast<RichEditBox *>(box)->put_InputScope(static_cast<IUnknown *>(scope));
}

#endif // _WIN32
