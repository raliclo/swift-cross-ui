#if canImport(WebKit) && !os(tvOS)
    import Foundation
    import WebKit

    /// ``WebPage`` on a `WKWebView`, for AppKitBackend, UIKitBackend and GtkBackend on macOS. The backend keeps it with
    /// the web view; it is the web view's navigation delegate.
    /// `WKWebView` 上的 ``WebPage``,供 AppKitBackend、UIKitBackend 與 macOS 上的 GtkBackend 使用。backend 讓它與網頁視圖同壽；它是該網頁視圖的
    /// navigation delegate。
    @_spi(Backends)
    @MainActor
    public final class WebKitPageDriver: NSObject, WKNavigationDelegate {
        private weak var webView: WKWebView?
        private let events: WebPageEvents
        private var observations: [NSKeyValueObservation] = []
        /// The navigation last started, and its number. 最近開始的導覽與其號碼。
        private var navigation: WKNavigation?
        private var navigationID = 0
        /// The navigation that has finished and is not reported yet. 已完成但尚未回報的導覽。
        private var finishedID: Int?
        /// Stopped, and nothing has been asked for since. A WKWebView stopped while its delegate is still being asked
        /// about the load goes on saying it is loading, for good (WebKitPageTests.stopping).
        /// 已停止，之後沒有新的要求。在 delegate 仍被詢問該次載入時停止 WKWebView,它會一直說自己在載入中(WebKitPageTests.stopping)。
        private var isStopped = false
        /// Numbers for the entries of the back-forward list, which have none. 前後清單的項目沒有號碼，這裡為它們編號。
        private var itemIDs: [(item: WKBackForwardListItem, id: Int)] = []
        private var nextItemID = 0

        public init(webView: WKWebView, events: WebPageEvents) {
            self.webView = webView
            self.events = events
            super.init()
            webView.navigationDelegate = self
            observations = [
                observe(webView, \.url), observe(webView, \.title), observe(webView, \.isLoading),
                observe(webView, \.estimatedProgress), observe(webView, \.canGoBack), observe(webView, \.canGoForward),
            ]
        }

        private func observe<Value>(
            _ webView: WKWebView, _ keyPath: KeyPath<WKWebView, Value>
        ) -> NSKeyValueObservation {
            // WebKit changes these on the main thread. WebKit 在主執行緒上改變這些屬性。
            webView.observe(keyPath) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.publish() }
            }
        }

        private func publish() {
            guard let webView else { return }
            let list = webView.backForwardList
            let items = list.backList + (list.currentItem.map { [$0] } ?? []) + list.forwardList
            itemIDs = items.map { item in
                if let known = itemIDs.first(where: { $0.item === item }) { return known }
                nextItemID += 1
                return (item, nextItemID)
            }
            events.stateChanged(
                WebPageState(
                    url: webView.url,
                    title: webView.title ?? "",
                    isLoading: webView.isLoading && !isStopped,
                    estimatedProgress: webView.estimatedProgress,
                    history: itemIDs.map {
                        .init(id: $0.id, title: $0.item.title, url: $0.item.url, initialURL: $0.item.initialURL)
                    },
                    currentIndex: list.currentItem == nil ? nil : list.backList.count
                )
            )
        }

        public func load(_ load: WebPageLoad) {
            guard let webView else { return }
            isStopped = false
            switch load {
                case .url(let url) where url.isFileURL:
                    // A plain request for a file gives WebKit no access to its folder. 以一般 request 載入檔案時,WebKit 無法存取其資料夾。
                    webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
                case .url(let url):
                    webView.load(URLRequest(url: url))
                case .html(let html, let baseURL):
                    webView.loadHTMLString(html, baseURL: baseURL)
                case .history(let offset):
                    if let item = webView.backForwardList.item(at: offset) { webView.go(to: item) }
                case .reload(let fromOrigin):
                    if fromOrigin { webView.reloadFromOrigin() } else { webView.reload() }
            }
        }

        public func stop() {
            webView?.stopLoading()
            isStopped = true
            publish()
        }

        public func evaluate(
            _ expression: String, completion: @escaping @MainActor (Result<String, any Error>) -> Void
        ) {
            webView?.callAsyncJavaScript("return await \(expression)", in: nil, in: .page) { result in
                switch result {
                    case .success(let value as String):
                        completion(.success(value))
                    case .success:
                        completion(.failure(WebPage.JavaScriptError(message: "the script returned nothing")))
                    case .failure(let error):
                        let message = (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String
                        completion(
                            .failure(WebPage.JavaScriptError(message: message ?? error.localizedDescription))
                        )
                }
            }
        }

        // MARK: WKNavigationDelegate

        public func webView(
            _ webView: WKWebView,
            decidePolicyFor action: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            // The page itself, or a new window (no target). 頁面本身，或新視窗(沒有目標)。
            guard let decide = events.decide, action.targetFrame?.isMainFrame ?? true, let url = action.request.url
            else {
                decisionHandler(.allow)
                return
            }
            let type: WebPage.NavigationType =
                switch action.navigationType {
                    case .linkActivated: .linkActivated
                    case .formSubmitted: .formSubmitted
                    case .backForward: .backForward
                    case .reload: .reload
                    case .formResubmitted: .formResubmitted
                    default: .other
                }
            decide(WebPage.NavigationAction(url: url, navigationType: type)) { allowed in
                decisionHandler(allowed ? .allow : .cancel)
            }
        }

        public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            reportFinish()
            isStopped = false
            self.navigation = navigation
            navigationID += 1
            events.navigation(.started(id: navigationID))
        }

        public func webView(
            _ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!
        ) {
            if navigation === self.navigation { events.navigation(.redirected(id: navigationID)) }
        }

        public func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            if navigation === self.navigation { events.navigation(.committed(id: navigationID)) }
        }

        public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard navigation === self.navigation else { return }
            finishedID = navigationID
            // The title comes from the page's process in a message of its own, which may be behind this one. A script's
            // answer comes after both. 標題由頁面的行程以另一則訊息送來，可能比這一則晚到；腳本的回答則在兩者之後。
            webView.evaluateJavaScript("0") { [weak self] _, _ in self?.reportFinish() }
        }

        private func reportFinish() {
            guard let id = finishedID else { return }
            finishedID = nil
            publish()
            events.navigation(.finished(id: id))
        }

        public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
            failed(navigation, error)
        }

        public func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: any Error
        ) {
            failed(navigation, error)
        }

        public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            events.navigation(.processTerminated)
        }

        private func failed(_ navigation: WKNavigation!, _ error: any Error) {
            guard navigation === self.navigation else { return }
            let isCancelled = (error as? URLError)?.code == .cancelled
            events.navigation(isCancelled ? .cancelled(id: navigationID) : .failed(id: navigationID, error))
        }
    }
#endif
