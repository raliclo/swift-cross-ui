import DefaultBackend
import Foundation
@_spi(Backends) import SwiftCrossUI

// P145: is TabView the platform's own tab bar, and does pressing it work?
//
// The number was checked: `ls testapp` gives P0..P140, and P141..P144 belong to
// branches that are not merged yet.
//
// Four tabs: Home (written with `.tabItem`), Inbox with badge 3, Locked, which is
// disabled, and News with badge "New". The action file presses the native tabs
// and two buttons in the pages:
//
//   1. Locked      must change nothing
//   2. Inbox       the selection and the page follow
//   3. "Go home"   a button in Inbox sets the selection in code; the bar follows
//   4. News        the selection and the page follow
//   5. "Check"     a button in News compares and logs the verdict
//
// "P145 PASS" needs all of: one native bar, whose titles, badges, icons and
// enabled states -- read back from the platform's control, not from the view --
// are the ones written here; its selected tab following both the presses and the
// code; the selections Inbox, Home, News in that order and nothing else; and the
// pages shown in the same order, each page but the last left again, and Home, shown
// twice, having kept its @State (since 2026-12-24; it was rebuilt before). Otherwise
// "P145 FAIL (...)" says which part.
//
// `-composed` on the launch line draws the tabs as a row of buttons, as TabView
// did before 2026-12-23: the verdict must then be FAIL (no native tab bar).
//
// P145:TabView 是不是平台自己的分頁列，按下它有沒有作用?
//
// 編號查過:`ls testapp` 是 P0..P140,P141..P144 屬於尚未合併的分支。
//
// 四個分頁:Home(以 `.tabItem` 寫成)、徽章為 3 的 Inbox、停用的 Locked、徽章為「New」的 News。動作檔依序按下原生分頁與頁面中的
// 兩個按鈕：
//   1. Locked      不可改變任何東西
//   2. Inbox       selection 與頁面跟著改變
//   3. 「Go home」 Inbox 裡的按鈕以程式設定 selection,分頁列跟著改變
//   4. News        selection 與頁面跟著改變
//   5. 「Check」   News 裡的按鈕進行比對並記下結論
//
// 「P145 PASS」需要全部成立：恰有一個原生分頁列，其標題、徽章、圖示與啟用狀態——由平台控制項讀回，而不是取自 view——都與此處所寫相同；
// 它所選的分頁跟著按壓與程式改變;selection 依序為 Inbox、Home、News,沒有其他；頁面也依相同順序顯示。否則記下「P145 FAIL (...)」並指出是哪一部分。
// 除最後一頁外每頁都再次離開；顯示兩次的 Home 保留了它的 @State(自 2026-12-24 起；以前會重建)。
//
// 啟動行加上 `-composed` 會把分頁畫成一列按鈕，即 2026-12-23 之前的 TabView:結論必須是 FAIL(沒有原生分頁列)。
//
// Build this file as a standalone app target.

enum P145Page: String, Hashable {
    case home, inbox, locked, news
}

enum P145 {
    static let title = "P145 Native tab bar"
    static let isComposed = CommandLine.arguments.contains("-composed")
    #if os(iOS)
        /// The test build's mode button pushes the whole layout down by its 36
        /// points; without this the tab bar's lower half went off the screen.
        /// 測試建置的模式按鈕會把整個版面往下推 36 點；沒有這個，分頁列的下半部會超出螢幕。
        static let bottomPadding = 36.0
    #else
        static let bottomPadding = 0.0
    #endif

    @MainActor static var selections: [P145Page] = []
    @MainActor static var shown: [P145Page] = []
    @MainActor static var left: [P145Page] = []
    /// How often each page appeared, as the page itself counted in its `@State`.
    /// 每個頁面出現的次數，由頁面自己以 `@State` 計數。
    @MainActor static var visits: [P145Page: Int] = [:]
    @MainActor static var nativeIndexAfterCode: Int?

