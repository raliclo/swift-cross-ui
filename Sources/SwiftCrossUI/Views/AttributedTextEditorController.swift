import Foundation

/// The control an ``AttributedTextEditorController`` works on: ``BackendFeatures/AttributedTextEditors`` for one widget.
/// ``AttributedTextEditorController`` 所操作的控制項：單一 widget 的 ``BackendFeatures/AttributedTextEditors``。
@MainActor
protocol AttributedTextSurface {
    var text: String { get }
    var selection: Range<Int> { get }
    var isComposing: Bool { get }
    func replaceText(in range: Range<Int>, with text: String)
    func setStyles(_ runs: [AttributedTextRun])
    func setTypingStyle(_ style: AttributedTextStyle)
    func setSelection(_ range: Range<Int>)
}

/// Keeps an `AttributedString`, its selection and the control that shows them the same.
///
/// The model is the core's. A user's edit is found by comparing the control's text with the model's, and only the
/// characters that differ are replaced in the `AttributedString`, so every attribute elsewhere stays, including ones
/// this framework does not know. An app's change goes the other way in the same manner, so the caret, the undo history
/// and a composition elsewhere in the text are not disturbed.
///
/// 讓 `AttributedString`、其選取與顯示它們的控制項保持一致。模型屬於 core。使用者的編輯以比對控制項文字與模型文字得出，只有相異的字元會在
/// `AttributedString` 中被取代，所以其他位置的每個屬性都會保留，包括本框架不認得的。app 的變更以同樣方式反向進行，因此不會打擾插入點、復原歷史
/// 與文字他處的組字。
@MainActor
final class AttributedTextEditorController {
    /// A range of the control's text and the look it is known to have; `nil` when it is not known.
    /// 控制項文字的一段範圍與已知的外觀;未知時為 `nil`。
    private struct ShownRun {
        var count: Int
        var style: AttributedTextStyle?
    }

    /// What the look of text without attributes depends on besides its font.
    /// 沒有屬性的文字，其外觀除字型外所取決的條件。
    private struct Defaults: Equatable {
        var isEnabled: Bool
        var colorScheme: ColorScheme
        var foregroundColor: Color?
    }

    private(set) var text = AttributedString()
    /// The model's characters, and the control's whenever nothing is pending. / 模型的字元;沒有待處理的變更時也是控制項的字元。
    private(set) var plain = ""
    private(set) var selection = 0..<0
    /// Attributes chosen for what is typed next, until the caret moves. / 為接下來的輸入選定的屬性，直到插入點移動。
    private(set) var typingAttributes: AttributeContainer?

    private var shown: [ShownRun] = []
    private var shownTypingStyle: AttributedTextStyle?
    private var defaults: Defaults?
    private var environment: EnvironmentValues?
    private var surface: (any AttributedTextSurface)?
    private var writeText: ((AttributedString) -> Void)?
    private var writeSelection: ((AttributedTextSelection) -> Void)?
    /// The binding's selection when it was last read or written. / 上次讀取或寫入時 binding 的選取。
    private var lastSelection: AttributedTextSelection?
    private var hasContent = false

    /// Texts the editor has held, for the attributes Undo brings back. / 編輯器曾有的文字，供 Undo 帶回屬性。
    private var past: [String: AttributedString] = [:]
    private var pastOrder: [String] = []
    private var pastCount = 0

    // MARK: From the app / 來自 app

