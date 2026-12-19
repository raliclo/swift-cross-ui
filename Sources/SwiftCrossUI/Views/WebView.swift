import Foundation

/// A web view.
@available(tvOS, unavailable)
public struct WebView: ElementaryView {
    /// The ideal size of a WebView.
    private static let idealSize = ViewSize(10, 10)

    @State var currentURL: URL?
    @Binding var url: URL

    /// Creates a web view.
    ///
    /// - Parameter url: A binding to the web view's URL.
    public init(_ url: Binding<URL>) {
        _url = url
    }

    @CastBackend<BackendFeatures.WebViews>(returnsWidget: true)
    func asWidget<Backend: BaseAppBackend>(backend: Backend) -> Backend.Widget {
        return backend.createWebView()
    }

    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        let size = proposedSize.replacingUnspecifiedDimensions(by: Self.idealSize)
        return ViewLayoutResult.leafView(size: size)
    }

    @CastBackend<BackendFeatures.WebViews>
    func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        if url != currentURL {
            backend.navigateWebView(widget, to: url)
            currentURL = url
        }
        backend.updateWebView(widget, environment: environment) { destination in
            currentURL = destination
            url = destination
        }
        updateMediaCapture(widget, environment: environment, backend: backend)
        backend.setSize(of: widget, to: layout.size.vector)
    }

    /// Hands the web view the handlers of ``View/webViewMediaCapture(_:onOutcome:)``. Not
    /// `@CastBackend`: a backend without ``BackendFeatures/WebViewMediaCapture``
    /// (only those outside the shipped five) keeps its engine's default and is
    /// told once, rather than aborting a web view that works.
    /// 把 ``View/webViewMediaCapture(_:onOutcome:)`` 的 handler 交給網頁視圖。不用 `@CastBackend`:沒有
    /// ``BackendFeatures/WebViewMediaCapture`` 的 backend(只會是已發布五個以外的)維持引擎的預設並被告知一次，
    /// 而不是讓一個能用的網頁視圖中止。
    func updateMediaCapture<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        func update<B: BackendFeatures.WebViewMediaCapture>(backend: B) {
            backend.updateWebViewMediaCapture(
                widget as! B.Widget,
                environment: environment,
                policy: WebViewMediaCapturePolicy(
                    handler: environment.webViewMediaCapture,
                    onOutcome: environment.webViewMediaCaptureOutcome
                )
            )
        }
        guard let capable = backend as? any BackendFeatures.WebViewMediaCapture else {
            if environment.webViewMediaCapture != nil {
                logger.warnOnce(
                    "\(type(of: backend)) doesn't implement BackendFeatures.WebViewMediaCapture; the web view's engine decides camera and microphone requests itself"
                )
            }
            return
        }
        update(backend: capable)
    }
}
