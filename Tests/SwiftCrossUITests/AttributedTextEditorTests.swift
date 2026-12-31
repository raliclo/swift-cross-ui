import DummyBackend
import Foundation
@testable @_spi(Backends) import SwiftCrossUI
import Testing

/// A control that keeps each UTF-16 unit's look, as a text view does: replaced text comes in without one.
/// 記錄每個 UTF-16 碼元外觀的控制項，如同 text view:取代進來的文字沒有外觀。
@MainActor
private final class FakeEditor: AttributedTextSurface {
    var text = ""
    var selection = 0..<0
    var isComposing = false
    var looks: [AttributedTextStyle?] = []
    var typingStyle: AttributedTextStyle?
    private(set) var replacements: [Range<Int>] = []
    private(set) var styled: [Range<Int>] = []

    func replaceText(in range: Range<Int>, with new: String) {
        replacements.append(range)
        put(new, in: range)
    }

    func put(_ new: String, in range: Range<Int>) {
        var units = Array(text.utf16)
        units.replaceSubrange(range, with: Array(new.utf16))
        text = String(decoding: units, as: UTF16.self)
        looks.replaceSubrange(range, with: Array(repeating: nil, count: new.utf16.count))
    }

    func setStyles(_ runs: [AttributedTextRun]) {
        for run in runs {
            styled.append(run.range)
            for index in run.range { looks[index] = run.style }
        }
    }

    func setTypingStyle(_ style: AttributedTextStyle) { typingStyle = style }
    func setSelection(_ range: Range<Int>) { selection = range }

    func forgetCalls() {
        replacements = []
        styled = []
    }
}

/// An app's state, an editor and the controller between them. / app 的狀態、編輯器，以及兩者之間的 controller。
@MainActor
private final class Harness {
    let editor = FakeEditor()
    let controller = AttributedTextEditorController()
    var environment = EnvironmentValues(backend: DummyBackend())
    var text: AttributedString
    var selection = AttributedTextSelection()
    var textWrites = 0

    init(_ text: AttributedString) {
        self.text = text
        update()
    }

    func update() {
        controller.sync(
            text: text,
            selection: selection,
            environment: environment,
            surface: editor,
            writeText: { [unowned self] in
                text = $0
                textWrites += 1
            },
            writeSelection: { [unowned self] in selection = $0 }
        )
    }

    func select(_ range: Range<Int>) {
        editor.selection = range
        controller.selectionChanged()
        update()
    }

    func type(_ new: String, isUndo: Bool = false) {
        let start = editor.selection.lowerBound
        editor.put(new, in: editor.selection)
        editor.selection = (start + new.utf16.count)..<(start + new.utf16.count)
        controller.textChanged(isUndo: isUndo)
        update()
    }

    func backspace() {
        let caret = editor.selection.lowerBound
        editor.selection = (caret - 1)..<caret
        type("")
    }

    func isBold(_ offset: Int) -> Bool { editor.looks[offset]?.font.weight == .bold }

    /// The words of the text that are bold. / 文字中為粗體的部分。
    var bold: String {
        text.runs.filter { $0.font?.resolve(in: environment.fontResolutionContext).weight == .bold }
            .map { String(text[$0.range].characters) }.joined(separator: "|")
    }

    /// The control must look as the text says everywhere. / 控制項各處的外觀都必須與文字所說的一致。
    var controlMatches: Bool {
        String(text.characters) == editor.text
            && controller.wantedRuns.allSatisfy { run in run.range.allSatisfy { editor.looks[$0] == run.style } }
    }
}

private func boldMiddle() -> AttributedString {
    var bold = AttributedString("bold")
    bold.font = .body.weight(.bold)
    return AttributedString("one ") + bold + AttributedString(" two")
}

@Suite("Attributed TextEditor")
@MainActor
struct AttributedTextEditorTests {
    @Test("Attributes reach the control, and a second update sends nothing")
    func firstShow() {
        let harness = Harness(boldMiddle())
        #expect(harness.controlMatches)
        #expect(harness.isBold(4) && harness.isBold(7) && !harness.isBold(3) && !harness.isBold(8))
        harness.editor.forgetCalls()
        harness.update()
        #expect(harness.editor.replacements.isEmpty && harness.editor.styled.isEmpty)
        #expect(harness.textWrites == 0)
    }

    @Test("Typed text takes the attributes before the caret")
    func typing() {
        let harness = Harness(boldMiddle())
        harness.select(6..<6)
        #expect(harness.editor.typingStyle?.font.weight == .bold)
        harness.type("X")
        #expect(harness.bold == "boXld" && harness.controlMatches)
        harness.select(0..<0)
        harness.type("Y")
        #expect(harness.bold == "boXld" && String(harness.text.characters) == "Yone boXld two")
        #expect(harness.controlMatches && harness.editor.replacements == [0..<0])
    }