    /// Makes the control show the app's text and selection. Does nothing when it already does.
    /// 讓控制項顯示 app 的文字與選取。已經一致時不做任何事。
    func sync(
        text appText: AttributedString,
        selection appSelection: AttributedTextSelection?,
        environment: EnvironmentValues,
        surface: any AttributedTextSurface,
        writeText: @escaping (AttributedString) -> Void,
        writeSelection: ((AttributedTextSelection) -> Void)?
    ) {
        self.environment = environment
        self.surface = surface
        self.writeText = writeText
        self.writeSelection = writeSelection

        let defaults = Defaults(
            isEnabled: environment.isEnabled,
            colorScheme: environment.colorScheme,
            foregroundColor: environment.foregroundColor
        )
        if defaults != self.defaults {
            self.defaults = defaults
            forgetLook()
            shownTypingStyle = nil
        }

        let normalized = appText.withUnixLineEndings()
        let isFirst = !hasContent
        hasContent = true
        if isFirst || normalized != text {
            show(normalized, on: surface, isFirst: isFirst)
        }
        if let appSelection, appSelection != lastSelection {
            lastSelection = appSelection
            choose(appSelection, in: appText, on: surface)
        } else if appSelection != nil, lastSelection?.offsets(in: text) != [selection] {
            // The app changed the text around the caret and left the selection as it was; its binding follows, after this
            // update. / app 變更了插入點周圍的文字而沒有動選取;在這次更新之後讓它的 binding 跟上。
            environment.backend.runInMainThread { [weak self] in self?.reportSelection() }
        }
        updateStyles()
    }

    private func show(_ new: AttributedString, on surface: any AttributedTextSurface, isFirst: Bool) {
        let newPlain = String(new.characters)
        let old = surface.text
        if !old.hasSameUnits(as: newPlain) {
            let change = TextChange(from: old, to: newPlain, caret: nil)
            surface.replaceText(in: change.old, with: change.inserted(in: newPlain))
            if isFirst || !old.hasSameUnits(as: plain) { shown = [ShownRun(count: old.utf16.count, style: nil)] }
            replaceShown(change.old, count: change.new.count)
            let caret = isFirst ? newPlain.utf16.count..<newPlain.utf16.count : change.moved(selection)
            if surface.selection != caret { surface.setSelection(caret) }
            if selection != caret {
                selection = caret
                typingAttributes = nil
            }
        } else if isFirst {
            shown = [ShownRun(count: newPlain.utf16.count, style: nil)]
            selection = surface.selection
        }
        text = new
        plain = newPlain
        remember()
    }

    private func choose(
        _ appSelection: AttributedTextSelection,
        in appText: AttributedString,
        on surface: any AttributedTextSurface
    ) {
        guard appSelection.storage != .unspecified else {
            typingAttributes = appSelection.explicitTypingAttributes
            return
        }
        let range = appSelection.ranges(in: appText)[0]
        // By character, which "\r\n" and "\n" both are one of. / 以字元計:"\r\n" 與 "\n" 都是一個字元。
        let chosen: Range<Int>
        if appText.utf16.count == text.utf16.count {
            chosen = appText.utf16Range(of: range)
        } else {
            let lower = appText.characters.distance(from: appText.startIndex, to: range.lowerBound)
            let count = appText.characters.distance(from: range.lowerBound, to: range.upperBound)
            let start = text.characters.index(text.startIndex, offsetBy: lower)
            chosen = text.utf16Range(of: start..<text.characters.index(start, offsetBy: count))
        }
        typingAttributes = appSelection.explicitTypingAttributes
        selection = chosen
        if surface.selection != chosen { surface.setSelection(chosen) }
    }

    // MARK: From the user / 來自使用者

    var handlers: AttributedTextEditorHandlers {
        AttributedTextEditorHandlers(
            textChanged: { [weak self] in self?.textChanged(isUndo: $0) },
            selectionChanged: { [weak self] in self?.selectionChanged() },
            format: { [weak self] in self?.format($0) },
            lookLost: { [weak self] in
                self?.forgetLook()
                self?.updateStyles()
            }
        )
    }

