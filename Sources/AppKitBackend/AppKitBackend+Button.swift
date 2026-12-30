import AppKit
@_spi(Backends) import SwiftCrossUI

extension AppKitBackend {
    public func createSimpleButton() -> Widget {
        NSButton()
    }

    public func updateSimpleButton(
        _ button: Widget,
        label: String,
        environment: EnvironmentValues,
        action: @escaping () -> Void
    ) {
        let button = button as! NSButton
        button.attributedTitle = Self.attributedString(
            for: label,
            in: environment.with(\.multilineTextAlignment, .center)
        )
        button.appearance = environment.colorScheme.nsAppearance
        button.isEnabled = environment.isEnabled

        button.onAction = { _ in
            action()
        }
    }

    public func createButton(
        wrapping child: Widget
    ) -> NSView {
        let button = NSCustomButton()
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setupButton()

        button.addAndSetupLabel(child)

        return button
    }

    public func updateButton(
        _ button: NSView,
        environment: EnvironmentValues,
        action: @escaping () -> Void
    ) {
        let button = button as! NSCustomButton

        button.action = action
        button.isEnabled = environment.isEnabled
        button.buttonStyle = environment.resolvedButtonStyle.kind
        // On every update rather than at creation: the label is a child view whose
        // text changes without this button being rebuilt.
        // 每次更新都做，而非在建立時做一次：標籤是一個子 view，它的文字會在這顆按鈕未被重建的
        // 情況下改變。
        button.refreshAccessibilityLabel()
        // The control's own flag as well as the red label, so VoiceOver and
        // anything else reading the NSButton know the action is destructive.
        // 除了紅色標籤，也設控制項自己的旗標，讓 VoiceOver 等讀取 NSButton 的東西知道這是危險動作。
        if #available(macOS 11, *) {
            button.button.hasDestructiveAction = environment.buttonRole == .destructive
        }
        // The bezel drawn with the metrics of `controlSize(_:)` -- corner radius
        // and shading. Its size is the label plus padding, both of which the
        // core has already scaled by the same control size.
        // 外框以 `controlSize(_:)` 的度量(圓角與陰影)繪製。它的大小是標籤加 padding,兩者都已由 core 依同一個
        // 控制項尺寸縮放。
        button.button.controlSize = environment.controlSize.nsControlSize
    }

    /// The system red, as AppKit draws a destructive action.
    /// 系統紅，即 AppKit 繪製危險動作所用的顏色。
    public func destructiveButtonLabelColor(in environment: EnvironmentValues) -> Color? {
        .system(.red)
    }

    public func buttonPadding(in environment: EnvironmentValues) -> SIMD2<Int> {
        switch environment.resolvedButtonStyle.kind {
            case .bordered: measureBorderedButtonPadding()
            case .plain, .borderless: SIMD2<Int>(0, 0)
        }
    }

    public func defaultButtonStyle() -> PrimitiveButtonStyle { .bordered }

    func measureBorderedButtonPadding() -> SIMD2<Int> {
        if let borderedButtonPadding { return borderedButtonPadding }

        let testString = "E"
        let dummyButton = NSButton()
        dummyButton.title = testString
        dummyButton.controlSize = .regular
        dummyButton.sizeToFit()

        let field = NSTextField(wrappingLabelWithString: "")
        field.stringValue = testString
        field.font = dummyButton.font
        let textSize = field.intrinsicContentSize

        let buttonSize = dummyButton.intrinsicContentSize

        let result = SIMD2(
            Int(buttonSize.width - textSize.width),
            Int(buttonSize.height - textSize.height)
        )

        borderedButtonPadding = result
        return result
    }
}

public final class NSCustomButton: NSView {
    fileprivate var action: (() -> Void)?
    fileprivate let button = NSButtonBackground()
    /// The element of the accessibility tree. 無障礙樹上的元素。
    var accessibilityButton: NSButton { button }
    fileprivate var buttonStyle: PrimitiveButtonStyle.Kind = .bordered {
        didSet { updateButtonAppearance() }
    }

