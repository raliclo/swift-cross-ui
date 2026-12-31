import CWinRT
import Foundation
@_spi(Backends) import SwiftCrossUI
import UWP
@_spi(WinRTInternal) import WindowsFoundation
@_spi(WinRTInternal) import WinUI
import WinUIInterop

extension WinUIBackend: BackendFeatures.AttributedTextEditors {
    public func createAttributedTextEditor() -> Widget {
        let editor = AttributedRichEditBox()
        editor.prepare()
        configureTextEditor(editor)
        // Applying its template, the control gives its font family and size to all of the text.
        // 控制項套用 template 時，會把自己的字型與大小套用到整段文字。
        editor.loaded.addHandler { [weak editor] _, _ in
            let handlers = editor?.handlers
            MainActor.assumeIsolated { handlers?.lookLost() }
        }
        return editor
    }

    public func updateAttributedTextEditor(
        _ editor: Widget,
        environment: EnvironmentValues,
        handlers: AttributedTextEditorHandlers
    ) {
        let editor = editor as! AttributedRichEditBox
        editor.handlers = handlers
        editor.environment = environment
        let font = environment.resolvedFont
        if font != editor.appliedFont {
            // The control gives its own font to text that has another. / 控制項會把自己的字型套用到帶有其他字型的文字上。
            let styles = editor.appliedFont == nil ? [] : attributedTextEditorStyles(editor)
            environment.apply(to: editor)
            editor.appliedFont = font
            setAttributedTextEditorStyles(editor, styles)
        } else {
            environment.apply(to: editor)
        }
        updateInputScope(of: editor, environment: environment)
        updateKeyboardTraits(of: editor, environment: environment)
    }

    public func attributedTextEditorText(_ editor: Widget) -> String {
        (editor as! AttributedRichEditBox).text
    }

    public func replaceAttributedTextEditorText(_ editor: Widget, in range: Range<Int>, with text: String) {
        let editor = editor as! AttributedRichEditBox
        editor.withoutReporting { editor.replace(range, with: text) }
        editor.steps.record(editor.text, fromApp: true)
    }

    public func setAttributedTextEditorStyles(_ editor: Widget, _ runs: [AttributedTextRun]) {
        guard !runs.isEmpty else { return }
        let editor = editor as! AttributedRichEditBox
        editor.withoutReporting {
            _ = scui_rich_edit_begin_updates(editor.box)
            for run in runs {
                var style = editor.richStyle(run.style)
                let result = scui_rich_edit_set_style(
                    editor.box, Int32(run.range.lowerBound), Int32(run.range.upperBound), &style
                )
                AttributedRichEditBox.check(result, "style")
            }
            _ = scui_rich_edit_end_updates(editor.box)
        }
    }

    public func setAttributedTextEditorTypingStyle(_ editor: Widget, _ style: AttributedTextStyle) {
        let editor = editor as! AttributedRichEditBox
        var style = editor.richStyle(style)
        editor.withoutReporting {
            AttributedRichEditBox.check(scui_rich_edit_set_typing_style(editor.box, &style), "typing style")
        }
    }

    public func attributedTextEditorStyles(_ editor: Widget) -> [AttributedTextRun] {
        let editor = editor as! AttributedRichEditBox
        final class Runs {
            var runs: [(Range<Int>, scui_rich_text_style)] = []
        }
        let result = Runs()
        let length = Int32(editor.text.utf16.count)
        let status = scui_rich_edit_each_style(
            editor.box, length,
            { context, start, end, style in
                Unmanaged<Runs>.fromOpaque(context!).takeUnretainedValue().runs
                    .append((Int(start)..<Int(end), style!.pointee))
            },
            Unmanaged.passUnretained(result).toOpaque()
        )
        AttributedRichEditBox.check(status, "styles")
        return result.runs.map { AttributedTextRun(range: $0.0, style: editor.style($0.1)) }
    }

    public func attributedTextEditorSelection(_ editor: Widget) -> Range<Int> {
        (editor as! AttributedRichEditBox).selection
    }

    public func setAttributedTextEditorSelection(_ editor: Widget, to range: Range<Int>) {
        let editor = editor as! AttributedRichEditBox
        editor.withoutReporting { editor.selection = range }
    }

