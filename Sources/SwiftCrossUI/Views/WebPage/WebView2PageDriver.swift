import Foundation

/// The calls ``WebView2PageDriver`` makes on a `CoreWebView2`. WinUIBackend makes them through WinRT, GtkBackend through COM.
/// ``WebView2PageDriver`` 對 `CoreWebView2` 的呼叫。WinUIBackend 經 WinRT、GtkBackend 經 COM 進行。
@_spi(Backends)
@MainActor
public protocol WebView2PageEngine: AnyObject {
    /// `Source`. / `Source`。
    var pageSource: String { get }
    /// `DocumentTitle`. / `DocumentTitle`。
    var pageTitle: String { get }
    func navigatePage(to uri: String)
    func navigatePage(toString html: String)
    func stopPage()
    /// `CallDevToolsProtocolMethod`; `nil` when it failed. / `CallDevToolsProtocolMethod`;失敗時為 `nil`。
    func callDevTools(_ method: String, _ parameters: String, completion: @escaping @MainActor (String?) -> Void)
    /// `GetDevToolsProtocolEventReceiver`, for as long as the engine lives. / `GetDevToolsProtocolEventReceiver`,與引擎同壽。
    func listenToDevTools(_ event: String, handler: @escaping @MainActor (String) -> Void)
}

/// ``WebPage`` on WebView2, for both Windows backends. It holds no Windows type, so its rules are tested on any host.
///
/// WebView2's own API has no back-forward list, no progress, and no script call that waits for a promise. Its browser
/// has them in the DevTools protocol, which WebView2 lets the host speak: `Page.getNavigationHistory`,
/// `Page.navigateToHistoryEntry`, `Runtime.evaluate` with `awaitPromise`. `NavigateToString` takes no base URL, so HTML
/// with an http(s) one is the answer to a real navigation to that URL, given through the `Fetch` domain before any
/// request leaves the machine. `NavigationStarting` must be answered at once, so when the app decides, the navigation is
/// cancelled and made again once allowed.
///
/// WebView2 上的 ``WebPage``,供 Windows 的兩個 backend 使用。它不含任何 Windows 型別，因此其規則可在任何主機上測試。WebView2 自己的 API 沒有前後
/// 清單、沒有進度，也沒有會等待 promise 的腳本呼叫；其瀏覽器在 DevTools 協定中有，而 WebView2 允許 host 使用該協定。`NavigateToString` 不接受
/// base URL,所以帶 http(s) base URL 的 HTML 是對該 URL 真正導覽的回應，在任何請求離開本機之前經 `Fetch` domain 給出。`NavigationStarting`
/// 必須立即回答，所以由 app 決定時，導覽先被取消，獲准後再進行一次。
@_spi(Backends)
@MainActor
public final class WebView2PageDriver {
    public enum Kind: Int, Sendable {
        // The values of COREWEBVIEW2_NAVIGATION_KIND. / COREWEBVIEW2_NAVIGATION_KIND 的值。
        case reload = 0
        case backOrForward = 1
        case newDocument = 2
    }

    private let events: WebPageEvents
    private weak var engine: (any WebView2PageEngine)?
    /// Why there will be no browser; then every load and script fails with it.
    /// 不會有瀏覽器的原因；此時每個載入與腳本都以它失敗。
    private var failure: String?
    private var waitingLoad: WebPageLoad?
    private var waitingScripts: [(String, @MainActor (Result<String, any Error>) -> Void)] = []
    private var state = WebPageState()
    private var current: UInt64?
    /// The number `current` is reported under. `current` 回報時所用的號碼。
    private var reported = 0
    /// `current` was cancelled at a redirect to ask the app, and is to go on under the same number.
    /// `current` 在重新導向時為了詢問 app 而被取消，之後要以同一個號碼繼續。
    private var isRemakingRedirect = false
    /// The navigation this driver makes next was already decided. `.any` for one whose URI WebView2 writes itself.
    /// 本 driver 接下來進行的導覽已經決定過了。URI 由 WebView2 自己寫出的導覽用 `.any`。
    private var approved: Approval?
    /// HTML for the next request of a document, and its base URL. 給下一個文件請求的 HTML 與其 base URL。
    private var html: String?
    /// The base URL of a document made by `NavigateToString`, which WebView2 calls about:blank.
    /// 以 `NavigateToString` 建立之文件的 base URL;WebView2 稱它為 about:blank。
    private var stringBase: URL?
    /// Counts what makes an earlier question to the app void. 計數，讓先前對 app 的詢問失效。
    private var generation = 0

