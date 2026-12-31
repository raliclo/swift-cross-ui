import AndroidKit
@_spi(Backends) import SwiftCrossUI
import SwiftJava

/// `Kotlin/AttributedText.kt`: the spans of an editor's text. / `Kotlin/AttributedText.kt`:編輯器文字的 span。
@JavaClass("dev.swiftcrossui.androidbackend.AttributedText")
class KotlinAttributedText: JavaObject {}

extension JavaClass<KotlinAttributedText> {
    @JavaStaticMethod
    func replace(_ view: SwiftEditText?, _ start: Int32, _ end: Int32, _ text: String, _ isFirst: Bool)

    @JavaStaticMethod
    func setStyle(
        _ view: SwiftEditText?, _ start: Int32, _ end: Int32, _ typeface: AndroidKit.Typeface?, _ size: Float,
        _ flags: Int32, _ color: Int32, _ background: Int32, _ underlineColor: Int32
    )

    @JavaStaticMethod
    func styles(_ view: SwiftEditText?) -> [Int32]
}

/// The flags of `AttributedText.kt`. / `AttributedText.kt` 的旗標。
private enum StyleFlag {
    static let underline: Int32 = 1
    static let strikethrough: Int32 = 2
    static let color: Int32 = 4
    static let background: Int32 = 8
    static let underlineColor: Int32 = 16
    static let italic: Int32 = 32
    static let monospaced: Int32 = 64
}

// swiftlint:disable force_try
extension AndroidBackend: BackendFeatures.AttributedTextEditors {
    private static var attributedText: JavaClass<KotlinAttributedText> {
        try! JavaClass<KotlinAttributedText>(environment: env)
    }

    private func field(_ editor: Widget) -> SwiftEditText { editor.as(SwiftEditText.self)! }

    private func hooks(_ field: SwiftEditText) -> AttributedTextInputHooks {
        field.hooksObject(as: AttributedTextInputHooks.self)!
    }

    public func createAttributedTextEditor() -> Widget {
        let field = makeTextInput(hooks: AttributedTextInputHooks())
        field.startAttributedEditing(["Bold", "Italic", "Underline"])
        return field
    }

    public func updateAttributedTextEditor(
        _ editor: Widget,
        environment: EnvironmentValues,
        handlers: AttributedTextEditorHandlers
    ) {
        let field = field(editor)
        hooks(field).handlers = handlers
        // The spans cover the whole text, so the font and colour set here show only in an empty editor.
        // span 涵蓋整段文字，所以此處設定的字型與顏色只在編輯器為空時看得到。
        updateTextField(
            field, placeholder: "", environment: environment, onChange: { _ in }, onSubmit: nil, isMultiline: true
        )
    }

    public func attributedTextEditorText(_ editor: Widget) -> String {
        field(editor).getText().toString()
    }

    public func replaceAttributedTextEditorText(_ editor: Widget, in range: Swift.Range<Int>, with text: String) {
        let field = field(editor)
        let hooks = hooks(field)
        hooks.withoutReporting {
            Self.attributedText.replace(
                field, Int32(range.lowerBound), Int32(range.upperBound), text, !hooks.hasContent
            )
        }
        hooks.hasContent = true
    }

    public func setAttributedTextEditorStyles(_ editor: Widget, _ runs: [AttributedTextRun]) {
        let field = field(editor)
        let density = AndroidBackend.density { field.getResources().getDisplayMetrics().density }
        let attributedText = Self.attributedText
        for run in runs {
            let style = run.style
            var flags: Int32 = 0
            if style.underline != nil { flags |= StyleFlag.underline }
            if style.underline?.color != nil { flags |= StyleFlag.underlineColor }
            if style.strikethrough != nil { flags |= StyleFlag.strikethrough }
            if style.foregroundColor != nil { flags |= StyleFlag.color }
            if style.backgroundColor != nil { flags |= StyleFlag.background }
            attributedText.setStyle(
                field,
                Int32(run.range.lowerBound),
                Int32(run.range.upperBound),
                Self.typeface(for: style.font),
                Float(style.font.pointSize) * density,
                flags,
                style.foregroundColor?.asColorInt() ?? 0,
                style.backgroundColor?.asColorInt() ?? 0,
                style.underline?.color?.asColorInt() ?? 0
            )
        }
    }

    /// Nothing to set: Android has no typing style, and the core styles what was typed when it is reported, before the
    /// frame that would show it. / 無需設定:Android 沒有輸入外觀;輸入的內容在回報時由 core 套用外觀，早於會顯示它的那一幀。
    public func setAttributedTextEditorTypingStyle(_ editor: Widget, _ style: AttributedTextStyle) {}

