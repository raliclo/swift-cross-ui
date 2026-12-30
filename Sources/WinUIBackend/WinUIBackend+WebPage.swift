import Foundation
@_spi(Backends) import SwiftCrossUI
import WebView2Core
import WinUI
import WindowsFoundation

extension WinUIBackend: BackendFeatures.WebPages {
    public func createWebPageView(events: WebPageEvents) -> Widget {
        let widget = WebViewWidget()
        widget.page = WebView2Page(events: events)
        // The browser starts when the widget is first loaded into a window. 瀏覽器在 widget 首次載入視窗時啟動。
        widget.startCoreIfNeeded()
        return widget
    }

    public func loadWebPage(_ view: Widget, _ load: WebPageLoad) {
        (view as! WebViewWidget).page?.driver.load(load)
    }

    public func stopLoadingWebPage(_ view: Widget) {
        (view as! WebViewWidget).page?.driver.stop()
    }

    public func evaluateWebPageScript(
        _ view: Widget,
        _ expression: String,
        completion: @escaping @MainActor (Result<String, any Swift.Error>) -> Void
    ) {
        (view as! WebViewWidget).page?.driver.evaluate(expression, completion: completion)
    }
}

extension WebViewWidget {
    /// From the completion of `EnsureCoreWebView2Async`, on the UI thread.
    /// 由 `EnsureCoreWebView2Async` 的完成呼叫，在 UI 執行緒上。
    func startPage() {
        guard let page else { return }
        guard let core = control.coreWebView2 else {
            failPage("no CoreWebView2 after the browser started")
            return
        }
        nonisolated(unsafe) let running = core
        MainActor.assumeIsolated { page.start(running) }
    }

    func failPage(_ why: String) {
        guard let page else { return }
        MainActor.assumeIsolated { page.fail(why) }
    }
}

/// ``WebPage`` on the control's `CoreWebView2`; the rules are ``WebView2PageDriver``'s.
/// 控制項的 `CoreWebView2` 上的 ``WebPage``;規則在 ``WebView2PageDriver``。
///
/// `@unchecked Sendable`: WebView2 raises its events and completions on the UI thread, and nothing else touches this.
/// WebView2 在 UI 執行緒上發出事件與完成通知，沒有其他東西會碰它。
@MainActor
final class WebView2Page: WebView2PageEngine, @unchecked Sendable {
    let driver: WebView2PageDriver
    private var core: CoreWebView2?
    /// Kept because dropping a registration ends it. 保留它們，因為丟掉註冊就等於取消訂閱。
    private var registrations: [WindowsFoundation.EventCleanup] = []
    private var receivers: [CoreWebView2DevToolsProtocolEventReceiver] = []
    /// The DevTools calls under way. An operation that is let go of is never heard from again.
    /// 進行中的 DevTools 呼叫。被放掉的 operation 不會再有回音。
    private var calls: [Int: Call] = [:]
    private var nextCall = 0

    private struct Call {
        var operation: WindowsFoundation.AnyIAsyncOperation<String>?
        var completion: @MainActor (String?) -> Void
    }

    init(events: WebPageEvents) {
        driver = WebView2PageDriver(events: events)
    }

    func fail(_ why: String) {
        driver.fail(why)
    }

