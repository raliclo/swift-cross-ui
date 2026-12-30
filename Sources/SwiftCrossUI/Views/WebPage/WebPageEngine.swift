import Foundation

/// The running app's way to give a ``WebPage`` an engine before any view shows it.
/// 執行中的 app 在任何 view 顯示 ``WebPage`` 之前就給它引擎的方法。
@MainActor
enum WebPages {
    private struct Waiting {
        weak var page: WebPage?
    }

    private static var makeEngine: ((WebPage) -> WebPageEngine)?
    private static var waiting: [Waiting] = []

    /// Called once the backend can create widgets. backend 能建立 widget 時呼叫一次。
    static func install(_ backend: some BaseAppBackend) {
        func open(_ backend: some BackendFeatures.WebPages) {
            makeEngine = { $0.engine(on: backend) }
        }
        guard let backend = backend as? any BackendFeatures.WebPages else { return }
        open(backend)
        let pages = waiting
        waiting = []
        for entry in pages { entry.page.map { _ = makeEngine?($0) } }
    }

    /// `nil` until the app runs; the page then gets its engine from ``install(_:)``.
    /// app 開始執行之前為 `nil`;之後頁面由 ``install(_:)`` 得到引擎。
    static func make(for page: WebPage) -> WebPageEngine? {
        if let makeEngine { return makeEngine(page) }
        waiting.removeAll { $0.page == nil || $0.page === page }
        waiting.append(Waiting(page: page))
        return nil
    }
}

/// A page's widget and the backend behind it, with the backend's type taken away.
/// 頁面的 widget 與其背後的 backend,去掉了 backend 的型別。
@MainActor
final class WebPageEngine {
    let widget: Any
    let load: (WebPageLoad) -> Void
    let stop: () -> Void
    let evaluate: (String, @escaping @MainActor (Result<String, any Error>) -> Void) -> Void
    /// The place the widget is in now. Kept after the view has gone, so that the container is still there to take the
    /// widget out of. widget 目前所在之處。在 view 消失後仍保留，好讓容器還在，可以把 widget 取出來。
    private var place: WebPagePlace?

    init<Backend: BackendFeatures.WebPages>(backend: Backend, events: WebPageEvents) {
        let widget = backend.createWebPageView(events: events)
        self.widget = widget
        load = { backend.loadWebPage(widget, $0) }
        stop = { backend.stopLoadingWebPage(widget) }
        evaluate = { backend.evaluateWebPageScript(widget, $0, completion: $1) }
    }

    /// Moves the widget into `container`, out of wherever it was. 把 widget 從原處移到 `container`。
    func move<Backend: BaseAppBackend>(to container: Backend.Widget, place: WebPagePlace, backend: Backend) {
        self.place?.leave?()
        backend.insert(widget as! Backend.Widget, into: container, at: 0)
        backend.setPosition(ofChildAt: 0, in: container, to: .zero)
        place.leave = { [weak place] in
            backend.remove(childAt: 0, from: container)
            place?.leave = nil
        }
        self.place = place
    }

    func widget<Backend: BaseAppBackend>(for backend: Backend) -> Backend.Widget { widget as! Backend.Widget }

    func isIn(_ place: WebPagePlace) -> Bool { self.place === place && place.leave != nil }
}

/// The part of a ``WebView`` a page's widget can be in. ``WebView`` 中可放置頁面 widget 的部分。
@MainActor
final class WebPagePlace: ObservableObject {
    /// The page this view put here, whether or not another view has taken it since.
    /// 此 view 放在這裡的頁面，不論之後是否被另一個 view 取走。
    weak var page: WebPage?
    var leave: (() -> Void)?

    nonisolated init() {}
}
