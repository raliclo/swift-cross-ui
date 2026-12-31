import DefaultBackend
import Foundation
import Observation
@_spi(Backends) import SwiftCrossUI

// P164: a TextEditor on an AttributedString, checked in the native control and not in the binding.
//
// By itself, one step after another:
//   1. A text of ten words, each with its own look: the control's own runs are read back and must have it (bold, italic,
//      size 28, red, a yellow background, underline, strikethrough, monospaced), and nothing where nothing was asked for.
//   2. The control is taller for a narrow width than for a wide one.
//   3. The app selects "plain" and makes it bold with transformAttributes(in:), then back. The control selects it too.
//   4. The app puts "é界 " in front: the selection stays on the same word, the looks move along.
// Then it puts the caret after "bold", gives the editor the focus, and the keys of the action file follow:
//   5. x: bold, as the text before it; the binding has it.   6. Italic by the shortcut, then y: bold and italic.
//   7. Shift+Left: y is selected, in the binding too.        8. Underline by the shortcut: y is underlined.
//   9. q over the selection: bold, italic, underlined.      10. Undo: y is back, with its look.
// Then "P164 PASS (10 steps)" or "P164 FAIL (...)" in the window, on stdout and in p164-debug-events.log.
// `-p164 blind`: the app leaves "bold" plain; reading the control must give FAIL.
//
// P164:編輯 AttributedString 的 TextEditor,檢查的是原生控制項而非 binding。它自行依序:1. 十個單字各有外觀：讀回控制項自己的各段，必須具有該外觀
// (粗體、斜體、大小 28、紅色、黃色背景、底線、刪除線、等寬),而且沒有要求的地方什麼都沒有。2. 控制項在窄的寬度下比寬的時候高。3. app 選取「plain」並以
// transformAttributes(in:) 改為粗體，再改回;控制項也選取它。4. app 在最前面加入「é界 」:選取仍在同一個單字，外觀隨之移動。接著把插入點放在「bold」之後、讓編輯器
// 取得焦點，由動作檔的按鍵繼續:5. x:與前面的文字一樣是粗體,binding 也有。6. 以快速鍵切換斜體再輸入 y:粗體加斜體。7. Shift+Left:選取 y,binding 亦然。
// 8. 以快速鍵加底線:y 有底線。9. 以 q 覆蓋選取：粗體、斜體、底線。10. Undo:y 回來且外觀相同。最後在視窗、stdout 與 p164-debug-events.log 給出
// 「P164 PASS (10 steps)」或「P164 FAIL (...)」。`-p164 blind`:app 讓「bold」維持一般外觀；讀取控制項必須得出 FAIL。
//
// Build this file as a standalone app target.

@MainActor
@Observable
final class P164 {
    static let shared = P164()
    static let isBlind = CommandLine.arguments.contains("blind")

    /// How a word must look in the control. 單字在控制項中應有的外觀。
    struct Look {
        var word: String
        var isBold = false
        var isItalic = false
        var isMonospaced = false
        var size = 16.0
        var color: [Float]?
        var background: [Float]?
        var isUnderlined = false
        var isStruck = false
        /// No space before it. 前面沒有空白。
        var isJoined = false

        var attributes: AttributeContainer {
            var attributes = AttributeContainer()
            if isBold || isItalic || isMonospaced || size != 16 {
                attributes.font = Font.system(size: size, weight: isBold ? .bold : .regular, design: isMonospaced ? .monospaced : .default)
                    .italic(isItalic)
            }
            if let color { attributes.foregroundColor = Color(red: Double(color[0]), green: Double(color[1]), blue: Double(color[2])) }
            if let background {
                attributes.backgroundColor = Color(red: Double(background[0]), green: Double(background[1]), blue: Double(background[2]))
            }
            if isUnderlined { attributes.underlineStyle = Text.LineStyle() }
            if isStruck { attributes.strikethroughStyle = Text.LineStyle() }
            return attributes
        }

        /// What is wrong with a run of the control. 控制項的某一段有何不符。
        func fault(in style: AttributedTextStyle) -> String? {
            func differs(_ color: Color.Resolved?, _ wanted: [Float]?) -> Bool {
                guard let color, let wanted else { return (color == nil) != (wanted == nil) }
                return abs(color.red - wanted[0]) > 0.02 || abs(color.green - wanted[1]) > 0.02
                    || abs(color.blue - wanted[2]) > 0.02 || color.opacity < 0.98
            }
            if (style.font.weight == .bold) != isBold { return "the weight is \(style.font.weight)" }
            if style.font.isItalic != isItalic { return "italic is \(style.font.isItalic)" }
            if (style.font.design == .monospaced) != isMonospaced { return "the design is \(style.font.design)" }
            if abs(style.font.pointSize - size) > 0.6 { return "the size is \(style.font.pointSize)" }
            if differs(style.foregroundColor, color) { return "the colour is \(String(describing: style.foregroundColor))" }
            if differs(style.backgroundColor, background) {
                return "the background is \(String(describing: style.backgroundColor))"
            }
            if (style.underline != nil) != isUnderlined { return "underline is \(!isUnderlined)" }
            if (style.strikethrough != nil) != isStruck { return "strikethrough is \(!isStruck)" }
            return nil
        }
    }

