import AppKit
import ObjectiveC
@_spi(Backends) import SwiftCrossUI

// macOS has no on-screen keyboard that takes space from a window. Its
// Accessibility Keyboard is a floating panel of another process, which the user
// drags where they like, and AppKit has no notification or frame for it --
// NSWindow, NSScreen, NSTextInputContext and NSWorkspace were read for one -- so
// SwiftUI on macOS has no keyboard safe area either. What is implemented here is
// what the platform does have, and the framework's own avoidance, which
// `SCUI_SIMULATED_KEYBOARD_HEIGHT` drives in tests.
//
// - keyboardType: a password field on macOS limits the input sources to Roman
//   ones, through `NSTextView.allowedInputSourceLocales`. The ASCII keyboard
//   types do the same, so an e-mail or number field does not open in an input
//   method that cannot type it. The others leave the user's source alone.
// - submitLabel: there is no key to print on. It names the field's submit action
//   for VoiceOver, as an accessibility custom action that submits.
//
// No conformance clause: `FullAppBackend` includes `BackendFeatures.KeyboardAvoidance`.
//
// macOS 沒有會佔用視窗空間的螢幕鍵盤。「輔助使用鍵盤」是另一個行程的浮動面板，由使用者拖到任何位置，而 AppKit 沒有關於它的通知或框架
// (查閱過 NSWindow、NSScreen、NSTextInputContext 與 NSWorkspace),所以 macOS 上的 SwiftUI 也沒有鍵盤 safe area。此處實作的是平台確實
// 具備的部分，以及框架自己的避讓，測試時由 `SCUI_SIMULATED_KEYBOARD_HEIGHT` 驅動。
// - keyboardType:macOS 的密碼欄位經由 `NSTextView.allowedInputSourceLocales` 把輸入來源限制為羅馬字。ASCII 類鍵盤做同樣的事，因此電子郵件或
//   數字欄位不會以無法輸入它的輸入法開啟。其他類型不更動使用者的輸入來源。
// - submitLabel:沒有按鍵可以印字。它為 VoiceOver 命名欄位的送出動作，做成會執行送出的輔助使用自訂動作。
// 不寫 conformance:`FullAppBackend` 已包含 `BackendFeatures.KeyboardAvoidance`。
extension AppKitBackend {
    public func keyboardSafeArea(ofWindow window: Window) -> KeyboardSafeArea {
        guard let height = KeyboardSafeArea.simulatedHeight,
            focusedTextInput(in: window) != nil
        else { return .none }
        return KeyboardSafeArea(isVisible: true, overlap: min(height, size(ofWindow: window).y))
    }

