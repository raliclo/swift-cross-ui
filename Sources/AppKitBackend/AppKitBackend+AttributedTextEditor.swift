import AppKit
@_spi(Backends) import SwiftCrossUI

// No conformance clause: `FullAppBackend` includes `BackendFeatures.AttributedTextEditors`.
// 不寫 conformance:`FullAppBackend` 已包含 `BackendFeatures.AttributedTextEditors`。
extension AppKitBackend {
    public func createAttributedTextEditor() -> Widget {
        let editor = NSAttributedTextView()
        configureTextEditor(editor)
        return editor
    }

    public func updateAttributedTextEditor(
        _ editor: Widget,
        environment: EnvironmentValues,
        handlers: AttributedTextEditorHandlers
    ) {
        let editor = editor as! NSAttributedTextView
        editor.handlers = handlers
        // Not `font` or `textColor`: both set the whole text. / 不用 `font` 或 `textColor`:兩者都會設定整段文字。
        editor.defaultColor =
            environment.foregroundColor?.resolve(in: environment).nsColor
            ?? (environment.isEnabled ? .textColor : .disabledControlTextColor)
        applyTextEditorEnvironment(environment, to: editor)
    }

    public func attributedTextEditorText(_ editor: Widget) -> String {
        (editor as! NSAttributedTextView).string
    }

    public func replaceAttributedTextEditorText(_ editor: Widget, in range: Range<Int>, with text: String) {
        let editor = editor as! NSAttributedTextView
        editor.withoutReporting {
            // The first text is where the history starts, not a step of it. / 第一段文字是歷史的起點，不是其中一步。
            editor.allowsUndo = editor.hasContent
            defer {
                editor.allowsUndo = true
                editor.hasContent = true
            }
            guard editor.shouldChangeText(in: NSRange(range), replacementString: text) else { return }
            editor.textStorage!.replaceCharacters(in: NSRange(range), with: text)
            editor.didChangeText()
        }
    }

    public func setAttributedTextEditorStyles(_ editor: Widget, _ runs: [AttributedTextRun]) {
        let editor = editor as! NSAttributedTextView
        let storage = editor.textStorage!
        storage.beginEditing()
        for run in runs { storage.setAttributes(editor.attributes(for: run.style), range: NSRange(run.range)) }
        storage.endEditing()
    }

    public func setAttributedTextEditorTypingStyle(_ editor: Widget, _ style: AttributedTextStyle) {
        let editor = editor as! NSAttributedTextView
        editor.typingAttributes = editor.attributes(for: style)
    }

    public func attributedTextEditorStyles(_ editor: Widget) -> [AttributedTextRun] {
        let editor = editor as! NSAttributedTextView
        let storage = editor.textStorage!
        var runs: [AttributedTextRun] = []
        storage.enumerateAttributes(in: NSRange(location: 0, length: storage.length)) { attributes, range, _ in
            runs.append(AttributedTextRun(range: Range(range)!, style: editor.style(from: attributes)))
        }
        return runs
    }

    public func attributedTextEditorSelection(_ editor: Widget) -> Range<Int> {
        Range((editor as! NSAttributedTextView).selectedRange()) ?? 0..<0
    }

    public func setAttributedTextEditorSelection(_ editor: Widget, to range: Range<Int>) {
        let editor = editor as! NSAttributedTextView
        editor.withoutReporting { editor.setSelectedRange(NSRange(range)) }
    }

    public func attributedTextEditorIsComposing(_ editor: Widget) -> Bool {
        (editor as! NSAttributedTextView).hasMarkedText()
    }

    public func attributedTextEditorHeight(_ editor: Widget, width: Int) -> Int {
        let editor = editor as! NSAttributedTextView
        let text = NSMutableAttributedString(attributedString: editor.textStorage!)
        // A text that is empty or ends in a line break has one more line, as tall as what is typed there.
        // 空的或以換行結尾的文字還有一行，高度與在那裡輸入的內容相同。
        if text.length == 0 || text.string.hasSuffix("\n") {
            text.append(NSAttributedString(string: " ", attributes: editor.typingAttributes))
        }
        let bounds = text.boundingRect(
            with: NSSize(width: CGFloat(width), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        return Int(bounds.height.rounded(.up))
    }
}

/// The text view of a ``TextEditor`` with an `AttributedString`.
///
/// Plain in AppKit's sense (`isRichText` is off): its attributes are set on the text storage by the core, pasted text
/// comes in without its own, and the Format menu does not reach it. Command-B, -I and -U are taken here.
///
/// 帶 `AttributedString` 的 ``TextEditor`` 的 text view。在 AppKit 的意義上是純文字(`isRichText` 關閉):屬性由 core 設定在 text storage 上，
/// 貼上的文字不帶自己的屬性,Format 選單也影響不到它。Command-B、-I、-U 在這裡處理。
final class NSAttributedTextView: NSObservableTextView {
    var handlers: AttributedTextEditorHandlers?
    var defaultColor = NSColor.textColor
    var hasContent = false
    private var isReporting = true

    func withoutReporting(_ body: () -> Void) {
        let was = isReporting
        isReporting = false
        defer { isReporting = was }
        body()
    }

    private var isUndoing: Bool { undoManager.map { $0.isUndoing || $0.isRedoing } ?? false }

    override func textDidChange(_ notification: Notification) {
        guard isReporting, !isUndoing else { return }
        hasContent = true
        handlers?.textChanged(false)
    }

    @objc func textViewDidChangeSelection(_ notification: Notification) {
        guard isReporting, !isUndoing else { return }
        handlers?.selectionChanged()
    }

    /// Undo and Redo are reported once, when they are done: in between only the selection was reported, not the text
    /// (unit test, macOS 27.4). / Undo 與 Redo 在完成時回報一次：過程中只回報選取而不回報文字(單元測試,macOS 27.4)。
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.removeObserver(self, name: name, object: nil)
            NotificationCenter.default.addObserver(
                self, selector: #selector(undoManagerDidChange), name: name, object: nil
            )
        }
    }

