import DebugFeatures
import Foundation

/// A control for editing multiline text, plain or attributed.
/// 編輯多行文字的控制項，純文字或帶屬性皆可。
public struct TextEditor: ElementaryView {
    enum Source {
        case plain(Binding<String>)
        case attributed(Binding<AttributedString>, Binding<AttributedTextSelection>?)
    }

    /// The editor's content.
    var source: Source

    /// Creates a text editor.
    ///
    /// - Parameter text: The editor's content.
    public init(text: Binding<String>) {
        source = .plain(text)
    }

    /// Creates a text editor that keeps the attributes of its text, as SwiftUI's does.
    ///
    /// It shows and edits the attributes of ``Foundation/AttributeScopes/SwiftCrossUIAttributes``: font, foreground and
    /// background colour, underline and strikethrough. Typed text takes the attributes of the text around it, and
    /// attributes the editor does not show stay on the characters that have them. Control-B, Control-I and Control-U
    /// (Command on Apple platforms) toggle bold, italic and underline.
    ///
    /// 建立一個會保留文字屬性的文字編輯器，同 SwiftUI。它顯示並編輯 ``Foundation/AttributeScopes/SwiftCrossUIAttributes`` 的屬性：字型、前景與
    /// 背景顏色、底線、刪除線。輸入的文字沿用周圍文字的屬性，編輯器不顯示的屬性則留在原本的字元上。Control-B、Control-I 與 Control-U(Apple 平台為
    /// Command)切換粗體、斜體與底線。
    ///
    /// - Parameters:
    ///   - text: The editor's content.
    ///   - selection: The selection, which also holds the attributes of the text typed next.
    ///     選取，其中也含接下來輸入的文字的屬性。
    public init(text: Binding<AttributedString>, selection: Binding<AttributedTextSelection>? = nil) {
        source = .attributed(text, selection)
    }

    /// The controller of an attributed editor lives as long as its widget. / 帶屬性編輯器的 controller 與其 widget 同壽命。
    struct Children: ViewGraphNodeChildren {
        let widgets: [AnyWidget] = []
        let erasedNodes: [ErasedViewGraphNode] = []
        let controller = AttributedTextEditorController()
    }

    public func children<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> any ViewGraphNodeChildren {
        Children()
    }

    func asWidget<Backend: BaseAppBackend>(backend: Backend) -> Backend.Widget {
        if case .attributed = source, let capable = backend as? any BackendFeatures.AttributedTextEditors {
            func create<B: BackendFeatures.AttributedTextEditors>(_ backend: B) -> Backend.Widget {
                backend.createAttributedTextEditor() as! Backend.Widget
            }
            return create(capable)
        }
        return backend.createTextEditor()
    }

