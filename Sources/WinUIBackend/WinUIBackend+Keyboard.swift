import CWindowsInputPane
import Foundation
@_spi(Backends) import SwiftCrossUI
import UWP
import WinSDK
import WinUI

// The Windows touch keyboard. WinUI's text boxes ask for it themselves when a
// finger touches them, and `InputPane` says where it is.
//
// The key that submits has no label of its own to set: the touch keyboard takes
// it from the input scope, and only `Search` changes it, to a magnifying glass.
// So `.submitLabel(.search)` on a plain field uses that scope, and every label
// describes the field to assistive technology.
//
// Windows 觸控鍵盤。手指觸碰時,WinUI 的文字框會自行要求顯示它,`InputPane` 則說明它在哪裡。「送出」鍵沒有可設定的標籤：觸控鍵盤依 input scope
// 決定，而只有 `Search` 會改變它，變成放大鏡。所以一般欄位的 `.submitLabel(.search)` 使用該 scope,而每一種標籤都用來向輔助科技描述該欄位。
extension WinUIBackend: BackendFeatures.KeyboardAvoidance {
    public func keyboardSafeArea(ofWindow window: Window) -> KeyboardSafeArea {
        guard !window.isClosed else { return .none }
        let height = size(ofWindow: window).y
        if let simulated = KeyboardSafeArea.simulatedHeight {
            guard focusedTextInput(in: window) != nil else { return .none }
            return KeyboardSafeArea(isVisible: true, overlap: min(simulated, height))
        }
        guard let handle = WinUIKeyboardWatch.watches[ObjectIdentifier(window)]?.handle else {
            return .none
        }
        let pixels = Double(scui_input_pane_overlap(handle))
        let overlap = min(Int((pixels / window.scaleFactor).rounded(.up)), height)
        return overlap > 0 ? KeyboardSafeArea(isVisible: true, overlap: overlap) : .none
    }

    public func setKeyboardChangeHandler(
        ofWindow window: Window,
        to action: @escaping @MainActor () -> Void
    ) {
        // Twice: XAML scrolls and lays out after this turn of the message loop.
        // 呼叫兩次:XAML 在這一輪訊息迴圈之後才捲動與排版。
        let watch = WinUIKeyboardWatch { [weak self, weak window] in
            guard let self, let window else { return false }
            return KeyboardSafeArea.simulatedHeight != nil
                || self.keyboardSafeArea(ofWindow: window).isVisible
        } changed: {
            action()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                MainActor.assumeIsolated { action() }
            }
        }
        WinUIKeyboardWatch.watches[ObjectIdentifier(window)] = watch
        window.closed.addHandler { [weak window] _, _ in
            guard let window else { return }
            MainActor.assumeIsolated {
                WinUIKeyboardWatch.watches[ObjectIdentifier(window)] = nil
            }
        }
        guard KeyboardSafeArea.simulatedHeight == nil else { return }
        // Not now: it talks to other processes, and no keyboard opens before a
        // text box has the focus.
        // 現在還不監看：它會與其他行程通訊，而在文字框取得焦點之前不會有鍵盤開啟。
        watch.start = { [weak window, weak watch] in
            guard let window, let watch, !window.isClosed, let handle = window.getHWND() else {
                return
            }
            // The watch is kept for the C side, which calls it for as long as the
            // window lives. 為 C 端保留 watch,在視窗存活期間由它呼叫。
            let result = scui_input_pane_watch(
                UnsafeMutableRawPointer(handle),
                { context in
                    guard let context else { return }
                    let watch = Unmanaged<WinUIKeyboardWatch>.fromOpaque(context)
                        .takeUnretainedValue()
                    DispatchQueue.main.async { watch.changed() }
                },
                Unmanaged.passRetained(watch).toOpaque()
            )
            if result == 0 {
                watch.handle = UnsafeMutableRawPointer(handle)
            } else {
                logger.warning(
                    "InputPane is not available; the touch keyboard will not be avoided",
                    metadata: ["hresult": "\(String(UInt32(bitPattern: result), radix: 16))"]
                )
            }
        }
    }

    public func revealFocusedTextInput(inWindow window: Window) -> Int? {
        guard let input = focusedTextInput(in: window),
            WinUITextInputTraits.of(input)?.ignoresKeyboard != true
        else { return nil }
        let options = BringIntoViewOptions()
        options.animationDesired = false
        try? input.startBringIntoView(options)
        return focusedTextInputState(inWindow: window).map { state in
            state.bottom + 8 - state.visibleHeight
        }
    }

    public func focusedTextInputState(inWindow window: Window) -> NativeTextInputState? {
        guard let input = focusedTextInput(in: window),
            let origin = originInWindow(ofWidget: input),
            let content = window.child,
            let contentOrigin = originInWindow(ofWidget: content)
        else { return nil }
        let top = origin.y - contentOrigin.y
        let scope = (input as? TextBox)?.inputScope ?? (input as? PasswordBox)?.inputScope
        return NativeTextInputState(
            top: top,
            bottom: top + Int(input.actualHeight.rounded()),
            visibleHeight: size(ofWindow: window).y - keyboardSafeArea(ofWindow: window).overlap,
            keyboardType: scope.map { scope in
                scope.names.compactMap { $0.map { Self.name(of: $0.nameValue) } }
                    .joined(separator: ",")
            } ?? "",
            submitLabel: WinUITextInputTraits.of(input)?.submitTitle ?? ""
        )
    }

    /// The text box the user is typing in. 使用者正在輸入的文字框。
    private func focusedTextInput(in window: Window) -> WinUI.Control? {
        guard !window.isClosed, let root = window.child?.xamlRoot,
            let focused = try? FocusManager.getFocusedElement(root)
        else { return nil }
        return (focused as? TextBox) ?? (focused as? PasswordBox)
    }

    /// Applies `keyboardType`, `submitLabel` and `ignoresSafeArea` to a text input.
    /// 將 `keyboardType`、`submitLabel` 與 `ignoresSafeArea` 套用到文字輸入。
    func updateKeyboardTraits(of input: WinUI.Control, environment: EnvironmentValues) {
        let traits = WinUITextInputTraits.of(input) ?? WinUITextInputTraits.attach(to: input)
        traits.ignoresKeyboard = environment.ignoresKeyboardSafeArea
        let title = environment.submitLabel?.title
        if traits.submitTitle != title {
            traits.submitTitle = title
            try? AutomationProperties.setHelpText(input, title.map { "Enter: \($0)" } ?? "")
        }
    }

    /// The input scope for `keyboardType` and `submitLabel`; `nil` leaves it to
    /// the content type. `keyboardType` 與 `submitLabel` 的 input scope;`nil` 表示由內容型別決定。
    static func inputScope(for environment: EnvironmentValues) -> InputScopeNameValue? {
        switch environment.keyboardType {
            case .default?: .default
            case .asciiCapable?: .alphanumericHalfWidth
            case .numbersAndPunctuation?, .decimalPad?: .number
            case .URL?: .url
            case .numberPad?, .asciiCapableNumberPad?: .digits
            case .phonePad?: .telephoneNumber
            case .namePhonePad?: .nameOrPhoneNumber
            case .emailAddress?: .emailSmtpAddress
            case .twitter?: .text
            case .webSearch?: .search
            case nil:
                if environment.submitLabel == .search, case .text = environment.textContentType {
                    .search
                } else {
                    nil
                }
        }
    }

    private static func name(of scope: InputScopeNameValue) -> String {
        switch scope {
            case .default: "default"
            case .emailSmtpAddress: "emailSmtpAddress"
            case .digits: "digits"
            case .number: "number"
            case .search: "search"
            default: "scope \(scope.rawValue)"
        }
    }
}

