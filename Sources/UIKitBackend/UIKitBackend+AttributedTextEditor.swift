@_spi(Backends) import SwiftCrossUI
import UIKit

extension UIKitBackend: BackendFeatures.AttributedTextEditors {
    public func createAttributedTextEditor() -> Widget {
        let widget = AttributedTextEditorWidget()
        configureTextEditor(widget)
        return widget
    }

    public func updateAttributedTextEditor(
        _ editor: Widget,
        environment: EnvironmentValues,
        handlers: AttributedTextEditorHandlers
    ) {
        let widget = editor as! AttributedTextEditorWidget
        widget.handlers = handlers
        // Not `font` or `textColor`: both set the whole text. / 不用 `font` 或 `textColor`:兩者都會設定整段文字。
        widget.defaultColor = UIKitBackend.resolvedForegroundColor(environment)
        applyTextEditorEnvironment(environment, to: widget)
    }

    public func attributedTextEditorText(_ editor: Widget) -> String {
        (editor as! AttributedTextEditorWidget).child.text ?? ""
    }

    public func replaceAttributedTextEditorText(_ editor: Widget, in range: Range<Int>, with text: String) {
        let widget = editor as! AttributedTextEditorWidget
        let view = widget.child
        widget.withoutReporting {
            // The first text is where the history starts, not a step of it; `text` starts a new one.
            // 第一段文字是歷史的起點，不是其中一步;`text` 會重新開始歷史。
            if widget.hasContent,
               let start = view.position(from: view.beginningOfDocument, offset: range.lowerBound),
               let end = view.position(from: start, offset: range.count),
               let place = view.textRange(from: start, to: end)
            {
                view.replace(place, withText: text)
            } else {
                view.text = (view.text as NSString).replacingCharacters(in: NSRange(range), with: text)
            }
            widget.hasContent = true
        }
    }

    public func setAttributedTextEditorStyles(_ editor: Widget, _ runs: [AttributedTextRun]) {
        let widget = editor as! AttributedTextEditorWidget
        let storage = widget.child.textStorage
        storage.beginEditing()
        for run in runs { storage.setAttributes(widget.attributes(for: run.style), range: NSRange(run.range)) }
        storage.endEditing()
    }

    public func setAttributedTextEditorTypingStyle(_ editor: Widget, _ style: AttributedTextStyle) {
        let widget = editor as! AttributedTextEditorWidget
        widget.child.typingAttributes = widget.attributes(for: style)
    }

    public func attributedTextEditorStyles(_ editor: Widget) -> [AttributedTextRun] {
        let widget = editor as! AttributedTextEditorWidget
        let storage = widget.child.textStorage
        var runs: [AttributedTextRun] = []
        storage.enumerateAttributes(in: NSRange(location: 0, length: storage.length)) { attributes, range, _ in
            runs.append(AttributedTextRun(range: Range(range)!, style: widget.style(from: attributes)))
        }
        return runs
    }

    public func attributedTextEditorSelection(_ editor: Widget) -> Range<Int> {
        Range((editor as! AttributedTextEditorWidget).child.selectedRange) ?? 0..<0
    }

    public func setAttributedTextEditorSelection(_ editor: Widget, to range: Range<Int>) {
        let widget = editor as! AttributedTextEditorWidget
        widget.withoutReporting { widget.child.selectedRange = NSRange(range) }
    }

    public func attributedTextEditorIsComposing(_ editor: Widget) -> Bool {
        (editor as! AttributedTextEditorWidget).child.markedTextRange != nil
    }

    public func attributedTextEditorHeight(_ editor: Widget, width: Int) -> Int {
        let view = (editor as! AttributedTextEditorWidget).child
        let size = view.sizeThatFits(CGSize(width: CGFloat(width), height: .greatestFiniteMagnitude))
        return Int(size.height.rounded(.up))
    }
}

