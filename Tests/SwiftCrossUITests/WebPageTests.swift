import DummyBackend
import Foundation
import Testing

@testable @_spi(Backends) import SwiftCrossUI

/// The rules of ``WebPage`` that no engine is needed for. ``WebPage`` 中不需要引擎的規則。
@MainActor
@Suite("WebPage script values")
struct WebPageScriptTests {
    @Test("null is a value and undefined is none")
    func nullAndUndefined() throws {
        #expect(try WebPageScript.value(from: "{}") == nil)
        #expect(try WebPageScript.value(from: #"{"value":null}"#) is NSNull)
    }

    @Test("A thrown error arrives with its message")
    func thrown() {
        #expect(throws: WebPage.JavaScriptError(message: "boom")) {
            try WebPageScript.value(from: #"{"error":"boom"}"#)
        }
    }

    @Test("Numbers, booleans and nested values keep their kinds")
    func kinds() throws {
        let value = try #require(
            try WebPageScript.value(from: #"{"value":{"n":42,"f":1.5,"yes":true,"list":["a",null]}}"#)
                as? [String: Any]
        )
        #expect(value["n"] as? Int == 42)
        #expect(value["f"] as? Double == 1.5)
        #expect(value["yes"] as? Bool == true)
        #expect((value["list"] as? [Any])?.first as? String == "a")
    }

    @Test("An argument that JSON cannot carry is refused")
    func badArgument() {
        #expect(throws: WebPage.JavaScriptError.self) {
            try WebPageScript.expression(body: "", arguments: ["a": Date()])
        }
    }
}

/// ``WebView2PageDriver`` against a browser played by the test. 以測試扮演的瀏覽器測試 ``WebView2PageDriver``。
@MainActor
@Suite("WebPage on WebView2")
struct WebView2PageDriverTests {
    @MainActor
    final class Browser: WebView2PageEngine {
        var pageSource = "about:blank"
        var pageTitle = ""
        var calls: [String] = []
        var answers: [String: String] = [:]
        var handlers: [String: @MainActor (String) -> Void] = [:]

        func navigatePage(to uri: String) { calls.append("navigate \(uri)") }
        func navigatePage(toString html: String) { calls.append("string \(html)") }
        func stopPage() { calls.append("stop") }
        func callDevTools(
            _ method: String, _ parameters: String, completion: @escaping @MainActor (String?) -> Void
        ) {
            calls.append("\(method) \(parameters)")
            completion(answers[method] ?? "{}")
        }
        func listenToDevTools(_ event: String, handler: @escaping @MainActor (String) -> Void) {
            handlers[event] = handler
        }
    }

    @MainActor
    final class Log {
        var reports: [String] = []
        var states: [WebPageState] = []
        var asked: [WebPage.NavigationAction] = []
        var allows = true

        func events(deciding: Bool) -> WebPageEvents {
            var events = WebPageEvents(
                stateChanged: { self.states.append($0) },
                navigation: { self.reports.append("\($0)") },
                decide: nil
            )
            if deciding {
                events.decide = { action, answer in
                    self.asked.append(action)
                    answer(self.allows)
                }
            }
            return events
        }
    }

    private func starting(
        _ driver: WebView2PageDriver, _ id: UInt64, _ uri: String, kind: WebView2PageDriver.Kind = .newDocument,
        redirected: Bool = false, user: Bool = false, body: Bool = false
    ) -> Bool {
        driver.navigationStarting(
            id: id, uri: uri, kind: kind, isRedirected: redirected, isUserInitiated: user, hasBody: body
        )
    }

    @Test("A load waits for the browser, and the list comes before the end of the load")
    func order() {
        let log = Log(), browser = Browser()
        let driver = WebView2PageDriver(events: log.events(deciding: false))
        driver.load(.url(URL(string: "http://a/x")!))
        #expect(browser.calls.isEmpty)
        driver.attach(browser)
        #expect(browser.calls.last == "navigate http://a/x")

        browser.answers["Page.getNavigationHistory"] =
            #"{"currentIndex":1,"entries":[{"id":3,"url":"http://a/","userTypedURL":"","title":"A"},"#
            + #"{"id":7,"url":"http://a/x","userTypedURL":"http://a/x","title":"X"}]}"#
        #expect(!starting(driver, 1, "http://a/x"))
        browser.pageSource = "http://a/x"
        driver.contentLoading(id: 1, isErrorPage: false)
        browser.handlers["Page.domContentEventFired"]?("{}")
        driver.navigationCompleted(id: 1, isSuccess: true, isCancelled: false, status: 0)
        #expect(log.reports == ["started(id: 1)", "committed(id: 1)", "finished(id: 1)"])
        #expect(log.states.map(\.estimatedProgress) == [0.1, 0.5, 0.8, 1])
        #expect(log.states.last?.history.map(\.id) == [3, 7])
        #expect(log.states.last?.currentIndex == 1)

        driver.load(.history(offset: -1))
        #expect(browser.calls.last == #"Page.navigateToHistoryEntry {"entryId":3}"#)
    }

