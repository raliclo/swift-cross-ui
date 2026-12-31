import CGtk
import Gtk
import GtkCHelpers
@_spi(Backends) import SwiftCrossUI

extension GtkBackend: BackendFeatures.AttributedTextEditors {
    public func createAttributedTextEditor() -> Widget {
        let editor = AttributedTextView()
        editor.wrapMode = .wordCharacter
        editor.watch()
        return editor
    }

    public func updateAttributedTextEditor(
        _ editor: Widget,
        environment: EnvironmentValues,
        handlers: AttributedTextEditorHandlers
    ) {
        let editor = editor as! AttributedTextView
        editor.handlers = handlers
        editor.sensitive = environment.isEnabled
        updateKeyboardTraits(of: editor, environment: environment)
        editor.css.set(
            properties: cssProperties(for: environment, isControl: false)
                + [CSSProperty(key: "background", value: "none")],
            clear: true)
    }

    public func attributedTextEditorText(_ editor: Widget) -> String {
        (editor as! AttributedTextView).buffer.text
    }

    public func replaceAttributedTextEditorText(_ editor: Widget, in range: Swift.Range<Int>, with text: String) {
        let editor = editor as! AttributedTextView
        editor.withoutReporting { editor.replace(range, with: text) }
        editor.history?.record(editor.buffer.text, fromApp: true)
    }

    public func setAttributedTextEditorStyles(_ editor: Widget, _ runs: [AttributedTextRun]) {
        let editor = editor as! AttributedTextView
        let offsets = CharacterOffsets(editor.buffer.text)
        for run in runs {
            var style = scui_text_style(run.style)
            scui_text_buffer_set_style(
                editor.textBuffer, offsets.character(run.range.lowerBound), offsets.character(run.range.upperBound), &style
            )
        }
    }

    /// Nothing to set: GTK has no typing style, and the core styles what was typed when it is reported, before the
    /// frame that would show it. / 無需設定:GTK 沒有輸入外觀;輸入的內容在回報時由 core 套用外觀，早於會顯示它的那一幀。
    public func setAttributedTextEditorTypingStyle(_ editor: Widget, _ style: AttributedTextStyle) {}

    public func attributedTextEditorStyles(_ editor: Widget) -> [AttributedTextRun] {
        let editor = editor as! AttributedTextView
        final class Runs {
            var runs: [(Swift.Range<Int>, AttributedTextStyle)] = []
        }
        let result = Runs()
        scui_text_buffer_each_style(editor.textBuffer, { context, start, end, style in
            Unmanaged<Runs>.fromOpaque(context!).takeUnretainedValue().runs
                .append((Int(start)..<Int(end), AttributedTextStyle(style!.pointee)))
        }, Unmanaged.passUnretained(result).toOpaque())
        let offsets = CharacterOffsets(editor.buffer.text)
        return result.runs.map { range, style in
            AttributedTextRun(range: offsets.utf16(range.lowerBound)..<offsets.utf16(range.upperBound), style: style)
        }
    }

    public func attributedTextEditorSelection(_ editor: Widget) -> Swift.Range<Int> {
        let editor = editor as! AttributedTextView
        var start: Int32 = 0
        var end: Int32 = 0
        scui_text_buffer_get_selection(editor.textBuffer, &start, &end)
        let offsets = CharacterOffsets(editor.buffer.text)
        return offsets.utf16(Int(start))..<offsets.utf16(Int(end))
    }

    public func setAttributedTextEditorSelection(_ editor: Widget, to range: Swift.Range<Int>) {
        let editor = editor as! AttributedTextView
        let offsets = CharacterOffsets(editor.buffer.text)
        editor.withoutReporting {
            scui_text_buffer_set_selection(
                editor.textBuffer, offsets.character(range.lowerBound), offsets.character(range.upperBound)
            )
        }
    }

    /// Never: GTK draws the text being composed over the view and puts it in the buffer when it is done.
    /// 永遠為否:GTK 把組字中的文字畫在 view 上，完成後才放進 buffer。
    public func attributedTextEditorIsComposing(_ editor: Widget) -> Bool { false }

