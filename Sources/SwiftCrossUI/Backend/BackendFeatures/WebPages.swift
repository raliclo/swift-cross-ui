import Foundation

extension BackendFeatures {
    /// Backend methods for ``WebPage``: a web view the app drives and observes.
    ///
    /// The page owns one widget for its whole life, made by ``createWebPageView(events:)`` and moved to whichever
    /// ``WebView`` shows it, so the document survives the view that showed it. The backend reports through `events`,
    /// always on the main thread; ``WebPage`` turns the reports into observable properties and event sequences.
    ///
    /// ``WebPage`` 的 backend 方法：由 app 驅動並觀察的網頁視圖。頁面一生只有一個 widget,由 ``createWebPageView(events:)``
    /// 建立，並移到顯示它的 ``WebView`` 中，因此文件比顯示它的 view 活得久。backend 一律在主執行緒上經 `events` 回報;
    /// ``WebPage`` 把回報轉成可觀察的屬性與事件序列。
    @MainActor
    public protocol WebPages: Core {
        /// Creates the page's widget. It must also work with ``WebViewMediaCapture`` where the backend has it.
        /// 建立頁面的 widget;backend 有 ``WebViewMediaCapture`` 時，它也必須能搭配使用。
        func createWebPageView(events: WebPageEvents) -> Widget

        /// Starts a load. An engine that is not ready yet keeps the last one and starts it when it is.
        /// 開始載入。引擎尚未就緒時保留最後一個，就緒後再開始。
        func loadWebPage(_ view: Widget, _ load: WebPageLoad)

        /// Stops the current load, and drops one the engine has not started. 停止目前的載入，並捨棄引擎尚未開始的載入。
        func stopLoadingWebPage(_ view: Widget)

        /// Evaluates a JavaScript expression whose value is a promise of a string, waits for the promise, and passes on
        /// the string. Fails when the expression does not parse or the document goes away first.
        /// 求值一個 JavaScript 運算式，其值是「字串的 promise」;等 promise 完成後交出字串。運算式無法剖析、或文件先消失時失敗。
        func evaluateWebPageScript(
            _ view: Widget,
            _ expression: String,
            completion: @escaping @MainActor (Result<String, any Error>) -> Void
        )
    }
}

/// What a ``WebPage`` asks its engine to load. ``WebPage`` 要求引擎載入的內容。
public enum WebPageLoad: Equatable, Sendable {
    case url(URL)
    case html(String, baseURL: URL)
    /// An entry of the back-forward list, counted from the current one. 前後清單中的項目，自目前項目起算。
    case history(offset: Int)
    case reload(fromOrigin: Bool)
}

/// What the engine says about a page now. 引擎目前對頁面的說法。
public struct WebPageState: Equatable, Sendable {
    public struct HistoryItem: Equatable, Sendable {
        /// The same for one entry for as long as it is in the list, as far as the engine can tell.
        /// 在引擎能分辨的範圍內，同一項目在清單中期間保持不變。
        public var id: Int
        public var title: String?
        public var url: URL
        public var initialURL: URL

        public init(id: Int, title: String?, url: URL, initialURL: URL) {
            self.id = id
            self.title = title
            self.url = url
            self.initialURL = initialURL
        }
    }

    public var url: URL?
    public var title: String
    public var isLoading: Bool
    /// From 0 to 1. 由 0 到 1。
    public var estimatedProgress: Double
    /// Oldest first. 最舊的在前。
    public var history: [HistoryItem]
    /// The current entry's index in `history`. 目前項目在 `history` 中的索引。
    public var currentIndex: Int?

    public init(
        url: URL? = nil,
        title: String = "",
        isLoading: Bool = false,
        estimatedProgress: Double = 0,
        history: [HistoryItem] = [],
        currentIndex: Int? = nil
    ) {
        self.url = url
        self.title = title
        self.isLoading = isLoading
        self.estimatedProgress = estimatedProgress
        self.history = history
        self.currentIndex = currentIndex
    }
}

/// One step of one navigation of the main frame. `id` is the backend's own number for the navigation.
/// 主框架一次導覽的一步。`id` 是 backend 自己為該次導覽編的號碼。
public enum WebPageNavigationReport: Sendable {
    case started(id: Int)
    case redirected(id: Int)
    case committed(id: Int)
    case finished(id: Int)
    case failed(id: Int, any Error)
    /// Ended because another navigation took its place or the engine was told to stop; not a failure of the page.
    /// 因另一次導覽取代它、或引擎被要求停止而結束；不是頁面的失敗。
    case cancelled(id: Int)
    /// The process that ran the page is gone. 執行該頁面的行程消失了。
    case processTerminated
}

/// Where a backend sends what happens to a page. backend 把頁面上發生的事送往何處。
@MainActor
public struct WebPageEvents {
    public var stateChanged: @MainActor (WebPageState) -> Void
    public var navigation: @MainActor (WebPageNavigationReport) -> Void
    /// Asks the app whether a navigation may go on, and calls back once. `nil` when the app does not decide, and then
    /// the engine must not be held up. 詢問 app 某次導覽可否繼續，並回呼一次。app 不做決定時為 `nil`,此時不可耽擱引擎。
    public var decide: (@MainActor (WebPage.NavigationAction, @escaping @MainActor (Bool) -> Void) -> Void)?

    public init(
        stateChanged: @escaping @MainActor (WebPageState) -> Void,
        navigation: @escaping @MainActor (WebPageNavigationReport) -> Void,
        decide: (@MainActor (WebPage.NavigationAction, @escaping @MainActor (Bool) -> Void) -> Void)?
    ) {
        self.stateChanged = stateChanged
        self.navigation = navigation
        self.decide = decide
    }
}

/// A load that failed for a reason only the engine's own words describe. 只有引擎自己的說法能描述原因的載入失敗。
public struct WebPageLoadError: Error, Equatable, CustomStringConvertible, LocalizedError {
    public var description: String
    public var errorDescription: String? { description }

    public init(_ description: String) {
        self.description = description
    }
}