    public func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: any ViewGraphNodeChildren,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        if case .attributed(let text, let selection) = source,
           let width = proposedSize.width, width.isFinite, proposedSize.height == nil,
           let editor = AttributedEditor(widget, backend: backend)
        {
            // Only the control knows how tall lines of several fonts are, so it has the text first.
            // 含多種字型的行有多高只有控制項知道，所以先把文字給它。
            sync(text, selection, with: (children as! Children).controller, editor: editor, environment: environment)
            let width = max(1, LayoutSystem.roundSize(width))
            return .leafView(size: ViewSize(Double(width), Double(editor.height(width: width))))
        }
        return computeLayout(widget, proposedSize: proposedSize, environment: environment, backend: backend)
    }

    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        // Avoid evaluating the binding multiple times
        let content =
            switch source {
                case .plain(let text): text.wrappedValue
                case .attributed(let text, _): String(text.wrappedValue.characters)
            }

        let size: ViewSize
        if proposedSize == .unspecified {
            size = ViewSize(10, 10)
        } else if let width = proposedSize.width, proposedSize.height == nil {
            // See ``Text``'s computeLayout for a more details on why we clamp
            // the width to be positive.
            let idealSize = backend.size(
                of: content,
                whenDisplayedIn: widget,
                // For text, an infinite proposal is the same as an unspecified
                // proposal, and this works nicer with most backends than converting
                // .infinity to a large integer (which is the alternative).
                proposedWidth: width == .infinity ? nil : max(1, LayoutSystem.roundSize(width)),
                proposedHeight: nil,
                environment: environment
            )
            size = ViewSize(
                max(width, Double(idealSize.x)),
                Double(idealSize.y)
            )
        } else {
            size = proposedSize.replacingUnspecifiedDimensions(by: ViewSize(10, 10))
        }

        return ViewLayoutResult.leafView(size: size)
    }

    public func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: any ViewGraphNodeChildren,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        switch source {
            case .plain(let text):
                commitPlain(text, to: widget, environment: environment, backend: backend)
            case .attributed(let text, let selection):
                let controller = (children as! Children).controller
                if let editor = AttributedEditor(widget, backend: backend) {
                    sync(text, selection, with: controller, editor: editor, environment: environment)
                } else {
                    commitWithoutAttributes(text, to: widget, controller: controller, environment: environment, backend: backend)
                }
        }

        LongPressTextSelectionSupport.update(
            widget, kind: .textEditor, backend: backend, environment: environment
        )
        backend.setSize(of: widget, to: layout.size.vector)
    }

    func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        commit(widget, children: Children(), layout: layout, environment: environment, backend: backend)
    }

    private func sync(
        _ text: Binding<AttributedString>,
        _ selection: Binding<AttributedTextSelection>?,
        with controller: AttributedTextEditorController,
        editor: AttributedEditor,
        environment: EnvironmentValues
    ) {
        // Its default colour comes first: the look of the text depends on it. / 先設定預設顏色：文字的外觀取決於它。
        editor.update(environment, controller.handlers)
        controller.sync(
            text: text.wrappedValue,
            selection: selection?.wrappedValue,
            environment: environment,
            surface: editor,
            writeText: { text.wrappedValue = $0 },
            writeSelection: selection.map { selection in { selection.wrappedValue = $0 } }
        )
        environment.attributedTextEditorInspector?.read = { [weak controller] in
            guard let controller else { return nil }
            return AttributedTextEditorInspector.State(
                text: editor.text,
                selection: editor.selection,
                styles: editor.styles,
                wantedStyles: controller.wantedRuns,
                height: { editor.height(width: $0) }
            )
        }
    }

    /// An editor that shows the characters only, for a backend outside the shipped ones. The attributes stay in the
    /// binding. / 只顯示字元的編輯器，供已發布範圍以外的 backend 使用。屬性留在 binding 中。
    private func commitWithoutAttributes<Backend: BaseAppBackend>(
        _ text: Binding<AttributedString>,
        to widget: Backend.Widget,
        controller: AttributedTextEditorController,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        logger.warnOnce("\(type(of: backend)) shows an attributed TextEditor without its attributes")
        backend.updateTextEditor(widget, environment: environment) { _ in controller.textChanged(isUndo: false) }
        controller.sync(
            text: text.wrappedValue,
            selection: nil,
            environment: environment,
            surface: PlainEditor(widget: widget, backend: backend),
            writeText: { text.wrappedValue = $0 },
            writeSelection: nil
        )
    }

    private func commitPlain<Backend: BaseAppBackend>(
        _ text: Binding<String>,
        to widget: Backend.Widget,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        // Avoid evaluating the binding multiple times
        let content = text.wrappedValue

        backend.updateTextEditor(widget, environment: environment) { newValue in
            // We perform this check to catch backends that cause unnecessary
            // binding writes, but not unconditionally, because comparing text
            // may often be more expensive than just avoiding the additional
            // write at the backend level. These additional writes are often the
            // result of the handler being triggered when we call
            // backend.setContent(ofTextEditor:to:)
            //
            // On `SCUI_DEBUG` rather than `#if DEBUG`, for the reasons set out
            // at the matching check in `TextField.swift`.
            //
            // 改以 `SCUI_DEBUG` 為條件、而非 `#if DEBUG`，理由詳見 `TextField.swift` 中對應的
            // 檢查。
            if DebugFeatures.isEnabled, text.wrappedValue == newValue {
                logger.warning(
                    """
                    Unnecessary write to text Binding of TextEditor detected, \
                    please open an issue at \(Meta.issueReportingURL) \
                    so we can fix it for \(type(of: backend)).
                    """
                )
            }
            text.wrappedValue = newValue
        }
        if text.wrappedValue != backend.getContent(ofTextEditor: widget) {
            backend.setContent(ofTextEditor: widget, to: content)
        }
    }
}

