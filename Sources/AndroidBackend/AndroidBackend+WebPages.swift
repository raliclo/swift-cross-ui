import AndroidKit
import Foundation
import SwiftJava
@_spi(Backends) import SwiftCrossUI

extension AndroidBackend: BackendFeatures.WebPages {
    public func createWebPageView(events: WebPageEvents) -> Widget {
        let webView = CustomWebView(Self.activity, environment: Self.env)
        let page = AndroidWebPage(events: events)
        // The Java object keeps the page, and the page is told which view it is about each time: a page that kept the
        // view would keep itself. Java 物件持有 page,而每次都告訴 page 是哪個 view:若 page 持有 view,就會持有它自己。
        let callback = SwiftCallback(environment: Self.env) { event, args in
            guard event == .webPage, let webView = args.first??.as(CustomWebView.self) else { return nil }
            let details = args.dropFirst().map { $0?.toString() ?? "" }
            MainActor.assumeIsolated { page.heard(details, from: webView) }
            return nil
        }
        webView.startPage(page.id, callback, events.decide != nil)
        return webView
    }

    public func loadWebPage(_ view: Widget, _ load: WebPageLoad) {
        let webView = view.as(CustomWebView.self)!
        AndroidWebPage.page(of: webView)?.load(load, in: webView)
    }

    public func stopLoadingWebPage(_ view: Widget) {
        let webView = view.as(CustomWebView.self)!
        AndroidWebPage.page(of: webView)?.stop(webView)
    }

    public func evaluateWebPageScript(
        _ view: Widget,
        _ expression: String,
        completion: @escaping @MainActor (Result<String, any Error>) -> Void
    ) {
        let webView = view.as(CustomWebView.self)!
        guard let page = AndroidWebPage.page(of: webView) else {
            completion(.failure(WebPage.JavaScriptError(message: "the page is gone")))
            return
        }
        page.evaluate(expression, in: webView, completion: completion)
    }
}

/// ``WebPage`` on the Android WebView: what its callbacks (CustomWebView.kt) amount to.
///
/// The WebView has no notion of a navigation, only calls about URLs, and those of an abandoned load go on after the
/// next one was asked for. So this counts the loads it has replaced: a "finished" without a commit belongs to one of
/// them while there are any. A commit is `doUpdateVisitedHistory`; `onPageStarted` is not, as its place in the order
/// differs between WebView versions.
///
/// Android WebView 上的 ``WebPage``:由其回呼(CustomWebView.kt)推斷發生了什麼。WebView 沒有「導覽」的概念，只有關於 URL 的呼叫，而且被放棄的
/// 載入在下一次載入被要求之後仍會繼續發出呼叫。因此這裡計算被取代的載入數量：只要還有，未經 commit 的 "finished" 就屬於其中之一。commit
/// 以 `doUpdateVisitedHistory` 為準；`onPageStarted` 不是，因為它在順序中的位置隨 WebView 版本而異。
@MainActor
final class AndroidWebPage {
    private struct Weak {
        weak var page: AndroidWebPage?
    }

    private static var pages: [Int32: Weak] = [:]
    private static var lastID: Int32 = 0

    static func page(of webView: CustomWebView) -> AndroidWebPage? {
        pages[webView.getPageId()]?.page
    }

    private struct Navigation {
        let id: Int
        var url: String
        var hasCommitted = false
    }

    let id: Int32
    private let events: WebPageEvents
    private var current: Navigation?
    private var lastNavigationID = 0
    /// Loads replaced before they finished, whose "finished" is still to come.
    /// 在完成之前被取代、其 "finished" 尚未到達的載入數。
    private var replaced = 0
    /// The URLs that failed since a page last committed, and whether each one's "finished" has come. The calls of an error
    /// page are started, failed, finished, visited, visible, so they go on after its "finished" and into the next load
    /// (CI run 52833158031 took a late "visited" for the commit of the load after it).
    /// 自上次有頁面 commit 以來失敗的 URL,以及各自的 "finished" 是否已到達。錯誤頁的呼叫依序為 started、failed、finished、visited、visible,
    /// 因此在它的 "finished" 之後仍會繼續，並延續到下一次載入期間(CI run 52833158031 把遲來的 "visited" 當成了下一次載入的 commit)。
    private var failedURLs: [String: Bool] = [:]
    /// The URL of a load that ended by the document's own word, while its "finished" may still come.
    /// 依文件自己的說法結束、而其 "finished" 仍可能到達的載入之 URL。
    private var unheardURL: String?
    private var progress = 0.0
    /// The page's process is gone; this WebView cannot be used again. 頁面的行程消失了；這個 WebView 無法再使用。
    private var isGone = false
    /// Counts what makes an earlier question to the app void. 計數，讓先前對 app 的詢問失效。
    private var generation = 0
    private var scripts: [String: @MainActor (String) -> Void] = [:]
    /// The calls of ``evaluate(_:in:completion:)`` without an answer yet, by name.
    /// 尚未得到回答的 ``evaluate(_:in:completion:)`` 呼叫，依名稱。
    private var waiting: [String: @MainActor (Result<String, any Error>) -> Void] = [:]

