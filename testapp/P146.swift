import DefaultBackend
import Foundation
@_spi(Backends) import SwiftCrossUI

#if os(Windows)
    import WinSDK
#endif

// P146: does a focused text field stay visible when the on-screen keyboard opens?
//
// The number was checked: `ls testapp` gives P0..P140, P141..P144 belong to
// branches that are not merged yet, and P145 is the tab bar.
//
// Three fields, each read back from the platform's own control:
//
//   bottom    at the bottom edge of the window; `.keyboardType(.emailAddress)`,
//             `.submitLabel(.search)`. The action file presses it.
//   scrolled  the last row of a scroll view, below the fold;
//             `.keyboardType(.numberPad)`, `.submitLabel(.done)`. Focused in code.
//   ignoring  at the bottom edge inside `.ignoresSafeArea(.keyboard)`. Focused in code.
//
// A press on "bottom" opens the keyboard; the app then waits, measures, moves the
// focus and measures again. "P146 PASS" needs: a keyboard over the window; the
// first two fields wholly above it; the third one where it was without a keyboard,
// under it; and each native control holding the keyboard type and the submit label
// written here. Otherwise "P146 FAIL (...)" says which part.
//
// iOS and Android open their real keyboards. The desktop runners have no touch
// screen, so there the app sets `SCUI_SIMULATED_KEYBOARD_HEIGHT` (see
// KeyboardSafeArea.simulatedHeight): a focused field makes the window behave as
// if a keyboard 180 points high covered its bottom edge. `-real-keyboard` leaves
// that out, for a Windows tablet.
//
// `-ignore-keyboard` on the launch line puts the first two fields inside
// `.ignoresSafeArea(.keyboard)` as well, which is how the window behaved before
// 2026-12-23: the verdict must then be FAIL (the fields are covered).
//
// P146:螢幕鍵盤開啟時，取得焦點的文字欄位是否仍然可見?
//
// 編號查過:`ls testapp` 是 P0..P140,P141..P144 屬於尚未合併的分支,P145 是分頁列。
//
// 三個欄位，各自由平台自己的控制項讀回：
//   bottom    位於視窗下緣;`.keyboardType(.emailAddress)`、`.submitLabel(.search)`。由動作檔按下。
//   scrolled  scroll view 的最後一列，在可見範圍之下;`.keyboardType(.numberPad)`、`.submitLabel(.done)`。以程式取得焦點。
//   ignoring  位於下緣，在 `.ignoresSafeArea(.keyboard)` 之中。以程式取得焦點。
//
// 按下「bottom」會開啟鍵盤;app 接著等待、量測、移動焦點、再量測。「P146 PASS」需要：鍵盤蓋住視窗；前兩個欄位完全在鍵盤之上；第三個留在
// 沒有鍵盤時的位置，即鍵盤之下；每個原生控制項都持有此處所寫的鍵盤類型與送出標籤。否則「P146 FAIL (...)」指出是哪一部分。
//
// iOS 與 Android 會開啟真正的鍵盤。桌面 runner 沒有觸控螢幕，因此 app 在那裡設定 `SCUI_SIMULATED_KEYBOARD_HEIGHT`
// (見 KeyboardSafeArea.simulatedHeight):取得焦點的欄位會讓視窗的行為如同有一個高 180 點的鍵盤蓋住其下緣。`-real-keyboard` 不使用它，供 Windows
// 平板使用。
//
// 啟動行加上 `-ignore-keyboard` 會把前兩個欄位也放進 `.ignoresSafeArea(.keyboard)`,即 2026-12-23 之前視窗的行為：結論必須是 FAIL(欄位被遮住)。
//
// Build this file as a standalone app target.

enum P146Field: String, Hashable {
    case bottom, scrolled, ignoring
}

enum P146 {
    static let title = "P146 Keyboard"
    #if os(iOS)
        /// The test build's mode button pushes the whole layout down by its 36
        /// points; without this the bottom field went off the screen.
        /// 測試建置的模式按鈕會把整個版面往下推 36 點；沒有這個，底部的欄位會超出螢幕。
        static let bottomPadding = 36.0
    #else
        static let bottomPadding = 0.0
    #endif
    static let ignoresKeyboard = CommandLine.arguments.contains("-ignore-keyboard")
    @MainActor static var failures: [String] = []
    @MainActor static var hasStarted = false