/// Reads the control of the attributed ``TextEditor`` it is in the environment of, for a test that must not take the
/// binding's word for what is shown. / 讀取其環境所在之帶屬性 ``TextEditor`` 的控制項，供不能只憑 binding 判斷畫面內容的測試使用。
@_spi(Backends) @MainActor
public final class AttributedTextEditorInspector {
    public struct State {
        public var text: String
        /// In UTF-16 code units, as every range here. / 以 UTF-16 碼元計，此處每個範圍皆同。
        public var selection: Range<Int>
        /// What the control has. / 控制項擁有的外觀。
        public var styles: [AttributedTextRun]
        /// What it should have. / 控制項應有的外觀。
        public var wantedStyles: [AttributedTextRun]
        public var height: (_ width: Int) -> Int
    }

    /// `nil` until there is a control. / 有控制項之前為 `nil`。
    public internal(set) var read: (() -> State?)?

    public init() {}
}

extension EnvironmentValues {
    @_spi(Backends)
    @Entry public var attributedTextEditorInspector: AttributedTextEditorInspector? = nil
}

/// One widget of a backend with ``BackendFeatures/AttributedTextEditors``. / 具 ``BackendFeatures/AttributedTextEditors`` 的 backend 的一個 widget。
@MainActor
struct AttributedEditor: AttributedTextSurface {
    let update: (EnvironmentValues, AttributedTextEditorHandlers) -> Void
    private let getHeight: (Int) -> Int
    private let getText: () -> String
    private let getSelection: () -> Range<Int>
    private let getIsComposing: () -> Bool
    private let getStyles: () -> [AttributedTextRun]
    private let replace: (Range<Int>, String) -> Void
    private let style: ([AttributedTextRun]) -> Void
    private let styleTyping: (AttributedTextStyle) -> Void
    private let select: (Range<Int>) -> Void

    init?<Backend: BaseAppBackend>(_ widget: Backend.Widget, backend: Backend) {
        guard let capable = backend as? any BackendFeatures.AttributedTextEditors else { return nil }
        self.init(anyWidget: widget, capable)
    }

    private init<Backend: BackendFeatures.AttributedTextEditors>(anyWidget: Any, _ backend: Backend) {
        let widget = anyWidget as! Backend.Widget
        update = { backend.updateAttributedTextEditor(widget, environment: $0, handlers: $1) }
        getHeight = { backend.attributedTextEditorHeight(widget, width: $0) }
        getText = { backend.attributedTextEditorText(widget) }
        getSelection = { backend.attributedTextEditorSelection(widget) }
        getIsComposing = { backend.attributedTextEditorIsComposing(widget) }
        getStyles = { backend.attributedTextEditorStyles(widget) }
        replace = { backend.replaceAttributedTextEditorText(widget, in: $0, with: $1) }
        style = { backend.setAttributedTextEditorStyles(widget, $0) }
        styleTyping = { backend.setAttributedTextEditorTypingStyle(widget, $0) }
        select = { backend.setAttributedTextEditorSelection(widget, to: $0) }
    }

    var text: String { getText() }
    var selection: Range<Int> { getSelection() }
    var isComposing: Bool { getIsComposing() }
    var styles: [AttributedTextRun] { getStyles() }
    func height(width: Int) -> Int { getHeight(width) }
    func replaceText(in range: Range<Int>, with text: String) { replace(range, text) }
    func setStyles(_ runs: [AttributedTextRun]) { style(runs) }
    func setTypingStyle(_ style: AttributedTextStyle) { styleTyping(style) }
    func setSelection(_ range: Range<Int>) { select(range) }
}

/// A plain text editor's widget: no attributes, and a caret that is always at the end.
/// 純文字編輯器的 widget:沒有屬性，插入點永遠在結尾。
@MainActor
private struct PlainEditor<Backend: BaseAppBackend>: AttributedTextSurface {
    let widget: Backend.Widget
    let backend: Backend

    var text: String { backend.getContent(ofTextEditor: widget) }
    var selection: Range<Int> { text.utf16.count..<text.utf16.count }
    var isComposing: Bool { false }
    func replaceText(in range: Range<Int>, with new: String) {
        let units = Array(text.utf16)
        backend.setContent(
            ofTextEditor: widget,
            to: String(decoding: units[..<range.lowerBound] + Array(new.utf16) + units[range.upperBound...], as: UTF16.self)
        )
    }
    func setStyles(_ runs: [AttributedTextRun]) {}
    func setTypingStyle(_ style: AttributedTextStyle) {}
    func setSelection(_ range: Range<Int>) {}
}