    private enum Approval {
        case any
        case uri(String)

        func covers(_ uri: String) -> Bool {
            switch self {
                case .any: true
                case .uri(let approved): Self.plain(approved) == Self.plain(uri)
            }
        }

        /// WebView2 writes `http://a` as `http://a/`. / WebView2 把 `http://a` 寫成 `http://a/`。
        private static func plain(_ uri: String) -> Substring { uri.hasSuffix("/") ? uri.dropLast() : uri[...] }
    }

    public init(events: WebPageEvents) {
        self.events = events
    }

    /// The browser has started. 瀏覽器已啟動。
    public func attach(_ engine: any WebView2PageEngine) {
        guard self.engine == nil else { return }
        self.engine = engine
        engine.listenToDevTools("Fetch.requestPaused") { [weak self] in self?.requestPaused($0) }
        engine.listenToDevTools("Page.domContentEventFired") { [weak self] _ in
            guard let self, state.isLoading else { return }
            state.estimatedProgress = max(state.estimatedProgress, 0.8)
            publish()
        }
        engine.callDevTools("Page.enable", "{}") { _ in }
        if let load = waitingLoad {
            waitingLoad = nil
            self.load(load)
        }
        let scripts = waitingScripts
        waitingScripts = []
        for (expression, completion) in scripts { evaluate(expression, completion: completion) }
    }

    /// The browser will not start: what waited for it fails. 瀏覽器不會啟動：等待它的一切都失敗。
    public func fail(_ why: String) {
        guard engine == nil, failure == nil else { return }
        failure = why
        if let load = waitingLoad {
            waitingLoad = nil
            self.load(load)
        }
        let scripts = waitingScripts
        waitingScripts = []
        for (expression, completion) in scripts { evaluate(expression, completion: completion) }
    }

    // MARK: What the page asks for

    public func load(_ load: WebPageLoad) {
        if let failure {
            reported += 1
            events.navigation(.started(id: reported))
            events.navigation(.failed(id: reported, WebPageLoadError(failure)))
            return
        }
        guard engine != nil else {
            waitingLoad = load
            return
        }
        generation += 1
        guard let decide = events.decide else {
            start(load)
            return
        }
        let url: URL?
        var type = WebPage.NavigationType.other
        switch load {
            case .url(let target): url = target
            case .html(_, let baseURL): url = baseURL
            case .history(let offset):
                url = item(at: offset)?.url
                type = .backForward
            case .reload:
                url = state.url
                type = .reload
        }
        let asked = generation
        decide(WebPage.NavigationAction(url: url ?? URL(string: "about:blank")!, navigationType: type)) {
            [weak self] allowed in
            guard let self, allowed, asked == generation else { return }
            start(load)
        }
    }

    private func item(at offset: Int) -> WebPageState.HistoryItem? {
        guard let index = state.currentIndex, state.history.indices.contains(index + offset) else { return nil }
        return state.history[index + offset]
    }