    public func attributedTextEditorIsComposing(_ editor: Widget) -> Bool {
        (editor as! AttributedRichEditBox).isComposing
    }

    /// A RichEditBox measured at a width other than its own answers for lines it has not broken again (40 high at 2000 and
    /// at 160 on Windows, 2026-12-31), so a TextBlock with the same runs is measured, as a plain editor's text is.
    /// RichEditBox 以非自身的寬度量測時不會重新換行(2026-12-31 在 Windows 上，寬 2000 與 160 都回答高 40),
    /// 所以改量測帶有相同各段外觀的 TextBlock,與純文字編輯器的做法相同。
    public func attributedTextEditorHeight(_ editor: Widget, width: Int) -> Int {
        let editor = editor as! AttributedRichEditBox
        let text = editor.text
        let block = TextBlock()
        block.textWrapping = .wrap
        block.isTextScaleFactorEnabled = false
        let characters = Array(text.utf16)
        func add(_ text: String, _ font: SwiftCrossUI.Font.Resolved) {
            let run = Run()
            run.text = text
            run.fontSize = font.pointSize
            run.fontWeight.weight = font.winUIFontWeight
            run.fontStyle = font.isItalic ? .italic : .normal
            if font.design == .monospaced { run.fontFamily = FontFamily("Consolas") }
            block.inlines.append(run)
        }
        let runs = attributedTextEditorStyles(editor)
        for run in runs {
            let range = run.range.clamped(to: 0..<characters.count)
            add(String(decoding: characters[range], as: UTF16.self), run.style.font)
        }
        // An empty last line is a line as well. / 空的最後一行也是一行。
        if text.isEmpty || text.hasSuffix("\n"), let font = runs.last?.style.font ?? editor.environment?.resolvedFont {
            add("\u{200B}", font)
        }
        try? block.measure(WindowsFoundation.Size(width: Float(width), height: .infinity))
        let border = editor.borderThickness
        return Int((Double(block.desiredSize.height) + border.top + border.bottom).rounded(.up))
    }
}

/// The control of a ``TextEditor`` with an `AttributedString`: a `RichEditBox`, which swift-winui does not project, made
/// and driven by `rich_edit.cpp`. To Swift it is a `Control`, so it is aggregated as one and can override what one can.
///
/// 帶 `AttributedString` 的 ``TextEditor`` 的控制項:swift-winui 沒有投影的 `RichEditBox`,由 `rich_edit.cpp` 建立與操作。對 Swift 而言它是
/// `Control`,因此以 Control 的方式聚合，可以覆寫 Control 能覆寫的東西。
final class AttributedRichEditBox: WinUI.Control, TextBoxProtocol {
    var handlers: AttributedTextEditorHandlers?
    var environment: EnvironmentValues?
    var appliedFont: SwiftCrossUI.Font.Resolved?
    /// The control's own history takes a change of look as a step, so it is off and this one is used.
    /// 控制項自己的歷史會把外觀變更當成一步，所以將它關閉，改用這一份。
    var steps = TextUndoSteps("")
    private(set) var isComposing = false
    private var isReporting = true
    private(set) var box: UnsafeMutableRawPointer!

    override init() {
        var made: UnsafeMutableRawPointer?
        super.init(composing: __IMPL_Microsoft_UI_Xaml_Controls.ControlBridge.Composable.self) { outer, inner in
            var box: UnsafeMutableRawPointer?
            let result: ComPtr<C_IInspectable>? = ComPtrs.initialize(to: C_IInspectable.self) { innerAbi in
                let outerAbi = outer?.toIInspectableABI { UnsafeMutableRawPointer($0) }
                let status = scui_rich_edit_create(outerAbi, &innerAbi, &box)
                precondition(status >= 0, "RichEditBox could not be made: \(String(UInt32(bitPattern: status), radix: 16))")
            }
            made = box
            let object = WindowsFoundation.IInspectable(result!)
            inner = object
            // Asked of `inner` and not of the box, which would ask this object, not made yet.
            // 向 `inner` 而非 box 查詢;box 會來問這個尚未建立完成的物件。
            // swiftlint:disable:next force_try
            return try! object.QueryInterface()
        }
        box = made
    }

    private final class Link {
        weak var editor: AttributedRichEditBox?
    }