/// Watches one window for its keyboard and for text boxes taking the focus.
/// 監看某個視窗的鍵盤，以及取得焦點的文字框。
final class WinUIKeyboardWatch: @unchecked Sendable {
    @MainActor static var watches: [ObjectIdentifier: WinUIKeyboardWatch] = [:]
    let changed: @MainActor () -> Void
    /// Starts watching the touch keyboard; run once, at the first focus.
    /// 開始監看觸控鍵盤；只在第一次取得焦點時執行一次。
    @MainActor var start: (@MainActor () -> Void)?
    /// The window, once it is watched. 視窗開始受監看之後的 handle。
    @MainActor var handle: UnsafeMutableRawPointer?
    /// Whether a move of the focus matters: only while a keyboard is open.
    /// 焦點移動是否需要處理：只在鍵盤開啟時。
    let followsFocus: @MainActor () -> Bool

    init(
        followsFocus: @escaping @MainActor () -> Bool,
        changed: @escaping @MainActor () -> Void
    ) {
        self.followsFocus = followsFocus
        self.changed = changed
    }

    @MainActor
    static func focusMoved() {
        for watch in watches.values {
            if let start = watch.start {
                watch.start = nil
                DispatchQueue.main.async { start() }
            }
            if watch.followsFocus() {
                DispatchQueue.main.async { watch.changed() }
            }
        }
    }
}

/// What `submitLabel` and `ignoresSafeArea` say about a text box.
/// `submitLabel` 與 `ignoresSafeArea` 對某個文字框的設定。
@MainActor
final class WinUITextInputTraits {
    private static var all: [ObjectIdentifier: WinUITextInputTraits] = [:]

    private weak var input: WinUI.Control?
    var ignoresKeyboard = false
    var submitTitle: String?

    private init(_ input: WinUI.Control) {
        self.input = input
    }

    static func of(_ input: WinUI.Control) -> WinUITextInputTraits? {
        guard let traits = all[ObjectIdentifier(input)], traits.input === input else { return nil }
        return traits
    }

    static func attach(to input: WinUI.Control) -> WinUITextInputTraits {
        all = all.filter { $0.value.input != nil }
        let traits = WinUITextInputTraits(input)
        all[ObjectIdentifier(input)] = traits
        input.gotFocus.addHandler { _, _ in
            MainActor.assumeIsolated { WinUIKeyboardWatch.focusMoved() }
        }
        input.lostFocus.addHandler { _, _ in
            MainActor.assumeIsolated { WinUIKeyboardWatch.focusMoved() }
        }
        return traits
    }
}