    private func start(_ load: WebPageLoad) {
        guard let engine else { return }
        html = nil
        switch load {
            case .url(let url):
                approved = .uri(url.absoluteString)
                engine.navigatePage(to: url.absoluteString)
            case .html(let html, let baseURL) where ["http", "https"].contains(baseURL.scheme?.lowercased()):
                self.html = html
                let asked = generation
                engine.callDevTools(
                    "Fetch.enable",
                    #"{"patterns":[{"urlPattern":"*","resourceType":"Document","requestStage":"Request"}]}"#
                ) { [weak self] answer in
                    guard let self, asked == generation else { return }
                    if answer == nil { logger.warning("WebView2: Fetch.enable failed; the page's HTML cannot be shown") }
                    approved = .uri(baseURL.absoluteString)
                    engine.navigatePage(to: baseURL.absoluteString)
                }
            case .html(let html, let baseURL):
                approved = .any
                stringBase = baseURL
                // Without a base element, relative URLs are resolved against about:blank. 沒有 base 元素時，相對 URL 以 about:blank 解析。
                let base = baseURL.scheme == "about"
                    ? "" : "<base href=\"\(baseURL.absoluteString.replacingOccurrences(of: "\"", with: "%22"))\">"
                engine.navigatePage(toString: base + html)
            case .history(let offset):
                guard let item = item(at: offset) else { return }
                approved = .uri(item.url.absoluteString)
                engine.callDevTools("Page.navigateToHistoryEntry", #"{"entryId":\#(item.id)}"#) { _ in }
            case .reload(let fromOrigin):
                approved = .any
                engine.callDevTools("Page.reload", #"{"ignoreCache":\#(fromOrigin)}"#) { _ in }
        }
    }

    public func stop() {
        waitingLoad = nil
        html = nil
        approved = nil
        isRemakingRedirect = false
        generation += 1
        engine?.stopPage()
    }

    public func evaluate(
        _ expression: String, completion: @escaping @MainActor (Result<String, any Error>) -> Void
    ) {
        if let failure {
            completion(.failure(WebPage.JavaScriptError(message: failure)))
            return
        }
        guard let engine else {
            waitingScripts.append((expression, completion))
            return
        }
        engine.callDevTools(
            "Runtime.evaluate",
            #"{"expression":\#(JSONValue.literal(expression)),"awaitPromise":true,"returnByValue":true}"#
        ) { answer in
            let answer = answer.flatMap { JSONValue(json: $0) }
            if let value = answer?["result"]?["value"]?.string {
                completion(.success(value))
                return
            }
            let details = answer?["exceptionDetails"]
            let message = details?["exception"]?["description"]?.string ?? details?["text"]?.string
            completion(
                .failure(WebPage.JavaScriptError(message: message ?? "the page went away before the script finished"))
            )
        }
    }

    // MARK: What WebView2 reports

    /// `NavigationStarting`. Returns whether to cancel it. / `NavigationStarting`。回傳是否要取消它。
    public func navigationStarting(
        id: UInt64, uri: String, kind: Kind, isRedirected: Bool, isUserInitiated: Bool, hasBody: Bool
    ) -> Bool {
        let wasApproved = approved?.covers(uri) ?? false
        if wasApproved { approved = nil }
        if let decide = events.decide, !wasApproved, !hasBody, let url = URL(string: uri) {
            let type: WebPage.NavigationType =
                switch kind {
                    case .reload: .reload
                    case .backOrForward: .backForward
                    case .newDocument: isUserInitiated ? .linkActivated : .other
                }
            generation += 1
            let asked = generation
            let isRedirect = isRedirected && current == id
            if isRedirect { current = nil }
            decide(WebPage.NavigationAction(url: url, navigationType: type)) { [weak self] allowed in
                guard let self, asked == generation else { return }
                guard allowed else {
                    if isRedirect {
                        state.isLoading = false
                        publish()
                        events.navigation(.cancelled(id: reported))
                    }
                    return
                }
                isRemakingRedirect = isRedirect
                switch kind {
                    case .reload:
                        start(.reload(fromOrigin: false))
                    case .backOrForward:
                        if item(at: -1)?.url == url {
                            start(.history(offset: -1))
                        } else if item(at: 1)?.url == url {
                            start(.history(offset: 1))
                        } else {
                            start(.url(url))
                        }
                    case .newDocument:
                        start(.url(url))
                }
            }
            return true
        }
        if isRemakingRedirect || (isRedirected && current == id) {
            isRemakingRedirect = false
            current = id
            events.navigation(.redirected(id: reported))
            return false
        }
        current = id
        reported += 1
        state.isLoading = true
        state.estimatedProgress = 0.1
        events.navigation(.started(id: reported))
        publish()
        return false
    }