    public func setKeyboardChangeHandler(
        ofWindow window: Window,
        to action: @escaping @MainActor () -> Void
    ) {
        guard KeyboardSafeArea.simulatedHeight != nil else { return }
        // Asynchronously, because a text field first makes itself the first
        // responder and then its field editor. 非同步，因為文字欄位會先讓自己、再讓其 field editor 成為 first responder。
        let observation = window.observe(\.firstResponder, options: []) { _, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { action() }
            }
        }
        objc_setAssociatedObject(
            window, &AppKitTextInputTraits.observationKey, observation, .OBJC_ASSOCIATION_RETAIN
        )
    }

    public func revealFocusedTextInput(inWindow window: Window) -> Int? {
        guard let input = focusedTextInput(in: window),
            AppKitTextInputTraits.of(input)?.ignoresKeyboard != true
        else { return nil }
        let margin: CGFloat = 8
        // The layout for the space that is left has to be in place first.
        // 必須先完成剩餘空間的排版。
        window.contentView?.layoutSubtreeIfNeeded()

        // Every scroll view it is in, from the inside out.
        // 它所在的每一層 scroll view,由內而外。
        var inner: NSView = input
        while let scrollView = inner.enclosingScrollView, let document = scrollView.documentView {
            document.scrollToVisible(
                input.convert(input.bounds, to: document).insetBy(dx: 0, dy: -margin)
            )
            inner = scrollView
        }

        return focusedTextInputState(inWindow: window).map { state in
            state.bottom + Int(margin) - state.visibleHeight
        }
    }

    public func focusedTextInputState(inWindow window: Window) -> NativeTextInputState? {
        guard let input = focusedTextInput(in: window),
            let origin = originInWindow(ofWidget: input)
        else { return nil }
        let locales = (window.firstResponder as? NSTextView)?.allowedInputSourceLocales
        return NativeTextInputState(
            top: origin.y,
            bottom: origin.y + Int(input.frame.height.rounded()),
            visibleHeight: size(ofWindow: window).y - keyboardSafeArea(ofWindow: window).overlap,
            keyboardType: locales?.joined(separator: ",") ?? "any input source",
            submitLabel: input.accessibilityCustomActions()?.map(\.name).joined(separator: ",") ?? ""
        )
    }

    /// The text field or text view the user is typing in. 使用者正在輸入的文字欄位或文字視圖。
    private func focusedTextInput(in window: NSWindow) -> NSView? {
        guard let editor = window.firstResponder as? NSText else { return nil }
        if editor.isFieldEditor {
            return editor.delegate as? NSTextField
        }
        return (editor as? NSTextView)?.isEditable == true ? editor : nil
    }

    /// Applies `keyboardType`, `submitLabel` and `ignoresSafeArea` to a text input.
    /// 將 `keyboardType`、`submitLabel` 與 `ignoresSafeArea` 套用到文字輸入。
    func updateKeyboardTraits(
        of input: NSView,
        environment: EnvironmentValues,
        onSubmit: (() -> Void)?
    ) {
        let traits = AppKitTextInputTraits.of(input) ?? AppKitTextInputTraits.attach(to: input)
        traits.ignoresKeyboard = environment.ignoresKeyboardSafeArea
        let romanOnly = environment.keyboardType?.isASCIIOnly ?? false
        if traits.romanOnly != romanOnly {
            traits.romanOnly = romanOnly
            traits.apply(to: input)
        }

        guard let onSubmit else { return }
        traits.onSubmit = onSubmit
        let name = environment.submitLabel?.title
        if traits.submitName != name {
            traits.submitName = name
            input.setAccessibilityCustomActions(
                name.map { name in
                    [
                        NSAccessibilityCustomAction(name: name) { [weak traits] in
                            MainActor.assumeIsolated { traits?.onSubmit?() }
                            return true
                        }
                    ]
                }
            )
        }
    }
}

/// What `keyboardType`, `submitLabel` and `ignoresSafeArea` say about a text input.
/// `keyboardType`、`submitLabel` 與 `ignoresSafeArea` 對某個文字輸入的設定。
@MainActor
final class AppKitTextInputTraits: NSObject {
    fileprivate nonisolated(unsafe) static var key: UInt8 = 0
    fileprivate nonisolated(unsafe) static var observationKey: UInt8 = 0

    var ignoresKeyboard = false
    var romanOnly = false
    var submitName: String?
    var onSubmit: (() -> Void)?

    static func of(_ input: NSView) -> AppKitTextInputTraits? {
        objc_getAssociatedObject(input, &key) as? AppKitTextInputTraits
    }

    static func attach(to input: NSView) -> AppKitTextInputTraits {
        let traits = AppKitTextInputTraits()
        objc_setAssociatedObject(input, &key, traits, .OBJC_ASSOCIATION_RETAIN)
        return traits
    }

    /// Limits the input sources of the text view that types into `input`: itself,
    /// or its field editor, which the window lends to one field after another, so
    /// every field sets it again when it takes the focus.
    ///
    /// 限制輸入到 `input` 的文字視圖的輸入來源：它自己，或其 field editor。後者由視窗輪流借給各個欄位，因此每個欄位取得焦點時都要重新設定。
    func apply(to input: NSView) {
        let editor = (input as? NSTextView) ?? ((input as? NSTextField)?.currentEditor() as? NSTextView)
        editor?.allowedInputSourceLocales = romanOnly ? [NSAllRomanInputSourcesLocaleIdentifier] : nil
    }
}

extension KeyboardType {
    /// Whether the keyboard has ASCII characters only. 該鍵盤是否只有 ASCII 字元。
    fileprivate var isASCIIOnly: Bool {
        switch self {
            case .asciiCapable, .numbersAndPunctuation, .URL, .numberPad, .phonePad,
                .emailAddress, .decimalPad, .asciiCapableNumberPad:
                true
            case .default, .namePhonePad, .twitter, .webSearch:
                false
        }
    }
}