    func textChanged(isUndo: Bool) {
        guard hasContent, let surface else { return }
        let newPlain = surface.text
        let caret = surface.selection
        guard !newPlain.hasSameUnits(as: plain) else {
            // A composition that ended as it began, or the selected text replaced with the same text.
            // 組字結束後與開始前相同，或選取的文字被相同的文字取代。
            if caret != selection {
                forgetLook()
                selection = caret
                typingAttributes = nil
                reportSelection()
            }
            updateStyles()
            return
        }
        var change = TextChange(from: plain, to: newPlain, caret: caret.upperBound)
        // What was typed over a selection replaced all of it, even where it came out the same.
        // 覆蓋選取而輸入的內容取代了整個選取，即使有一部分剛好相同。
        if !isUndo, !selection.isEmpty { change.cover(selection) }
        let inserted = change.inserted(in: newPlain)
        let new: AttributedString
        if inserted.isEmpty {
            new = AttributedString()
        } else if isUndo, let before = past[newPlain], String(before.characters).hasSameUnits(as: newPlain) {
            new = AttributedString(before[before.range(utf16: change.new)])
        } else {
            new = AttributedString(
                inserted,
                attributes: typingAttributes ?? text.attributesPassedOn(at: text.range(utf16: change.old))
            )
        }
        text.replaceSubrange(text.range(utf16: change.old), with: new)
        plain = newPlain
        replaceShown(change.old, count: change.new.count)
        // Undo puts back more than the difference shows, in a look only the control knows.
        // 復原放回的內容比差異所顯示的多，其外觀只有控制項知道。
        if isUndo { forgetLook() }
        selection = caret
        if !surface.isComposing { typingAttributes = nil }
        remember()
        updateStyles()
        writeText?(text)
        reportSelection()
    }

    func selectionChanged() {
        guard hasContent, let surface else { return }
        let range = surface.selection
        // A control may move the caret before it says the text changed; that report brings the selection too.
        // 控制項可能先移動插入點，再回報文字變更;那次回報會連同選取一起處理。
        guard range != selection, surface.text.hasSameUnits(as: plain) else { return }
        selection = range
        typingAttributes = nil
        updateTypingStyle()
        reportSelection()
    }

    func format(_ format: AttributedTextFormat) {
        guard hasContent, let environment, environment.isEnabled, let surface, !surface.isComposing else { return }
        var chosen = AttributedTextSelection(storage: .offsets([selection]), typingAttributes: typingAttributes)
        let isOn = chosen.attributes(in: text).allSatisfy { attributes in
            let style = Self.style(of: attributes, in: environment)
            return switch format {
                case .bold: style.font.weight.isBold
                case .italic: style.font.isItalic
                case .underline: style.underline != nil
            }
        }
        text.transformAttributes(in: &chosen) { attributes in
            switch format {
                case .bold:
                    attributes.font = (attributes.font ?? environment.font).weight(isOn ? .regular : .bold)
                case .italic:
                    attributes.font = (attributes.font ?? environment.font).italic(!isOn)
                case .underline:
                    attributes.underlineStyle = isOn ? nil : Text.LineStyle()
            }
        }
        typingAttributes = chosen.explicitTypingAttributes
        remember()
        updateStyles()
        if selection.isEmpty {
            reportSelection()
        } else {
            writeText?(text)
        }
    }

    private func reportSelection() {
        let new = AttributedTextSelection(storage: .offsets([selection]), typingAttributes: typingAttributes)
        guard let writeSelection, new != lastSelection else { return }
        lastSelection = new
        writeSelection(new)
    }

    // MARK: Look / 外觀

    static func style(of attributes: AttributeContainer, in environment: EnvironmentValues) -> AttributedTextStyle {
        func line(_ line: Text.LineStyle?) -> AttributedTextLine? {
            line.map { AttributedTextLine(pattern: $0.pattern, color: $0.color?.resolve(in: environment)) }
        }
        return AttributedTextStyle(
            font: attributes.font?.resolve(in: environment.fontResolutionContext) ?? environment.resolvedFont,
            foregroundColor: attributes.foregroundColor?.resolve(in: environment),
            backgroundColor: attributes.backgroundColor?.resolve(in: environment),
            underline: line(attributes.underlineStyle),
            strikethrough: line(attributes.strikethroughStyle)
        )
    }