/// The widget of a ``TextEditor`` with an `AttributedString`: a `UITextView` whose attributes the core sets on the text
/// storage. `allowsEditingTextAttributes` stays off, so pasted text comes in without its own attributes; the Format menu
/// and Command-B, -I and -U are this view's (`AttributedUITextView`).
///
/// 帶 `AttributedString` 的 ``TextEditor`` 的 widget:一個由 core 在 text storage 上設定屬性的 `UITextView`。`allowsEditingTextAttributes`
/// 維持關閉，所以貼上的文字不帶自己的屬性;Format 選單與 Command-B、-I、-U 由這個 view 提供(`AttributedUITextView`)。
final class AttributedTextEditorWidget: TextEditorWidget {
    var handlers: AttributedTextEditorHandlers? {
        didSet { (child as? AttributedUITextView)?.format = handlers?.format }
    }
    var defaultColor = UIColor.black
    var hasContent = false
    private var isReporting = true

    init() {
        let view = AttributedUITextView()
        super.init(textView: view)
        view.compositionEnded = { [weak self] in
            guard let self, self.isReporting else { return }
            self.handlers?.textChanged(false)
        }
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(undoManagerDidChange), name: name, object: nil
            )
        }
    }

    func withoutReporting(_ body: () -> Void) {
        let was = isReporting
        isReporting = false
        defer { isReporting = was }
        body()
    }

    private var isUndoing: Bool { child.undoManager.map { $0.isUndoing || $0.isRedoing } ?? false }

    override func textViewDidChange(_: UITextView) {
        guard isReporting, !isUndoing else { return }
        hasContent = true
        handlers?.textChanged(false)
    }

    @objc func textViewDidChangeSelection(_: UITextView) {
        guard isReporting, !isUndoing else { return }
        handlers?.selectionChanged()
    }

    /// Undo and Redo are reported once, when they are done. / Undo 與 Redo 在完成時回報一次。
    @objc private func undoManagerDidChange(_ notification: Notification) {
        guard isReporting, let manager = notification.object as? UndoManager, manager === child.undoManager else { return }
        handlers?.textChanged(true)
    }

    #if !os(tvOS)
        @objc(textView:editMenuForTextInRange:suggestedActions:)
        func textView(
            _: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]
        ) -> UIMenu? {
            guard isEditable, range.length > 0 else { return UIMenu(children: suggestedActions) }
            let formats: [(String, String, AttributedTextFormat)] = [
                ("Bold", "bold", .bold), ("Italic", "italic", .italic), ("Underline", "underline", .underline),
            ]
            let menu = UIMenu(
                title: "Format",
                children: formats.map { title, image, format in
                    UIAction(title: title, image: UIImage(systemName: image)) { [weak self] _ in
                        self?.handlers?.format(format)
                    }
                }
            )
            return UIMenu(children: suggestedActions + [menu])
        }
    #endif

    // MARK: Attributes / 屬性

    func attributes(for style: AttributedTextStyle) -> [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [
            .font: style.font.uiFont,
            .foregroundColor: style.foregroundColor?.uiColor ?? defaultColor,
        ]
        attributes[.backgroundColor] = style.backgroundColor?.uiColor
        if let line = style.underline {
            attributes[.underlineStyle] = UIKitBackend.lineStyleMask(line.pattern)
            attributes[.underlineColor] = line.color?.uiColor
        }
        if let line = style.strikethrough {
            attributes[.strikethroughStyle] = UIKitBackend.lineStyleMask(line.pattern)
            attributes[.strikethroughColor] = line.color?.uiColor
        }
        return attributes
    }

    func style(from attributes: [NSAttributedString.Key: Any]) -> AttributedTextStyle {
        func color(_ key: NSAttributedString.Key) -> SwiftCrossUI.Color.Resolved? {
            guard let color = attributes[key] as? UIColor else { return nil }
            var (red, green, blue, alpha) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
            guard color.resolvedColor(with: traitCollection).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            else { return nil }
            return .init(red: Float(red), green: Float(green), blue: Float(blue), opacity: Float(alpha))
        }
        func line(_ styleKey: NSAttributedString.Key, _ colorKey: NSAttributedString.Key) -> AttributedTextLine? {
            guard let mask = attributes[styleKey] as? Int, mask != 0 else { return nil }
            let patterns: [Text.LineStyle.Pattern] = [.dot, .dash, .dashDot, .dashDotDot]
            return AttributedTextLine(
                pattern: patterns.first { UIKitBackend.lineStyleMask($0) == mask } ?? .solid,
                color: color(colorKey)
            )
        }
        let font = attributes[.font] as? UIFont ?? .systemFont(ofSize: UIFont.systemFontSize)
        let traits = font.fontDescriptor.object(forKey: .traits) as? [UIFontDescriptor.TraitKey: Any]
        let weight = traits?[.weight] as? CGFloat ?? 0
        let symbolic = font.fontDescriptor.symbolicTraits
        return AttributedTextStyle(
            font: SwiftCrossUI.Font.Resolved(
                pointSize: Double(font.pointSize),
                lineHeight: Double(font.lineHeight),
                weight: SwiftCrossUI.Font.Weight.allCases.min {
                    abs(Self.weight($0) - weight) < abs(Self.weight($1) - weight)
                }!,
                design: symbolic.contains(.traitMonoSpace) ? .monospaced : .default,
                isItalic: symbolic.contains(.traitItalic)
            ),
            foregroundColor: attributes[.foregroundColor] as? UIColor == defaultColor ? nil : color(.foregroundColor),
            backgroundColor: color(.backgroundColor),
            underline: line(.underlineStyle, .underlineColor),
            strikethrough: line(.strikethroughStyle, .strikethroughColor)
        )
    }

    private static func weight(_ weight: SwiftCrossUI.Font.Weight) -> CGFloat {
        let native: UIFont.Weight =
            switch weight {
                case .ultraLight: .ultraLight
                case .thin: .thin
                case .light: .light
                case .regular: .regular
                case .medium: .medium
                case .semibold: .semibold
                case .bold: .bold
                case .heavy: .heavy
                case .black: .black
            }
        return native.rawValue
    }
}

