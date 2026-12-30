import Foundation

/// A web view, for a URL in a binding or for a ``WebPage`` the app drives and observes.
/// 網頁視圖，顯示 binding 中的 URL,或由 app 驅動並觀察的 ``WebPage``。
@available(tvOS, unavailable)
public struct WebView: ElementaryView {
    /// The ideal size of a WebView.
    private static let idealSize = ViewSize(10, 10)

    @State var currentURL: URL?
    @Binding var url: URL
    /// Set instead of `url` by ``init(_:)-(WebPage)``. 由 ``init(_:)-(WebPage)`` 設定，取代 `url`。
    let page: WebPage?
    @State var place = WebPagePlace()

    /// Creates a web view.
    ///
    /// - Parameter url: A binding to the web view's URL.
    public init(_ url: Binding<URL>) {
        _url = url
        page = nil
    }

    /// Shows a page the app drives and observes. 顯示由 app 驅動並觀察的頁面。
    public init(_ page: WebPage) {
        _url = Binding(get: { URL(string: "about:blank")! }, set: { _ in })
        self.page = page
    }

    func asWidget<Backend: BaseAppBackend>(backend: Backend) -> Backend.Widget {
        // A page's widget is the page's own and moves between views, so each view is a container for it.
        // 頁面的 widget 屬於頁面自己，會在 view 之間移動，所以每個 view 是裝它的容器。
        page == nil ? urlWidget(backend: backend) : backend.createContainer()
    }

    @CastBackend<BackendFeatures.WebViews>(returnsWidget: true)
    func urlWidget<Backend: BaseAppBackend>(backend: Backend) -> Backend.Widget {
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

    func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        if let page {
            commitPage(page, in: widget, environment: environment, size: layout.size.vector, backend: backend)
        } else {
            commitURL(widget, environment: environment, backend: backend)
        }
        backend.setSize(of: widget, to: layout.size.vector)
    }

    @CastBackend<BackendFeatures.WebViews>
    func commitURL<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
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
    }

    @CastBackend<BackendFeatures.WebPages>
    func commitPage<Backend: BaseAppBackend>(
        _ page: WebPage,
        in widget: Backend.Widget,
        environment: EnvironmentValues,
        size: SIMD2<Int>,
        backend: Backend
    ) {
        let engine = page.engine(on: backend)
        if place.page !== page {
            place.leave?()
            place.page = page
            engine.move(to: widget, place: place, backend: backend)
        }
        // Another view has taken the page since; its size is that view's. 頁面之後被另一個 view 取走；其大小由那個 view 決定。
        guard engine.isIn(place) else { return }
        let pageWidget = engine.widget(for: backend)
        updateMediaCapture(pageWidget, environment: environment, backend: backend)
        backend.setSize(of: pageWidget, to: size)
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
