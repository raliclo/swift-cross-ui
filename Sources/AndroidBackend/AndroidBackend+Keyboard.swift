import AndroidGraphics
import AndroidKit
import AndroidView
import DebugFeatures
@_spi(Backends) import SwiftCrossUI
import SwiftJava

// swiftlint:disable force_try

/// The on-screen keyboard, from the window insets of `WindowInsets.Type.ime()`.
///
/// The insets arrive at the decor view through `SwiftCallback`, the one Kotlin
/// class that carries listeners; everything else is Swift through JNI.
///
/// 螢幕鍵盤，來自 `WindowInsets.Type.ime()` 的 window insets。insets 經由 `SwiftCallback`(唯一承載 listener 的 Kotlin 類別)送達
/// decor view;其餘皆為 Swift 經由 JNI。
extension AndroidBackend: BackendFeatures.KeyboardAvoidance {
    /// `WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE`: without it the system
    /// may move the whole window as well (`ADJUST_PAN`).
    /// 沒有它的話，系統可能也會移動整個視窗(`ADJUST_PAN`)。
    private static let softInputAdjustResize: Int32 = 0x10

    public func keyboardSafeArea(ofWindow window: Window) -> KeyboardSafeArea {
        let covered = keyboardOverlap(ofWindow: window)
        guard covered > 0 else { return .none }
        // An actualView test build is laid out at the size the app asked for and
        // scrolls; only the scroll view gets shorter.
        // actualView 測試建置以 app 要求的尺寸排版並以捲動瀏覽，變短的只有 scroll view。
        let isActualSize =
            DebugFeatures.allowsRootScrollControl && window.defaultSize != nil
                && (window.scrollHost?.getModeIndex() ?? 0) == 0
        return KeyboardSafeArea(isVisible: true, overlap: isActualSize ? 0 : covered)
    }

    /// How far the keyboard reaches into the space the content is laid out in.
    /// 鍵盤伸入內容排版空間的高度。
    private func keyboardOverlap(ofWindow window: Window) -> Int {
        let activity = activity(of: window) ?? Self.activity!
        guard let decor = activity.getWindow()?.getDecorView(),
            let insets = decor.getRootWindowInsets()
        else { return 0 }
        let types = try! JavaClass<WindowInsetsType>(environment: Self.env)
        guard insets.isVisible(types.ime()) else { return 0 }
        // The content ends where the navigation bar begins.
        // 內容止於導覽列的起點。
        let pixels = insets.getInsets(types.ime()).bottom - insets.getInsets(types.systemBars()).bottom
        let density = AndroidBackend.density { activity.getResources().getDisplayMetrics().density }
        return max(Int((Float(pixels) / density).rounded(.up)), 0)
    }

    public func setKeyboardChangeHandler(
        ofWindow window: Window,
        to action: @escaping @MainActor () -> Void
    ) {
        window.keyboardHandler = action
        // A later window has its activity, and so its insets, once it is open.
        // 之後的視窗要在開啟後才有 activity 與其 insets。
        if window.token == nil {
            watchKeyboard(of: window)
        }
    }

    func watchKeyboard(of window: Window) {
        guard let system = (activity(of: window) ?? Self.activity)?.getWindow(),
            let decor = system.getDecorView()
        else { return }
        system.setSoftInputMode(Self.softInputAdjustResize)
        let listener = SwiftCallback(environment: Self.env) { [weak self, weak window] event, _ in
            if event == .applyWindowInsets {
                self?.runInMainThread {
                    guard let self, let window else { return }
                    self.keyboardMayHaveMoved(in: window)
                }
            }
            // `nil`: the view applies the insets as it would without a listener.
            // `nil`:view 以沒有 listener 時的方式套用 insets。
            return nil
        }
        decor.setOnApplyWindowInsetsListener(
            listener.as(AndroidKit.View.OnApplyWindowInsetsListener.self)
        )
    }

    private func keyboardMayHaveMoved(in window: Window) {
        let covered = keyboardOverlap(ofWindow: window)
        guard covered != window.keyboardOverlap else { return }
        window.keyboardOverlap = covered
        if let host = window.scrollHost?.as(AndroidKit.View.self) {
            let density = AndroidBackend.density { host.getResources().getDisplayMetrics().density }
            host.setPadding(0, 0, 0, Int32((Float(covered) * density).rounded()))
        }
        window.keyboardHandler?()
        // Again after the pass that gives the views their new sizes: what has to
        // scroll is known only then. 在 view 得到新尺寸的那一輪之後再一次：到那時才知道需要捲動多少。
        runInMainThread { [weak window] in
            window?.keyboardHandler?()
        }
    }

    public func revealFocusedTextInput(inWindow window: Window) -> Int? {
        guard let input = focusedTextInput(in: window),
            input.hooksObject(as: TextInputHooks.self)?.ignoresKeyboard != true
        else { return nil }
        // Every scroll view around it answers this, the root ones included.
        // 周圍的每一層 scroll view 都會回應它，包括根部的。
        let density = AndroidBackend.density { input.getResources().getDisplayMetrics().density }
        let margin = Int32((8 * density).rounded())
        _ = input.requestRectangleOnScreen(
            AndroidGraphics.Rect(
                0, -margin, input.getWidth(), input.getHeight() + margin, environment: Self.env
            ),
            true
        )
        return nil
    }