    @objc private func undoManagerDidChange(_ notification: Notification) {
        guard isReporting, let manager = notification.object as? UndoManager, manager === undoManager else { return }
        handlers?.textChanged(true)
    }

    /// A composition can end with its text as it is, which is no change. / 組字可以維持原文字結束，那不算變更。
    override func unmarkText() {
        super.unmarkText()
        if isReporting { handlers?.textChanged(false) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if modifiers == .command, window?.firstResponder === self, let handlers {
            let format: AttributedTextFormat? =
                switch event.charactersIgnoringModifiers {
                    case "b": .bold
                    case "i": .italic
                    case "u": .underline
                    default: nil
                }
            if let format {
                handlers.format(format)
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    // MARK: Attributes / 屬性

    func attributes(for style: AttributedTextStyle) -> [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [
            .font: AppKitBackend.font(for: style.font),
            .foregroundColor: style.foregroundColor?.nsColor ?? defaultColor,
        ]
        attributes[.backgroundColor] = style.backgroundColor?.nsColor
        if let line = style.underline {
            attributes[.underlineStyle] = AppKitBackend.lineStyleMask(line.pattern)
            attributes[.underlineColor] = line.color?.nsColor
        }
        if let line = style.strikethrough {
            attributes[.strikethroughStyle] = AppKitBackend.lineStyleMask(line.pattern)
            attributes[.strikethroughColor] = line.color?.nsColor
        }
        return attributes
    }

    func style(from attributes: [NSAttributedString.Key: Any]) -> AttributedTextStyle {
        func color(_ key: NSAttributedString.Key) -> SwiftCrossUI.Color.Resolved? {
            guard let color = (attributes[key] as? NSColor)?.usingColorSpace(.sRGB) else { return nil }
            return .init(
                red: Float(color.redComponent), green: Float(color.greenComponent),
                blue: Float(color.blueComponent), opacity: Float(color.alphaComponent)
            )
        }
        func line(_ styleKey: NSAttributedString.Key, _ colorKey: NSAttributedString.Key) -> AttributedTextLine? {
            guard let mask = attributes[styleKey] as? Int, mask != 0 else { return nil }
            let patterns: [Text.LineStyle.Pattern] = [.dot, .dash, .dashDot, .dashDotDot]
            return AttributedTextLine(
                pattern: patterns.first { AppKitBackend.lineStyleMask($0) == mask } ?? .solid,
                color: color(colorKey)
            )
        }
        let font = attributes[.font] as? NSFont ?? .systemFont(ofSize: NSFont.systemFontSize)
        let traits = font.fontDescriptor.object(forKey: .traits) as? [NSFontDescriptor.TraitKey: Any]
        let weight = traits?[.weight] as? CGFloat ?? 0
        return AttributedTextStyle(
            font: SwiftCrossUI.Font.Resolved(
                identifier: .system,
                pointSize: Double(font.pointSize),
                lineHeight: Double(font.ascender - font.descender + font.leading),
                weight: SwiftCrossUI.Font.Weight.allCases.min {
                    abs(AppKitBackend.weight(for: $0).rawValue - weight) < abs(AppKitBackend.weight(for: $1).rawValue - weight)
                }!,
                design: font.isFixedPitch ? .monospaced : .default,
                isItalic: font.fontDescriptor.symbolicTraits.contains(.italic)
            ),
            foregroundColor: attributes[.foregroundColor] as? NSColor == defaultColor ? nil : color(.foregroundColor),
            backgroundColor: color(.backgroundColor),
            underline: line(.underlineStyle, .underlineColor),
            strikethrough: line(.strikethroughStyle, .strikethroughColor)
        )
    }
}
