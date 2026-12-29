@_spi(Backends) import SwiftCrossUI
import UIKit

/// The on-screen keyboard, from `UIResponder.keyboardWillChangeFrameNotification`.
/// 螢幕鍵盤，來自 `UIResponder.keyboardWillChangeFrameNotification`。
extension UIKitBackend: BackendFeatures.KeyboardAvoidance {
    public func keyboardSafeArea(ofWindow window: Window) -> KeyboardSafeArea {
        guard let root = window.rootViewController as? RootViewController else { return .none }
        return root.keyboardSafeArea
    }

    public func setKeyboardChangeHandler(
        ofWindow window: Window,
        to action: @escaping @MainActor () -> Void
    ) {
        (window.rootViewController as? RootViewController)?.watchKeyboard(action)
    }

    public func revealFocusedTextInput(inWindow window: Window) -> Int? {
        guard let input = Self.focusedTextInput(in: window), !Self.ignoresKeyboard(input) else {
            return nil
        }
        window.layoutIfNeeded()
        Self.scrollToShow(input)
        // The root scroll view moves the whole content; see `RootScrollHost`.
        // 根 scroll view 會移動整個內容；見 `RootScrollHost`。
        return nil
    }

    public func focusedTextInputState(inWindow window: Window) -> NativeTextInputState? {
        guard let input = Self.focusedTextInput(in: window),
            let root = window.rootViewController as? RootViewController
        else { return nil }
        window.layoutIfNeeded()
        let content = root.view.safeAreaLayoutGuide.layoutFrame
        let frame = input.convert(input.bounds, to: root.view)
        let keyboard = (input as? UITextField)?.keyboardType ?? (input as? UITextView)?.keyboardType
        let returnKey = (input as? UITextField)?.returnKeyType ?? (input as? UITextView)?.returnKeyType
        return NativeTextInputState(
            top: Int((frame.minY - content.minY).rounded()),
            bottom: Int((frame.maxY - content.minY).rounded()),
            visibleHeight: Int((content.height - root.keyboardInset).rounded()),
            keyboardType: keyboard.map { Self.name(of: $0) } ?? "",
            submitLabel: returnKey.map { Self.name(of: $0) } ?? ""
        )
    }

    /// The text field or text view being edited. 正在編輯的文字欄位或文字視圖。
    static func focusedTextInput(in view: UIView) -> UIView? {
        if view.isFirstResponder { return view is any UITextInput ? view : nil }
        for subview in view.subviews {
            if let found = focusedTextInput(in: subview) { return found }
        }
        return nil
    }

    static func ignoresKeyboard(_ input: UIView) -> Bool {
        (input.superview as? any KeyboardAvoidingWidget)?.ignoresKeyboard ?? false
    }

    /// Scrolls every scroll view around `input` so that it shows; for a text view,
    /// the line with the insertion point. A field wider than the scroll view keeps its place sideways, unless the
    /// insertion point is out of view: showing the whole of it moved everything else off the screen (P70).
    /// 捲動 `input` 周圍的每一層 scroll view 使其可見；對文字視圖則是插入點所在的那一行。比 scroll view 寬的欄位在水平方向維持原位,除非插入點不在畫面內:要顯示整個欄位會把其他內容都移出螢幕(P70)。
    static func scrollToShow(_ input: UIView) {
        var area = input.bounds
        if let textView = input as? UITextView, let end = textView.selectedTextRange?.end {
            area = textView.caretRect(for: end)
        }
        area = area.insetBy(dx: 0, dy: -8)
        var ancestor = input.superview
        while let current = ancestor {
            if let scrollView = current as? UIScrollView {
                (scrollView as? RootScrollHost)?.isRevealing = true
                var target = input.convert(area, to: scrollView)
                if target.width > scrollView.bounds.width, let field = input as? UITextField,
                    let end = field.selectedTextRange?.end
                {
                    let caret = field.convert(field.caretRect(for: end), to: scrollView)
                    target.origin.x = caret.minX
                    target.size.width = max(caret.width, 1)
                }
                scrollView.scrollRectToVisible(target, animated: false)
            }
            ancestor = current.superview
        }
    }