    @Test("What the user starts is cancelled, asked about once, and made again")
    func deciding() {
        let log = Log(), browser = Browser()
        let driver = WebView2PageDriver(events: log.events(deciding: true))
        driver.attach(browser)
        #expect(starting(driver, 1, "http://a/", user: true))
        #expect(log.asked.map(\.navigationType) == [.linkActivated])
        #expect(browser.calls.last == "navigate http://a/")
        // The cancelled one ends without a word. 被取消的那次無聲結束。
        driver.navigationCompleted(id: 1, isSuccess: false, isCancelled: true, status: 14)
        #expect(log.reports.isEmpty)
        #expect(!starting(driver, 2, "http://a/"))
        #expect(log.asked.count == 1)
        #expect(log.reports == ["started(id: 1)"])
    }

    @Test("A denied navigation is not made again")
    func denied() {
        let log = Log(), browser = Browser()
        log.allows = false
        let driver = WebView2PageDriver(events: log.events(deciding: true))
        driver.attach(browser)
        let calls = browser.calls.count
        #expect(starting(driver, 1, "http://a/", user: true))
        driver.load(.url(URL(string: "http://b/")!))
        #expect(browser.calls.count == calls)
        #expect(log.asked.map { $0.request.url?.absoluteString } == ["http://a/", "http://b/"])
    }

    @Test("A redirect that was asked about goes on as the same navigation")
    func redirect() {
        let log = Log(), browser = Browser()
        let driver = WebView2PageDriver(events: log.events(deciding: true))
        driver.attach(browser)
        driver.load(.url(URL(string: "http://a/")!))
        #expect(!starting(driver, 1, "http://a/"))
        #expect(starting(driver, 1, "http://b/", redirected: true))
        driver.navigationCompleted(id: 1, isSuccess: false, isCancelled: true, status: 14)
        #expect(!starting(driver, 2, "http://b/"))
        driver.navigationCompleted(id: 2, isSuccess: true, isCancelled: false, status: 0)
        #expect(log.reports == ["started(id: 1)", "redirected(id: 1)", "finished(id: 1)"])
    }

    @Test("HTML with an http base URL answers the request for that URL")
    func html() {
        let log = Log(), browser = Browser()
        let driver = WebView2PageDriver(events: log.events(deciding: false))
        driver.attach(browser)
        driver.load(.html("<p>hi</p>", baseURL: URL(string: "http://p.test/dir/")!))
        #expect(browser.calls.last == "navigate http://p.test/dir/")
        browser.handlers["Fetch.requestPaused"]?(#"{"requestId":"r1"}"#)
        #expect(browser.calls.contains { $0.hasPrefix("Fetch.fulfillRequest") && $0.contains("PHA+aGk8L3A+") })
        #expect(browser.calls.last == "Fetch.disable {}")

        driver.load(.html("x", baseURL: URL(string: "file:///d/")!))
        #expect(browser.calls.last == #"string <base href="file:///d/">x"#)
    }

    @Test("A script's error keeps the browser's words")
    func scripts() {
        let log = Log(), browser = Browser()
        let driver = WebView2PageDriver(events: log.events(deciding: false))
        driver.attach(browser)
        var results: [Result<String, any Error>] = []
        browser.answers["Runtime.evaluate"] = #"{"result":{"type":"string","value":"{}"}}"#
        driver.evaluate("f(\"1\")") { results.append($0) }
        #expect(browser.calls.last?.contains(#""expression":"f(\"1\")""#) == true)
        browser.answers["Runtime.evaluate"] =
            #"{"result":{"type":"object"},"exceptionDetails":{"text":"Uncaught","exception":{"description":"SyntaxError: x"}}}"#
        driver.evaluate("(") { results.append($0) }
        #expect((try? results[0].get()) == "{}")
        #expect(throws: WebPage.JavaScriptError(message: "SyntaxError: x")) { try results[1].get() }
    }
}

/// ``WebPage`` with an engine that asks the app as soon as a load is asked for, as those of Android and WebView2 do.
/// 以「一被要求載入就詢問 app」的引擎測試 ``WebPage``,Android 與 WebView2 的引擎即是如此。
@MainActor
private final class PageStub {
    static var all: [ObjectIdentifier: PageStub] = [:]
    let widget = DummyBackend().createContainer()
    let events: WebPageEvents
    var asked = 0
    var started: [String] = []