    var isEnabled = true {
        didSet {
            if !isEnabled {
                isPressed = false
                isHighlighted = false
            }
            buttonStyle.applyModifications(self)
            needsDisplay = true
        }
    }

    // Whether left mousebutton is pressed on this view.
    private var isPressed = false

    private var highlightResetWorkItem: DispatchWorkItem?

    public var isHighlighted = false {
        didSet {
            buttonStyle.applyModifications(self)
            needsDisplay = true
        }
    }

    override public func accessibilityRole() -> NSAccessibility.Role? {
        .button
    }

    override public func accessibilityActionNames() -> [NSAccessibility.Action] {
        return [.press]
    }

    override public func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        action?()
        return true
    }

    override public func accessibilityLabel() -> String? {
        // Automatically uses the label text of a Button("") {} as accessibilityLabel.
        // This should be improved via a future .accessibilityLabel(_:) modifier.
        //
        // **The label has to reach the INNER `NSButton`, which is the element
        // accessibility actually sees.** `NSCustomButton` is a plain `NSView`, so
        // it is transparent in the accessibility tree and this override is never
        // consulted -- dumping P28's tree showed the `AXButton` and the label's
        // `AXStaticText` as SIBLINGS, which is what a transparent parent looks
        // like. Setting it here alone changed nothing; ``refreshAccessibilityLabel``
        // is what makes it visible, and this stays so the two cannot disagree.
        //
        // It reads every text field below, not `subviews.first`. `setupButton`
        // adds the `NSButton` first and `addAndSetupLabel` adds the label after
        // it, so `subviews.first` is the button and a cast to `NSTextField`
        // fails, leaving every `AXButton` with `title=''` and `desc=''` and a
        // screen reader with nothing to announce. `button.title` is set to `""`
        // a few lines above, which is why the empty title is not a second bug.
        //
        // **標籤必須送達**內層**的 `NSButton`——那才是 accessibility 真正看見的元素。**
        // `NSCustomButton` 是一個單純的 `NSView`，因此它在 accessibility 樹中是透明的，這個
        // override 從不會被詢問——傾印 P28 的樹時，`AXButton` 與標籤的 `AXStaticText` 是**兄弟**，
        // 而那正是「父節點透明」的樣子。只改這裡毫無作用；讓它現身的是 ``refreshAccessibilityLabel``，
        // 而此處保留下來，是為了讓兩者不會各說各話。
        //
        // 它讀的是底下的每一個文字欄位，而不是 `subviews.first`。`setupButton` 先加入 `NSButton`，
        // `addAndSetupLabel` 之後才加入標籤，因此 `subviews.first` 是那顆按鈕，轉型為 `NSTextField`
        // 會失敗，每一個 `AXButton` 的 `title` 與 `desc` 都是空的，螢幕閱讀器沒有任何東西可念。
        // 上方數行處將 `button.title` 設為 `""`，因此「標題為空」不是第二個錯誤。
        firstTextFieldValue(in: self)
    }

    /// What ``View/accessibilityLabel(_:)`` and its siblings asked for, or
    /// `nil` where they asked for nothing.
    ///
    /// **Held here rather than written onto a view from outside, because the
    /// element that gets it is `fileprivate` and the timing is not the
    /// caller's to know.** `refreshAccessibilityLabel` runs from `updateButton`
    /// on every layout pass and derives a name from the button's own text; an
    /// override written straight onto the inner `NSButton` is correct until the
    /// next pass overwrites it. Measured on 2026-09-16: `ax_dump` reported
    /// `desc='X'` on a button carrying `.accessibilityLabel("Close")` no matter
    /// which pass the modifier wrote in. Storing the override and letting the
    /// derivation consult it removes the race instead of winning it.
    ///
    /// ``View/accessibilityLabel(_:)`` 與它的兄弟們所要求的東西;它們沒有要求時為 `nil`。
    ///
    /// **存放在此,而不是由外部寫到某個 view 上——因為接收它的那個元素是 `fileprivate` 的,而時機
    /// 也不是呼叫端該知道的事。** `refreshAccessibilityLabel` 會在每一次版面計算時由 `updateButton`
    /// 呼叫,並從按鈕自己的文字推導出一個名字;一個直接寫到內層 `NSButton` 上的覆寫,在下一次
    /// pass 蓋掉它之前都是正確的。2026-09-16 量到:無論那個 modifier 寫在哪一個 pass,`ax_dump` 對
    /// 一顆帶著 `.accessibilityLabel("Close")` 的按鈕都回報 `desc='X'`。把覆寫存起來、讓推導去參考
    /// 它,是**移除**這場競賽,而不是去贏它。
    var accessibilityLabelOverride: String? {
        didSet { refreshAccessibilityLabel() }
    }
    var accessibilityHintOverride: String? {
        didSet { refreshAccessibilityLabel() }
    }
    /// `.accessibilityIdentifier`, on the inner button with the others.
    /// `.accessibilityIdentifier`,與其他屬性一起設在內層按鈕上。
    var accessibilityIdentifierOverride: String? {
        didSet { refreshAccessibilityLabel() }
    }
    var accessibilityValueOverride: String? {
        didSet { refreshAccessibilityLabel() }
    }

    /// Pushes the label onto the inner `NSButton`, and takes it off the label
    /// itself so it is announced once rather than twice.
    /// 把標籤推到內層的 `NSButton` 上，並將它從標籤自身移除，使它只被念一次而非兩次。
    func refreshAccessibilityLabel() {
        // The override wins where there is one, and where there is not the
        // derivation stands. `??` rather than a branch: "no override" and
        // "override of nil" are the same request -- use the derived name --
        // and giving them different code paths would invite them to differ.
        // 有覆寫時覆寫獲勝,沒有時則維持推導。用 `??` 而不是分支:「沒有覆寫」與「覆寫為 nil」是
        // 同一個要求——使用推導出的名字——而給它們兩條不同的程式路徑,等於邀請它們日後產生分歧。
        button.setAccessibilityLabel(accessibilityLabelOverride ?? firstTextFieldValue(in: self))
        button.setAccessibilityHelp(accessibilityHintOverride)
        button.setAccessibilityValue(accessibilityValueOverride)
        button.setAccessibilityIdentifier(accessibilityIdentifierOverride)
        // Expose ONLY the inner button, so the name is announced once.
        //
        // **`setAccessibilityElement(false)` does not remove a view from the
        // tree.** A dump showed every button as an `AXButton` AND an
        // `AXStaticText` carrying the same words, so a screen reader read each
        // button's name twice, although the text field had
        // `setAccessibilityElement(false)`. The flag declines to BE an
        // element; it does not stop AppKit deriving one, and for `NSTextField`
        // it derives one.
        //
        // Naming the children is what holds. The flag stays on the text fields
        // as well, because the two answer different questions and a future
        // parent that did expose them should still find them declining.
        //
        // 只暴露內層那顆按鈕,好讓名字只被唸一次。
        //
        // **`setAccessibilityElement(false)` 不會把一個 view 從樹上移除。** 傾印顯示每一顆按鈕都同時以
        // `AXButton` 與一個帶著相同文字的 `AXStaticText` 出現,於是螢幕閱讀器把每顆按鈕的名字唸了兩次
        // ——儘管那個文字欄位已經設了 `setAccessibilityElement(false)`。那個旗標拒絕**成為**一個元素;
        // 它並不會阻止 AppKit 推導出一個,而對 `NSTextField` 來說,它就是會推導出一個。
        //
        // 真正站得住的是指名子元件。旗標仍然留在那些文字欄位上,因為兩者回答的是不同的問題,而
        // 未來若有某個父節點確實暴露了它們,它們仍應被發現是拒絕的。
        setAccessibilityChildren([button])
        for subview in subviews where subview !== button {
            hideFromAccessibility(subview)
        }
    }

    private func hideFromAccessibility(_ view: NSView) {
        if view is NSTextField {
            view.setAccessibilityElement(false)
        }
        for subview in view.subviews {
            hideFromAccessibility(subview)
        }
    }

    /// **Every text in the label, in order, joined by spaces -- not just the
    /// first one.** A button labelled with two `Text`s (P67's second button)
    /// would otherwise announce itself as "two", dropping the word "texts"
    /// sitting beside it on screen.
    ///
    /// The rule matches the other readings compared on 2026-09-17: GtkBackend
    /// under WSLg, read externally over AT-SPI, names it `two texts`; SwiftUI's
    /// VoiceOver reads both texts; WinUIBackend joins them the same way. P67's
    /// on-screen expectation reads `two texts`.
    ///
    /// `.accessibilityLabel(_:)` (#123) still overrides all of this, which is
    /// what an author reaches for when the joined text is not the name they
    /// want.
    ///
    /// **標籤中的每一段文字,依序、以空白串接——而不是只取第一段。** 否則一顆以兩個 `Text` 標示的按鈕
    /// (P67 的第二顆按鈕)會把自己宣告為「two」,丟掉畫面上就在旁邊的「texts」。
    ///
    /// 這條規則與 2026-09-17 比對的其他讀數一致:WSLg 上的 GtkBackend 經 AT-SPI 由外部讀到的是
    /// `two texts`;SwiftUI 的 VoiceOver 會唸出兩段;WinUIBackend 也以同樣方式串接。P67 畫面上的預期
    /// 寫著 `two texts`。
    ///
    /// `.accessibilityLabel(_:)`(#123)仍然覆蓋這一切——當串接出來的文字不是作者要的名字時,
    /// 那才是他要用的東西。
    private func firstTextFieldValue(in view: NSView) -> String? {
        var texts: [String] = []
        collectTextFieldValues(in: view, into: &texts)
        return texts.isEmpty ? nil : texts.joined(separator: " ")
    }

    private func collectTextFieldValues(in view: NSView, into texts: inout [String]) {
        for subview in view.subviews {
            if let field = subview as? NSTextField, !field.stringValue.isEmpty {
                texts.append(field.stringValue)
                continue
            }
            collectTextFieldValues(in: subview, into: &texts)
        }
    }

    // overriding draw(_:) changes how AppKit draws a layer-backed view, so it stays
    // swiftlint:disable:next unneeded_override
    override public func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
    }

    override public var acceptsFirstResponder: Bool {
        // Even though its called FullKeyboardAccess, it's actually
        // the "Keyboard navigation" setting.
        isEnabled && NSApplication.shared.isFullKeyboardAccessEnabled
    }

    override public var focusRingMaskBounds: NSRect { bounds }

    override public func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { noteFocusRingMaskChanged() }
        return ok
    }

    override public func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { noteFocusRingMaskChanged() }
        return ok
    }

    override public func drawFocusRingMask() {
        guard isEnabled else { return }
        buttonStyle.drawFocusRingMask(on: self)
    }

    override public func keyDown(with event: NSEvent) {
        guard
            isEnabled,
            (event.charactersIgnoringModifiers ?? "") == " "
        else {
            super.keyDown(with: event)
            return
        }

        highlightResetWorkItem?.cancel()
        isHighlighted = true
        action?()

        // Task with Task.sleep could be used in the future,
        // it has a min version requirement of macOS 13.
        let workItem = DispatchWorkItem { [weak self] in
            self?.isHighlighted = false
        }
        highlightResetWorkItem = workItem

        // 0.1 highlight duration is an estimate of what it feels like.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: workItem)
    }

    override public func viewWillMove(toWindow newWindow: NSWindow?) {
        // Reset internal state when moved (or potentially re-used in the future).
        if newWindow == nil {
            highlightResetWorkItem?.cancel()
            isHighlighted = false
            isPressed = false
        }
    }

    override public func mouseDown(with _: NSEvent) {
        guard isEnabled else { return }

        isPressed = true
        isHighlighted = true
    }

    override public func mouseDragged(with event: NSEvent) {
        guard isEnabled else { return }

        let pointInView = convert(event.locationInWindow, from: nil)

        if isPressed && bounds.contains(pointInView) {
            isHighlighted = true
        } else {
            isHighlighted = false
        }
    }

    override public func mouseUp(with event: NSEvent) {
        guard isEnabled else { return }

        let pointInView = self.convert(event.locationInWindow, from: nil)

        if bounds.contains(pointInView) {
            action?()
        }

        isPressed = false
        isHighlighted = false
    }

    private func updateButtonAppearance() {
        buttonStyle.applyModifications(self)
        noteFocusRingMaskChanged()
        self.needsDisplay = true
    }

    /// VoiceOver presses the inner button, which the pointer never reaches. VoiceOver 按下的是內層按鈕，指標從不會抵達它。
    @objc private func innerButtonPressed() {
        guard isEnabled else { return }
        action?()
    }

    fileprivate func setupButton() {
        button.title = ""
        button.isBordered = true
        button.bezelStyle = .flexiblePush
        button.target = self
        button.action = #selector(innerButtonPressed)

        button.translatesAutoresizingMaskIntoConstraints = false

        addSubview(button)

        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: leadingAnchor),
            button.trailingAnchor.constraint(equalTo: trailingAnchor),
            button.topAnchor.constraint(equalTo: topAnchor),
            button.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    fileprivate func addAndSetupLabel(_ child: NSView) {
        addSubview(child)
        child.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            child.centerXAnchor.constraint(equalTo: centerXAnchor),
            child.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
}

