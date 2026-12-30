import AppKit
@_spi(Backends) import SwiftCrossUI
import WebKit

extension AppKitBackend {
    public func createWebView() -> Widget {
        let webView = CustomWKWebView(frame: .zero, configuration: .swiftCrossUI())
        webView.navigationDelegate = webView.strongNavigationDelegate
        webView.uiDelegate = webView.strongNavigationDelegate
        return webView
    }

    public func updateWebView(
        _ webView: Widget,
        environment: EnvironmentValues,
        onNavigate: @escaping (URL) -> Void
    ) {
        let webView = webView as! CustomWKWebView
        webView.strongNavigationDelegate.onNavigate = onNavigate
    }

    public func navigateWebView(_ webView: Widget, to url: URL) {
        let webView = webView as! CustomWKWebView
        // A local file through loadFileURL, which grants WebKit read access to its
        // folder (P135 serves its page this way); every other URL as a request.
        // 本機檔案經 loadFileURL,讓 WebKit 能讀取其資料夾(P135 以此提供頁面);其他 URL 以 request 載入。
        if url.isFileURL {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            webView.load(URLRequest(url: url))
        }
    }
}

// Conforms through FullAppBackend, as in AppKitBackend+WebViewMediaCapture.swift.
// 經由 FullAppBackend conform,同 AppKitBackend+WebViewMediaCapture.swift。
extension AppKitBackend {
    public func createWebPageView(events: WebPageEvents) -> Widget {
        let webView = createWebView() as! CustomWKWebView
        webView.pageDriver = WebKitPageDriver(webView: webView, events: events)
        return webView
    }

    public func loadWebPage(_ view: Widget, _ load: WebPageLoad) {
        (view as! CustomWKWebView).pageDriver?.load(load)
    }

    public func stopLoadingWebPage(_ view: Widget) {
        (view as! CustomWKWebView).pageDriver?.stop()
    }

    public func evaluateWebPageScript(
        _ view: Widget,
        _ expression: String,
        completion: @escaping @MainActor (Result<String, any Error>) -> Void
    ) {
        (view as! CustomWKWebView).pageDriver?.evaluate(expression, completion: completion)
    }
}

final class CustomWKWebView: WKWebView {
    var strongNavigationDelegate = CustomWKNavigationDelegate()
    /// Drives a ``WebPage``; `nil` for a web view of a plain URL. 驅動 ``WebPage``;只顯示 URL 的網頁視圖為 `nil`。
    var pageDriver: WebKitPageDriver?
}

final class CustomWKNavigationDelegate: NSObject, WKNavigationDelegate {
    var onNavigate: ((URL) -> Void)?
    /// Set by `updateWebViewMediaCapture` (AppKitBackend+WebViewMediaCapture.swift).
    /// 由 `updateWebViewMediaCapture` 設定(AppKitBackend+WebViewMediaCapture.swift)。
    var mediaCapturePolicy = WebViewMediaCapturePolicy(handler: nil, onOutcome: nil)

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard let url = webView.url else {
            logger.warning("web view has no URL")
            return
        }

        onNavigate?(url)
    }
}