    /// Applies `keyboardType`, `submitLabel` and `ignoresSafeArea` to a text input.
    /// 將 `keyboardType`、`submitLabel` 與 `ignoresSafeArea` 套用到文字輸入。
    static func updateKeyboardTraits(
        of input: UITextField, in widget: TextFieldWidget, environment: EnvironmentValues
    ) {
        widget.ignoresKeyboard = environment.ignoresKeyboardSafeArea
        let type = environment.keyboardType?.uiKeyboardType ?? input.keyboardType
        let returnKey = environment.submitLabel?.uiReturnKeyType ?? .default
        guard type != input.keyboardType || returnKey != input.returnKeyType else { return }
        input.keyboardType = type
        input.returnKeyType = returnKey
        // An open keyboard keeps its keys until told. 已開啟的鍵盤要收到通知才會換鍵。
        if input.isFirstResponder { input.reloadInputViews() }
    }

    static func updateKeyboardTraits(
        of input: UITextView, in widget: TextEditorWidget, environment: EnvironmentValues
    ) {
        widget.ignoresKeyboard = environment.ignoresKeyboardSafeArea
        let type = environment.keyboardType?.uiKeyboardType ?? input.keyboardType
        let returnKey = environment.submitLabel?.uiReturnKeyType ?? .default
        guard type != input.keyboardType || returnKey != input.returnKeyType else { return }
        input.keyboardType = type
        input.returnKeyType = returnKey
        if input.isFirstResponder { input.reloadInputViews() }
    }

    private static func name(of type: UIKeyboardType) -> String {
        KeyboardType.allCases.first { $0.uiKeyboardType == type }?.rawValue ?? "\(type.rawValue)"
    }

    private static func name(of key: UIReturnKeyType) -> String {
        SubmitLabel.Kind.allCases.first {
            $0 != .return && SubmitLabel(kind: $0).uiReturnKeyType == key
        }?.rawValue ?? "return"
    }
}

/// A text input's widget, which knows whether to stay when the keyboard opens.
/// 文字輸入的 widget,知道鍵盤開啟時是否要留在原位。
@MainActor
protocol KeyboardAvoidingWidget: AnyObject {
    var ignoresKeyboard: Bool { get set }
}

extension RootViewController {
    var keyboardSafeArea: KeyboardSafeArea {
        guard keyboardInset > 0 else { return .none }
        let content = view.safeAreaLayoutGuide.layoutFrame.size
        // An actualView test build is laid out at the size the app asked for and
        // scrolls; only the scroll view gets shorter.
        // actualView 測試建置以 app 要求的尺寸排版並以捲動瀏覽，變短的只有 scroll view。
        guard layoutSize(for: content).height == content.height - contentBottomInset else {
            return KeyboardSafeArea(isVisible: true, overlap: 0)
        }
        // The layout also has the rows above the content in it (setContentTopInset).
        // 排版的高度還包含內容上方的各列(setContentTopInset)。
        // A bottom bar is not in it, and the keyboard covers that first. 底部列不包含在內，而鍵盤會先蓋住它。
        let overlap = max(keyboardInset - contentBottomInset, 0) + contentTopInset
        return KeyboardSafeArea(isVisible: true, overlap: Int(overlap.rounded(.up)))
    }

    func watchKeyboard(_ action: @escaping @MainActor () -> Void) {
        #if os(iOS)
            keyboardHandler = action
            let center = NotificationCenter.default
            center.addObserver(
                self,
                selector: #selector(keyboardFrameWillChange),
                name: UIResponder.keyboardWillChangeFrameNotification,
                object: nil
            )
            center.addObserver(
                self,
                selector: #selector(keyboardWillHide),
                name: UIResponder.keyboardWillHideNotification,
                object: nil
            )
            for name in [
                UITextField.textDidBeginEditingNotification,
                UITextView.textDidBeginEditingNotification,
            ] {
                center.addObserver(
                    self, selector: #selector(textInputDidBeginEditing), name: name, object: nil
                )
            }
        #endif
    }