    /// The look the text should have, neighbours that look the same joined.
    /// 文字應有的外觀，外觀相同的相鄰段已合併。
    var wantedRuns: [AttributedTextRun] {
        guard let environment else { return [] }
        var runs: [AttributedTextRun] = []
        var start = 0
        for run in text.runs {
            let end = start + text.utf16.distance(from: run.range.lowerBound, to: run.range.upperBound)
            let style = Self.style(of: run.attributes, in: environment)
            if let last = runs.last, last.style == style {
                runs[runs.count - 1].range = last.range.lowerBound..<end
            } else {
                runs.append(AttributedTextRun(range: start..<end, style: style))
            }
            start = end
        }
        return runs
    }

    private func updateStyles() {
        guard let surface, !surface.isComposing else { return }
        var changed: [AttributedTextRun] = []
        var shownRuns = shown[...]
        for run in wantedRuns {
            var position = run.range.lowerBound
            while position < run.range.upperBound, let next = shownRuns.first {
                let end = min(run.range.upperBound, position + next.count)
                if next.style != run.style {
                    if let last = changed.last, last.range.upperBound == position, last.style == run.style {
                        changed[changed.count - 1].range = last.range.lowerBound..<end
                    } else {
                        changed.append(AttributedTextRun(range: position..<end, style: run.style))
                    }
                }
                if end - position == next.count {
                    shownRuns.removeFirst()
                } else {
                    shownRuns[shownRuns.startIndex].count -= end - position
                }
                position = end
            }
        }
        shown = wantedRuns.map { ShownRun(count: $0.range.count, style: $0.style) }
        if !changed.isEmpty { surface.setStyles(changed) }
        updateTypingStyle(force: !changed.isEmpty)
    }

    /// Controls work out their own typing style again when the text around the caret or the caret changes.
    /// 插入點或其周圍文字改變時，控制項會重新算出自己的輸入外觀。
    private func updateTypingStyle(force: Bool = true) {
        guard let surface, let environment, !surface.isComposing else { return }
        let attributes = typingAttributes ?? text.attributesPassedOn(at: text.range(utf16: selection))
        let style = Self.style(of: attributes, in: environment)
        guard force || style != shownTypingStyle else { return }
        shownTypingStyle = style
        surface.setTypingStyle(style)
    }

    private func forgetLook() {
        shown = shown.map { ShownRun(count: $0.count, style: nil) }
    }

    private func replaceShown(_ range: Range<Int>, count: Int) {
        var before: [ShownRun] = []
        var after: [ShownRun] = []
        var start = 0
        for run in shown {
            let end = start + run.count
            if start < range.lowerBound {
                before.append(ShownRun(count: min(end, range.lowerBound) - start, style: run.style))
            }
            if end > range.upperBound {
                after.append(ShownRun(count: end - max(start, range.upperBound), style: run.style))
            }
            start = end
        }
        shown = before + (count > 0 ? [ShownRun(count: count, style: nil)] : []) + after
    }

    // MARK: The past / 過去

    /// The most characters kept for Undo. / 為 Undo 保留的字元上限。
    private static let pastLimit = 1_000_000

    private func remember() {
        if past.updateValue(text, forKey: plain) != nil {
            // The newest look of a text is the one to bring back. / 同一段文字以最新的外觀為準。
            if let index = pastOrder.lastIndex(of: plain) { pastOrder.remove(at: index) }
        } else {
            pastCount += plain.utf8.count
        }
        pastOrder.append(plain)
        while pastOrder.count > 200 || (pastCount > Self.pastLimit && pastOrder.count > 1) {
            let oldest = pastOrder.removeFirst()
            past[oldest] = nil
            pastCount -= oldest.utf8.count
        }
    }
}

/// The one range in which two texts differ, in UTF-16 code units, on character boundaries of both.
/// 兩段文字唯一相異的範圍，以 UTF-16 碼元計，落在兩者的字元邊界上。
@_spi(Backends) public struct TextChange: Equatable {
    public var old: Range<Int>
    public var new: Range<Int>

    init(old: Range<Int>, new: Range<Int>) {
        self.old = old
        self.new = new
    }