    static func log(_ message: String) {
        // `write(_:)` stops the app when there is no stdout to write to.
        // 沒有 stdout 可寫時,`write(_:)` 會讓 app 中止。
        try? FileHandle.standardOutput.write(contentsOf: Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p146-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    /// See the header. Before any window exists. 見檔頭。在任何視窗存在之前。
    static func simulateKeyboard() {
        guard !CommandLine.arguments.contains("-real-keyboard") else { return }
        #if os(Windows)
            "SCUI_SIMULATED_KEYBOARD_HEIGHT".withCString(encodedAs: UTF16.self) { name in
                "180".withCString(encodedAs: UTF16.self) { value in
                    _ = SetEnvironmentVariableW(name, value)
                }
            }
        #elseif !os(iOS) && !os(Android)
            setenv("SCUI_SIMULATED_KEYBOARD_HEIGHT", "180", 1)
        #endif
    }

    /// What each platform's control should hold for the keyboard types and the
    /// submit labels of the first two fields.
    /// 每個平台的控制項應為前兩個欄位的鍵盤類型與送出標籤持有的值。
    static var expected: [P146Field: (keyboard: String, submit: String)] {
        switch String(describing: DefaultBackend.self) {
            case "UIKitBackend":
                [.bottom: ("emailAddress", "search"), .scrolled: ("numberPad", "done")]
            case "AndroidBackend":
                [
                    .bottom: ("textEmailAddress", "actionSearch"),
                    .scrolled: ("number", "actionDone"),
                ]
            case "WinUIBackend":
                [.bottom: ("emailSmtpAddress", "Search"), .scrolled: ("digits", "Done")]
            case "GtkBackend":
                [.bottom: ("email", "Search"), .scrolled: ("digits", "Done")]
            default:
                [
                    .bottom: ("NSAllRomanInputSourcesLocaleIdentifier", "Search"),
                    .scrolled: ("NSAllRomanInputSourcesLocaleIdentifier", "Done"),
                ]
        }
    }

    @MainActor static func measure(_ field: P146Field) {
        guard let (keyboard, input) = KeyboardInspection.focusedTextInput else {
            log("P146 \(field.rawValue): no focused text input")
            failures.append("\(field.rawValue): no focused text input")
            return
        }
        log(
            "P146 \(field.rawValue): \(input.top)..\(input.bottom) of \(input.visibleHeight) visible,"
                + " keyboard \(keyboard.isVisible ? "open" : "closed") over \(keyboard.overlap),"
                + " type \(input.keyboardType), submit \(input.submitLabel)"
        )
        if !keyboard.isVisible || keyboard.overlap < 100 {
            failures.append("\(field.rawValue): no keyboard over the window")
        }
        if field == .ignoring {
            if input.bottom <= input.visibleHeight {
                failures.append("ignoring: moved out of the keyboard's way")
            }
        } else if input.top < 0 || input.bottom > input.visibleHeight {
            failures.append("\(field.rawValue): covered by the keyboard")
        }
        if let want = expected[field] {
            if input.keyboardType != want.keyboard {
                failures.append("\(field.rawValue): keyboard type \(input.keyboardType)")
            }
            if input.submitLabel != want.submit {
                failures.append("\(field.rawValue): submit label \(input.submitLabel)")
            }
        }
    }
}

@main
struct P146App: App {
    init() {
        P146.simulateKeyboard()
    }

    var body: some Scene {
        #if os(iOS) || os(Android)
            // No default size: laid out on the whole screen, as a shipped app is.
            // 不給預設尺寸：以整個螢幕排版，與正式的 app 相同。
            WindowGroup(P146.title) {
                P146View()
            }
        #else
            WindowGroup(P146.title) {
                P146View()
            }
            .defaultSize(width: 480, height: 460)
        #endif
    }
}

struct P146View: View {
    @State var verdict = "Press the field at the bottom"
    @State var bottomText = ""
    @State var scrolledText = ""
    @State var ignoringText = ""
    @State var showsIgnoring = false
    @FocusState var focus: P146Field?

    var body: some View {
        Group {
            if showsIgnoring {
                ignoringPage
            } else if P146.ignoresKeyboard {
                fields.ignoresSafeArea(.keyboard)
            } else {
                fields
            }
        }
        .onChange(of: focus) {
            P146.log("P146 focus \(focus?.rawValue ?? "none")")
            if focus == .bottom, !P146.hasStarted {
                P146.hasStarted = true
                after(2) { step(.bottom) }
            }
        }
        .onAppear {
            // A new macOS window gives its first text field the focus, and the
            // keyboard with it; the action file starts without one.
            // 新的 macOS 視窗會把焦點給第一個文字欄位，鍵盤隨之開啟；動作檔要從沒有鍵盤開始。
            after(1) {
                focus = nil
                P146.log("P146 ready")
            }
        }
    }

    /// The title and the verdict; on iOS the verdict as a colour as well, because
    /// under the XCUITest runner the app's log is not checked and the action file
    /// reads the screenshot: grey, then green for PASS or red for FAIL.
    /// 標題與結論;iOS 上另以顏色表示結論，因為在 XCUITest runner 之下不會檢查 app 的 log,由動作檔讀取截圖：先為灰色，之後 PASS 為綠色、FAIL 為紅色。
    var heading: some View {
        VStack(spacing: 8) {
            #if os(iOS)
                verdictColor.frame(height: 24)
            #endif
            Text(P146.title)
            Text(verdict)
        }
    }

    var verdictColor: Color {
        if verdict.contains("PASS") {
            Color(red: 0, green: 0.6, blue: 0)
        } else if verdict.contains("FAIL") {
            Color(red: 0.8, green: 0, blue: 0)
        } else {
            Color(red: 0.5, green: 0.5, blue: 0.5)
        }
    }

    var fields: some View {
        VStack(spacing: 8) {
            heading
            ScrollView {
                VStack(spacing: 8) {
                    // Enough rows to put the field below the fold on a phone too.
                    // 列數足以讓欄位在手機上也位於可見範圍之下。
                    ForEach(Array(1...60), id: \.self) { row in
                        Text("Row \(row)")
                    }
                    TextField("Scrolled", text: $scrolledText)
                        .focused($focus, equals: .scrolled)
                        .keyboardType(.numberPad)
                        .submitLabel(.done)
                }
            }
            // The action files find the field by this line, 30 points above it.
            // 動作檔以這一行找到其下方 30 點處的欄位。
            Text("Bottom field")
            TextField("Bottom", text: $bottomText)
                .focused($focus, equals: .bottom)
                .keyboardType(.emailAddress)
                .submitLabel(.search)
        }
        .padding(12)
        .padding(.bottom, P146.bottomPadding)
    }

    var ignoringPage: some View {
        VStack(spacing: 8) {
            heading
            Spacer()
            TextField("Ignoring", text: $ignoringText)
                .focused($focus, equals: .ignoring)
        }
        .padding(12)
        .padding(.bottom, P146.bottomPadding)
        .ignoresSafeArea(.keyboard)
    }

    func after(_ seconds: Double, _ action: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            MainActor.assumeIsolated { action() }
        }
    }

    func step(_ field: P146Field) {
        P146.measure(field)
        switch field {
            case .bottom:
                focus = .scrolled
                after(2) { step(.scrolled) }
            case .scrolled:
                showsIgnoring = true
                // The page is on screen first, then its field takes the focus.
                // 頁面先出現在畫面上，欄位再取得焦點。
                after(1) { focus = .ignoring }
                after(3) { step(.ignoring) }
            case .ignoring:
                focus = nil
                verdict = P146.failures.isEmpty
                    ? "P146 PASS" : "P146 FAIL (\(P146.failures.joined(separator: "; ")))"
                P146.log(verdict)
        }
    }
}