    @Test("Attributes the framework does not know survive an edit elsewhere")
    func foreignAttributes() {
        var text = boldMiddle()
        text[text.range(utf16: 0..<3)].link = URL(string: "https://example.com")
        let harness = Harness(text)
        harness.select(8..<8)
        harness.type("!")
        #expect(harness.text.runs.first?.link != nil)
        #expect(String(harness.text.characters) == "one bold! two")
    }

    @Test("A selection typed over keeps the selection's attributes")
    func typingOverSelection() {
        let harness = Harness(boldMiddle())
        harness.select(4..<8)
        harness.type("new")
        #expect(harness.bold == "new" && harness.controlMatches)
        // Starts with the letter it replaces, so the texts first differ past the bold. / 開頭與被取代者相同，因此兩段文字的相異處落在粗體之後。
        harness.select(4..<7)
        harness.type("news")
        #expect(harness.bold == "news" && harness.controlMatches)
    }

    @Test("Undo brings the attributes back, and typing the same letters does not")
    func undo() {
        let harness = Harness(boldMiddle())
        harness.select(4..<8)
        harness.type("")
        #expect(harness.bold.isEmpty)
        harness.type("bold", isUndo: true)
        #expect(harness.bold == "bold" && harness.controlMatches)
        harness.select(4..<8)
        harness.type("")
        harness.type("bold")
        #expect(harness.bold.isEmpty && harness.controlMatches)
    }

    @Test("An app's change replaces only what differs and keeps the caret")
    func appChange() {
        let harness = Harness(boldMiddle())
        harness.select(10..<10)
        harness.editor.forgetCalls()
        harness.text.replaceSubrange(harness.text.range(utf16: 0..<3), with: AttributedString("three"))
        harness.update()
        #expect(harness.editor.text == "three bold two")
        #expect(harness.editor.selection == 12..<12)
        #expect(harness.editor.replacements.count == 1 && harness.controlMatches)
        harness.editor.forgetCalls()
        harness.text[harness.text.range(utf16: 0..<5)].foregroundColor = Color.red
        harness.update()
        #expect(harness.editor.replacements.isEmpty && harness.editor.styled == [0..<5])
        #expect(harness.editor.selection == 12..<12)
    }

    @Test("What the app puts right before a selection is not selected")
    func insertionBeforeSelection() {
        let harness = Harness(boldMiddle())
        harness.select(0..<3)
        harness.text.insert(AttributedString("two "), at: harness.text.startIndex)
        harness.update()
        #expect(harness.editor.text == "two one bold two" && harness.editor.selection == 4..<7)
        harness.text.insert(AttributedString("!"), at: harness.text.index(utf16: 7))
        harness.update()
        #expect(harness.editor.selection == 4..<7 && harness.controlMatches)
    }

    @Test("An app that changes what was typed wins")
    func appCorrects() {
        let harness = Harness(AttributedString("ab"))
        harness.editor.put("c", in: 1..<1)
        harness.editor.selection = 2..<2
        harness.controller.textChanged(isUndo: false)
        harness.text = AttributedString(String(harness.text.characters).uppercased())
        harness.update()
        #expect(harness.editor.text == "ACB" && harness.editor.selection == 2..<2)
    }

    @Test("Typing attributes set on the selection apply to the next characters only")
    func typingAttributes() {
        let harness = Harness(AttributedString("plain"))
        harness.select(5..<5)
        harness.text.transformAttributes(in: &harness.selection) { $0.font = .body.weight(.bold) }
        harness.update()
        #expect(harness.textWrites == 0 && harness.editor.typingStyle?.font.weight == .bold)
        harness.type("X")
        harness.type("Y")
        #expect(harness.bold == "XY" && harness.controlMatches)
        harness.controller.format(.bold)
        harness.update()
        harness.type("z")
        #expect(harness.bold == "XY" && harness.controlMatches)
    }

    @Test("A format turns on for a mixed selection, then off")
    func format() {
        let harness = Harness(boldMiddle())
        harness.select(0..<8)
        harness.controller.format(.bold)
        harness.update()
        #expect(harness.isBold(0) && harness.isBold(7) && harness.controlMatches)
        harness.controller.format(.bold)
        harness.controller.format(.underline)
        harness.controller.format(.italic)
        harness.update()
        #expect(harness.bold.isEmpty && harness.controlMatches)
        #expect(harness.editor.looks[0]?.underline != nil && harness.editor.looks[0]?.font.isItalic == true)
        #expect(harness.editor.selection == 0..<8)
    }

