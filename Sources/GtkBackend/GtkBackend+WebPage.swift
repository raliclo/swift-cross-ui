import Foundation
import Gtk
import GtkCHelpers
@_spi(Backends) import SwiftCrossUI

#if os(macOS)
    extension WebKitPageDriver: GtkWebPageDriver {}
#endif

/// The engine half of a ``WebPage``, whichever engine GtkBackend has here: WebKit on macOS, WebKitGTK on Linux and
/// WebView2 on Windows. ``WebPage`` 中屬於引擎的那一半，不論 GtkBackend 在此用的是哪個引擎:macOS 為 WebKit,Linux 為 WebKitGTK,
/// Windows 為 WebView2。
@MainActor
protocol GtkWebPageDriver: AnyObject {
    func load(_ load: WebPageLoad)
    func stop()
    func evaluate(_ expression: String, completion: @escaping @MainActor (Result<String, any Error>) -> Void)
}

extension GtkBackend {
    public func createWebPageView(events: WebPageEvents) -> Widget {
        let widget = createWebView()
        #if os(macOS)
            (widget as? GtkWebViewHost).map { ($0.engine as? WKWebEngine)?.startPage(events) }
        #else
            if let host = widget as? WebViewHost, let view = host.view {
                #if os(Windows)
                    host.pageDriver = GtkWebView2Page(view, events: events)
                #else
                    host.pageDriver = GtkWebKitPage(view, events: events)
                #endif
            }
        #endif
        return widget
    }

    private func pageDriver(of view: Widget) -> (any GtkWebPageDriver)? {
        #if os(macOS)
            if let host = view as? GtkWebViewHost { return (host.engine as? WKWebEngine)?.pageDriver }
        #endif
        return (view as? WebViewHost)?.pageDriver
    }

    public func loadWebPage(_ view: Widget, _ load: WebPageLoad) {
        guard let driver = pageDriver(of: view) else {
            logger.warning("WebPage: this build of GtkBackend has no web view, so nothing is loaded")
            return
        }
        driver.load(load)
    }

    public func stopLoadingWebPage(_ view: Widget) {
        pageDriver(of: view)?.stop()
    }

    public func evaluateWebPageScript(
        _ view: Widget,
        _ expression: String,
        completion: @escaping @MainActor (Result<String, any Error>) -> Void
    ) {
        guard let driver = pageDriver(of: view) else {
            completion(.failure(WebPage.JavaScriptError(message: "this build has no web view")))
            return
        }
        driver.evaluate(expression, completion: completion)
    }
}

/// Carries a completion through a C `user_data`. 讓 completion 經由 C 的 `user_data` 傳遞。
private final class Completion {
    let call: @MainActor (Result<String, any Error>) -> Void
    init(_ call: @escaping @MainActor (Result<String, any Error>) -> Void) { self.call = call }

    var pointer: UnsafeMutableRawPointer { Unmanaged.passRetained(self).toOpaque() }

    /// `ScuiWebPageAnswerFunc`, called once. `ScuiWebPageAnswerFunc`,只呼叫一次。
    static let answer: ScuiWebPageAnswerFunc = { answer, error, data in
        guard let data else { return }
        let result: Result<String, any Error> =
            if let answer {
                .success(String(cString: answer))
            } else {
                .failure(WebPage.JavaScriptError(message: error.map { String(cString: $0) } ?? "no answer"))
            }
        let address = UInt(bitPattern: data)
        MainActor.assumeIsolated {
            guard let data = UnsafeMutableRawPointer(bitPattern: address) else { return }
            Unmanaged<Completion>.fromOpaque(data).takeRetainedValue().call(result)
        }
    }
}

/// Holds a driver weakly for its C callbacks; the C side releases it with the web view.
/// 為 C 回呼弱持有 driver;由 C 端隨網頁視圖釋放。
private final class DriverBox<Driver: AnyObject> {
    weak var driver: Driver?
    init(_ driver: Driver) { self.driver = driver }

    var pointer: UnsafeMutableRawPointer { Unmanaged.passRetained(self).toOpaque() }

    static func driver(_ data: UnsafeMutableRawPointer?) -> Driver? {
        data.flatMap { Unmanaged<DriverBox<Driver>>.fromOpaque($0).takeUnretainedValue().driver }
    }