/// A text view that reports formats and the end of a composition. / 會回報格式要求與組字結束的 text view。
final class AttributedUITextView: UITextView {
    var format: (@MainActor (AttributedTextFormat) -> Void)?
    var compositionEnded: (() -> Void)?

    /// A composition can end with its text as it is, which is no change. / 組字可以維持原文字結束，那不算變更。
    override func unmarkText() {
        super.unmarkText()
        compositionEnded?()
    }

    // Command-B, -I and -U: as key commands, as the system menu's own actions, and as plain key presses. Which of them a
    // hardware key takes depends on the device and on what else claims it, and one press can take two; it counts once.
    // Command-B、-I、-U:作為 key command、系統選單自己的 action,以及一般按鍵。實體按鍵走哪一條取決於裝置與是否有其他對象先取用，而同一次按下
    // 可能走兩條;只算一次。
    private static let formatKeys: [(String, AttributedTextFormat, Selector)] = [
        ("b", .bold, #selector(toggleBoldface(_:))),
        ("i", .italic, #selector(toggleItalics(_:))),
        ("u", .underline, #selector(toggleUnderline(_:))),
    ]
    private var lastFormat: (format: AttributedTextFormat, time: CFTimeInterval)?

    private func toggle(_ chosen: AttributedTextFormat) {
        let now = CACurrentMediaTime()
        defer { lastFormat = (chosen, now) }
        if let lastFormat, lastFormat.format == chosen, now - lastFormat.time < 0.1 { return }
        format?(chosen)
    }

    override var keyCommands: [UIKeyCommand]? {
        let own = Self.formatKeys.map { key, _, action in
            let command = UIKeyCommand(input: key, modifierFlags: .command, action: action)
            command.wantsPriorityOverSystemBehavior = true
            return command
        }
        return (super.keyCommands ?? []) + own
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        // From a key only: in the edit menu they are in the Format menu already. / 只限按鍵：編輯選單中已有 Format 選單。
        if Self.formatKeys.contains(where: { $0.2 == action }) { return sender is UIKeyCommand }
        return super.canPerformAction(action, withSender: sender)
    }

    override func toggleBoldface(_ sender: Any?) { toggle(.bold) }
    override func toggleItalics(_ sender: Any?) { toggle(.italic) }
    override func toggleUnderline(_ sender: Any?) { toggle(.underline) }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let modifiers: UIKeyModifierFlags = [.command, .shift, .alternate, .control]
        for press in presses {
            guard let key = press.key, key.modifierFlags.intersection(modifiers) == .command,
                  let format = Self.formatKeys.first(where: { $0.0 == key.charactersIgnoringModifiers.lowercased() })
            else { continue }
            toggle(format.1)
            return
        }
        super.pressesBegan(presses, with: event)
    }
}