    func prepare() {
        let link = Link()
        link.editor = self
        let status = scui_rich_edit_prepare(
            box,
            { context, event in
                Unmanaged<Link>.fromOpaque(context!).takeUnretainedValue().editor?.happened(Int(event))
            },
            { Unmanaged<Link>.fromOpaque($0!).release() },
            Unmanaged.passRetained(link).toOpaque()
        )
        Self.check(status, "events")
    }

    /// A failure is said once for each operation. / 每種操作的失敗只說一次。
    static func check(_ status: Int32, _ operation: String) {
        guard status < 0, reported.insert(operation).inserted else { return }
        logger.warning(
            "RichEditBox failed",
            metadata: ["operation": "\(operation)", "hresult": "\(String(UInt32(bitPattern: status), radix: 16))"]
        )
    }
    nonisolated(unsafe) private static var reported: Set<String> = []

    func withoutReporting(_ body: () -> Void) {
        let was = isReporting
        isReporting = false
        defer { isReporting = was }
        body()
    }

    private func happened(_ event: Int) {
        let handlers = handlers
        switch event {
            case Int(SCUI_RICH_EDIT_TEXT):
                // Raised later, also for what the app or a change of look did; the core finds nothing new then.
                // 事後才引發，app 或外觀變更造成的也會引發;那時 core 找不到新內容。
                steps.record(text)
                MainActor.assumeIsolated { handlers?.textChanged(false) }
            case Int(SCUI_RICH_EDIT_SELECTION):
                guard isReporting else { return }
                MainActor.assumeIsolated { handlers?.selectionChanged() }
            case Int(SCUI_RICH_EDIT_PASTE):
                clipboard(SCUI_RICH_EDIT_PASTE_TEXT)
            case Int(SCUI_RICH_EDIT_COMPOSITION_STARTED):
                isComposing = true
            default:
                isComposing = false
                MainActor.assumeIsolated { handlers?.textChanged(false) }
        }
    }

    // MARK: Text / 文字

    var text: String {
        var characters: UnsafeMutablePointer<wchar_t>?
        var length: Int32 = 0
        Self.check(scui_rich_edit_get_text(box, &characters, &length), "text")
        guard let characters else { return "" }
        defer { free(characters) }
        return String(decoding: UnsafeBufferPointer(start: characters, count: Int(length)), as: UTF16.self)
    }

    func replace(_ range: Range<Int>, with text: String) {
        let characters = Array(text.utf16)
        let status = characters.withUnsafeBufferPointer { buffer in
            scui_rich_edit_replace(
                box, Int32(range.lowerBound), Int32(range.upperBound), buffer.baseAddress, Int32(buffer.count)
            )
        }
        Self.check(status, "replace")
    }

    var selection: Range<Int> {
        get {
            var start: Int32 = 0
            var end: Int32 = 0
            Self.check(scui_rich_edit_get_selection(box, &start, &end), "selection")
            // It can reach past the end mark of the last paragraph. / 它可以超過最後一段的結尾標記。
            let length = Int32(text.utf16.count)
            return Int(min(start, length))..<Int(min(max(start, end), length))
        }
        set {
            Self.check(
                scui_rich_edit_set_selection(box, Int32(newValue.lowerBound), Int32(newValue.upperBound)), "select"
            )
        }
    }

    private var storedInputScope: InputScope?
    var inputScope: InputScope! {
        get { storedInputScope }
        set {
            storedInputScope = newValue
            let abi: UnsafeMutablePointer<__x_ABI_CMicrosoft_CUI_CXaml_CInput_CIInputScope>? = newValue?._getABI()
            Self.check(scui_rich_edit_set_input_scope(box, abi), "input scope")
        }
    }

    // MARK: Look / 外觀

    /// RichEdit draws no transparent text, so a colour that is not opaque is mixed with the theme's background.
    /// RichEdit 不畫透明文字，所以不完全不透明的顏色會與佈景主題的背景混合。
    private func argb(_ color: SwiftCrossUI.Color.Resolved) -> UInt32 {
        let background: Float = environment?.colorScheme == .dark ? 32 / 255 : 1
        func byte(_ value: Float) -> UInt32 {
            UInt32((min(max(value * color.opacity + background * (1 - color.opacity), 0), 1) * 255).rounded())
        }
        return 0xFF00_0000 | byte(color.red) << 16 | byte(color.green) << 8 | byte(color.blue)
    }