    static func release(_ data: UnsafeMutableRawPointer?) {
        data.map { Unmanaged<DriverBox<Driver>>.fromOpaque($0).release() }
    }
}

#if !os(Windows)
    /// ``WebPage`` on WebKitGTK (gtk_webkit_page.c). WebKitGTK 上的 ``WebPage``(gtk_webkit_page.c)。
    ///
    /// `@unchecked Sendable`: touched only on GTK's thread. 只在 GTK 的執行緒上被觸碰。
    @MainActor
    final class GtkWebKitPage: GtkWebPageDriver, @unchecked Sendable {
        private typealias Box = DriverBox<GtkWebKitPage>

        private let events: WebPageEvents
        private var page: OpaquePointer?
        private var failure = ""
        private var navigationID = 0
        /// Finished, and waiting for the title; see ``loadChanged(_:_:)``. 已完成，正在等標題；見 ``loadChanged(_:_:)``。
        private var finishedID: Int?
        /// Stopped, and nothing has been asked for since. WebKitGTK goes on saying it is loading when it is stopped
        /// before the load began (CI run 52765166954).
        /// 已停止，之後沒有新的要求。在載入開始之前被停止時,WebKitGTK 會一直說它在載入中(CI run 52765166954)。
        private var isStopped = false

        init(_ view: OpaquePointer, events: WebPageEvents) {
            self.events = events
            var callbacks = ScuiWebKitPageEvents()
            callbacks.changed = { data in
                let page = Box.driver(data)
                MainActor.assumeIsolated { page?.publish() }
            }
            callbacks.load = { event, message, data in
                let page = Box.driver(data)
                let message = message.map { String(cString: $0) }
                MainActor.assumeIsolated { page?.loadChanged(event, message) }
            }
            if events.decide != nil {
                callbacks.decide = { decision, uri, type, data in
                    let page = Box.driver(data)
                    nonisolated(unsafe) let decision = decision
                    let uri = uri.map { String(cString: $0) } ?? ""
                    MainActor.assumeIsolated {
                        guard let page else {
                            scui_webkit_decision_finish(decision, 0)
                            return
                        }
                        page.decide(uri, type) { scui_webkit_decision_finish(decision, $0 ? 1 : 0) }
                    }
                }
            }
            callbacks.destroy = { Box.release($0) }
            let data = Box(self).pointer
            var why: UnsafeMutablePointer<CChar>?
            page = scui_webkit_page_new(view, callbacks, data, &why)
            if page == nil {
                Box.release(data)
                failure = why.map { String(cString: $0) } ?? "WebKitGTK could not start"
                g_free(why)
            }
        }

        private func decide(_ uri: String, _ type: Int32, _ answer: @escaping @MainActor (Bool) -> Void) {
            guard let url = URL(string: uri), let decide = events.decide else {
                answer(true)
                return
            }
            // WebKitNavigationType, in order. 依序為 WebKitNavigationType。
            let types: [WebPage.NavigationType] = [
                .linkActivated, .formSubmitted, .backForward, .reload, .formResubmitted, .other,
            ]
            let type = types.indices.contains(Int(type)) ? types[Int(type)] : .other
            decide(WebPage.NavigationAction(url: url, navigationType: type), answer)
        }

        private func loadChanged(_ event: Int32, _ message: String?) {
            if event != SCUI_WEBKIT_FINISHED { reportFinish() }
            switch event {
                case SCUI_WEBKIT_STARTED:
                    isStopped = false
                    navigationID += 1
                    events.navigation(.started(id: navigationID))
                case SCUI_WEBKIT_REDIRECTED:
                    events.navigation(.redirected(id: navigationID))
                case SCUI_WEBKIT_COMMITTED:
                    events.navigation(.committed(id: navigationID))
                case SCUI_WEBKIT_FINISHED:
                    // After a script's answer, as in WebKitPageDriver: the title may be behind this.
                    // 在腳本回答之後才回報，同 WebKitPageDriver:標題可能比這個晚到。
                    finishedID = navigationID
                    guard let page else { return }
                    let completion = Completion { [weak self] _ in self?.reportFinish() }
                    scui_webkit_page_call(page, "return 0", Completion.answer, completion.pointer)
                case SCUI_WEBKIT_CANCELLED:
                    events.navigation(.cancelled(id: navigationID))
                case SCUI_WEBKIT_TERMINATED:
                    events.navigation(.processTerminated)
                default:
                    events.navigation(.failed(id: navigationID, WebPageLoadError(message ?? "the load failed")))
            }
        }

        private func reportFinish() {
            guard let id = finishedID else { return }
            finishedID = nil
            publish()
            events.navigation(.finished(id: id))
        }

        private func publish() {
            guard let page else { return }
            var history: [WebPageState.HistoryItem] = []
            var offset: Int32 = 0
            while item(at: offset - 1) != nil { offset -= 1 }
            let currentIndex = item(at: 0) == nil ? nil : Int(-offset)
            while let item = item(at: offset) {
                history.append(item)
                offset += 1
            }
            events.stateChanged(
                WebPageState(
                    url: scui_webkit_page_uri(page).flatMap { URL(string: String(cString: $0)) },
                    title: scui_webkit_page_title(page).map { String(cString: $0) } ?? "",
                    isLoading: !isStopped && scui_webkit_page_is_loading(page) != 0,
                    estimatedProgress: scui_webkit_page_progress(page),
                    history: history,
                    currentIndex: currentIndex
                )
            )
        }

        private func item(at offset: Int32) -> WebPageState.HistoryItem? {
            var title: UnsafePointer<CChar>?
            var uri: UnsafePointer<CChar>?
            var original: UnsafePointer<CChar>?
            let id = scui_webkit_page_history_item(page, offset, &title, &uri, &original)
            guard id != 0, let uri, let url = URL(string: String(cString: uri)) else { return nil }
            return .init(
                id: Int(id),
                title: title.map { String(cString: $0) },
                url: url,
                initialURL: original.flatMap { URL(string: String(cString: $0)) } ?? url
            )
        }

        func load(_ load: WebPageLoad) {
            guard let page else {
                navigationID += 1
                events.navigation(.started(id: navigationID))
                events.navigation(.failed(id: navigationID, WebPageLoadError(failure)))
                return
            }
            isStopped = false
            switch load {
                case .url(let url): scui_webkit_page_load_uri(page, url.absoluteString)
                case .html(let html, let baseURL): scui_webkit_page_load_html(page, html, baseURL.absoluteString)
                case .history(let offset): scui_webkit_page_go(page, Int32(offset))
                case .reload(let fromOrigin): scui_webkit_page_reload(page, fromOrigin ? 1 : 0)
            }
        }

        func stop() {
            guard let page else { return }
            scui_webkit_page_stop(page)
            isStopped = true
            publish()
        }

        func evaluate(
            _ expression: String, completion: @escaping @MainActor (Result<String, any Error>) -> Void
        ) {
            guard let page else {
                completion(.failure(WebPage.JavaScriptError(message: failure)))
                return
            }
            scui_webkit_page_call(
                page, "return await \(expression)", Completion.answer, Completion(completion).pointer
            )
        }
    }