    init(events: WebPageEvents) {
        self.events = events
        Self.lastID += 1
        id = Self.lastID
        Self.pages = Self.pages.filter { $0.value.page != nil }
        Self.pages[id] = Weak(page: self)
    }

    // MARK: What the page asks for

    func load(_ load: WebPageLoad, in webView: CustomWebView) {
        generation += 1
        guard !isGone else {
            begin("")
            fail("the page's process ended; a new WebPage is needed", in: webView)
            return
        }
        guard let decide = events.decide else {
            start(load, in: webView)
            return
        }
        let state = webView.pageState()
        var type = WebPage.NavigationType.other
        switch load {
            case .history: type = .backForward
            case .reload: type = .reload
            case .url, .html: break
        }
        let asked = generation
        decide(action(target(of: load, state), type)) { [weak self] allowed in
            guard let self, allowed, asked == generation else { return }
            start(load, in: webView)
        }
    }

    private func action(_ url: String, _ type: WebPage.NavigationType) -> WebPage.NavigationAction {
        WebPage.NavigationAction(url: URL(string: url) ?? URL(string: "about:blank")!, navigationType: type)
    }

    private func target(of load: WebPageLoad, _ state: [String]) -> String {
        switch load {
            case .url(let url):
                return url.absoluteString
            case .html(_, let baseURL):
                return baseURL.absoluteString
            case .reload:
                return state[0]
            case .history(let offset):
                let index = 3 + ((Int(state[2]) ?? 0) + offset) * 3 + 1
                return state.indices.contains(index) ? state[index] : ""
        }
    }

    private func start(_ load: WebPageLoad, in webView: CustomWebView) {
        begin(target(of: load, webView.pageState()))
        publish(webView)
        switch load {
            case .url(let url):
                webView.loadUrl(url.absoluteString)
            case .html(let html, let baseURL):
                // The last argument is the entry's URL in the back-forward list. 最後一個參數是該項目在前後清單中的 URL。
                let base = baseURL.absoluteString
                webView.loadDataWithBaseURL(base, html, "text/html", "utf-8", base)
            case .history(let offset):
                webView.goBackOrForward(Int32(offset))
            case .reload(let fromOrigin):
                webView.reloadPage(fromOrigin)
        }
    }

    private func begin(_ url: String) {
        if current != nil { replaced += 1 }
        lastNavigationID += 1
        current = Navigation(id: lastNavigationID, url: url)
        if failedURLs.removeValue(forKey: url) == false { replaced += 1 }
        if unheardURL == url {
            replaced += 1
            unheardURL = nil
        }
        progress = 0
        events.navigation(.started(id: lastNavigationID))
    }

    func stop(_ webView: CustomWebView) {
        generation += 1
        if current != nil { replaced += 1 }
        current = nil
        webView.stopLoading()
        publish(webView)
    }

    // MARK: What the WebView says