// This class is needed, because you cannot set
// isUserInteractionEnabled on a regular NSButton.
private final class NSButtonBackground: NSButton {
    override func hitTest(_ point: NSPoint) -> NSView? {
        return nil
    }

    override var canBecomeKeyView: Bool { false }

    override func drawFocusRingMask() {
        guard let cell else { return }
        var bounds = bounds
        if #unavailable(macOS 26) {
            // For some reason the focus ring drawing appears is offset
            // by the width of the focusring prior to macOS 26.
            // As far as I know the focus ring width is always 3.
            bounds.origin.x -= 3
            bounds.origin.y -= 3
        }
        cell.drawFocusRingMask(withFrame: bounds, in: self)
    }
}

extension PrimitiveButtonStyle.Kind {
    @MainActor fileprivate func applyModifications(_ button: NSCustomButton) {
        // In every style: the hidden button is still the one VoiceOver finds.
        // 每種樣式皆然：隱藏的按鈕仍是 VoiceOver 找到的那一顆。
        button.button.isEnabled = button.isEnabled
        button.button.isHidden = true
        switch self {
            case .bordered:
                button.button.isHidden = false
                button.button.isHighlighted = button.isHighlighted
            case .plain, .borderless:
                button.alphaValue = button.isEnabled
                    ? button.isHighlighted ? 0.80: 1.0
                    : 0.5
                // Why 50% disabled opacity was chosen:
                // A disabled SwiftUI .plain button looks visually the same as
                // an enabled one at 0.5 opacity.
                // Why 80% for active(pressed) was chosen:
                // A pressed SwiftUI .plain button looks visually the same as
                // a not pressed one at 0.8 opacity.
        }
    }

    fileprivate var shouldRenderNativeBackground: Bool {
        switch self {
            case .bordered:
                true
            case .plain, .borderless:
                false
        }
    }

    @MainActor fileprivate func drawFocusRingMask(on button: NSCustomButton) {
        switch self {
            case .bordered:
                button.button.drawFocusRingMask()
            case .plain, .borderless:
                let maskPath = NSBezierPath(rect: button.bounds)
                maskPath.fill()
        }
    }
}

extension ControlSize {
    /// The AppKit size with the same name. `.extraLarge` exists from macOS 14;
    /// before that the largest AppKit size, `.large`, is used.
    /// 同名的 AppKit 尺寸。`.extraLarge` 自 macOS 14 起才有；在那之前使用 AppKit 最大的 `.large`。
    var nsControlSize: NSControl.ControlSize {
        switch self {
            case .mini: return .mini
            case .small: return .small
            case .regular: return .regular
            case .large: return .large
            case .extraLarge:
                if #available(macOS 14, *) { return .extraLarge } else { return .large }
        }
    }
}
