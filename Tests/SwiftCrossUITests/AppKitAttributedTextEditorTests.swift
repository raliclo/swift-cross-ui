#if os(macOS)
    import AppKit
    @testable import AppKitBackend
    import DummyBackend
    import Foundation
    @testable @_spi(Backends) import SwiftCrossUI
    import Testing

    /// The real `NSTextView`, in a window that is never shown. / 真正的 `NSTextView`,位於從不顯示的視窗中。
    @Suite("Attributed TextEditor on AppKit", .serialized)
    @MainActor
    struct AppKitAttributedTextEditorTests {
        @MainActor
        private final class Harness {
            let backend = AppKitBackend()
            let view: NSAttributedTextView
            let window: NSWindow
            let editor: AttributedEditor
            let controller = AttributedTextEditorController()
            let environment: EnvironmentValues
            var text: AttributedString
            var selection = AttributedTextSelection()

            init(_ text: AttributedString) {
                self.text = text
                // Not AppKitBackend: see AppKitRadioGroupTests. / 不用 AppKitBackend:見 AppKitRadioGroupTests。
                environment = EnvironmentValues(backend: DummyBackend())
                view = backend.createAttributedTextEditor() as! NSAttributedTextView
                view.frame = NSRect(x: 0, y: 0, width: 300, height: 100)
                window = NSWindow(
                    contentRect: view.frame, styleMask: .titled, backing: .buffered, defer: true
                )
                window.isReleasedWhenClosed = false
                window.contentView = view
                editor = AttributedEditor(view, backend: backend)!
                update()
            }

            func update() {
                editor.update(environment, controller.handlers)
                controller.sync(
                    text: text, selection: selection, environment: environment, surface: editor,
                    writeText: { [unowned self] in text = $0 },
                    writeSelection: { [unowned self] in selection = $0 }
                )
            }

            func type(_ new: String) {
                view.insertText(new, replacementRange: NSRange(location: NSNotFound, length: 0))
                update()
            }

            /// The text of the view that `test` picks by its look. / view 中外觀符合 `test` 的文字。
            func text(where test: (AttributedTextStyle) -> Bool) -> String {
                let string = view.string as NSString
                return backend.attributedTextEditorStyles(view).filter { test($0.style) }
                    .map { string.substring(with: NSRange($0.range)) }.joined()
            }

            var bold: String { text { $0.font.weight == .bold } }

            var viewMatches: Bool {
                String(text.characters) == view.string
                    && controller.wantedRuns.map { String(describing: ($0.range, $0.style.font.weight, $0.style.font.isItalic, $0.style.font.pointSize, $0.style.underline != nil, $0.style.strikethrough != nil, $0.style.backgroundColor != nil)) }
                    == backend.attributedTextEditorStyles(view).map { String(describing: ($0.range, $0.style.font.weight, $0.style.font.isItalic, $0.style.font.pointSize, $0.style.underline != nil, $0.style.strikethrough != nil, $0.style.backgroundColor != nil)) }
            }
        }

        private func sample() -> AttributedString {
            var text = AttributedString("one bold two")
            text[text.range(utf16: 4..<8)].font = .body.weight(.bold)
            text[text.range(utf16: 9..<12)].font = .system(size: 24).italic()
            text[text.range(utf16: 9..<12)].underlineStyle = Text.LineStyle(pattern: .dash)
            text[text.range(utf16: 0..<3)].strikethroughStyle = Text.LineStyle()
            text[text.range(utf16: 0..<3)].backgroundColor = Color(red: 1, green: 1, blue: 0)
            text[text.range(utf16: 0..<3)].foregroundColor = Color(red: 0, green: 0, blue: 1)
            return text
        }

        @Test("Every attribute comes back out of the text storage")
        func readBack() {
            let harness = Harness(sample())
            #expect(harness.bold == "bold" && harness.viewMatches)
            #expect(harness.text { $0.font.isItalic && $0.font.pointSize == 24 && $0.underline?.pattern == .dash } == "two")
            #expect(harness.text { $0.foregroundColor == .init(red: 0, green: 0, blue: 1) && $0.strikethrough != nil } == "one")
            #expect(harness.text { $0.foregroundColor == nil } == " bold two")
        }

        @Test("Typing, a selection typed over, and undo keep the look")
        func typing() {
            let harness = Harness(sample())
            harness.view.setSelectedRange(NSRange(location: 6, length: 0))
            harness.type("X")
            #expect(harness.bold == "boXld" && harness.viewMatches)
            harness.view.breakUndoCoalescing()
            harness.view.setSelectedRange(NSRange(location: 4, length: 5))
            harness.type("Y")
            #expect(harness.bold == "Y" && harness.viewMatches)
            #expect(harness.view.undoManager?.canUndo == true)
            harness.view.undoManager?.undo()
            harness.update()
            #expect(harness.view.string.contains("bo") && harness.bold.hasPrefix("bo") && harness.viewMatches)
        }

        @Test("The first text is not a step of the undo history, a later one is")
        func undoOfAppText() {
            let harness = Harness(AttributedString("first"))
            #expect(harness.view.undoManager?.canUndo == false)
            harness.text = AttributedString("first, second")
            harness.update()
            #expect(harness.view.undoManager?.canUndo == true)
            harness.view.undoManager?.undo()
            #expect(String(harness.text.characters) == "first")
        }

        @Test("A composition is left alone until it ends")
        func composition() {
            let harness = Harness(sample())
            harness.view.setSelectedRange(NSRange(location: 6, length: 0))
            harness.view.setMarkedText(
                "ㄋㄧ", selectedRange: NSRange(location: 2, length: 0),
                replacementRange: NSRange(location: NSNotFound, length: 0)
            )
            harness.update()
            #expect(harness.view.hasMarkedText())
            harness.type("你")
            #expect(!harness.view.hasMarkedText() && harness.view.string == "one bo你ld two")
            #expect(harness.bold == "bo你ld" && harness.viewMatches)
        }

        @Test("Typing attributes and formats reach what is typed next")
        func typingAttributes() {
            let harness = Harness(AttributedString("a"))
            harness.view.setSelectedRange(NSRange(location: 1, length: 0))
            harness.controller.format(.bold)
            harness.update()
            harness.type("b")
            harness.controller.format(.bold)
            harness.update()
            harness.type("c")
            #expect(harness.bold == "b" && harness.view.string == "abc" && harness.viewMatches)
        }

        @Test("The height counts tall lines and an empty last one")
        func height() {
            let harness = Harness(AttributedString("a"))
            let one = harness.editor.height(width: 300)
            harness.text = AttributedString("a\n")
            harness.update()
            #expect(harness.editor.height(width: 300) == 2 * one || harness.editor.height(width: 300) == 2 * one - 1)
            harness.text.font = .system(size: 40)
            harness.update()
            #expect(harness.editor.height(width: 300) > 80)
        }
    }
#endif