    /// `caret`: where the caret is in `new`, if the user made the change. A letter typed among equal letters could have
    /// gone in at any of them; the caret says which. / `caret`:使用者造成變更時，插入點在 `new` 中的位置。在相同字母之間輸入的字母可能
    /// 是其中任何一個;插入點說明是哪一個。
    public init(from oldText: String, to newText: String, caret: Int?) {
        let old = Array(oldText.utf16)
        let new = Array(newText.utf16)
        let shorter = min(old.count, new.count)
        var suffix = 0
        let longestSuffix = min(shorter, caret.map { max(0, new.count - $0) } ?? shorter)
        while suffix < longestSuffix, old[old.count - 1 - suffix] == new[new.count - 1 - suffix] { suffix += 1 }
        var prefix = 0
        while prefix < shorter - suffix, old[prefix] == new[prefix] { prefix += 1 }

        while !Self.isBoundary(prefix, in: oldText) || !Self.isBoundary(prefix, in: newText) { prefix -= 1 }
        while !Self.isBoundary(old.count - suffix, in: oldText) || !Self.isBoundary(new.count - suffix, in: newText) {
            suffix -= 1
        }
        self.old = prefix..<(old.count - suffix)
        self.new = prefix..<(new.count - suffix)
    }

    private static func isBoundary(_ offset: Int, in text: String) -> Bool {
        guard offset > 0, let index = text.utf16.index(text.startIndex, offsetBy: offset, limitedBy: text.endIndex),
              index < text.endIndex
        else { return true }
        return String.Index(index, within: text) != nil
    }

    /// Widens the change so that it takes in all of a range of the old text. / 擴大變更，使其涵蓋舊文字的一整段範圍。
    mutating func cover(_ range: Range<Int>) {
        let before = max(0, old.lowerBound - range.lowerBound)
        let after = max(0, range.upperBound - old.upperBound)
        old = (old.lowerBound - before)..<(old.upperBound + after)
        new = (new.lowerBound - before)..<(new.upperBound + after)
    }

    public func inserted(in newText: String) -> String {
        let start = newText.utf16.index(newText.startIndex, offsetBy: new.lowerBound)
        return String(newText[start..<newText.utf16.index(start, offsetBy: new.count)])
    }

    /// Where a selection in the old text is in the new one. / 舊文字中的選取在新文字中的位置。
    func moved(_ range: Range<Int>) -> Range<Int> {
        func moved(_ offset: Int) -> Int {
            if offset <= old.lowerBound { return offset }
            if offset >= old.upperBound { return offset + new.count - old.count }
            return min(offset, new.upperBound)
        }
        // Text inserted right before a selection is not part of it. / 緊接在選取之前插入的文字不屬於選取。
        let isBefore = old.isEmpty && !range.isEmpty && old.lowerBound == range.lowerBound
        let lower = isBefore ? new.upperBound : moved(range.lowerBound)
        return lower..<max(lower, moved(range.upperBound))
    }
}

extension String {
    /// Whether two texts have the same offsets. `==` also holds for a letter with its accent as one character and as two.
    /// 兩段文字的位移是否相同。對於把重音併成一個字元與拆成兩個的字母，`==` 同樣成立。
    fileprivate func hasSameUnits(as other: String) -> Bool { utf16.elementsEqual(other.utf16) }
}

extension Font.Weight {
    /// Whether the bold command shows as on. / 粗體指令是否顯示為開啟。
    var isBold: Bool {
        switch self {
            case .semibold, .bold, .heavy, .black: true
            case .ultraLight, .thin, .light, .regular, .medium: false
        }
    }
}

extension AttributedString {
    /// The text with every line ending as "\n", which the controls count as one character as well.
    /// 每個行尾都是 "\n" 的文字，控制項同樣把它算成一個字元。
    func withUnixLineEndings() -> AttributedString {
        guard unicodeScalars.contains("\r") else { return self }
        var result = AttributedString()
        for run in runs {
            let characters = self[run.range].characters.map { $0 == "\r\n" || $0 == "\r" ? "\n" : $0 }
            result += AttributedString(String(characters), attributes: run.attributes)
        }
        return result
    }
}
