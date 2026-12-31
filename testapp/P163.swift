import DefaultBackend
import Foundation
import Observation
import SwiftCrossUI

#if os(macOS)
    import AppKit
#endif

// P163: a WebPage the app loads, drives and observes, in WebView(page).
//
// The app writes its own pages to a folder and needs no network. By itself, one step after another:
//   1. one.html loads: exactly started, committed, finished; the title and URL; isLoading on and off; a progress between 0
//      and 1 on the way. The title is also read off the text the view shows.
//   2. callJavaScript: arguments and a number back, an awaited promise, a dictionary, undefined, a thrown error, a syntax error.
//   3. The page follows its own link to two.html: the back list has "One", `navigations` heard it.
//   4. Back and forward through items of the list; reload clears what a script left in the window.
//   5. The decider denies blocked.html, asked for by the app and by a link: the page stays.
//   6. A missing file and a closed port fail with failedProvisionalNavigation, load(nil) with invalidURL.
//   7. HTML from a string resolves its relative URLs against the base URL.
//   8. stopLoading ends the load's sequence and keeps the document.
//   9. The page moves to a second WebView and is still the same document: a value a script left is there.
// Then "P163 PASS" or "P163 FAIL (...)" in the window, on stdout and in p163-debug-events.log. Nothing is pressed.
// `-p163 blind`: the decider allows everything and the missing file is not missing; the verdict must be FAIL.
//
// P163:由 app 載入、驅動並觀察的 WebPage,顯示於 WebView(page)。app 把自己的頁面寫進資料夾，不需要網路。它自行依序:1. 載入 one.html:恰好
// started、committed、finished;標題與 URL;isLoading 開與關；途中有介於 0 與 1 的進度。標題也從 view 顯示的文字讀回。2. callJavaScript:參數
// 與數字、等待 promise、字典、undefined、丟出的錯誤、語法錯誤。3. 頁面自己跟隨連結到 two.html:後退清單有「One」,`navigations` 聽得到。4. 以清單
// 項目後退與前進;reload 會清掉腳本留在 window 的值。5. decider 拒絕 blocked.html,由 app 與由連結要求皆然：頁面不變。6. 不存在的檔案與關閉的 port
// 以 failedProvisionalNavigation 失敗,load(nil) 以 invalidURL 失敗。7. 字串中的 HTML 以 base URL 解析相對 URL。8. stopLoading 結束該載入的序列並保留
// 文件。9. 頁面移到第二個 WebView 仍是同一份文件：腳本留下的值還在。最後在視窗、stdout 與 p163-debug-events.log 給出「P163 PASS」或
// 「P163 FAIL (...)」。不需按任何東西。`-p163 blind`:decider 全部允許，且不存在的檔案其實存在；結果必須是 FAIL。
//
// Build this file as a standalone app target.

@MainActor
@Observable
final class P163 {
    static let shared = P163()
    static let isBlind = CommandLine.arguments.contains("blind")

    struct Decider: WebPage.NavigationDeciding {
        var asked = 0

        mutating func decidePolicy(for action: WebPage.NavigationAction) async -> WebPage.NavigationActionPolicy {
            asked += 1
            let name = action.request.url?.lastPathComponent ?? ""
            P163.log("P163 asked \(asked): \(name) (\(action.navigationType))")
            P163.shared.asked.append(name)
            return name == "blocked.html" && !P163.isBlind ? .cancel : .allow
        }
    }

    struct Failure: Error, CustomStringConvertible {
        var description: String
    }

    let page = WebPage(navigationDecider: Decider())
    var status = "Starting"
    var isMoved = false
    @ObservationIgnored var asked: [String] = []
    /// The titles the view's body has read. view 的 body 讀到的標題。
    @ObservationIgnored var shownTitles: Set<String> = []
    @ObservationIgnored var step = "the first load"
    @ObservationIgnored var hasStarted = false
    @ObservationIgnored var isJudged = false
    @ObservationIgnored var passed = 0

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p163-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    /// A folder the app may write and its web view may read. app 可寫、其網頁視圖可讀的資料夾。
    static let folder: URL = {
        #if os(Android)
            let command = (try? String(contentsOfFile: "/proc/self/cmdline", encoding: .utf8)) ?? ""
            let package = command.split(separator: "\0").first.map(String.init) ?? ""
            let parent = URL(fileURLWithPath: "/data/data/\(package)/cache", isDirectory: true)
        #elseif os(iOS)
            let parent = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        #else
            let parent = FileManager.default.temporaryDirectory
        #endif
        return parent.appendingPathComponent("p163", isDirectory: true)
    }()

