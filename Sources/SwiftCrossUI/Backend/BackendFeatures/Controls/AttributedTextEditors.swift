extension BackendFeatures {
    /// Backend methods for a ``TextEditor`` that edits an `AttributedString`.
    ///
    /// The core owns the text and its attributes; the control shows them. A backend reports that the text, the selection
    /// or the composition changed, and the core reads the control, works out what changed, and sends back only the
    /// ranges whose look must change. So the control needs no formatting of its own: a shortcut or menu item that
    /// formats calls ``AttributedTextEditorHandlers/format`` instead, and formatting that came in with pasted text is
    /// overwritten. No method here may call a handler back, and none may move the caret except where it says so.
    ///
    /// Every range is in UTF-16 code units of ``attributedTextEditorText(_:)``, whose lines end in `\n`.
    ///
    /// 供編輯 `AttributedString` 的 ``TextEditor`` 使用的 backend 方法。文字與屬性由 core 持有，控制項負責顯示。backend 回報文字、選取或組字
    /// 有變動;core 讀取控制項、算出變動，只把外觀必須改變的範圍送回。所以控制項不需要自己的格式功能：會套用格式的快速鍵或選單項目改為呼叫
    /// ``AttributedTextEditorHandlers/format``,隨貼上文字而來的格式會被覆寫。此處的方法都不得回呼 handler,除了明說者以外也不得移動插入點。
    /// 每個範圍都以 ``attributedTextEditorText(_:)`` 的 UTF-16 碼元計，該文字的行以 `\n` 結尾。
    @MainActor
    public protocol AttributedTextEditors: TextEditors {
        /// Creates the control, with the look ``createTextEditor()`` gives. / 建立控制項，外觀與 ``createTextEditor()`` 相同。
        func createAttributedTextEditor() -> Widget

        /// Applies the environment, all but the look of the text itself. / 套用環境，但不含文字本身的外觀。
        func updateAttributedTextEditor(
            _ editor: Widget,
            environment: EnvironmentValues,
            handlers: AttributedTextEditorHandlers
        )

        func attributedTextEditorText(_ editor: Widget) -> String

        /// Replaces characters, as an undoable step where the control has its own undo history.
        /// 取代字元;控制項有自己的復原歷史時，算作可復原的一步。
        func replaceAttributedTextEditorText(_ editor: Widget, in range: Range<Int>, with text: String)

        /// Changes how the ranges look; the rest stays. Not an undoable step. / 變更各範圍的外觀，其餘不變。不是可復原的步驟。
        func setAttributedTextEditorStyles(_ editor: Widget, _ runs: [AttributedTextRun])

        /// How text typed at the caret looks. / 在插入點輸入的文字的外觀。
        func setAttributedTextEditorTypingStyle(_ editor: Widget, _ style: AttributedTextStyle)

        /// How the whole text looks, read from the control and not from what was sent to it.
        /// 整段文字的外觀，從控制項讀取，而不是來自先前送給它的值。
        func attributedTextEditorStyles(_ editor: Widget) -> [AttributedTextRun]

        func attributedTextEditorSelection(_ editor: Widget) -> Range<Int>

        func setAttributedTextEditorSelection(_ editor: Widget, to range: Range<Int>)

        /// Whether an input method is composing, during which the control's text must not be touched.
        /// 輸入法是否正在組字;組字期間不得更動控制項的文字。
        func attributedTextEditorIsComposing(_ editor: Widget) -> Bool

        /// The height of the whole text at `width`. / 整段文字在 `width` 下的高度。
        func attributedTextEditorHeight(_ editor: Widget, width: Int) -> Int
    }
}

/// What a backend reports about an attributed text editor. / backend 對帶屬性文字編輯器的回報。
public struct AttributedTextEditorHandlers: Sendable {
    /// The user changed the text, or a composition ended. `isUndo`: by Undo or Redo.
    /// 使用者變更了文字，或組字結束。`isUndo`:由 Undo 或 Redo 造成。
    public var textChanged: @MainActor (_ isUndo: Bool) -> Void
    /// The caret or the selection moved. / 插入點或選取移動了。
    public var selectionChanged: @MainActor () -> Void
    /// The user asked for a format. / 使用者要求套用格式。
    public var format: @MainActor (AttributedTextFormat) -> Void
    /// The control lost the look it was given, and gets it again. / 控制項失去了設定給它的外觀，需要重新設定。
    public var lookLost: @MainActor () -> Void

    public init(
        textChanged: @escaping @MainActor (_ isUndo: Bool) -> Void,
        selectionChanged: @escaping @MainActor () -> Void,
        format: @escaping @MainActor (AttributedTextFormat) -> Void,
        lookLost: @escaping @MainActor () -> Void
    ) {
        self.textChanged = textChanged
        self.selectionChanged = selectionChanged
        self.format = format
        self.lookLost = lookLost
    }
}

/// A format a keyboard shortcut or an editing menu toggles. / 由快速鍵或編輯選單切換的格式。
public enum AttributedTextFormat: Sendable {
    case bold
    case italic
    case underline
}

/// How a run of an attributed text editor's text looks. / 帶屬性文字編輯器中一段文字的外觀。
public struct AttributedTextStyle: Hashable, Sendable {
    public var font: Font.Resolved
    /// `nil` is the editor's own colour. / `nil` 為編輯器自己的顏色。
    public var foregroundColor: Color.Resolved?
    public var backgroundColor: Color.Resolved?
    public var underline: AttributedTextLine?
    public var strikethrough: AttributedTextLine?

    public init(
        font: Font.Resolved,
        foregroundColor: Color.Resolved? = nil,
        backgroundColor: Color.Resolved? = nil,
        underline: AttributedTextLine? = nil,
        strikethrough: AttributedTextLine? = nil
    ) {
        self.font = font
        self.foregroundColor = foregroundColor
        self.backgroundColor = backgroundColor
        self.underline = underline
        self.strikethrough = strikethrough
    }
}

/// A line under or through text. A control without the pattern or the colour draws a solid line in the text's colour.
/// 文字底下或穿過文字的線。控制項沒有該樣式或顏色時，以文字顏色畫實線。
public struct AttributedTextLine: Hashable, Sendable {
    public var pattern: Text.LineStyle.Pattern
    /// `nil` is the text's colour. / `nil` 為文字的顏色。
    public var color: Color.Resolved?

    public init(pattern: Text.LineStyle.Pattern = .solid, color: Color.Resolved? = nil) {
        self.pattern = pattern
        self.color = color
    }
}

/// A range that looks one way. / 外觀一致的一段範圍。
public struct AttributedTextRun: Hashable, Sendable {
    /// In UTF-16 code units. / 以 UTF-16 碼元計。
    public var range: Range<Int>
    public var style: AttributedTextStyle

    public init(range: Range<Int>, style: AttributedTextStyle) {
        self.range = range
        self.style = style
    }
}