    public func attributedTextEditorHeight(_ editor: Widget, width: Int) -> Int {
        let editor = editor as! AttributedTextView
        return Int(scui_text_view_height(UnsafeMutableRawPointer(editor.widgetPointer).assumingMemoryBound(to: GtkTextView.self), Int32(width)))
    }
}

/// The text view of a ``TextEditor`` with an `AttributedString`. Its undo history is the framework's, as a plain
/// editor's is, but a step changes only the text that differs, since what is replaced loses its tags.
///
/// 帶 `AttributedString` 的 ``TextEditor`` 的 text view。它的復原歷史與純文字編輯器一樣由框架保存，但每一步只變更相異的文字，因為被取代的內容會失去 tag。
@MainActor
final class AttributedTextView: Gtk.TextView {
    var handlers: AttributedTextEditorHandlers?
    private var isReporting = true

    var textBuffer: UnsafeMutablePointer<GtkTextBuffer> { buffer.gobjectPointer.cast() }

    var history: TextUndoHistory? { TextUndoHistory.byPointer[UnsafeMutableRawPointer(widgetPointer)] }

    private final class Link {
        weak var view: AttributedTextView?
    }

    func watch() {
        TextUndoHistory.install(on: self) { [weak self] text in
            guard let self else { return }
            let change = TextChange(from: self.buffer.text, to: text, caret: nil)
            self.replace(change.old, with: change.inserted(in: text), movesCaret: true)
        }
        let link = Link()
        link.view = self
        scui_text_buffer_watch(
            textBuffer,
            { context in
                MainActor.assumeIsolated { AttributedTextView.linked(to: context)?.textChanged() }
            },
            { context in
                MainActor.assumeIsolated {
                    guard let view = AttributedTextView.linked(to: context), view.isReporting else { return }
                    view.handlers?.selectionChanged()
                }
            },
            { Unmanaged<Link>.fromOpaque($0!).release() },
            Unmanaged.passRetained(link).toOpaque()
        )
        let keys = EventControllerKey()
        gtk_event_controller_set_propagation_phase(keys.opaquePointer, GTK_PHASE_CAPTURE)
        keys.keyPressed = { [weak self] _, keyval, _, state in
            let modifiers = state.rawValue & (GDK_CONTROL_MASK.rawValue | GDK_META_MASK.rawValue | GDK_ALT_MASK.rawValue | GDK_SHIFT_MASK.rawValue)
            guard let self, let handlers = self.handlers,
                  modifiers == GDK_CONTROL_MASK.rawValue || modifiers == GDK_META_MASK.rawValue
            else { return false }
            switch Int32(keyval) {
                case GDK_KEY_b: handlers.format(.bold)
                case GDK_KEY_i: handlers.format(.italic)
                case GDK_KEY_u: handlers.format(.underline)
                default: return false
            }
            return true
        }
        addEventController(keys)
    }

    private static func linked(to context: UnsafeMutableRawPointer?) -> AttributedTextView? {
        Unmanaged<Link>.fromOpaque(context!).takeUnretainedValue().view
    }

    private func textChanged() {
        guard isReporting else { return }
        history?.record(buffer.text)
        handlers?.textChanged(history?.isApplying ?? false)
    }

    func withoutReporting(_ body: () -> Void) {
        let was = isReporting
        isReporting = false
        defer { isReporting = was }
        body()
    }

    /// Replaces characters; with `movesCaret` the caret goes after them. / 取代字元;`movesCaret` 時插入點移到其後。
    func replace(_ range: Swift.Range<Int>, with text: String, movesCaret: Bool = false) {
        let offsets = CharacterOffsets(buffer.text)
        scui_text_buffer_replace(
            textBuffer, offsets.character(range.lowerBound), offsets.character(range.upperBound), text, movesCaret ? 1 : 0
        )
    }
}

/// GTK counts characters in code points, the core in UTF-16 code units. / GTK 以 code point 計字元,core 以 UTF-16 碼元計。
struct CharacterOffsets {
    /// The UTF-16 offset of each code point, and of the end; `nil` when every one is a single unit.
    /// 每個 code point 與結尾的 UTF-16 位移;每個都只有一個碼元時為 `nil`。
    private var starts: [Int]?