    func file(_ name: String) -> URL { Self.folder.appendingPathComponent(name) }

    func writePages() throws {
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        func write(_ name: String, _ title: String, _ colour: String, _ more: String) throws {
            let html = """
                <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width">
                <title>\(title)</title></head>
                <body style="font: 20px sans-serif; background: \(colour)"><h1>Page \(title)</h1>\(more)</body></html>
                """
            try Data(html.utf8).write(to: file(name))
        }
        // The script holds the load up, so that there is a progress to see. 腳本拖住載入，才有進度可看。
        let slow = "<script>const end = Date.now() + 400; while (Date.now() < end) {}</script>"
        let links = "<p><a id=next href=two.html>two</a> <a id=blocked href=blocked.html>blocked</a></p>"
        try write("one.html", "One", "#cfe8ff", links + slow + "<p>the end</p>")
        try write("two.html", "Two", "#d8f5d0", "<p><a id=blocked href=blocked.html>blocked</a></p>")
        try write("blocked.html", "Blocked", "#ffd0d0", "")
        if Self.isBlind {
            try write("missing.html", "Missing", "#ffd0d0", "")
        } else {
            try? FileManager.default.removeItem(at: file("missing.html"))
        }
    }

    // MARK: Checks

    func expect(_ condition: Bool, _ failure: @autoclosure () -> String) throws {
        if !condition { throw Failure(description: failure()) }
    }

    func events(_ sequence: WebPage.NavigationEvents) async throws -> [WebPage.NavigationEvent] {
        var events: [WebPage.NavigationEvent] = []
        for try await event in sequence { events.append(event) }
        return events
    }

    func number(_ value: Any?) -> Double? {
        (value as? Int).map(Double.init) ?? value as? Double
    }