    public func focusedTextInputState(inWindow window: Window) -> NativeTextInputState? {
        guard let input = focusedTextInput(in: window), let view = input.as(Widget.self),
            let origin = originInWindow(ofWidget: view), let content = window.content
        else { return nil }
        let density = AndroidBackend.density { input.getResources().getDisplayMetrics().density }
        // The content without its scrolling: where the root scroll host starts,
        // plus the inset of its child.
        // 不含捲動的內容位置：根 scroll host 的起點加上其子元件的內縮。
        let host = window.scrollHost?.as(Widget.self).flatMap { originInWindow(ofWidget: $0) } ?? .zero
        let inset = content.as(CustomContainer.self)?.getChildAt(0)?.getLayoutParams()?
            .as(CustomContainer.LayoutParams.self)?.getY() ?? 0
        let top = origin.y - host.y - Int((Float(inset) / density).rounded())
        return NativeTextInputState(
            top: top,
            bottom: top + Int((Float(input.getHeight()) / density).rounded()),
            visibleHeight: size(ofWindow: window).y - keyboardOverlap(ofWindow: window),
            keyboardType: Self.name(ofInputType: input.getInputType()),
            submitLabel: Self.name(ofImeAction: input.getImeOptions() & 0xFF)
        )
    }

    private func focusedTextInput(in window: Window) -> SwiftEditText? {
        let activity = activity(of: window) ?? Self.activity
        return activity?.getWindow()?.getCurrentFocus()?.as(SwiftEditText.self)
    }

    private static func name(ofInputType type: Int32) -> String {
        let classes: [Int32: String] = [1: "text", 2: "number", 3: "phone"]
        // InputType.TYPE_MASK_CLASS and, for text, TYPE_MASK_VARIATION.
        if type & 0xF == 1 {
            let variations: [Int32: String] = [
                0x10: "textUri", 0x20: "textEmailAddress", 0x60: "textPersonName",
                0x80: "textPassword", 0x90: "textVisiblePassword",
            ]
            return variations[type & 0xFF0] ?? "text"
        }
        return classes[type & 0xF] ?? "\(type)"
    }

    private static func name(ofImeAction action: Int32) -> String {
        let names = [
            "actionUnspecified", "actionNone", "actionGo", "actionSearch", "actionSend",
            "actionNext", "actionDone", "actionPrevious",
        ]
        return names.indices.contains(Int(action)) ? names[Int(action)] : "\(action)"
    }

    /// The `inputType` for `keyboardType`; `nil` leaves it to the content type.
    /// `keyboardType` 的 `inputType`;`nil` 表示由內容型別決定。
    static func inputType(for type: KeyboardType?, isMultiline: Bool) -> Int32? {
        guard let type else { return nil }
        let names = try! JavaClass<InputType>()
        var value: Int32
        switch type {
            case .default, .twitter, .webSearch:
                value = names.TYPE_CLASS_TEXT
            case .asciiCapable:
                // The variation that asks a keyboard for Latin letters.
                // 要求鍵盤提供拉丁字母的變體。
                value = names.TYPE_CLASS_TEXT | names.TYPE_TEXT_VARIATION_NORMAL
            case .URL:
                value = names.TYPE_CLASS_TEXT | names.TYPE_TEXT_VARIATION_URI
            case .emailAddress:
                value = names.TYPE_CLASS_TEXT | names.TYPE_TEXT_VARIATION_EMAIL_ADDRESS
            case .namePhonePad:
                value = names.TYPE_CLASS_TEXT | names.TYPE_TEXT_VARIATION_PERSON_NAME
            case .phonePad:
                return names.TYPE_CLASS_PHONE
            case .numberPad, .asciiCapableNumberPad:
                return names.TYPE_CLASS_NUMBER
            case .decimalPad:
                return names.TYPE_CLASS_NUMBER | names.TYPE_NUMBER_FLAG_DECIMAL
            case .numbersAndPunctuation:
                return names.TYPE_CLASS_NUMBER | names.TYPE_NUMBER_FLAG_DECIMAL
                    | names.TYPE_NUMBER_FLAG_SIGNED
        }
        if isMultiline {
            value |= names.TYPE_TEXT_FLAG_MULTI_LINE
        }
        return value
    }

    /// `EditorInfo.IME_FLAG_FORCE_ASCII`, for the ASCII-only keyboard.
    /// 用於只有 ASCII 的鍵盤。
    nonisolated static let imeFlagForceASCII = Int32(bitPattern: 0x8000_0000)
}

extension SubmitLabel {
    /// The IME action, and the text for the key where no action has that name.
    /// IME 動作；沒有同名動作時，另附按鍵上的文字。
    var imeAction: (action: Int32, text: String?) {
        switch kind {
            case .go: (2, nil)
            case .search: (3, nil)
            case .send: (4, nil)
            case .next: (5, nil)
            case .done: (6, nil)
            case .join, .route, .continue, .return: (2, title)
        }
    }
}
// swiftlint:enable force_try