    func heard(_ details: [String], from webView: CustomWebView) {
        let url = details.count > 1 ? details[1] : ""
        #if SCUI_DEBUG
            if ["asked", "redirected", "started", "visited", "visible", "finished", "failed"].contains(details[0]) {
                let line = "web page: \(details[0]) \(url.suffix(24)); loading \(current?.url.suffix(24) ?? "nothing")"
                FileHandle.standardOutput.write(Data("\(line), replaced \(replaced)\n".utf8))
            }
        #endif
        if failedURLs[url] != nil, ["started", "visited", "visible", "finished"].contains(details[0]) {
            if details[0] == "finished" { failedURLs[url] = true }
            publish(webView)
            return
        }
        switch details[0] {
            case "asked":
                asked(url, hasGesture: details[2] == "true", isRedirect: details[3] == "true", in: webView)
            case "redirected":
                failedURLs[url] = nil
                if let current { events.navigation(.redirected(id: current.id)) }
            case "started":
                // A navigation nobody here began: a link, or a script. 不是由這裡開始的導覽：連結或腳本。
                if current == nil || (current?.hasCommitted == true && current?.url != url) {
                    begin(url)
                }
                publish(webView)
            case "visited":
                commit(url, in: webView)
                publish(webView)
            case "visible":
                if current?.url == url { commit(url, in: webView) }
            case "finished":
                finished(url, in: webView)
            case "failed":
                if current == nil { begin(url) }
                failedURLs[url] = false
                fail(details[2], in: webView)
            case "progress":
                if current != nil, let percent = Double(url) {
                    progress = max(progress, percent / 100)
                    publish(webView)
                }
            case "title":
                publish(webView)
            case "value":
                scripts.removeValue(forKey: url)?(details[2])
            case "said":
                // name:length:value; one that was cut short is left to the asking. 名稱:長度:值；被截短的留給反覆詢問處理。
                let parts = url.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
                if parts.count == 3, Int(parts[1]) == parts[2].utf16.count {
                    settle(String(parts[0]), .success(String(parts[2])))
                }
            case "gone":
                isGone = true
                current = nil
                let waiting = scripts
                scripts = [:]
                for answer in waiting.values { answer("0") }
                events.navigation(.processTerminated)
            default:
                break
        }
    }

    private func asked(_ url: String, hasGesture: Bool, isRedirect: Bool, in webView: CustomWebView) {
        guard let decide = events.decide else { return }
        generation += 1
        let question = generation
        // The load this redirect belongs to was dropped by asking. 詢問的同時，這個重新導向所屬的載入已被放棄。
        let redirected = isRedirect ? current : nil
        decide(action(url, hasGesture ? .linkActivated : .other)) { [weak self] allowed in
            guard let self, question == generation else { return }
            if let redirected, current?.id == redirected.id {
                guard allowed else {
                    current = nil
                    publish(webView)
                    events.navigation(.cancelled(id: redirected.id))
                    return
                }
                replaced += 1
                failedURLs[url] = nil
                current?.url = url
                events.navigation(.redirected(id: redirected.id))
                webView.loadUrl(url)
            } else if allowed {
                start(.url(URL(string: url) ?? URL(string: "about:blank")!), in: webView)
            }
        }
    }

    private func commit(_ url: String, in webView: CustomWebView) {
        guard let navigation = current, !navigation.hasCommitted else { return }
        current?.hasCommitted = true
        current?.url = url
        replaced = 0
        failedURLs = [:]
        events.navigation(.committed(id: navigation.id))
        watch(navigation.id, in: webView)
    }

