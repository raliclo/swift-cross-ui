@_spi(Backends) import SwiftCrossUI

#if canImport(WebKit)
    import WebKit

    extension UIKitBackend: BackendFeatures.WebViews {
        public func createWebView() -> Widget {
            WebViewWidget()
        }

        public func updateWebView(
            _ webView: Widget,
            environment: EnvironmentValues,
            onNavigate: @escaping (URL) -> Void
        ) {
            let webView = webView as! WebViewWidget
            webView.onNavigate = onNavigate
        }

        public func navigateWebView(_ webView: Widget, to url: URL) {
            let webView = webView as! WebViewWidget
            // A local file through loadFileURL, which grants WebKit read access to
            // its folder (P135 serves its page this way); a plain request for a
            // file URL fails inside the app sandbox.
            // 本機檔案經 loadFileURL,讓 WebKit 能讀取其資料夾(P135 以此提供頁面);在 app 沙箱內以一般 request 載入檔案 URL 會失敗。
            if url.isFileURL {
                webView.child.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
            } else {
                webView.child.load(URLRequest(url: url))
            }
        }
    }

    /// A wrapper for WKWebView. Acts as the web view's delegate as well.
    final class WebViewWidget: WrapperWidget<WKWebView>, WKNavigationDelegate {
        var onNavigate: ((URL) -> Void)?
        /// Set by `updateWebViewMediaCapture` (UIKitBackend+WebViewMediaCapture.swift).
        /// 由 `updateWebViewMediaCapture` 設定(UIKitBackend+WebViewMediaCapture.swift)。
        var mediaCapturePolicy = WebViewMediaCapturePolicy(handler: nil, onOutcome: nil)

        init() {
            super.init(child: WKWebView(frame: .zero, configuration: .swiftCrossUI()))
            child.navigationDelegate = self
            child.uiDelegate = self
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            guard let url = webView.url else {
                logger.warning("web view has no URL")
                return
            }

            onNavigate?(url)
        }
    }
#endif
