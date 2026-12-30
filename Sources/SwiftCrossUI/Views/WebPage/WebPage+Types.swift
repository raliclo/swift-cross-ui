import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

extension WebPage {
    public enum NavigationEvent: Hashable, Sendable {
        case startedProvisionalNavigation
        case receivedServerRedirect
        case committed
        case finished
    }

    public enum NavigationError: Error {
        /// The load did not finish; the error is the engine's own, or a `CancellationError`.
        /// 載入沒有完成；錯誤是引擎自己的，或是 `CancellationError`。
        case failedProvisionalNavigation(any Error)
        case pageClosed
        case webContentProcessTerminated
        case invalidURL
    }

    /// A script given to ``WebPage/callJavaScript(_:arguments:)`` threw or could not run.
    /// 交給 ``WebPage/callJavaScript(_:arguments:)`` 的腳本丟出錯誤或無法執行。
    public struct JavaScriptError: Error, Equatable, CustomStringConvertible, LocalizedError {
        public var message: String
        public var description: String { message }
        public var errorDescription: String? { message }

        public init(message: String) {
            self.message = message
        }
    }

    /// Where the page has been. 頁面去過的地方。
    public struct BackForwardList: Equatable, Sendable {
        public struct Item: Equatable, Identifiable, Sendable {
            public struct ID: Hashable, Sendable {
                let rawValue: Int
            }

            public let id: ID
            public let title: String?
            public let url: URL
            /// The URL asked for, before any redirect, where the engine keeps it.
            /// 任何重新導向之前所要求的 URL(引擎有保留時)。
            public let initialURL: URL
        }

        let items: [Item]
        let currentIndex: Int?

        init(items: [WebPageState.HistoryItem], currentIndex: Int?) {
            self.items = items.map {
                Item(id: .init(rawValue: $0.id), title: $0.title, url: $0.url, initialURL: $0.initialURL)
            }
            self.currentIndex = currentIndex.flatMap { items.indices.contains($0) ? $0 : nil }
        }

        /// The entries before the current one, oldest first. 目前項目之前的項目，最舊的在前。
        public var backList: [Item] { currentIndex.map { Array(items[..<$0]) } ?? [] }
        public var currentItem: Item? { currentIndex.map { items[$0] } }
        /// The entries after the current one, nearest first. 目前項目之後的項目，最近的在前。
        public var forwardList: [Item] { currentIndex.map { Array(items[($0 + 1)...]) } ?? [] }

        /// The entry `index` steps from the current one: -1 is the one before it, 1 the one after it.
        /// 距目前項目 `index` 步的項目:-1 是前一個，1 是後一個。
        public subscript(index: Int) -> Item? {
            guard let currentIndex, items.indices.contains(currentIndex + index) else { return nil }
            return items[currentIndex + index]
        }

        func offset(of item: Item) -> Int? {
            guard let currentIndex, let index = items.firstIndex(where: { $0.id == item.id && $0.url == item.url })
            else { return nil }
            return index - currentIndex
        }
    }

    public enum NavigationType: Hashable, Sendable {
        case linkActivated
        case formSubmitted
        case backForward
        case reload
        case formResubmitted
        /// Anything else, a load the app asked for included. 其他一切，包括 app 要求的載入。
        case other
    }

    public enum NavigationActionPolicy: Hashable, Sendable {
        case cancel
        case allow
    }

    /// A navigation about to happen. 即將發生的導覽。
    public struct NavigationAction: Sendable {
        /// Where to. Only the URL is known on every engine. 前往何處。每個引擎都知道的只有 URL。
        public let request: URLRequest
        public let navigationType: NavigationType

        @_spi(Backends)
        public init(url: URL, navigationType: NavigationType) {
            request = URLRequest(url: url)
            self.navigationType = navigationType
        }
    }

    /// Decides which navigations a page may make.
    ///
    /// Asked about the page itself, not about frames inside it, except on Linux, where WebKitGTK does not say which frame
    /// a navigation is for. The Android WebView and WebView2 cannot wait for an answer: there the navigation is put off
    /// and made again once it is allowed, and a form sent with POST, which cannot be made again, goes ahead without
    /// being asked about. So does a move through history that the page itself makes on Android.
    ///
    /// 決定頁面可以進行哪些導覽。只詢問頁面本身，不詢問其中的框架;Linux 除外，因為 WebKitGTK 不說明導覽屬於哪個框架。Android WebView 與
    /// WebView2 無法等待回答：在那裡導覽先被擱置，獲准後再重新進行；以 POST 送出的表單無法重來，因此不經詢問就繼續。
    /// Android 上由頁面自己進行的歷史移動亦然。
    public protocol NavigationDeciding {
        @MainActor
        mutating func decidePolicy(for action: WebPage.NavigationAction) async -> WebPage.NavigationActionPolicy
    }
}

extension WebPage.NavigationDeciding {
    @MainActor
    public func decidePolicy(for action: WebPage.NavigationAction) async -> WebPage.NavigationActionPolicy { .allow }
}