    static func log(_ message: String) {
        // `write(_:)` stops the app when there is no stdout to write to.
        // 沒有 stdout 可寫時,`write(_:)` 會讓 app 中止。
        try? FileHandle.standardOutput.write(contentsOf: Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p145-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    @MainActor static func describe(_ bar: NativeTabBarState) -> String {
        let items = bar.items.enumerated().map { index, item in
            var text = item.title
            if let badge = item.badge { text += "(\(badge))" }
            if !item.isEnabled { text += "[disabled]" }
            if !bar.hasIcon[index] { text += "[no icon]" }
            return text
        }
        let selected = bar.selectedIndex.map(String.init) ?? "none"
        return "\(bar.control): \(items.joined(separator: ", ")); selected \(selected)"
    }

    @MainActor static func verdict() -> String {
        var failures: [String] = []
        func check<T: Equatable>(_ what: String, _ got: T, _ want: T) {
            if got != want { failures.append("\(what) is \(got), not \(want)") }
        }
        let bars = TabViewInspection.nativeTabBars
        if let bar = bars.first, bars.count == 1 {
            log("P145 \(describe(bar))")
            check("titles", bar.items.map(\.title), ["Home", "Inbox", "Locked", "News"])
            check("badges", bar.items.map { $0.badge ?? "-" }, ["-", "3", "-", "New"])
            check("enabled", bar.items.map(\.isEnabled), [true, true, false, true])
            check("icons", bar.hasIcon, [true, true, true, true])
            check("native selection", bar.selectedIndex, 3)
        } else {
            failures.append(bars.isEmpty ? "no native tab bar" : "\(bars.count) native tab bars")
        }
        check("native selection after the code set Home", nativeIndexAfterCode, 0)
        check("selections", selections, [.inbox, .home, .news])
        check("pages shown", shown, [.home, .inbox, .home, .news])
        check("pages left", left, [.home, .inbox, .home])
        check("visits Home counted in its own state", visits[.home], 2)
        return failures.isEmpty ? "P145 PASS" : "P145 FAIL (\(failures.joined(separator: "; ")))"
    }
}

@main
struct P145App: App {
    var body: some Scene {
        #if os(iOS) || os(Android)
            // No default size: the app is laid out on the whole screen, as a
            // shipped one is, so the bar is where the platform puts it.
            // 不給預設尺寸:app 以整個螢幕排版，與正式的 app 相同，因此分頁列位於平台放置它的地方。
            WindowGroup(P145.title) {
                P145View()
            }
        #else
            WindowGroup(P145.title) {
                P145View()
            }
            .defaultSize(width: 560, height: 420)
        #endif
    }
}

struct P145View: View {
    @State var page = P145Page.home
    @State var verdict = "Waiting for the presses"

    var body: some View {
        VStack(spacing: 8) {
            #if os(iOS)
                // The verdict as a colour: under the XCUITest runner the app's log is
                // not checked, so the action file reads this from the screenshot.
                // 以顏色表示的結論：在 XCUITest runner 之下不會檢查 app 的 log,所以動作檔從截圖讀取它。
                P145VerdictStrip(verdict: verdict)
            #endif
            Text(P145.title)
            Text(verdict)
            TabView(selection: $page) {
                P145PageView(name: .home, button: nil) {}
                    .tabItem { Label("Home", systemImage: "map") }
                    .tag(P145Page.home)
                Tab("Inbox", systemImage: "envelope", value: P145Page.inbox) {
                    P145PageView(name: .inbox, button: "Go home") { goHome() }
                }
                .badge(3)
                Tab("Locked", systemImage: "lock", value: P145Page.locked) {
                    P145PageView(name: .locked, button: nil) {}
                }
                .disabled()
                Tab("News", systemImage: "bell", value: P145Page.news) {
                    P145PageView(name: .news, button: "Check") {
                        verdict = P145.verdict()
                        P145.log(verdict)
                    }
                }
                .badge("New")
            }
            .tint(.purple)
            .environment(\.composesTabViews, P145.isComposed)
        }
        .padding(.top, 8)
        .padding(.bottom, P145.bottomPadding)
        .onChange(of: page) {
            P145.log("P145 selection \(page.rawValue)")
            P145.selections.append(page)
        }
        .onAppear {
            P145.log("P145 ready")
        }
    }

    func goHome() {
        page = .home
        // After the update that carries the selection to the bar.
        // 在把 selection 帶到分頁列的那次更新之後。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            P145.nativeIndexAfterCode = TabViewInspection.nativeTabBars.first?.selectedIndex
        }
    }
}

/// Grey until the verdict, then green for PASS and red for FAIL.
/// 結論出現前為灰色，之後 PASS 為綠色、FAIL 為紅色。
struct P145VerdictStrip: View {
    var verdict: String

    var body: some View {
        color.frame(height: 24)
    }

    var color: Color {
        if verdict.contains("PASS") {
            Color(red: 0, green: 0.6, blue: 0)
        } else if verdict.contains("FAIL") {
            Color(red: 0.8, green: 0, blue: 0)
        } else {
            Color(red: 0.5, green: 0.5, blue: 0.5)
        }
    }
}

struct P145PageView: View {
    var name: P145Page
    var button: String?
    var action: @MainActor @Sendable () -> Void
    @State var visits = 0

    var body: some View {
        VStack(spacing: 12) {
            Text("Page \(name.rawValue)")
            if let button {
                Button(button, action: action)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            P145.log("P145 page \(name.rawValue)")
            P145.shown.append(name)
            visits += 1
            P145.visits[name] = visits
        }
        .onDisappear { P145.left.append(name) }
    }
}