    init(events: WebPageEvents) {
        self.events = events
        Self.all[ObjectIdentifier(widget)] = self
    }
}

extension DummyBackend: BackendFeatures.WebPages {
    public func createWebPageView(events: WebPageEvents) -> Widget { PageStub(events: events).widget }

    public func loadWebPage(_ view: Widget, _ load: WebPageLoad) {
        guard let stub = PageStub.all[ObjectIdentifier(view)], case .url(let url) = load else { return }
        stub.asked += 1
        let id = stub.asked
        stub.events.decide?(WebPage.NavigationAction(url: url, navigationType: .other)) { allowed in
            guard allowed, id == stub.asked else { return }
            stub.started.append(url.absoluteString)
            stub.events.navigation(.started(id: id))
            stub.events.navigation(.committed(id: id))
            stub.events.navigation(.finished(id: id))
        }
    }

    public func stopLoadingWebPage(_ view: Widget) {}

    public func evaluateWebPageScript(
        _ view: Widget,
        _ expression: String,
        completion: @escaping @MainActor (Result<String, any Error>) -> Void
    ) {}
}

@MainActor
@Suite("WebPage decisions", .timeLimit(.minutes(1)))
struct WebPageDecisionTests {
    struct DenyA: WebPage.NavigationDeciding {
        mutating func decidePolicy(for action: WebPage.NavigationAction) async -> WebPage.NavigationActionPolicy {
            guard action.request.url?.host == "a" else {
                try? await Task.sleep(for: .milliseconds(100))
                return .allow
            }
            return .cancel
        }
    }

    private func events(_ sequence: WebPage.NavigationEvents) async throws -> [WebPage.NavigationEvent] {
        var events: [WebPage.NavigationEvent] = []
        for try await event in sequence { events.append(event) }
        return events
    }

    @Test("Denying a load that was replaced leaves the one that replaced it")
    func deniedLate() async throws {
        let page = WebPage(navigationDecider: DenyA())
        _ = page.engine(on: DummyBackend())
        let first = page.load(URL(string: "http://a/"))
        let second = page.load(URL(string: "http://b/"))
        await #expect(throws: WebPage.NavigationError.self) { try await events(first) }
        #expect(try await events(second) == [.startedProvisionalNavigation, .committed, .finished])
    }

    @Test("Stopping before the decider has heard of a load ends it")
    func stoppedAtOnce() async throws {
        let page = WebPage(navigationDecider: DenyA())
        let widget = page.engine(on: DummyBackend()).widget as! DummyBackend.Widget
        let load = page.load(URL(string: "http://b/"))
        page.stopLoading()
        await #expect(throws: WebPage.NavigationError.self) { try await events(load) }
        try await Task.sleep(for: .milliseconds(300))
        #expect(PageStub.all[ObjectIdentifier(widget)]?.started == [])
    }
}

#if os(macOS)
    import AppKitBackend

    /// ``WebPage`` with WebKit itself, on pages in a folder of its own and without a window.
    /// 以 WebKit 本身測試 ``WebPage``;頁面位於自己的資料夾，且沒有視窗。
    @MainActor
    @Suite("WebPage on WebKit", .serialized, .timeLimit(.minutes(1)))
    struct WebKitPageTests {
        let folder: URL
        let backend = AppKitBackend()

        init() throws {
            folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("scui-webpage-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (name, title, next) in [("one", "One", "two"), ("two", "Two", "one")] {
                try Data("<title>\(title)</title><a id=next href=\(next).html>next</a><p id=low>low</p>".utf8)
                    .write(to: folder.appendingPathComponent("\(name).html"))
            }
        }

        func file(_ name: String) -> URL { folder.appendingPathComponent("\(name).html") }

        func page(_ decider: some WebPage.NavigationDeciding = Everything()) -> WebPage {
            let page = WebPage(navigationDecider: decider)
            _ = page.engine(on: backend)
            return page
        }

        struct Everything: WebPage.NavigationDeciding {}

        func events(_ sequence: WebPage.NavigationEvents) async throws -> [WebPage.NavigationEvent] {
            var events: [WebPage.NavigationEvent] = []
            for try await event in sequence { events.append(event) }
            return events
        }

        @Test("Loading, history, scripts and reloading")
        func session() async throws {
            let page = page()
            #expect(
                try await events(page.load(file("one")))
                    == [.startedProvisionalNavigation, .committed, .finished]
            )
            #expect(page.title == "One")
            #expect(!page.isLoading)
            #expect(page.estimatedProgress == 1)
            #expect(page.url?.lastPathComponent == "one.html")

