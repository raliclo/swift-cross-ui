import Foundation
import Observation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// A web page the app loads, drives and observes. Shown by ``WebView/init(_:)-(WebPage)``.
///
/// ```swift
/// struct Browser: View {
///     @State var page = WebPage()
///
///     var body: some View {
///         VStack {
///             Text(page.title)
///             Button("Back") { page.backForwardList.backList.last.map { _ = page.load($0) } }
///             WebView(page)
///         }
///         .onAppear { page.load(URL(string: "https://swift.org")) }
///     }
/// }
/// ```
///
/// The page outlives the view: a page taken off the screen and shown again elsewhere is the same document. One view
/// shows a page at a time; the view made last has it.
///
/// Names and signatures are those of WebKit's `WebPage` (iOS 26, macOS 26). Differences: the event sequences are
/// `AsyncThrowingStream`s; a navigation that is cancelled ends only its own sequence, not ``navigations``;
/// `callJavaScript` hands results over as JSON, so a `Date` arrives as a string.
///
/// The engine is WebKit on Apple platforms (GtkBackend on macOS too), WebKitGTK on Linux, WebView2 on Windows and the
/// Android WebView. A page may load before a view shows it, except on Windows: WebView2 lives in a window, so there
/// loads and scripts wait until a ``WebView`` shows the page.
///
/// 由 app 載入、驅動並觀察的網頁，以 ``WebView/init(_:)-(WebPage)`` 顯示。頁面比 view 活得久：從螢幕上移除、又在別處顯示的頁面仍是同一份
/// 文件。一個頁面同時只由一個 view 顯示，歸最後建立的那個。名稱與簽名同 WebKit 的 `WebPage`(iOS 26、macOS 26)。差異：事件序列是
/// `AsyncThrowingStream`;被取消的導覽只結束自己的序列，不結束 ``navigations``;`callJavaScript` 的結果以 JSON 傳遞，所以 `Date` 會是字串。
/// 引擎:Apple 平台(含 macOS 上的 GtkBackend)為 WebKit,Linux 為 WebKitGTK,Windows 為 WebView2,Android 為其 WebView。頁面可在被 view
/// 顯示之前載入,Windows 除外:WebView2 存在於視窗之中，因此載入與腳本會等到 ``WebView`` 顯示該頁面。
@MainActor
@Observable
public final class WebPage {
    /// The steps of a navigation, in order; ends when it finishes and throws a ``NavigationError`` when it does not.
    /// 一次導覽依序的各步；完成時結束，未完成時丟出 ``NavigationError``。
    public typealias NavigationEvents = AsyncThrowingStream<NavigationEvent, any Error>

    /// The URL of the current document, or of the one being loaded. 目前文件(或載入中文件)的 URL。
    public private(set) var url: URL?
    /// The document's title; empty without one. 文件標題；沒有時為空字串。
    public private(set) var title = ""
    public private(set) var isLoading = false
    /// An estimate of how much of the page has loaded, from 0 to 1. WebView2 has no such figure; there it moves at the
    /// start, when content arrives, when the document is parsed and at the end.
    /// 頁面已載入多少的估計，由 0 到 1。WebView2 沒有這個數字；在那裡它於開始、內容到達、文件剖析完成與結束時前進。
    public private(set) var estimatedProgress = 0.0
    public private(set) var backForwardList = BackForwardList(items: [], currentIndex: nil)

    @ObservationIgnored private var engine: WebPageEngine?
    @ObservationIgnored private var navigationDecider: (any NavigationDeciding)?
    /// Asked for before there was an engine. 在引擎存在之前要求的載入。
    @ObservationIgnored private var waitingLoad: WebPageLoad?
    @ObservationIgnored private var waitingScripts: [@MainActor (WebPageEngine?) -> Void] = []
    /// Asked for, and the engine has not started it. 已要求，引擎尚未開始。
    @ObservationIgnored private var issued: PageNavigation?
    @ObservationIgnored private var active: PageNavigation?
    /// How often the app has stopped loading. app 停止載入的次數。
    @ObservationIgnored private var stops = 0
    @ObservationIgnored private var listeners: [Int: NavigationEvents.Continuation] = [:]
    @ObservationIgnored private var nextListener = 0