    private func color(_ argb: UInt32) -> SwiftCrossUI.Color.Resolved {
        func part(_ shift: UInt32) -> Float { Float(argb >> shift & 0xFF) / 255 }
        return .init(red: part(16), green: part(8), blue: part(0), opacity: part(24))
    }

    /// The text's colour where it has none: the theme's TextFillColorPrimary, or -Disabled, as a TextBox shows it.
    /// 文字未指定顏色時的顏色：佈景主題的 TextFillColorPrimary 或 -Disabled,與 TextBox 相同。
    private var defaultColor: UInt32 {
        guard let current = environment else { return 0xFF00_0000 }
        nonisolated(unsafe) let environment = current
        let color: SwiftCrossUI.Color.Resolved = MainActor.assumeIsolated {
            if environment.isEnabled, let chosen = environment.foregroundColor {
                return chosen.resolve(in: environment)
            }
            let level: Float = environment.colorScheme == .dark ? 1 : 0
            let opacity: Float =
                environment.isEnabled ? (environment.colorScheme == .dark ? 1 : 0.894) : 0.363
            return .init(red: level, green: level, blue: level, opacity: opacity)
        }
        return argb(color)
    }

    private static let patterns: [(SwiftCrossUI.Text.LineStyle.Pattern, Int32)] = [
        (.solid, 2), (.dot, 5), (.dash, 6), (.dashDot, 7), (.dashDotDot, 8),
    ]

    func richStyle(_ style: AttributedTextStyle) -> scui_rich_text_style {
        var rich = scui_rich_text_style()
        rich.size = Float(style.font.pointSize)
        rich.weight = Int32(style.font.winUIFontWeight)
        rich.italic = style.font.isItalic ? 1 : 0
        rich.monospaced = style.font.design == .monospaced ? 1 : 0
        rich.underline = style.underline.map { line in
            Self.patterns.first { $0.0 == line.pattern }?.1 ?? 2
        } ?? 1
        rich.strikethrough = style.strikethrough == nil ? 0 : 1
        rich.foreground = style.foregroundColor.map(argb) ?? defaultColor
        rich.has_background = style.backgroundColor == nil ? 0 : 1
        rich.background = style.backgroundColor.map(argb) ?? 0
        return rich
    }

    func style(_ rich: scui_rich_text_style) -> AttributedTextStyle {
        func weight(_ weight: SwiftCrossUI.Font.Weight) -> Int32 {
            let font = SwiftCrossUI.Font.Resolved(
                pointSize: 1, lineHeight: 1, weight: weight, design: .default, isItalic: false
            )
            return Int32(font.winUIFontWeight)
        }
        return AttributedTextStyle(
            font: SwiftCrossUI.Font.Resolved(
                pointSize: Double(rich.size),
                lineHeight: Double(rich.size),
                weight: SwiftCrossUI.Font.Weight.allCases.min {
                    abs(weight($0) - rich.weight) < abs(weight($1) - rich.weight)
                }!,
                design: rich.monospaced == 0 ? .default : .monospaced,
                isItalic: rich.italic == 1
            ),
            foregroundColor: rich.foreground == defaultColor ? nil : color(rich.foreground),
            backgroundColor: rich.has_background == 0 ? nil : color(rich.background),
            underline: rich.underline <= 1
                ? nil
                : AttributedTextLine(pattern: Self.patterns.first { $0.1 == rich.underline }?.0 ?? .solid),
            strikethrough: rich.strikethrough == 1 ? AttributedTextLine() : nil
        )
    }

    // MARK: Commands / 指令

    func undo() { show(steps.undo()) }
    func redo() { show(steps.redo()) }

    private func show(_ step: String?) {
        guard let step, !isComposing else { return }
        let change = TextChange(from: text, to: step, caret: nil)
        withoutReporting {
            replace(change.old, with: change.inserted(in: step))
            selection = change.new.upperBound..<change.new.upperBound
        }
        let handlers = handlers
        MainActor.assumeIsolated { handlers?.textChanged(true) }
    }