#endif

#if os(Windows)
    /// ``WebPage`` on WebView2 through COM (gtk_webview2.c); the rules are ``WebView2PageDriver``'s. The browser starts
    /// when the box is first shown in a window, and loads and scripts wait for it.
    /// 經由 COM 在 WebView2 上的 ``WebPage``(gtk_webview2.c);規則在 ``WebView2PageDriver``。瀏覽器在 box 首次於視窗中顯示時啟動，載入
    /// 與腳本會等它。
    ///
    /// `@unchecked Sendable`: touched only on GTK's thread. 只在 GTK 的執行緒上被觸碰。
    @MainActor
    final class GtkWebView2Page: GtkWebPageDriver, WebView2PageEngine, @unchecked Sendable {
        private typealias Box = DriverBox<GtkWebView2Page>

        private let driver: WebView2PageDriver
        private let view: OpaquePointer

        init(_ view: OpaquePointer, events: WebPageEvents) {
            self.view = view
            driver = WebView2PageDriver(events: events)
            var callbacks = ScuiWebView2PageEvents()
            callbacks.ready = { data in
                let page = Box.driver(data)
                MainActor.assumeIsolated { page.map { $0.driver.attach($0) } }
            }
            callbacks.unavailable = { why, data in
                let page = Box.driver(data)
                let why = why.map { String(cString: $0) } ?? "WebView2 could not start"
                MainActor.assumeIsolated { page?.driver.fail(why) }
            }
            callbacks.starting = { id, uri, kind, isRedirected, isUserInitiated, hasBody, data in
                let page = Box.driver(data)
                let uri = uri.map { String(cString: $0) } ?? ""
                return MainActor.assumeIsolated {
                    page?.driver.navigationStarting(
                        id: UInt64(id),
                        uri: uri,
                        kind: .init(rawValue: Int(kind)) ?? .newDocument,
                        isRedirected: isRedirected != 0,
                        isUserInitiated: isUserInitiated != 0,
                        hasBody: hasBody != 0
                    ) ?? false
                } ? 1 : 0
            }
            callbacks.content_loading = { id, isErrorPage, data in
                let page = Box.driver(data)
                MainActor.assumeIsolated {
                    page?.driver.contentLoading(id: UInt64(id), isErrorPage: isErrorPage != 0)
                }
            }
            callbacks.completed = { id, isSuccess, isCancelled, status, data in
                let page = Box.driver(data)
                MainActor.assumeIsolated {
                    page?.driver.navigationCompleted(
                        id: UInt64(id), isSuccess: isSuccess != 0, isCancelled: isCancelled != 0, status: Int(status)
                    )
                }
            }
            callbacks.history_changed = { data in
                let page = Box.driver(data)
                MainActor.assumeIsolated { page?.driver.historyChanged() }
            }
            callbacks.source_or_title_changed = { data in
                let page = Box.driver(data)
                MainActor.assumeIsolated { page?.driver.sourceOrTitleChanged() }
            }
            callbacks.process_failed = { data in
                let page = Box.driver(data)
                MainActor.assumeIsolated { page?.driver.processFailed() }
            }
            callbacks.destroy = { Box.release($0) }
            scui_webview2_page_start(view, callbacks, Box(self).pointer)
        }

        func load(_ load: WebPageLoad) { driver.load(load) }

        func stop() { driver.stop() }

        func evaluate(
            _ expression: String, completion: @escaping @MainActor (Result<String, any Error>) -> Void
        ) {
            driver.evaluate(expression, completion: completion)
        }

        // MARK: WebView2PageEngine

        var pageSource: String { string(scui_webview2_source(view)) }
        var pageTitle: String { string(scui_webview2_title(view)) }

        private func string(_ text: UnsafeMutablePointer<CChar>?) -> String {
            defer { g_free(text) }
            return text.map { String(cString: $0) } ?? ""
        }

        func navigatePage(to uri: String) { scui_webview_navigate(view, uri) }
        func navigatePage(toString html: String) { scui_webview2_navigate_to_string(view, html) }
        func stopPage() { scui_webview2_stop(view) }

        func callDevTools(
            _ method: String, _ parameters: String, completion: @escaping @MainActor (String?) -> Void
        ) {
            let completion = Completion { result in
                switch result {
                    case .success(let answer):
                        completion(answer)
                    case .failure(let error):
                        logger.debug("WebView2: \(method) failed: \(error)")
                        completion(nil)
                }
            }
            scui_webview2_call_devtools(view, method, parameters, Completion.answer, completion.pointer)
        }

        private final class Listener {
            let handler: @MainActor (String) -> Void
            init(_ handler: @escaping @MainActor (String) -> Void) { self.handler = handler }
        }

        func listenToDevTools(_ event: String, handler: @escaping @MainActor (String) -> Void) {
            scui_webview2_listen_devtools(
                view,
                event,
                { parameters, data in
                    guard let parameters, let data else { return }
                    nonisolated(unsafe) let listener = Unmanaged<Listener>.fromOpaque(data).takeUnretainedValue()
                    let text = String(cString: parameters)
                    MainActor.assumeIsolated { listener.handler(text) }
                },
                Unmanaged.passRetained(Listener(handler)).toOpaque(),
                { data in data.map { Unmanaged<Listener>.fromOpaque($0).release() } }
            )
        }
    }
#endif