    struct Failure: Error, CustomStringConvertible {
        var description: String
    }

    static let looks = [
        Look(word: "plain"), Look(word: "bold", isBold: true), Look(word: "italic", isItalic: true),
        Look(word: "big", size: 28), Look(word: "red", color: [0.8, 0.1, 0.1]),
        Look(word: "marked", background: [1, 0.9, 0.3]), Look(word: "under", isUnderlined: true),
        Look(word: "struck", isStruck: true), Look(word: "code", isMonospaced: true),
        Look(word: "all", isBold: true, isItalic: true, size: 24, color: [0.1, 0.3, 0.8], isUnderlined: true, isStruck: true),
    ]

    let inspector = AttributedTextEditorInspector()
    var text = AttributedString()
    var selection = AttributedTextSelection()
    var status = "Starting"
    var wantsFocus = false
    @ObservationIgnored var step = "the first text"
    @ObservationIgnored var hasStarted = false
    @ObservationIgnored var isJudged = false
    @ObservationIgnored var passed = 0

    init() {
        for look in Self.looks {
            if look.word != "plain" { text += AttributedString(" ") }
            let attributes = Self.isBlind && look.word == "bold" ? AttributeContainer() : look.attributes
            text += AttributedString(look.word, attributes: attributes)
        }
    }

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p164-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    // MARK: Checks

    func expect(_ condition: Bool, _ failure: @autoclosure () throws -> String) throws {
        if !condition { throw Failure(description: try failure()) }
    }