    init(_ text: String) {
        guard text.utf16.count != text.unicodeScalars.count else { return }
        var starts = [0]
        for scalar in text.unicodeScalars { starts.append(starts.last! + UTF16.width(scalar)) }
        self.starts = starts
    }

    func utf16(_ character: Int) -> Int {
        guard let starts else { return character }
        return starts[min(character, starts.count - 1)]
    }

    func character(_ utf16: Int) -> Int32 {
        guard let starts else { return Int32(utf16) }
        var low = 0
        var high = starts.count - 1
        while low < high {
            let middle = (low + high) / 2
            if starts[middle] < utf16 { low = middle + 1 } else { high = middle }
        }
        return Int32(low)
    }
}

extension scui_text_style {
    init(_ style: AttributedTextStyle) {
        func rgba(_ color: SwiftCrossUI.Color.Resolved?) -> GdkRGBA {
            guard let color else { return GdkRGBA() }
            return GdkRGBA(red: color.red, green: color.green, blue: color.blue, alpha: color.opacity)
        }
        self.init()
        size = style.font.pointSize
        weight = Int32(style.font.weight.gtkWeight)
        italic = style.font.isItalic ? 1 : 0
        monospaced = style.font.design == .monospaced ? 1 : 0
        has_foreground = style.foregroundColor == nil ? 0 : 1
        foreground = rgba(style.foregroundColor)
        has_background = style.backgroundColor == nil ? 0 : 1
        background = rgba(style.backgroundColor)
        underline = style.underline == nil ? 0 : 1
        has_underline_color = style.underline?.color == nil ? 0 : 1
        underline_color = rgba(style.underline?.color)
        strikethrough = style.strikethrough == nil ? 0 : 1
        has_strikethrough_color = style.strikethrough?.color == nil ? 0 : 1
        strikethrough_color = rgba(style.strikethrough?.color)
    }
}

extension AttributedTextStyle {
    init(_ style: scui_text_style) {
        func color(_ isSet: Int32, _ color: GdkRGBA) -> SwiftCrossUI.Color.Resolved? {
            isSet == 0 ? nil : .init(red: color.red, green: color.green, blue: color.blue, opacity: color.alpha)
        }
        self.init(
            font: SwiftCrossUI.Font.Resolved(
                pointSize: style.size,
                lineHeight: style.size,
                // Semibold and bold are the same number here. / semibold 與 bold 在這裡是同一個數字。
                weight: style.weight == SwiftCrossUI.Font.Weight.bold.gtkWeight
                    ? .bold : SwiftCrossUI.Font.Weight.allCases.first { $0.gtkWeight == Int(style.weight) } ?? .regular,
                design: style.monospaced == 0 ? .default : .monospaced,
                isItalic: style.italic != 0
            ),
            foregroundColor: color(style.has_foreground, style.foreground),
            backgroundColor: color(style.has_background, style.background),
            underline: style.underline == 0
                ? nil : AttributedTextLine(color: color(style.has_underline_color, style.underline_color)),
            strikethrough: style.strikethrough == 0
                ? nil : AttributedTextLine(color: color(style.has_strikethrough_color, style.strikethrough_color))
        )
    }
}

extension SwiftCrossUI.Font.Weight {
    /// The CSS weight that looks like this one does on AppKit. Bold is 700 and not one step above it, as the numbers
    /// below it are: 700 is the bold face, and semibold has none of its own in most fonts.
    /// 外觀與 AppKit 上該字重相近的 CSS 字重。bold 是 700,而不像其下各級那樣再高一級:700 就是粗體字面，多數字型沒有獨立的 semibold。
    var gtkWeight: Int {
        switch self {
            case .ultraLight: 200
            case .thin: 300
            case .light: 400
            case .regular: 500
            case .medium: 600
            case .semibold, .bold: 700
            case .heavy: 800
            case .black: 900
        }
    }
}