    func clipboard<Command: BinaryInteger>(_ command: Command) {
        Self.check(scui_rich_edit_clipboard(box, Int32(command)), "clipboard")
    }

    func deleteSelection() { replace(selection, with: "") }
    func selectAll() { selection = 0..<text.utf16.count }

    override func onKeyDown(_ e: KeyRoutedEventArgs!) throws {
        guard let e, perform(key: Int(e.key.rawValue)) else {
            try super.onKeyDown(e)
            return
        }
        e.handled = true
    }

    private func perform(key: Int) -> Bool {
        let modifiers = MainActor.assumeIsolated { WinUIBackend.currentModifiers() }
        guard modifiers.contains(.control), !modifiers.contains(.option) else { return false }
        let handlers = handlers
        switch (key, modifiers.contains(.shift)) {
            case (0x5A, false): undo()
            case (0x5A, true), (0x59, false): redo()
            case (0x42, false): MainActor.assumeIsolated { handlers?.format(.bold) }
            case (0x49, false): MainActor.assumeIsolated { handlers?.format(.italic) }
            case (0x55, false): MainActor.assumeIsolated { handlers?.format(.underline) }
            default: return false
        }
        return true
    }

    // MARK: Long press and drag / 長按拖曳

    /// As ``LongPressTextBox``, with the document finding the character under the pointer.
    /// 與 ``LongPressTextBox`` 相同，但由文件找出指標底下的字元。
    var longPressSelection: (@MainActor (TextDragSelection, TextDragSelectionPhase) -> Void)?
    private var tracker = LongPressSelectionTracker()
    private var anchor = 0
    private var extent = 0

    private func position(_ event: PointerRoutedEventArgs!) -> SIMD2<Double>? {
        guard longPressSelection != nil, let point = try? event.getCurrentPoint(self) else { return nil }
        return SIMD2(Double(point.position.x), Double(point.position.y))
    }

    private static func now() -> Double { ProcessInfo.processInfo.systemUptime }

    override func onPointerPressed(_ e: PointerRoutedEventArgs!) throws {
        try super.onPointerPressed(e)
        guard let point = position(e) else { return }
        tracker.press(at: point, time: Self.now())
        anchor = selection.lowerBound
    }

    override func onPointerMoved(_ e: PointerRoutedEventArgs!) throws {
        if let point = position(e), handle(tracker.move(to: point, time: Self.now()), pointer: e) {
            e.handled = true
        } else {
            try super.onPointerMoved(e)
        }
    }

    override func onPointerReleased(_ e: PointerRoutedEventArgs!) throws {
        var taken = false
        if let point = position(e) {
            for event in tracker.release(at: point, time: Self.now()) { taken = handle(event, pointer: e) || taken }
        }
        if taken {
            try? releasePointerCapture(e.pointer)
            e.handled = true
        } else {
            try super.onPointerReleased(e)
        }
    }

    override func onPointerCaptureLost(_ e: PointerRoutedEventArgs!) throws {
        if tracker.cancel() == .finish { report(.ended) }
        try super.onPointerCaptureLost(e)
    }

    private func handle(_ event: LongPressSelectionTracker.Event, pointer e: PointerRoutedEventArgs!) -> Bool {
        func moveExtent(to point: SIMD2<Double>) {
            let index = scui_rich_edit_index_at(box, Float(point.x), Float(point.y))
            if index >= 0 { extent = min(Int(index), text.utf16.count) }
        }
        switch event {
            case .none, .passThrough:
                return tracker.isSelecting
            case .select(_, let point):
                _ = try? capturePointer(e.pointer)
                extent = anchor
                moveExtent(to: point)
                report(.began)
            case .extend(let point):
                moveExtent(to: point)
                report(.changed)
            case .finish:
                report(.ended)
        }
        return true
    }

    private func report(_ phase: TextDragSelectionPhase) {
        selection = min(anchor, extent)..<max(anchor, extent)
        // Read back, not echoed. / 讀回，而非照抄。
        let range = selection
        let reported =
            extent < anchor
            ? TextDragSelection(anchor: range.upperBound, extent: range.lowerBound)
            : TextDragSelection(anchor: range.lowerBound, extent: range.upperBound)
        let handler = longPressSelection
        MainActor.assumeIsolated { handler?(reported, phase) }
    }
}