    /// `onPageFinished` can stay away: Chromium's AwWebContentsObserver sends it only if loading stops at the URL that
    /// finished last, which an error page still ending can spoil (CI run 52845849219). So the document is asked too.
    /// `onPageFinished` 可能不會到達:Chromium 的 AwWebContentsObserver 只在「停止載入時的 URL」等於「最後完成的 URL」時才送出它，而尚在
    /// 結束中的錯誤頁會破壞這個條件(CI run 52845849219)。因此也直接詢問文件。
    private func watch(_ id: Int, in webView: CustomWebView) {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, current?.id == id else { return }
            run("document.readyState", webView) { [weak self] answer in
                guard let self, let navigation = current, navigation.id == id else { return }
                guard answer == "\"complete\"" else {
                    watch(id, in: webView)
                    return
                }
                unheardURL = navigation.url
                end(navigation, in: webView)
            }
        }
    }

    private func end(_ navigation: Navigation, in webView: CustomWebView) {
        current = nil
        progress = 1
        publish(webView)
        events.navigation(.finished(id: navigation.id))
    }

    private func finished(_ url: String, in webView: CustomWebView) {
        let isUnheard = url == unheardURL
        if isUnheard { unheardURL = nil }
        guard let navigation = current else {
            publish(webView)
            return
        }
        if navigation.hasCommitted {
            end(navigation, in: webView)
        } else if isUnheard {
            // The load before this one. 這是前一次載入的。
            return
        } else if replaced > 0 {
            replaced -= 1
        } else {
            current = nil
            publish(webView)
            events.navigation(.cancelled(id: navigation.id))
        }
    }

    private func fail(_ message: String, in webView: CustomWebView) {
        guard let navigation = current else { return }
        current = nil
        publish(webView)
        events.navigation(.failed(id: navigation.id, WebPageLoadError(message)))
    }

    private func publish(_ webView: CustomWebView) {
        let state = webView.pageState()
        var history: [WebPageState.HistoryItem] = []
        for start in stride(from: 3, to: state.count - 2, by: 3) {
            let text = state[start + 1].isEmpty ? "about:blank" : state[start + 1]
            let url = URL(string: text) ?? URL(string: "about:blank")!
            history.append(
                .init(
                    // The WebView's entries have no identity, but their place in the list is theirs while they last.
                    // WebView 的項目沒有身分，但在它們存在期間，清單中的位置就是它們的。
                    id: history.count,
                    title: Self.title(state[start], of: text),
                    url: url,
                    initialURL: URL(string: state[start + 2]) ?? url
                )
            )
        }
        let url = current.map { $0.hasCommitted ? state[0] : $0.url } ?? state[0]
        events.stateChanged(
            WebPageState(
                url: url.isEmpty ? nil : URL(string: url),
                title: Self.title(state[1], of: state[0]),
                isLoading: current != nil,
                estimatedProgress: progress,
                history: history,
                currentIndex: Int(state[2]).flatMap { $0 >= 0 ? $0 : nil }
            )
        )
    }

    /// The WebView gives a page without a title its URL for one, with or without the scheme.
    /// 對沒有標題的頁面,WebView 會以其 URL 作為標題，可能帶或不帶 scheme。
    private static func title(_ title: String, of url: String) -> String {
        !title.isEmpty && url.hasSuffix(title) ? "" : title
    }

    // MARK: Scripts

    /// `evaluateJavascript` does not wait for a promise. The promise says its value on the console, under a name of this
    /// call's own, and also leaves it in the page, where it is asked for until it is there: the console is prompt enough
    /// for a script whose page navigates right after it (CI run 52782656757 lost that one by asking alone), and a page
    /// may have replaced its console. A `JavascriptInterface` would be an object every page the app shows could call.
    /// `evaluateJavascript` 不會等待 promise。promise 以本次呼叫專屬的名稱在 console 說出它的值，同時也留在頁面中，由這裡反覆詢問直到它出現:
    /// console 夠即時，腳本之後頁面立刻導覽也來得及(CI run 52782656757 只靠詢問而遺失了它);而頁面可能換掉了自己的 console。
    /// `JavascriptInterface` 則會是 app 所顯示的每個頁面都能呼叫的物件。
    func evaluate(
        _ expression: String,
        in webView: CustomWebView,
        completion: @escaping @MainActor (Result<String, any Error>) -> Void
    ) {
        let name = "__scui_\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        waiting[name] = completion
        let kick = "(function(){window.\(name)=null;\(expression).then(function(v){window.\(name)=v;"
            + "console.log('\(name):'+v.length+':'+v)});return 1})()"
        run(kick, webView) { [self] answer in
            // What does not parse evaluates to null. 無法剖析的內容求值結果為 null。
            guard answer == "1" else {
                let message = "the script could not be run (SyntaxError?)"
                settle(name, .failure(WebPage.JavaScriptError(message: message)))
                return
            }
            ask(name, delay: 5, in: webView)
        }
    }

    private func settle(_ name: String, _ result: Result<String, any Error>) {
        waiting.removeValue(forKey: name)?(result)
    }

    /// Asks once more after an answer from the console, which takes the value out of the page.
    /// 在 console 回答之後仍會再詢問一次，藉此把值從頁面移除。
    private func ask(_ name: String, delay: Int, in webView: CustomWebView) {
        let question = "(function(){var v=window.\(name);if(v===undefined)return 0;if(v===null)return 1;"
            + "delete window.\(name);return v})()"
        run(question, webView) { [self] answer in
            switch JSONValue(json: answer) {
                case .string(let value):
                    settle(name, .success(value))
                case .int(1):
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(delay))
                        ask(name, delay: min(delay * 2, 100), in: webView)
                    }
                default:
                    let message = "the page went away before the script finished"
                    settle(name, .failure(WebPage.JavaScriptError(message: message)))
            }
        }
    }

    private func run(_ script: String, _ webView: CustomWebView, _ answer: @escaping @MainActor (String) -> Void) {
        guard !isGone else {
            answer("0")
            return
        }
        let token = UUID().uuidString
        scripts[token] = answer
        webView.evaluatePage(script, token)
    }
}