    func wait(_ what: String, seconds: Double = 5, until condition: () -> Bool) async throws {
        for _ in 0..<Int(seconds * 20) {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw Failure(description: "waited in vain for \(what); the control has \"\(inspector.read?()?.text ?? "nothing")\"")
    }

    func control() throws -> AttributedTextEditorInspector.State {
        guard let state = inspector.read?() else { throw Failure(description: "there is no attributed control") }
        return state
    }

    func shows(_ content: String) -> Bool { inspector.read?()?.text == content }

    /// Every word in the control, in order; spaces have the plain look. 依序檢查控制項中的每個單字;空白為一般外觀。
    func check(_ looks: [Look], isLogged: Bool = true) throws {
        let state = try control()
        var units: [AttributedTextStyle?] = Array(repeating: nil, count: state.text.utf16.count)
        for run in state.styles { for index in run.range { units[index] = run.style } }
        if isLogged { for run in state.styles { Self.log("P164 control: \(run.range) \(describe(run.style))") } }
        var offset = 0
        for look in looks {
            if offset > 0, !look.isJoined { offset += 1 }
            let place = offset..<offset + look.word.utf16.count
            let shown = String(decoding: Array(state.text.utf16)[place.clamped(to: 0..<units.count)], as: UTF16.self)
            try expect(shown == look.word, "the control has \"\(shown)\" where \"\(look.word)\" should be")
            for unit in place {
                guard let style = units[unit] else { throw Failure(description: "\"\(look.word)\" has no look") }
                if let fault = look.fault(in: style) { throw Failure(description: "\"\(look.word)\": \(fault)") }
            }
            offset = place.upperBound
        }
        try expect(offset == units.count, "the control has \(units.count) units, not \(offset)")
        try expect(String(text.characters) == state.text, "the binding has \"\(String(text.characters))\"")
    }

    func describe(_ style: AttributedTextStyle) -> String {
        "\(style.font.pointSize) \(style.font.weight) \(style.font.design)\(style.font.isItalic ? " italic" : "")"
            + " fg \(style.foregroundColor.map { "\($0)" } ?? "-") bg \(style.backgroundColor.map { "\($0)" } ?? "-")"
            + "\(style.underline == nil ? "" : " underlined")\(style.strikethrough == nil ? "" : " struck")"
    }

    func range(of word: String) throws -> Range<AttributedString.Index> {
        guard let range = text.range(of: word) else { throw Failure(description: "no \"\(word)\" in the binding") }
        return range
    }

    func selected() throws -> (binding: String, control: String) {
        let state = try control()
        var chosen = ""
        if case .ranges(let ranges) = selection.indices(in: text) {
            for range in ranges.ranges { chosen += String(text[range].characters) }
        }
        let units = Array(state.text.utf16)
        return (chosen, String(decoding: units[state.selection.clamped(to: 0..<units.count)], as: UTF16.self))
    }

    // MARK: Steps

    func run() async {
        guard !hasStarted else { return }
        hasStarted = true
        Task {
            try? await Task.sleep(for: .seconds(180))
            judge("no end after 180 s, at: \(step)")
        }
        do {
            try await step("look") {
                try await self.wait("the control") { self.inspector.read?()?.text.isEmpty == false }
                try await Task.sleep(for: .seconds(1))
                try self.check(Self.looks)
            }
            try await step("height") {
                let state = try self.control()
                let wide = state.height(2000)
                let narrow = state.height(160)
                Self.log("P164 height: \(wide) at 2000, \(narrow) at 160")
                try self.expect(wide >= 26 && wide <= 90, "one line with a word of 28 is \(wide) high")
                try self.expect(narrow >= wide * 2, "at 160 it is \(narrow) high, at 2000 \(wide)")
            }
            try await step("selection") { try await self.select() }
            try await step("insert") { try await self.insert() }
            try await keys()
            judge(nil)
        } catch {
            judge("\(step): \(error)")
        }
    }

    func step(_ name: String, _ body: () async throws -> Void) async throws {
        step = name
        try await body()
        passed += 1
        status = "Passed: \(name)"
        Self.log("P164 step passed: \(name)")
    }

    func judge(_ failure: String?) {
        guard !isJudged else { return }
        isJudged = true
        status = failure.map { "P164 FAIL (\($0))" } ?? "P164 PASS (\(passed) steps)"
        Self.log(status)
    }

    func select() async throws {
        selection = AttributedTextSelection(range: try range(of: "plain"))
        try await wait("the control to select \"plain\"") { (try? self.selected().control) == "plain" }
        text.transformAttributes(in: &selection) { $0.font = Font.system(size: 16, weight: .bold) }
        try await Task.sleep(for: .milliseconds(500))
        var looks = Self.looks
        looks[0].isBold = true
        try check(looks)
        try expect(try selected() == ("plain", "plain"), "the selection is now \(try selected())")
        text.transformAttributes(in: &selection) { $0.font = nil }
        try await Task.sleep(for: .milliseconds(500))
        try check(Self.looks)
    }

    func insert() async throws {
        text.insert(AttributedString("é界 "), at: text.startIndex)
        try await Task.sleep(for: .milliseconds(500))
        try check([Look(word: "é界")] + Self.looks)
        try expect(try selected() == ("plain", "plain"), "the selection moved to \(try selected())")
    }

    func keys() async throws {
        let first = [Look(word: "é界"), Self.looks[0], Self.looks[1]]
        let rest = Array(Self.looks[2...])
        func content(_ typed: String) -> String {
            (first + rest).map { $0.word == "bold" ? "bold" + typed : $0.word }.joined(separator: " ")
        }
        let x = Look(word: "x", isBold: true, isJoined: true)
        let y = Look(word: "y", isBold: true, isItalic: true, isJoined: true)
        var yUnder = y
        yUnder.isUnderlined = true
        var q = yUnder
        q.word = "q"

        selection = AttributedTextSelection(insertionPoint: try range(of: "bold").upperBound)
        wantsFocus = true
        status = "Waiting for the keys"
        Self.log("P164 waits for the keys")
        try await step("typed") {
            // On iOS the app runs before the XCUITest runner does, which has taken 30 s to start. / 在 iOS 上 app 比 XCUITest runner 先執行，後者曾花 30 秒才啟動。
            try await self.wait("x", seconds: 120) { self.shows(content("x")) }
            try await Task.sleep(for: .milliseconds(300))
            try self.check(first + [x] + rest)
        }
        try await step("typed after Italic") {
            try await self.wait("y", seconds: 15) { self.shows(content("xy")) }
            try await Task.sleep(for: .milliseconds(300))
            try self.check(first + [x, y] + rest)
        }
        try await step("selected by keys") {
            try await self.wait("y to be selected", seconds: 15) { (try? self.selected()).map { $0 == ("y", "y") } ?? false }
        }
        try await step("underlined") {
            try await self.wait("the underline", seconds: 15) { (try? self.check(first + [x, yUnder] + rest, isLogged: false)) != nil }
            try self.expect(try self.selected() == ("y", "y"), "the selection is now \(try self.selected())")
        }
        try await step("typed over the selection") {
            try await self.wait("q", seconds: 15) { self.shows(content("xq")) }
            try await Task.sleep(for: .milliseconds(300))
            try self.check(first + [x, q] + rest)
        }
        try await step("undone") {
            try await self.wait("y again", seconds: 15) { self.shows(content("xy")) }
            try await Task.sleep(for: .milliseconds(300))
            try self.check(first + [x, yUnder] + rest)
        }
    }
}

@main
struct P164App: App {
    var body: some Scene {
        WindowGroup("P164 attributed TextEditor") {
            P164View()
        }
        .defaultSize(width: 560, height: 420)
    }
}

struct P164View: View {
    @State var run = P164.shared
    @FocusState var isFocused = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("P164 attributed TextEditor")
            Text(run.status)
            TextEditor(
                text: Binding(get: { run.text }, set: { run.text = $0 }),
                selection: Binding(get: { run.selection }, set: { run.selection = $0 })
            )
            .font(.system(size: 16))
            .focused($isFocused)
            .frame(minHeight: 150)
            .border(.gray)
            .environment(\.attributedTextEditorInspector, run.inspector)
        }
        .padding(16)
        .onChange(of: run.wantsFocus) { isFocused = run.wantsFocus }
        .task { await run.run() }
    }
}