    func start(_ core: CoreWebView2) {
        guard self.core == nil else { return }
        self.core = core
        registrations.append(
            core.navigationStarting.addHandler { [weak self] _, args in
                guard let self, let args else { return }
                let id = args.navigationId
                let uri = args.uri
                let kind: WebView2PageDriver.Kind =
                    switch args.navigationKind {
                        case .reload: .reload
                        case .backOrForward: .backOrForward
                        default: .newDocument
                    }
                let isRedirected = args.isRedirected
                let isUserInitiated = args.isUserInitiated
                // Only a request with a body names the type of one. 只有帶主體的請求才會寫明主體的型別。
                let hasBody = (try? args.requestHeaders?.contains("Content-Type")) ?? false
                let isCancelled = MainActor.assumeIsolated {
                    self.driver.navigationStarting(
                        id: id,
                        uri: uri,
                        kind: kind,
                        isRedirected: isRedirected,
                        isUserInitiated: isUserInitiated,
                        hasBody: hasBody
                    )
                }
                if isCancelled { args.cancel = true }
            }
        )
        registrations.append(
            core.contentLoading.addHandler { [weak self] _, args in
                guard let self, let args else { return }
                let id = args.navigationId
                let isErrorPage = args.isErrorPage
                MainActor.assumeIsolated { self.driver.contentLoading(id: id, isErrorPage: isErrorPage) }
            }
        )
        registrations.append(
            core.navigationCompleted.addHandler { [weak self] _, args in
                guard let self, let args else { return }
                let id = args.navigationId
                let isSuccess = args.isSuccess
                let status = args.webErrorStatus
                let isCancelled = status == .operationCanceled || status == .connectionAborted
                let code = Int(status.rawValue)
                MainActor.assumeIsolated {
                    self.driver.navigationCompleted(
                        id: id, isSuccess: isSuccess, isCancelled: isCancelled, status: code
                    )
                }
            }
        )
        registrations.append(
            core.historyChanged.addHandler { [weak self] _, _ in
                MainActor.assumeIsolated { self?.driver.historyChanged() }
            }
        )
        registrations.append(
            core.sourceChanged.addHandler { [weak self] _, _ in
                MainActor.assumeIsolated { self?.driver.sourceOrTitleChanged() }
            }
        )
        registrations.append(
            core.documentTitleChanged.addHandler { [weak self] _, _ in
                MainActor.assumeIsolated { self?.driver.sourceOrTitleChanged() }
            }
        )
        registrations.append(
            core.processFailed.addHandler { [weak self] _, args in
                guard let self, let args else { return }
                let kind = args.processFailedKind
                guard kind == .browserProcessExited || kind == .renderProcessExited else { return }
                MainActor.assumeIsolated {
                    self.driver.processFailed()
                    for call in Array(self.calls.keys) { self.finish(call, nil) }
                }
            }
        )
        driver.attach(self)
    }

    private func finish(_ call: Int, _ answer: String?) {
        calls.removeValue(forKey: call)?.completion(answer)
    }

    // MARK: WebView2PageEngine

    var pageSource: String { core?.source ?? "" }
    var pageTitle: String { core?.documentTitle ?? "" }

    func navigatePage(to uri: String) {
        do { try core?.navigate(uri) } catch { logger.warning("WebView2: Navigate(\(uri)) failed: \(error)") }
    }

    func navigatePage(toString html: String) {
        do {
            try core?.navigateToString(html)
        } catch {
            logger.warning("WebView2: NavigateToString failed: \(error)")
        }
    }

    func stopPage() {
        try? core?.stop()
    }

    func callDevTools(
        _ method: String, _ parameters: String, completion: @escaping @MainActor (String?) -> Void
    ) {
        nextCall += 1
        let call = nextCall
        calls[call] = Call(completion: completion)
        do {
            guard let operation = try core?.callDevToolsProtocolMethodAsync(method, parameters) else {
                finish(call, nil)
                return
            }
            calls[call]?.operation = operation
            operation.completed = { [weak self] operation, status in
                let answer = status == .completed ? try? operation?.getResults() : nil
                MainActor.assumeIsolated { self?.finish(call, answer) }
            }
        } catch {
            logger.warning("WebView2: \(method) failed: \(error)")
            finish(call, nil)
        }
    }

    func listenToDevTools(_ event: String, handler: @escaping @MainActor (String) -> Void) {
        do {
            guard let receiver = try core?.getDevToolsProtocolEventReceiver(event) else { return }
            receivers.append(receiver)
            registrations.append(
                receiver.devToolsProtocolEventReceived.addHandler { _, args in
                    guard let args else { return }
                    let parameters = args.parameterObjectAsJson
                    MainActor.assumeIsolated { handler(parameters) }
                }
            )
        } catch {
            logger.warning("WebView2: no receiver for \(event): \(error)")
        }
    }
}