    public convenience init() {
        self.init(decider: nil)
    }

    /// - Parameter navigationDecider: Asked before each navigation of the page. 每次頁面導覽之前都會詢問它。
    public convenience init(navigationDecider: some NavigationDeciding) {
        self.init(decider: navigationDecider)
    }

    private init(decider: (any NavigationDeciding)?) {
        navigationDecider = decider
    }

    isolated deinit {
        for navigation in [issued, active] { navigation?.end(throwing: NavigationError.pageClosed) }
        for listener in listeners.values { listener.finish(throwing: NavigationError.pageClosed) }
        for script in waitingScripts { script(nil) }
    }

    // MARK: Loading

    /// Loads a URL. A `nil` URL throws ``NavigationError/invalidURL`` from the sequence.
    /// 載入 URL;`nil` 會由序列丟出 ``NavigationError/invalidURL``。
    @discardableResult
    public func load(_ url: URL?) -> NavigationEvents {
        guard let url else { return Self.failed(.invalidURL) }
        return begin(.url(url))
    }

    /// Loads HTML from a string; relative URLs in it are resolved against `baseURL`.
    ///
    /// WebView2 takes at most 2 MB unless `baseURL` is an http or https URL.
    /// 載入字串中的 HTML;其中的相對 URL 以 `baseURL` 解析。除非 `baseURL` 是 http 或 https,WebView2 最多接受 2 MB。
    @discardableResult
    public func load(html: String, baseURL: URL = URL(string: "about:blank")!) -> NavigationEvents {
        begin(.html(html, baseURL: baseURL))
    }

    /// Goes to an entry of ``backForwardList``. 前往 ``backForwardList`` 中的項目。
    @discardableResult
    public func load(_ item: BackForwardList.Item) -> NavigationEvents {
        guard let offset = backForwardList.offset(of: item) else { return Self.failed(.invalidURL) }
        return begin(offset == 0 ? .reload(fromOrigin: false) : .history(offset: offset))
    }

    /// Loads the page again; `fromOrigin` goes past the cache. 重新載入頁面;`fromOrigin` 略過快取。
    @discardableResult
    public func reload(fromOrigin: Bool = false) -> NavigationEvents {
        begin(.reload(fromOrigin: fromOrigin))
    }

    /// Stops loading. The sequence of the load that was going on throws; ``navigations`` goes on.
    /// 停止載入。進行中那次載入的序列會丟出錯誤;``navigations`` 繼續。
    public func stopLoading() {
        waitingLoad = nil
        stops += 1
        engine?.stop()
        let cancelled = NavigationError.failedProvisionalNavigation(CancellationError())
        issued?.end(throwing: cancelled)
        active?.end(throwing: cancelled)
        issued = nil
        active = nil
    }