    /// Waits for what is reported after an event, such as a title; the condition itself is the check.
    /// 等待在事件之後才回報的事(例如標題);條件本身就是檢查。
    func wait(_ what: String, until condition: () async throws -> Bool) async throws {
        for _ in 0..<100 {
            if try await condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw Failure(description: "waited in vain for \(what)")
    }

    func isFailedLoad(_ sequence: WebPage.NavigationEvents) async -> String? {
        do {
            return "it ended with \(try await events(sequence))"
        } catch WebPage.NavigationError.failedProvisionalNavigation(let error) {
            Self.log("P163 as it should, failed: \(error)")
            return nil
        } catch {
            return "it threw \(error)"
        }
    }

    func run() async {
        guard !hasStarted else { return }
        hasStarted = true
        Task {
            try? await Task.sleep(for: .seconds(45))
            judge("no end after 45 s, at: \(step)")
        }
        do {
            try writePages()
            try await step("load") { try await load() }
            try await step("scripts") { try await scripts() }
            try await step("link") { try await link() }
            try await step("history") { try await history() }
            try await step("deny") { try await deny() }
            try await step("failures") { try await failures() }
            try await step("html") { try await html() }
            try await step("stop") { try await stop() }
            try await step("move") { try await move() }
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
        Self.log("P163 step passed: \(name)")
    }

    func judge(_ failure: String?) {
        guard !isJudged else { return }
        isJudged = true
        status = failure.map { "P163 FAIL (\($0))" } ?? "P163 PASS (\(passed) steps)"
        Self.log(status)
    }

    func load() async throws {
        var progress: Set<Double> = []
        let watcher = Task { @MainActor in
            while !Task.isCancelled {
                if page.isLoading { progress.insert(page.estimatedProgress) }
                try? await Task.sleep(for: .milliseconds(5))
            }
        }
        defer { watcher.cancel() }
        let seen = try await events(page.load(file("one.html")))
        try expect(seen == [.startedProvisionalNavigation, .committed, .finished], "the events were \(seen)")
        try expect(page.title == "One", "the title is \"\(page.title)\"")
        try expect(page.url?.lastPathComponent == "one.html", "the URL is \(String(describing: page.url))")
        try expect(!page.isLoading, "it is still loading")
        try expect(page.estimatedProgress == 1, "the progress ended at \(page.estimatedProgress)")
        Self.log("P163 progress seen: \(progress.sorted())")
        try expect(progress.contains { $0 > 0 && $0 < 1 }, "no progress on the way: \(progress.sorted())")
        try await wait("the view to show the title") { shownTitles.contains("One") }
    }

    func scripts() async throws {
        let sum = try await page.callJavaScript("return a + b", arguments: ["a": 2, "b": 40])
        try expect(number(sum) == 42, "2 + 40 is \(String(describing: sum))")
        let late = try await page.callJavaScript(
            "await new Promise(r => setTimeout(r, 50)); return document.title + text", arguments: ["text": "\"é界"]
        )
        try expect(late as? String == "One\"é界", "after a promise: \(String(describing: late))")
        let object = try await page.callJavaScript("return {list: [1, 'two', null], yes: true}") as? [String: Any]
        let list = object?["list"] as? [Any]
        try expect(
            list?.count == 3 && number(list?[0]) == 1 && list?[1] as? String == "two" && list?[2] is NSNull
                && object?["yes"] as? Bool == true,
            "the object is \(String(describing: object))"
        )
        let nothing = try await page.callJavaScript("window.nothing = 1")
        try expect(nothing == nil, "undefined is \(String(describing: nothing))")
        do {
            try await page.callJavaScript("throw new Error('boom')")
            throw Failure(description: "a thrown error was lost")
        } catch let error as WebPage.JavaScriptError {
            try expect(error.message.contains("boom"), "the error is \(error)")
        }
        do {
            try await page.callJavaScript("return )")
            throw Failure(description: "a syntax error was lost")
        } catch let error as WebPage.JavaScriptError {
            Self.log("P163 as it should, a syntax error: \(error)")
        }
    }

    func click(_ id: String) async throws {
        try await page.callJavaScript("setTimeout(() => document.getElementById(id).click(), 0)", arguments: ["id": id])
    }

    func link() async throws {
        let all = page.navigations
        try await click("next")
        var seen: [WebPage.NavigationEvent] = []
        for try await event in all {
            seen.append(event)
            if event == .finished { break }
        }
        try expect(seen == [.startedProvisionalNavigation, .committed, .finished], "`navigations` had \(seen)")
        try expect(page.title == "Two", "the title is \"\(page.title)\"")
        let back = page.backForwardList.backList.map { $0.url.lastPathComponent }
        try expect(back == ["one.html"], "the back list is \(back)")
        try expect(page.backForwardList.backList[0].title == "One", "its title is not One")
        try expect(asked.contains("two.html"), "the decider was asked only about \(asked)")
    }

    func history() async throws {
        guard let back = page.backForwardList.backList.last else { throw Failure(description: "nothing to go back to") }
        _ = try await events(page.load(back))
        try expect(page.title == "One", "back is \"\(page.title)\"")
        try expect(page.backForwardList.forwardList.count == 1, "nothing is forward")
        guard let forward = page.backForwardList[1] else { throw Failure(description: "no item 1") }
        _ = try await events(page.load(forward))
        try expect(page.title == "Two", "forward is \"\(page.title)\"")
        try expect(page.backForwardList[1] == nil, "there is more forward")
        try await page.callJavaScript("window.mark = 1")
        _ = try await events(page.reload())
        try expect(try await page.callJavaScript("return window.mark") == nil, "reload kept the document")
        try await page.callJavaScript("window.mark = 1")
        _ = try await events(page.reload(fromOrigin: true))
        try expect(try await page.callJavaScript("return window.mark") == nil, "reload from origin kept the document")
    }

    func deny() async throws {
        let byApp = await isFailedLoad(page.load(file("blocked.html")))
        try expect(byApp == nil, "the denied load: \(byApp ?? "")")
        asked = []
        try await click("blocked")
        try await wait("the decider to be asked about the link") { asked.contains("blocked.html") }
        try await Task.sleep(for: .milliseconds(500))
        let title = try await page.callJavaScript("return document.title") as? String
        try expect(title == "Two" && page.title == "Two", "a denied link went to \(title ?? "nothing")")
    }

    func failures() async throws {
        let missing = await isFailedLoad(page.load(file("missing.html")))
        try expect(missing == nil, "the missing file: \(missing ?? "")")
        let closed = await isFailedLoad(page.load(URL(string: "http://127.0.0.1:49151/")))
        try expect(closed == nil, "the closed port: \(closed ?? "")")
        try expect(!page.isLoading, "a failed load is still loading")
        do {
            _ = try await events(page.load(nil))
            throw Failure(description: "load(nil) did not throw")
        } catch WebPage.NavigationError.invalidURL {}
    }

    func html() async throws {
        let base = URL(string: "http://p163.test/dir/")!
        let html = "<!doctype html><title>Text</title><body style='background:#fff3c4'><h1>From a string é界</h1>"
        let seen = try await events(page.load(html: html, baseURL: base))
        try expect(seen.last == .finished, "the events were \(seen)")
        try expect(page.title == "Text", "the title is \"\(page.title)\"")
        let resolved = try await page.callJavaScript(
            "const a = document.createElement('a'); a.href = 'x.png'; return a.href + document.querySelector('h1').innerText"
        )
        try expect(
            resolved as? String == "http://p163.test/dir/x.pngFrom a string é界",
            "it resolves to \(String(describing: resolved))"
        )
    }

    func stop() async throws {
        _ = try await events(page.load(file("two.html")))
        let load = page.load(file("one.html"))
        page.stopLoading()
        let stopped = await isFailedLoad(load)
        try expect(stopped == nil, "the stopped load: \(stopped ?? "")")
        try await Task.sleep(for: .milliseconds(700))
        let title = try await page.callJavaScript("return document.title") as? String
        try expect(title == "Two", "after stopLoading the document is \(title ?? "nothing")")
        try await wait("isLoading to end") { !page.isLoading }
    }

    func move() async throws {
        try await page.callJavaScript("window.keep = 7; document.querySelector('h1').innerText += ', moved'")
        isMoved = true
        try await Task.sleep(for: .seconds(1))
        let kept = try await page.callJavaScript("return window.keep")
        try expect(number(kept) == 7, "after the move the script's value is \(String(describing: kept))")
        try expect(page.title == "Two", "after the move the title is \"\(page.title)\"")
        #if os(macOS)
            // A web view put into the frame of a GTK window made AppKit draw the title over the buttons (macOS 27.0.1).
            // 網頁視圖若放進 GTK 視窗的外框,AppKit 會把標題畫在按鈕上(macOS 27.0.1)。
            for window in NSApplication.shared.windows where window.isVisible && window.title.hasPrefix("P163") {
                func title(in view: NSView) -> NSTextField? {
                    // The app's own text says the same as the title. app 自己的文字與標題相同。
                    if view === window.contentView { return nil }
                    if let field = view as? NSTextField, field.stringValue == window.title { return field }
                    return view.subviews.lazy.compactMap(title(in:)).first
                }
                guard let button = window.standardWindowButton(.zoomButton), let frame = window.contentView?.superview,
                    let field = title(in: frame)
                else { throw Failure(description: "the window has no title or no buttons") }
                let left = field.convert(field.bounds, to: nil).minX, right = button.convert(button.bounds, to: nil).maxX
                Self.log("P163 the title starts at \(left), the buttons end at \(right)")
                try expect(left >= right, "the title starts at \(left), over the buttons, which end at \(right)")
            }
        #endif
    }
}

@main
struct P163App: App {
    var body: some Scene {
        WindowGroup("P163 WebPage") {
            P163View()
        }
        .defaultSize(width: 560, height: 520)
    }
}

struct P163View: View {
    var run: P163 { P163.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("P163 WebPage")
            Text(run.status)
            Text(title)
            Text(run.page.isLoading ? "Loading" : "Idle")
            if run.isMoved {
                VStack(alignment: .leading, spacing: 4) {
                    Text("The second WebView:")
                    WebView(run.page)
                        .frame(minHeight: 180)
                }
            } else {
                WebView(run.page)
                    .frame(minHeight: 200)
            }
        }
        .padding(16)
        .task { await run.run() }
    }

    var title: String {
        run.shownTitles.insert(run.page.title)
        return "Title: \(run.page.title)"
    }
}