            #expect(try await page.callJavaScript("return a + b", arguments: ["a": 2, "b": 40]) as? Int == 42)
            #expect(
                try await page.callJavaScript(
                    "await new Promise(r => setTimeout(r, 20)); return document.title"
                ) as? String == "One"
            )
            await #expect(throws: WebPage.JavaScriptError(message: "boom")) {
                try await page.callJavaScript("throw new Error('boom')")
            }
            await #expect(throws: WebPage.JavaScriptError.self) { try await page.callJavaScript("return )") }

            let all = page.navigations
            try await page.callJavaScript("document.getElementById('next').click()")
            for try await event in all where event == .finished { break }
            #expect(page.title == "Two")
            #expect(page.backForwardList.backList.map(\.title) == ["One"])
            _ = try await events(page.load(page.backForwardList.backList[0]))
            #expect(page.title == "One")
            #expect(page.backForwardList.forwardList.map(\.url.lastPathComponent) == ["two.html"])
            _ = try await events(page.load(#require(page.backForwardList[1])))
            #expect(page.title == "Two")

            try await page.callJavaScript("window.mark = 1")
            _ = try await events(page.reload())
            #expect(try await page.callJavaScript("return window.mark") == nil)
        }

        @Test("A fragment of the same document ends its sequence")
        func fragment() async throws {
            let page = page()
            _ = try await events(page.load(file("one")))
            let low = try #require(URL(string: file("one").absoluteString + "#low"))
            #expect(try await events(page.load(low)).last == .finished)
        }

        @Test("HTML is resolved against its base URL")
        func html() async throws {
            let page = page()
            _ = try await events(page.load(html: "<title>H</title>", baseURL: URL(string: "http://p.test/d/")!))
            #expect(page.title == "H")
            #expect(try await page.callJavaScript("return new URL('x', document.baseURI).href") as? String == "http://p.test/d/x")
        }

        @Test("What fails throws")
        func failures() async throws {
            let page = page()
            await #expect(throws: WebPage.NavigationError.self) { try await events(page.load(file("missing"))) }
            await #expect(throws: WebPage.NavigationError.self) {
                try await events(page.load(URL(string: "http://127.0.0.1:49151/")))
            }
            await #expect(throws: WebPage.NavigationError.self) { try await events(page.load(nil)) }
            #expect(!page.isLoading)
        }

        @Test("The last of two loads wins, and the first throws")
        func twoLoads() async throws {
            let page = page()
            let first = page.load(file("one"))
            let second = page.load(file("two"))
            await #expect(throws: WebPage.NavigationError.self) { try await events(first) }
            #expect(try await events(second).last == .finished)
            #expect(page.title == "Two")
        }

        @Test("Stopping leaves the document that was there")
        func stopping() async throws {
            let page = page()
            _ = try await events(page.load(file("one")))
            let load = page.load(file("two"))
            page.stopLoading()
            await #expect(throws: WebPage.NavigationError.self) { try await events(load) }
            try await Task.sleep(for: .milliseconds(300))
            #expect(!page.isLoading)
            #expect(try await page.callJavaScript("return document.title") as? String == "One")
        }

        struct NotTwo: WebPage.NavigationDeciding {
            mutating func decidePolicy(for action: WebPage.NavigationAction) async -> WebPage.NavigationActionPolicy {
                action.request.url?.lastPathComponent == "two.html" ? .cancel : .allow
            }
        }

        @Test("A denied navigation does not happen, by the app or by the page")
        func denied() async throws {
            let page = page(NotTwo())
            _ = try await events(page.load(file("one")))
            await #expect(throws: WebPage.NavigationError.self) { try await events(page.load(file("two"))) }
            try await page.callJavaScript("document.getElementById('next').click()")
            try await Task.sleep(for: .milliseconds(300))
            #expect(page.title == "One")
        }

        @Test("The document outlives the view that showed it")
        func moving() async throws {
            let page = page()
            _ = try await events(page.load(file("one")))
            try await page.callJavaScript("window.keep = 7")
            let engine = page.engine(on: backend)
            let first = backend.createContainer(), second = backend.createContainer()
            let firstPlace = WebPagePlace(), secondPlace = WebPagePlace()
            engine.move(to: first, place: firstPlace, backend: backend)
            engine.move(to: second, place: secondPlace, backend: backend)
            #expect(first.subviews.isEmpty)
            #expect(second.subviews.count == 1)
            #expect(!engine.isIn(firstPlace))
            #expect(engine.isIn(secondPlace))
            #expect(try await page.callJavaScript("return window.keep") as? Int == 7)
        }
    }
#endif