    /// The events of every navigation from now on, the app's and the user's. Throws when one fails; ask again for the
    /// navigations after that. 從現在起每次導覽的事件，不論由 app 或使用者發起。有一次失敗時丟出錯誤；要之後的導覽請再要一次。
    public var navigations: NavigationEvents {
        let (stream, continuation) = NavigationEvents.makeStream()
        let id = nextListener
        nextListener += 1
        listeners[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.listeners[id] = nil }
        }
        return stream
    }

    private static func failed(_ error: NavigationError) -> NavigationEvents {
        NavigationEvents { $0.finish(throwing: error) }
    }

    private func begin(_ load: WebPageLoad) -> NavigationEvents {
        let (stream, continuation) = NavigationEvents.makeStream()
        issued?.end(throwing: NavigationError.failedProvisionalNavigation(CancellationError()))
        let navigation = PageNavigation(load, continuation, mayStartLate: issued != nil)
        navigation.origin = (url, backForwardList.currentIndex)
        issued = navigation
        if let engine = engine ?? WebPages.make(for: self) {
            engine.load(load)
        } else {
            waitingLoad = load
        }
        return stream
    }

    // MARK: Scripts

    /// Runs `functionBody` as the body of an async JavaScript function in the page and returns its value.
    ///
    /// ```swift
    /// let sum = try await page.callJavaScript("return a + b", arguments: ["a": 2, "b": 40])
    /// ```
    ///
    /// - Parameters:
    ///   - functionBody: May use `await`, and returns with `return`. 可使用 `await`,以 `return` 回傳。
    ///   - arguments: Named values the body can use: strings, numbers, booleans, `NSNull`, and arrays and dictionaries of
    ///     them. 函式主體可用的具名值：字串、數字、布林、`NSNull`,以及由它們組成的陣列與字典。
    /// - Returns: `nil` for `undefined`, `NSNull` for `null`, otherwise a string, number, boolean, array or dictionary. A
    ///   number is an `NSNumber` on Apple platforms, as from WebKit; elsewhere an `Int` when it is whole and a `Double`
    ///   when not. `undefined` 為 `nil`,`null` 為 `NSNull`,其餘為字串、數字、布林、陣列或字典。數字在 Apple 平台是 `NSNumber`(同 WebKit),
    ///   其他平台則整數為 `Int`、非整數為 `Double`。
    /// - Throws: ``JavaScriptError`` when the function throws, does not parse, or its document goes away first.
    ///   函式丟出錯誤、無法剖析，或其文件先消失時丟出 ``JavaScriptError``。
    @discardableResult
    public func callJavaScript(_ functionBody: String, arguments: [String: Any] = [:]) async throws -> Any? {
        let expression = try WebPageScript.expression(body: functionBody, arguments: arguments)
        let answer = try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<String, any Error>) in
            let run: @MainActor (WebPageEngine?) -> Void = { engine in
                guard let engine else {
                    continuation.resume(throwing: NavigationError.pageClosed)
                    return
                }
                engine.evaluate(expression) { continuation.resume(with: $0) }
            }
            if let engine = engine ?? WebPages.make(for: self) {
                run(engine)
            } else {
                waitingScripts.append(run)
            }
        }
        return try WebPageScript.value(from: answer)
    }

    // MARK: The engine

    /// The page's engine, made on `backend` if there is none yet. 頁面的引擎；尚未存在時在 `backend` 上建立。
    func engine(on backend: some BackendFeatures.WebPages) -> WebPageEngine {
        if let engine { return engine }
        var decide: (@MainActor (NavigationAction, @escaping @MainActor (Bool) -> Void) -> Void)?
        if navigationDecider != nil {
            decide = { [weak self] action, answer in
                // Now, not when the task runs: by then the app may have stopped this load or asked for another one.
                // 在此刻取得，而非 task 執行時：到那時 app 可能已停止這次載入，或要求了另一次。
                let load = self?.issued, stops = self?.stops
                Task { @MainActor in
                    let isAllowed = await self?.decide(action, for: load, stops) ?? false
                    answer(isAllowed)
                }
            }
        }
        let engine = WebPageEngine(
            backend: backend,
            events: WebPageEvents(
                stateChanged: { [weak self] in self?.update($0) },
                navigation: { [weak self] in self?.report($0) },
                decide: decide
            )
        )
        self.engine = engine
        if let load = waitingLoad {
            waitingLoad = nil
            engine.load(load)
        }
        let scripts = waitingScripts
        waitingScripts = []
        for script in scripts { script(engine) }
        return engine
    }

    private func decide(_ action: NavigationAction, for load: PageNavigation?, _ stops: Int?) async -> Bool {
        // A copy, so that two questions at once are not two writes at once. 用副本，讓同時的兩個詢問不會是同時的兩次寫入。
        guard var decider = navigationDecider else { return true }
        if stops != self.stops { return false }
        let policy = await decider.decidePolicy(for: action)
        navigationDecider = decider
        // Stopped while the decider was thinking. 在 decider 思考期間被停止。
        if stops != self.stops { return false }
        if policy == .cancel, let issued, issued === load {
            issued.end(throwing: NavigationError.failedProvisionalNavigation(CancellationError()))
            self.issued = nil
        }
        return policy == .allow
    }

    private func update(_ state: WebPageState) {
        // Only what changed, so a view that reads the title is not laid out for each step of the progress.
        // 只更新有變化的部分，讀取標題的 view 才不會隨進度的每一步重新排版。
        if url != state.url { url = state.url }
        if title != state.title { title = state.title }
        if isLoading != state.isLoading { isLoading = state.isLoading }
        if estimatedProgress != state.estimatedProgress { estimatedProgress = state.estimatedProgress }
        let list = BackForwardList(items: state.history, currentIndex: state.currentIndex)
        if backForwardList != list { backForwardList = list }

        // A move within one document (a fragment, or history made by the page) is no navigation to the engine, so nothing
        // else would end the sequence. 同一份文件內的移動(fragment,或頁面自己建立的歷史)對引擎而言不是導覽，所以沒有別的東西會結束這個序列。
        guard let issued, active == nil, !state.isLoading else { return }
        let arrived: Bool
        switch issued.load {
            case .url(let target):
                arrived = target.fragment != nil && state.url == target && issued.origin.url != target
            case .history(let offset):
                arrived = issued.origin.index.map { state.currentIndex == $0 + offset } ?? false
            case .html, .reload, nil:
                arrived = false
        }
        guard arrived else { return }
        self.issued = nil
        for event in [NavigationEvent.startedProvisionalNavigation, .committed, .finished] {
            emit(event, for: issued)
        }
        issued.end()
    }

    private func report(_ report: WebPageNavigationReport) {
        switch report {
            case .started(let id):
                active?.end(throwing: NavigationError.failedProvisionalNavigation(CancellationError()))
                let navigation = issued ?? PageNavigation(nil, nil, mayStartLate: false)
                issued = nil
                navigation.id = id
                active = navigation
                emit(.startedProvisionalNavigation, for: navigation)
            case .redirected(let id):
                if let active, active.id == id { emit(.receivedServerRedirect, for: active) }
            case .committed(let id):
                if let active, active.id == id { emit(.committed, for: active) }
            case .finished(let id):
                guard let active, active.id == id else { return }
                self.active = nil
                emit(.finished, for: active)
                active.end()
            case .failed(let id, let error):
                guard let active, active.id == id else { return }
                self.active = nil
                fail(active, .failedProvisionalNavigation(error))
            case .cancelled(let id):
                guard let active, active.id == id else { return }
                self.active = nil
                if active.mayStartLate, issued == nil {
                    // What was cancelled was the load before this one, issued a moment earlier: this one is still to
                    // come. 被取消的是片刻之前的上一次載入；這一次還沒開始。
                    active.mayStartLate = false
                    issued = active
                } else {
                    active.end(throwing: NavigationError.failedProvisionalNavigation(CancellationError()))
                }
            case .processTerminated:
                let navigation = active ?? issued ?? PageNavigation(nil, nil, mayStartLate: false)
                active = nil
                issued = nil
                fail(navigation, .webContentProcessTerminated)
        }
    }

    private func emit(_ event: NavigationEvent, for navigation: PageNavigation) {
        if event == .startedProvisionalNavigation {
            if navigation.hasStarted { return }
            navigation.hasStarted = true
        }
        navigation.continuation?.yield(event)
        for listener in listeners.values { listener.yield(event) }
    }

    private func fail(_ navigation: PageNavigation, _ error: NavigationError) {
        navigation.end(throwing: error)
        let listeners = Array(listeners.values)
        self.listeners = [:]
        for listener in listeners { listener.finish(throwing: error) }
    }
}

/// One load, and whoever is reading its events. 一次載入，以及讀取其事件的一方。
@MainActor
private final class PageNavigation {
    /// `nil` for a navigation the page or the user started. 頁面或使用者發起的導覽為 `nil`。
    let load: WebPageLoad?
    let continuation: WebPage.NavigationEvents.Continuation?
    var id: Int?
    /// Where the page was when this was asked for. 要求此次載入時頁面所在之處。
    var origin: (url: URL?, index: Int?)
    var hasStarted = false
    /// Issued while an earlier load had not started, so the next start may be the earlier one's.
    /// 發出時前一次載入尚未開始，所以下一個「開始」可能屬於前一次。
    var mayStartLate: Bool

    init(_ load: WebPageLoad?, _ continuation: WebPage.NavigationEvents.Continuation?, mayStartLate: Bool) {
        self.load = load
        self.continuation = continuation
        self.mayStartLate = mayStartLate
    }

    func end(throwing error: (any Error)? = nil) {
        continuation?.finish(throwing: error)
    }
}