    @Test("While composing the text passes on but the control is left alone")
    func composing() {
        let harness = Harness(boldMiddle())
        harness.select(6..<6)
        harness.editor.forgetCalls()
        harness.editor.isComposing = true
        harness.type("ㄋ")
        #expect(harness.bold == "boㄋld" && harness.editor.styled.isEmpty && harness.editor.replacements.isEmpty)
        harness.editor.isComposing = false
        harness.editor.selection = 6..<7
        harness.type("你")
        #expect(harness.bold == "bo你ld" && harness.controlMatches)
    }

    @Test("The selection reaches the binding, and the binding the control")
    func selection() {
        let harness = Harness(boldMiddle())
        harness.select(4..<8)
        #expect(String(harness.text[harness.selection].characters.map { $0 }) == "bold")
        harness.selection = AttributedTextSelection(range: harness.text.range(utf16: 0..<3))
        harness.update()
        #expect(harness.editor.selection == 0..<3)
        harness.selection = AttributedTextSelection(insertionPoint: harness.text.endIndex)
        harness.update()
        #expect(harness.editor.selection == 12..<12)
    }

    @Test("A stale index gives the end; an editor's selection stays in its place")
    func staleSelection() {
        var text = AttributedString("hello")
        let stale = AttributedTextSelection(insertionPoint: text.index(utf16: 2))
        text.characters.append(contentsOf: " you")
        #expect(stale.offsets(in: text) == [9..<9])
        #expect(AttributedTextSelection(storage: .offsets([2..<4])).offsets(in: text) == [2..<4])
        #expect(AttributedTextSelection(storage: .offsets([20..<24])).offsets(in: text) == [9..<9])
    }

    @Test("transform(updating:) and replaceSelection move the selection")
    func transforming() {
        var text = boldMiddle()
        var selection = AttributedTextSelection(range: text.range(utf16: 4..<8))
        text.transform(updating: &selection) { $0.insert(AttributedString("0 "), at: $0.startIndex) }
        #expect(selection.offsets(in: text) == [6..<10])
        text.replaceSelection(&selection, withCharacters: "strong")
        #expect(String(text.characters) == "0 one strong two" && selection.offsets(in: text) == [12..<12])
        #expect(text.runs[text.index(utf16: 6)].font == .body.weight(.bold))
        #expect(selection.attributes(in: text)[AttributeScopes.SwiftCrossUIAttributes.FontAttribute.self] == [.body.weight(.bold)])
    }

    @Test("Line endings and emoji keep their places")
    func charactersOfSeveralUnits() {
        let harness = Harness(AttributedString("a\r\nb👩‍👩‍👧c"))
        #expect(harness.editor.text == "a\nb👩‍👩‍👧c")
        let family = "👩‍👩‍👧".utf16.count
        harness.select((3 + family)..<(3 + family))
        harness.type("👩‍👩‍👦")
        #expect(harness.editor.text == "a\nb👩‍👩‍👧👩‍👩‍👦c" && harness.controlMatches)
    }

    @Test("Letters that only differ in how they are composed keep their places")
    func composedAndDecomposed() {
        var text = AttributedString("caf\u{E9} x")
        text[text.range(utf16: 5..<6)].font = .system(size: 16, weight: .bold)
        let harness = Harness(text)
        func isSame() -> Bool {
            harness.controlMatches && harness.text.utf16.elementsEqual(harness.editor.text.utf16)
        }
        // Swift strings that look the same are equal, though the offsets after them are not. / 看起來相同的 Swift 字串相等，但其後的位移不同。
        harness.select(3..<4)
        harness.type("e\u{301}")
        #expect(isSame() && harness.isBold(6) && !harness.isBold(5))
        harness.select(3..<5)
        harness.type("\u{E9}", isUndo: true)
        #expect(isSame() && harness.isBold(5) && !harness.isBold(4))
    }

    @Test("The caret says which of several equal letters is new")
    func changes() {
        #expect(TextChange(from: "aaa", to: "aaaa", caret: 1) == TextChange(old: 0..<0, new: 0..<1))
        #expect(TextChange(from: "aaa", to: "aaaa", caret: 4) == TextChange(old: 3..<3, new: 3..<4))
        #expect(TextChange(from: "aaa", to: "aa", caret: 1) == TextChange(old: 1..<2, new: 1..<1))
        #expect(TextChange(from: "same", to: "same", caret: nil).old.isEmpty)
        #expect(TextChange(from: "e", to: "e\u{301}", caret: 2) == TextChange(old: 0..<1, new: 0..<2))
    }

    @Test("The attributes are this framework's, whatever other scopes are visible")
    func names() {
        var text = AttributedString("x")
        text.font = .body
        text.foregroundColor = .red
        let red: Color? = text.foregroundColor
        #expect(red == .red && text.runs.first?.font == .body)
        let built = AttributeContainer().font(.body).foregroundColor(.red)
        #expect(text.runs.first?.attributes == built && built.underlineStyle == nil)
    }
}