    public func attributedTextEditorStyles(_ editor: Widget) -> [AttributedTextRun] {
        let field = field(editor)
        let density = AndroidBackend.density { field.getResources().getDisplayMetrics().density }
        let numbers = Self.attributedText.styles(field)
        return stride(from: 0, to: numbers.count, by: 8).map { index in
            let flags = numbers[index + 2]
            func color(_ flag: Int32, _ offset: Int) -> SwiftCrossUI.Color.Resolved? {
                flags & flag == 0 ? nil : .init(fromColorInt: numbers[index + offset])
            }
            let weights: [SwiftCrossUI.Font.Weight] = [
                .ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black,
            ]
            let size = Double(numbers[index + 4]) / 100 / Double(density)
            return AttributedTextRun(
                range: Int(numbers[index])..<Int(numbers[index + 1]),
                style: AttributedTextStyle(
                    font: SwiftCrossUI.Font.Resolved(
                        pointSize: size,
                        lineHeight: size,
                        weight: weights[min(max(Int(numbers[index + 3]) / 100, 1), 9) - 1],
                        design: flags & StyleFlag.monospaced == 0 ? .default : .monospaced,
                        isItalic: flags & StyleFlag.italic != 0
                    ),
                    foregroundColor: color(StyleFlag.color, 5),
                    backgroundColor: color(StyleFlag.background, 6),
                    underline: flags & StyleFlag.underline == 0
                        ? nil : AttributedTextLine(color: color(StyleFlag.underlineColor, 7)),
                    strikethrough: flags & StyleFlag.strikethrough == 0 ? nil : AttributedTextLine()
                )
            )
        }
    }

    public func attributedTextEditorSelection(_ editor: Widget) -> Swift.Range<Int> {
        let field = field(editor)
        // -1 without a caret; the start is the anchor, which can be after the end.
        // 沒有插入點時為 -1;start 是錨點，可能在 end 之後。
        let start = max(0, Int(field.getSelectionStart()))
        let end = max(0, Int(field.getSelectionEnd()))
        return min(start, end)..<max(start, end)
    }

    public func setAttributedTextEditorSelection(_ editor: Widget, to range: Swift.Range<Int>) {
        let field = field(editor)
        hooks(field).withoutReporting { field.setSelection(Int32(range.lowerBound), Int32(range.upperBound)) }
    }

    /// Never: on Android a composition is a span the text itself carries, so its look and the text around it can change
    /// meanwhile. Most keyboards compose every word, and the end of a composition is no change that would be reported.
    /// 永遠為否：在 Android 上，組字是文字自己帶著的 span,期間可以變更它的外觀與周圍的文字。多數鍵盤對每個單字都會組字，而組字結束不是會被回報的變更。
    public func attributedTextEditorIsComposing(_ editor: Widget) -> Bool { false }

    public func attributedTextEditorHeight(_ editor: Widget, width: Int) -> Int {
        let field = field(editor)
        let density = AndroidBackend.density { field.getResources().getDisplayMetrics().density }
        let measureSpec = try! JavaClass<AndroidKit.View.MeasureSpec>(environment: Self.env)
        field.measure(
            measureSpec.makeMeasureSpec(Int32((Float(width) * density).rounded()), measureSpec.EXACTLY),
            measureSpec.UNSPECIFIED
        )
        // Laid out for `width` now, which need not be the width it has. / 此時是以 `width` 排版，未必是它現有的寬度。
        field.requestLayout()
        return Int((Float(field.getMeasuredHeight()) / density).rounded(.up))
    }
}
// swiftlint:enable force_try

/// The hooks of a text editor with an `AttributedString`. / 帶 `AttributedString` 的文字編輯器所用的 hooks。
final class AttributedTextInputHooks: TextInputHooks {
    var handlers: AttributedTextEditorHandlers?
    var hasContent = false

    init() {
        super.init(isSecure: false, hooks: [.onDraw, .selectionChanged, .key])
    }

    override func textEdited(_ view: SwiftEditText, isUndo: Bool) {
        guard isReporting else { return }
        hasContent = true
        let handlers = handlers
        MainActor.assumeIsolated { handlers?.textChanged(isUndo) }
    }

    override func selectionChanged(_ view: SwiftEditText) {
        guard isReporting else { return }
        let handlers = handlers
        MainActor.assumeIsolated { handlers?.selectionChanged() }
    }

    override func formatChosen(_ view: SwiftEditText, index: Int32) {
        let formats: [AttributedTextFormat] = [.bold, .italic, .underline]
        let format = formats[Int(index)]
        let handlers = handlers
        MainActor.assumeIsolated { handlers?.format(format) }
    }

    override func keyEvent(_ view: SwiftEditText, _ event: AndroidView.KeyEvent) -> Bool {
        // Ctrl and no Shift or Alt; KEYCODE_B, _I and _U. / Ctrl,不含 Shift 或 Alt;KEYCODE_B、_I 與 _U。
        let ctrlOnly = event.getMetaState() & 0x1003 == 0x1000
        guard ctrlOnly, let index = [30, 37, 49].firstIndex(of: event.getKeyCode()) else {
            return view.superDispatchKeyEvent(event)
        }
        if event.getAction() == 0 { formatChosen(view, index: Int32(index)) }
        return true
    }
}