    #if os(iOS)
        @objc private func keyboardFrameWillChange(_ notification: Notification) {
            guard let window = view.window,
                let end = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue
            else { return }
            let frame = view.convert(end.cgRectValue, from: window.screen.coordinateSpace)
            setKeyboardFrame(frame)
        }

        @objc private func keyboardWillHide(_ notification: Notification) {
            setKeyboardFrame(.null)
        }

        @objc private func textInputDidBeginEditing(_ notification: Notification) {
            guard keyboardInset > 0 || sheetWithKeyboard != nil else { return }
            setKeyboardFrame(keyboardFrame)
        }
    #endif

    /// Takes the frame now and acts on it in the next turn of the run loop.
    ///
    /// UIKit posts these notifications synchronously, also while SwiftCrossUI is
    /// in the middle of an update: moving the focus, or removing the field that
    /// has it, changes the keyboard there and then. Laying out from here started
    /// an update inside that update, and P146 crashed (CI run 51248549772).
    ///
    /// 先記下框架，到下一輪 run loop 才處理。UIKit 會同步發出這些通知，即使 SwiftCrossUI 正在更新途中：移動焦點、或移除擁有焦點的欄位，都會當場
    /// 改變鍵盤。在此直接排版等於在更新之中又開始一次更新,P146 因此當掉(CI run 51248549772)。
    private func setKeyboardFrame(_ frame: CGRect) {
        keyboardFrame = frame
        guard !hasPendingKeyboardChange else { return }
        hasPendingKeyboardChange = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.hasPendingKeyboardChange = false
                self?.keyboardFrameDidChange()
            }
        }
    }

    private func keyboardFrameDidChange() {
        let frame = keyboardFrame
        // A floating or split keyboard on an iPad does not reach the bottom edge
        // and takes no space. iPad 上浮動或分離的鍵盤不觸及下緣，也不佔用空間。
        let isDocked = !frame.isNull && frame.height > 0 && frame.maxY >= view.bounds.maxY - 1
            && frame.minY < view.bounds.maxY
        let input = view.window.flatMap { UIKitBackend.focusedTextInput(in: $0) }

        sheetWithKeyboard?.view.bounds.origin.y = 0
        sheetWithKeyboard = nil
        if isDocked, let input, !input.isDescendant(of: view) {
            // In a sheet, whose own view moves; the window below it stays.
            // 位於 sheet 中：由 sheet 自己的 view 移動，其下方的視窗維持不變。
            revealInSheet(input, keyboardTop: frame.minY)
            applyKeyboardInset(0)
        } else {
            let content = view.safeAreaLayoutGuide.layoutFrame
            applyKeyboardInset(isDocked ? max(content.maxY - frame.minY, 0) : 0)
        }
        keyboardHandler?()
    }

    private func revealInSheet(_ input: UIView, keyboardTop: CGFloat) {
        guard !UIKitBackend.ignoresKeyboard(input) else { return }
        UIKitBackend.scrollToShow(input)
        let hidden = input.convert(input.bounds, to: view).maxY + 8 - keyboardTop
        guard hidden > 0 else { return }
        var controller = presentedViewController
        while let next = controller?.presentedViewController { controller = next }
        guard let controller, input.isDescendant(of: controller.view) else { return }
        controller.view.bounds.origin.y = hidden
        sheetWithKeyboard = controller
    }
}

extension KeyboardType {
    fileprivate var uiKeyboardType: UIKeyboardType {
        switch self {
            case .default: .default
            case .asciiCapable: .asciiCapable
            case .numbersAndPunctuation: .numbersAndPunctuation
            case .URL: .URL
            case .numberPad: .numberPad
            case .phonePad: .phonePad
            case .namePhonePad: .namePhonePad
            case .emailAddress: .emailAddress
            case .decimalPad: .decimalPad
            case .twitter: .twitter
            case .webSearch: .webSearch
            case .asciiCapableNumberPad: .asciiCapableNumberPad
        }
    }
}

extension SubmitLabel {
    fileprivate var uiReturnKeyType: UIReturnKeyType {
        switch kind {
            case .done: .done
            case .go: .go
            case .send: .send
            case .join: .join
            case .route: .route
            case .search: .search
            case .return: .default
            case .next: .next
            case .continue: .continue
        }
    }
}