    /// `ContentLoading`. / `ContentLoading`。
    public func contentLoading(id: UInt64, isErrorPage: Bool) {
        guard id == current, !isErrorPage else { return }
        state.estimatedProgress = 0.5
        if let source = engine?.pageSource, !Self.isStringDocument(source) { stringBase = nil }
        publish()
        events.navigation(.committed(id: reported))
    }

    /// `NavigationCompleted`. / `NavigationCompleted`。
    public func navigationCompleted(id: UInt64, isSuccess: Bool, isCancelled: Bool, status: Int) {
        guard id == current else { return }
        current = nil
        state.isLoading = false
        if isSuccess { state.estimatedProgress = 1 }
        let report: WebPageNavigationReport
        if isSuccess {
            report = .finished(id: reported)
        } else if isCancelled {
            report = .cancelled(id: reported)
        } else {
            report = .failed(
                id: reported, WebPageLoadError("WebView2 web error status \(status)")
            )
        }
        // The list first, so that it is right by the time the load has finished. 先取得清單，讓載入完成時清單已經正確。
        refreshHistory { [events] in events.navigation(report) }
    }

    /// `HistoryChanged`. / `HistoryChanged`。
    public func historyChanged() {
        refreshHistory {}
    }

    /// `SourceChanged` or `DocumentTitleChanged`. / `SourceChanged` 或 `DocumentTitleChanged`。
    public func sourceOrTitleChanged() {
        publish()
    }

    /// `ProcessFailed`, of the process that ran the page. / `ProcessFailed`(執行該頁面的行程)。
    public func processFailed() {
        current = nil
        state.isLoading = false
        publish()
        events.navigation(.processTerminated)
    }

    private static func isStringDocument(_ source: String) -> Bool {
        source == "about:blank" || source.hasPrefix("data:text/html")
    }

    private func refreshHistory(then done: @escaping @MainActor () -> Void) {
        guard let engine else {
            done()
            return
        }
        engine.callDevTools("Page.getNavigationHistory", "{}") { [weak self] answer in
            guard let self else { return }
            if let answer = answer.flatMap({ JSONValue(json: $0) }), let entries = answer["entries"]?.array {
                state.history = entries.compactMap { entry in
                    guard let id = entry["id"]?.int, let url = entry["url"]?.string.flatMap({ URL(string: $0) }) else {
                        return nil
                    }
                    let typed = entry["userTypedURL"]?.string.flatMap { $0.isEmpty ? nil : URL(string: $0) }
                    return .init(id: id, title: entry["title"]?.string, url: url, initialURL: typed ?? url)
                }
                state.currentIndex = answer["currentIndex"]?.int
            }
            publish()
            done()
        }
    }

    private func publish() {
        guard let engine else { return }
        let source = engine.pageSource
        state.url = Self.isStringDocument(source) ? stringBase ?? URL(string: source) : URL(string: source)
        state.title = engine.pageTitle
        events.stateChanged(state)
    }

    /// `Fetch.requestPaused`: the page's HTML is the answer to the first document asked for.
    /// `Fetch.requestPaused`:頁面的 HTML 就是對第一個被要求之文件的回應。
    private func requestPaused(_ parameters: String) {
        guard let engine, let id = JSONValue(json: parameters)?["requestId"]?.string else { return }
        let request = JSONValue.literal(id)
        guard let html else {
            engine.callDevTools("Fetch.continueRequest", #"{"requestId":\#(request)}"#) { _ in }
            return
        }
        self.html = nil
        let body = Data(html.utf8).base64EncodedString()
        engine.callDevTools(
            "Fetch.fulfillRequest",
            #"{"requestId":\#(request),"responseCode":200,"responseHeaders":"#
                + #"[{"name":"Content-Type","value":"text/html; charset=utf-8"}],"body":"\#(body)"}"#
        ) { _ in
            engine.callDevTools("Fetch.disable", "{}") { _ in }
        }
    }
}
