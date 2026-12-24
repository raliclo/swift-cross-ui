import Foundation

/// One tab of a ``TabView``: a label and the view behind it.
///
/// The iOS 18 SwiftUI shape, where a tab is a value written beside its content.
/// The older `.tabItem(_:)` spelling is also accepted inside a ``TabView``; see
/// ``View/tabItem(_:)``.
///
/// ``TabView`` 的一個分頁：一個標籤與其背後的視圖。採 iOS 18 SwiftUI 的形式——分頁是寫在內容旁邊的「值」。在 ``TabView``
/// 裡也接受較舊的 `.tabItem(_:)` 寫法；見 ``View/tabItem(_:)``。
public struct Tab {
    var title: String
    /// The icon beside or above the title. 標題旁邊或上方的圖示。
    var symbol: SystemSymbol?
    /// What the selection holds while this tab is shown; `nil` stands for the
    /// tab's index. 顯示此分頁時 selection 所持有的值;`nil` 代表分頁的索引。
    var value: AnyHashable?
    var content: AnyView
    var isEnabled = true

    /// Creates a tab.
    ///
    /// - Parameters:
    ///   - title: The label on the tab.
    ///   - content: The view shown when the tab is selected.
    @MainActor
    public init<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        // Erased so a tab view's tabs can be a plain array. Every other
        // approach to a heterogeneous list here needs a generated variadic
        // type; a `Tab` is a value rather than a view, so it can be erased
        // without the view graph noticing.
        // 進行型別抹除，使一個 tab view 的分頁能以單純的陣列表示。此處要處理異質清單的其他做法都
        // 需要產生式的可變參數型別；而 `Tab` 是「值」而非 view，因此可以在 view graph 無從察覺的
        // 情況下被抹除。
        self.content = AnyView(content())
    }

    /// Creates a tab with an icon.
    ///
    /// - Parameters:
    ///   - title: The label on the tab.
    ///   - systemImage: The icon's name, resolved as ``Image/init(systemName:)``
    ///     resolves it.
    ///   - content: The view shown when the tab is selected.
    ///
    /// 建立一個帶圖示的分頁。`systemImage` 的解析方式與 ``Image/init(systemName:)`` 相同。
    @MainActor
    public init<Content: View>(
        _ title: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) {
        self.init(title, content: content)
        symbol = SystemSymbol.named(systemImage) ?? .unresolved(systemImage)
    }

    /// Creates a tab chosen by a value of the ``TabView``'s selection.
    ///
    /// - Parameters:
    ///   - title: The label on the tab.
    ///   - value: What the selection holds while this tab is shown.
    ///   - content: The view shown when the tab is selected.
    ///
    /// 建立一個以 ``TabView`` 的 selection 值選取的分頁；`value` 是顯示此分頁時 selection 所持有的值。
    @MainActor
    public init<Value: Hashable, Content: View>(
        _ title: String,
        value: Value,
        @ViewBuilder content: () -> Content
    ) {
        self.init(title, content: content)
        self.value = AnyHashable(value)
    }

    /// Creates a tab with an icon, chosen by a value of the ``TabView``'s selection.
    ///
    /// - Parameters:
    ///   - title: The label on the tab.
    ///   - systemImage: The icon's name.
    ///   - value: What the selection holds while this tab is shown.
    ///   - content: The view shown when the tab is selected.
    ///
    /// 建立一個帶圖示、以 ``TabView`` 的 selection 值選取的分頁。
    @MainActor
    public init<Value: Hashable, Content: View>(
        _ title: String,
        systemImage: String,
        value: Value,
        @ViewBuilder content: () -> Content
    ) {
        self.init(title, systemImage: systemImage, content: content)
        self.value = AnyHashable(value)
    }

    /// A tab made from a view written with ``View/tabItem(_:)``, ``View/tag(_:)``
    /// and ``View/badge(_:)-(Int)``.
    /// 由以 ``View/tabItem(_:)``、``View/tag(_:)`` 與 ``View/badge(_:)-(Int)`` 寫成的 view 建立的分頁。
    @MainActor
    init<V: View>(view: V) {
        let attributes = TabItemAttributes(of: view)
        title = attributes.title ?? ""
        symbol = attributes.symbol
        value = attributes.value
        badge = attributes.badge
        content = AnyView(view)
    }

    /// What the tab's badge shows, or `nil` for no badge.
    /// 分頁徽章所顯示的內容;`nil` 表示沒有徽章。
    var badge: Text?

    /// Shows a count on the tab. Zero hides it.
    ///
    /// SwiftUI's iOS 18 spelling, `Tab(...) { ... }.badge(3)`: the badge belongs
    /// to the tab, not to its content. The platform's own tab bar draws it, as
    /// its string; the `Text` form's font and colour are not used, as on iOS.
    ///
    /// 在分頁上顯示一個數字；零會隱藏它。採 SwiftUI iOS 18 的寫法 `Tab(...) { ... }.badge(3)`:徽章屬於分頁而非其內容。
    /// 徽章由平台自己的分頁列以其字串繪製；與 iOS 相同,`Text` 形式的字型與顏色不會被採用。
    ///
    /// - Parameter count: The number to show; `0` hides the badge.
    public func badge(_ count: Int) -> Tab {
        var tab = self
        tab.badge = Badge.label(for: count)
        return tab
    }

    /// Shows a text on the tab. `nil` hides it.
    /// 在分頁上顯示一段文字;`nil` 會隱藏它。
    ///
    /// - Parameter label: The text to show; `nil` hides the badge.
    public func badge(_ label: Text?) -> Tab {
        var tab = self
        tab.badge = label
        return tab
    }

    /// Shows a string on the tab. An empty string hides it.
    /// 在分頁上顯示一個字串；空字串會隱藏它。
    ///
    /// - Parameter key: The string to show.
    public func badge(_ key: String) -> Tab {
        var tab = self
        tab.badge = Badge.label(for: key)
        return tab
    }

    /// Shows a string on the tab. `nil` or an empty string hides it.
    /// 在分頁上顯示一個字串;`nil` 或空字串會隱藏它。
    ///
    /// - Parameter label: The string to show; `nil` hides the badge.
    @_disfavoredOverload
    public func badge<S: StringProtocol>(_ label: S?) -> Tab {
        var tab = self
        tab.badge = Badge.label(for: label)
        return tab
    }

    /// Whether the user can choose the tab. The selection can still be set to a
    /// disabled tab in code, as in SwiftUI.
    ///
    /// 使用者能否選取此分頁。與 SwiftUI 相同，程式仍可把 selection 設為停用的分頁。
    ///
    /// - Parameter disabled: Whether to disable the tab.
    public func disabled(_ disabled: Bool = true) -> Tab {
        var tab = self
        tab.isEnabled = !disabled
        return tab
    }
}

/// Collects the tabs written inside a ``TabView``.
@resultBuilder
public enum TabBuilder {
    public static func buildExpression(_ tab: Tab) -> [Tab] { [tab] }
    /// A view with ``View/tabItem(_:)``. 一個帶有 ``View/tabItem(_:)`` 的 view。
    @MainActor
    public static func buildExpression<V: View>(_ view: V) -> [Tab] { [Tab(view: view)] }
    public static func buildBlock(_ components: [Tab]...) -> [Tab] { components.flatMap { $0 } }
    public static func buildArray(_ components: [[Tab]]) -> [Tab] { components.flatMap { $0 } }
    public static func buildOptional(_ component: [Tab]?) -> [Tab] { component ?? [] }
    public static func buildEither(first component: [Tab]) -> [Tab] { component }
    public static func buildEither(second component: [Tab]) -> [Tab] { component }
}

/// A container that shows one of several views at a time, with the platform's
/// own tab bar to choose between them.
///
/// ```swift
/// TabView(selection: $tab) {
///     Tab("Overview", systemImage: "house") { OverviewPage() }
///     Tab("Inbox", systemImage: "envelope") { InboxPage() }.badge(3)
/// }
/// ```
///
/// The bar is `UITabBarController`'s on iOS, along the bottom on an iPhone with
/// the system's own look (Liquid Glass from iOS 26); a segmented control over an
/// `NSTabView` on macOS; `GtkNotebook` with GtkBackend; a `NavigationView` with
/// its items along the top with WinUIBackend; `BottomNavigationView` on Android.
///
/// As in SwiftUI, a tab view takes all the space it is offered. With no size
/// offered (`fixedSize()`), it is as large as its bar and its content need.
///
/// 一次顯示多個視圖其中之一的容器，以平台自己的分頁列供選擇(如上)。iOS 上是 `UITabBarController` 的分頁列，在 iPhone 上位於底部，
/// 採系統自己的外觀(iOS 26 起為 Liquid Glass);macOS 上是 `NSTabView` 上方的分段控制項;GtkBackend 是 `GtkNotebook`;
/// WinUIBackend 是項目排在上方的 `NavigationView`;Android 是 `BottomNavigationView`。與 SwiftUI 相同,tab view 會佔滿所得到
/// 的空間；沒有給定尺寸時(`fixedSize()`),大小為分頁列與內容所需。
public struct TabView: View {
    var tabs: [Tab]
    var selection: TabSelection?

    @State private var internalSelection = 0
    @Environment(\.self) private var environment

    /// Creates a tab view.
    ///
    /// - Parameters:
    ///   - selection: The index of the visible tab. Omit it and the view keeps
    ///     its own, which is what a tab view with nothing else depending on it
    ///     wants.
    ///   - content: The tabs.
    public init(
        selection: Binding<Int>? = nil,
        @TabBuilder content: () -> [Tab]
    ) {
        self.selection = selection.map(TabSelection.init(index:))
        tabs = content()
    }

    /// Creates a tab view whose selection is a value: the `value` of a
    /// ``Tab/init(_:value:content:)``, or the ``View/tag(_:)`` of a view with
    /// ``View/tabItem(_:)``.
    ///
    /// - Parameters:
    ///   - selection: The value of the visible tab. When no tab has it, the
    ///     first tab is shown.
    ///   - content: The tabs.
    ///
    /// 建立一個以「值」選取的 tab view:該值是 ``Tab/init(_:value:content:)`` 的 `value`,或帶有 ``View/tabItem(_:)`` 之 view 的
    /// ``View/tag(_:)``。沒有任何分頁具有該值時，顯示第一個分頁。
    public init<SelectionValue: Hashable>(
        selection: Binding<SelectionValue>,
        @TabBuilder content: () -> [Tab]
    ) {
        // Swift prefers this initializer for a `Binding<Int>`, which may well be
        // an index: the other one takes an optional.
        // 對 `Binding<Int>`,Swift 會優先選用這個建構式，而它很可能是索引：另一個建構式接受的是 optional。
        if let index = selection as? Binding<Int> {
            self.selection = TabSelection(index: index)
        } else {
            self.selection = TabSelection(value: selection)
        }
        tabs = content()
    }

    private var selected: Int {
        selection?.index(in: tabs) ?? TabSelection.clamp(internalSelection, in: tabs)
    }

    private func select(_ index: Int) {
        guard tabs.indices.contains(index) else { return }
        if let selection {
            selection.select(index, tabs)
        } else {
            internalSelection = index
        }
    }

    public var body: some View {
        if environment.backend is any BackendFeatures.TabViews, !environment.composesTabViews {
            NativeTabView(tabs: tabs, selected: selected, select: { select($0) })
        } else {
            ComposedTabView(tabs: tabs, selected: selected, select: { select($0) })
        }
    }
}

extension EnvironmentValues {
    /// Draws tab views from buttons even where the backend has a native tab bar.
    /// For the test that has to fail without one (P145).
    /// 即使 backend 有原生分頁列，也以按鈕畫出 tab view。供「沒有原生分頁列就必須失敗」的測試使用(P145)。
    @_spi(Backends) @Entry public var composesTabViews: Bool = false
}

/// How a ``TabView`` reads and writes its selection. ``TabView`` 如何讀寫其 selection。
struct TabSelection {
    /// The index of the selected tab. 被選取分頁的索引。
    private var read: ([Tab]) -> Int
    /// Selects the tab at an index. 選取某索引的分頁。
    var select: (Int, [Tab]) -> Void

    @MainActor
    init(index: Binding<Int>) {
        // A tab with a `value` is chosen by it, even when the values are integers.
        // 帶有 `value` 的分頁以該值選取，即使值是整數。
        read = { tabs in
            tabs.firstIndex { $0.value == AnyHashable(index.wrappedValue) } ?? index.wrappedValue
        }
        select = { position, tabs in
            index.wrappedValue = tabs[position].value?.base as? Int ?? position
        }
    }

    @MainActor
    init<Value: Hashable>(value: Binding<Value>) {
        read = { tabs in
            tabs.firstIndex { ($0.value?.base as? Value) == value.wrappedValue } ?? 0
        }
        select = { position, tabs in
            guard let chosen = tabs[position].value?.base as? Value else {
                logger.warning(
                    """
                    TabView: the tab "\(tabs[position].title)" has no value of type \
                    \(Value.self), so choosing it cannot change the selection
                    """
                )
                return
            }
            value.wrappedValue = chosen
        }
    }

    func index(in tabs: [Tab]) -> Int {
        Self.clamp(read(tabs), in: tabs)
    }

    // Clamped rather than trusted. The binding belongs to the caller and
    // nothing stops it holding an index no tab has -- restored from disk,
    // or left behind by a shorter list -- and an out-of-range subscript
    // here would take the whole application down.
    // 進行夾制而非直接信任。該綁定屬於呼叫端，沒有任何機制阻止它持有一個沒有對應分頁的索引
    // ——可能是從磁碟還原，或是較短的清單所遺留——而此處若發生索引越界，會使整個應用程式崩潰。
    static func clamp(_ index: Int, in tabs: [Tab]) -> Int {
        min(max(index, 0), max(tabs.count - 1, 0))
    }
}

/// The selected tab's content, with the other opened tabs kept behind it.
///
/// As in SwiftUI, a tab is built the first time it is shown and stays in the view
/// graph from then on, so a half-filled form or a scroll position survives a
/// switch away and back. Only the selected tab's widget is in the container and
/// only it is laid out; the others hear through ``ViewAppearance`` that they left,
/// which runs their `onDisappear` and stops their `task`s, and `onAppear` when
/// they return. State that changes in a tab nobody sees is laid out when it comes
/// back.
///
/// Every tab's content is an `AnyView`, which keeps its node whenever the wrapped
/// type matches, so each tab needs a node of its own: two tabs whose content is
/// the same view type would otherwise share one `@State`.
///
/// 被選取分頁的內容，其他開啟過的分頁保留在背後。與 SwiftUI 相同：分頁在第一次顯示時建構，此後留在 view graph 中，因此填到一半的表單或
/// 捲動位置能在切走再切回之後留存。容器中只有被選取分頁的 widget,也只排版它；其他分頁經由 ``ViewAppearance`` 得知自己離開了，因而執行
/// `onDisappear` 並停止 `task`,回來時執行 `onAppear`。沒有人看見的分頁中改變的狀態，在它回來時才排版。
///
/// 每個分頁的內容都是 `AnyView`,而 `AnyView` 只要包裝的型別相同就保留原節點，所以每個分頁都要有自己的節點，否則兩個內容為同一種 view
/// 型別的分頁會共用同一份 `@State`。
struct TabPage: TypeSafeView {
    typealias PageContent = VStack<TupleView1<AnyView>>

    var tabs: [Tab]
    var selected: Int

    var body = EmptyView()

    init(tabs: [Tab], selected: Int) {
        self.tabs = tabs
        self.selected = selected
    }

    /// What a kept tab is found by. 用來找到被保留分頁的鍵。
    enum Key: Hashable {
        case value(AnyHashable)
        /// A tab without a value, or with one another tab already has.
        /// 沒有值的分頁，或其值已被另一個分頁使用。
        case index(Int)
    }

    static func keys(of tabs: [Tab]) -> [Key] {
        var seen = Set<AnyHashable>()
        return tabs.enumerated().map { index, tab in
            if let value = tab.value, seen.insert(value).inserted { .value(value) } else { .index(index) }
        }
    }

    fileprivate var selectedKey: Key {
        tabs.isEmpty ? .index(0) : Self.keys(of: tabs)[selected]
    }

    fileprivate var content: PageContent {
        let content = tabs.isEmpty ? AnyView(Text("No tabs")) : tabs[selected].content
        return VStack(spacing: 0) { content }
    }

    func children<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> TabPageChildren {
        TabPageChildren(
            view: self,
            backend: backend,
            snapshot: snapshots?.first,
            environment: environment
        )
    }

    func asWidget<Backend: BaseAppBackend>(
        _ children: TabPageChildren,
        backend: Backend
    ) -> Backend.Widget {
        backend.createContainer()
    }

    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: TabPageChildren,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        let page = children.page(for: self, backend: backend, environment: environment)
        children.current = page
        let result = page.node.computeLayout(
            with: content,
            proposedSize: proposedSize,
            environment: page.environment(in: environment)
        )
        return ViewLayoutResult(size: result.size, childResults: [result])
    }

    func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: TabPageChildren,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        let current = children.current
        if children.committed !== current {
            if children.committed != nil {
                backend.remove(childAt: 0, from: widget)
            }
            backend.insert(current.node.widget.into(), into: widget, at: 0)
            children.committed = current
        }
        children.forgetTabs(notIn: tabs)
        _ = current.node.commit()
        backend.setPosition(ofChildAt: 0, in: widget, to: .zero)
        backend.setSize(of: widget, to: layout.size.vector)
        // The page that appears first, then the one that left, as in SwiftUI.
        // 先是出現的頁面，再來才是離開的頁面，與 SwiftUI 相同。
        current.appearance.setShown(true)
        for page in children.pages.values where page !== current {
            page.appearance.setShown(false)
        }
    }
}

/// One opened tab. 一個開啟過的分頁。
@MainActor
final class KeptTabPage {
    let node: AnyViewGraphNode<TabPage.PageContent>
    let appearance: ViewAppearance

    init<Backend: BaseAppBackend>(
        content: TabPage.PageContent,
        backend: Backend,
        snapshot: ViewGraphSnapshotter.NodeSnapshot?,
        environment: EnvironmentValues
    ) {
        appearance = ViewAppearance(inside: environment.viewAppearance)
        node = AnyViewGraphNode(
            for: content,
            backend: backend,
            snapshot: snapshot,
            environment: environment.with(\.viewAppearance, appearance)
        )
    }

    /// The environment the page is laid out in. While another tab is shown, a
    /// change of its size stays its own: nothing around it has to move.
    /// 頁面排版所用的環境。顯示其他分頁時，它的尺寸改變只關它自己的事：周圍沒有東西需要移動。
    func environment(in environment: EnvironmentValues) -> EnvironmentValues {
        let onResize = environment.onResize
        return environment
            .with(\.viewAppearance, appearance)
            .with(\.onResize) { [weak self] size in
                guard let self else { return }
                if self.appearance.isShown {
                    onResize(size)
                } else {
                    // Commits the layout just computed, which also clears the cached
                    // ones, so the page's next view is not skipped.
                    // commit 剛算出的排版，同時清掉快取的排版，頁面的下一個 view 才不會被略過。
                    _ = self.node.commit()
                }
            }
    }
}

final class TabPageChildren: ViewGraphNodeChildren {
    /// Every tab opened so far that still exists. 到目前為止開啟過且仍存在的分頁。
    fileprivate(set) var pages: [TabPage.Key: KeptTabPage] = [:]
    fileprivate var tabCount: Int
    /// The page of the latest layout. 最近一次排版的頁面。
    fileprivate var current: KeptTabPage
    /// The page whose widget is in the container. 其 widget 位於容器中的頁面。
    fileprivate var committed: KeptTabPage?

    init<Backend: BaseAppBackend>(
        view: TabPage,
        backend: Backend,
        snapshot: ViewGraphSnapshotter.NodeSnapshot?,
        environment: EnvironmentValues
    ) {
        tabCount = view.tabs.count
        current = KeptTabPage(
            content: view.content,
            backend: backend,
            snapshot: snapshot,
            environment: environment
        )
        pages[view.selectedKey] = current
    }

    fileprivate func page<Backend: BaseAppBackend>(
        for view: TabPage,
        backend: Backend,
        environment: EnvironmentValues
    ) -> KeptTabPage {
        // An index names another tab once tabs come or go, so only the page on
        // screen keeps its node then, as it did before. Give the tabs values to
        // keep them all.
        // 分頁增減之後，同一個索引指的是另一個分頁，所以那時只有畫面上的頁面保留節點，與以前相同。要全部保留，請為分頁指定值。
        if view.tabs.count != tabCount {
            tabCount = view.tabs.count
            pages = pages.filter { key, page in
                if case .index = key { page === current } else { true }
            }
        }
        let key = view.selectedKey
        if let page = pages[key] { return page }
        let page = KeptTabPage(
            content: view.content,
            backend: backend,
            snapshot: nil,
            environment: environment
        )
        pages[key] = page
        return page
    }

    fileprivate func forgetTabs(notIn tabs: [Tab]) {
        let keys = Set(TabPage.keys(of: tabs))
        pages = pages.filter { keys.contains($0.key) || $0.value === current }
    }

    var widgets: [AnyWidget] { [current.node.widget] }
    var erasedNodes: [ErasedViewGraphNode] { [ErasedViewGraphNode(wrapping: current.node)] }
}

/// A tab view on the backend's native control. 使用 backend 原生控制項的 tab view。
struct NativeTabView: TypeSafeView {
    var tabs: [Tab]
    var selected: Int
    var select: @MainActor (Int) -> Void

    var body = EmptyView()

    init(tabs: [Tab], selected: Int, select: @escaping @MainActor (Int) -> Void) {
        self.tabs = tabs
        self.selected = selected
        self.select = select
    }

    private var page: TabPage {
        TabPage(tabs: tabs, selected: selected)
    }

    func children<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> NativeTabViewChildren {
        NativeTabViewChildren(
            page: page,
            backend: backend,
            snapshot: snapshots?.first,
            environment: environment
        )
    }

    func asWidget<Backend: BaseAppBackend>(
        _ children: NativeTabViewChildren,
        backend: Backend
    ) -> Backend.Widget {
        @MainActor
        func create<B: BackendFeatures.TabViews>(_ backend: B) -> Any {
            backend.createTabView(content: children.container.widget as! B.Widget)
        }
        let widget = create(tabBackend(backend)) as! Backend.Widget
        TabViewInspection.register(children, widget: AnyWidget(widget), backend: tabBackend(backend))
        return widget
    }

    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: NativeTabViewChildren,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        let chrome = updateBar(
            widget,
            children: children,
            environment: environment,
            backend: tabBackend(backend)
        )
        let horizontal = Double(chrome.leading + chrome.trailing)

        // A bar along the bottom stays where it is and the keyboard covers it, as
        // on iOS: the whole tab view reaches down behind the keyboard, and the
        // content stops at the keyboard's edge or the bar's, whichever is higher.
        // 位於底部的分頁列留在原處，由鍵盤蓋住，與 iOS 相同：整個 tab view 延伸到鍵盤後方，內容則止於鍵盤或分頁列的邊緣，取較高者。
        let keyboard = chrome.bottom > 0 ? environment.keyboardRegion?.overlap ?? 0 : 0
        let bottom = max(chrome.bottom - keyboard, 0)
        var pageEnvironment = environment
        if keyboard > 0 {
            pageEnvironment.keyboardRegion?.overlap = keyboard - chrome.bottom
            if keyboard <= chrome.bottom {
                pageEnvironment.keyboardRegion = nil
            }
        }
        children.behindKeyboard = keyboard
        let vertical = Double(chrome.top + bottom)
        let pageResult = children.page.computeLayout(
            with: page,
            proposedSize: ProposedViewSize(
                proposedSize.width.map { max($0 - horizontal, 0) },
                proposedSize.height.map { max($0 - vertical, 0) }
            ),
            environment: pageEnvironment
        )
        // The offered space, or more when the bar or the content cannot fit it;
        // with none offered, what the two need.
        // 所得到的空間；分頁列或內容放不下時則更大。沒有給定時，為兩者所需。
        //
        // A phone's window cannot grow for wide content, so asking for more would only
        // make the bar wider than the screen and put tabs outside it. There the
        // tab view keeps to the offered space, as in SwiftUI, and the content overflows.
        // 手機的視窗無法為了過寬的內容而變大，要求更多空間只會使分頁列比螢幕寬、分頁落在螢幕外。因此在那裡 tab view 與
        // SwiftUI 相同，只使用所得到的空間，由內容溢出。
        var size = ViewSize(
            max(
                proposedSize.width ?? Double(chrome.idealWidth),
                pageResult.size.width + horizontal,
                Double(chrome.minimumWidth)
            ),
            max(proposedSize.height ?? 0, pageResult.size.height + vertical)
        )
        if environment.windowSizeIsFixed {
            size = ViewSize(proposedSize.width ?? size.width, proposedSize.height ?? size.height)
        }
        children.chrome = chrome
        return ViewLayoutResult(size: size, childResults: [pageResult])
    }

    func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: NativeTabViewChildren,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        let chrome = children.chrome
        let pageSize = children.page.commit().size.vector
        let size = layout.size.vector
        let keyboard = children.behindKeyboard
        let contentSize = SIMD2(
            max(size.x - chrome.leading - chrome.trailing, 0),
            max(size.y - chrome.top - max(chrome.bottom - keyboard, 0), 0)
        )
        backend.setSize(of: widget, to: size &+ SIMD2(0, keyboard))
        let container: Backend.Widget = children.container.into()
        backend.setSize(of: container, to: contentSize)
        backend.setPosition(ofChildAt: 0, in: container, to: (contentSize &- pageSize) / 2)

        @MainActor
        func setSelected<B: BackendFeatures.TabViews>(_ backend: B) {
            backend.setSelectedTab(ofTabView: widget as! B.Widget, to: selected)
        }
        if !tabs.isEmpty {
            setSelected(tabBackend(backend))
        }
    }

    private func tabBackend<Backend: BaseAppBackend>(
        _ backend: Backend
    ) -> any BackendFeatures.TabViews {
        // `TabView.body` only makes this view on a backend that conforms.
        // `TabView.body` 只在符合該協定的 backend 上建立這個 view。
        backend as! any BackendFeatures.TabViews
    }

    private func updateBar<B: BackendFeatures.TabViews>(
        _ widget: Any,
        children: NativeTabViewChildren,
        environment: EnvironmentValues,
        backend: B
    ) -> TabViewChrome {
        let widget = widget as! B.Widget
        children.requestLayout = environment.requestWindowUpdate
        backend.updateTabView(
            widget,
            items: tabs.map { tab in
                TabViewItem(
                    title: tab.title,
                    symbol: tab.symbol,
                    badge: tab.badge?.string,
                    isEnabled: tab.isEnabled && environment.isEnabled
                )
            },
            environment: environment,
            onSelect: select,
            onChromeChange: { [weak children] in
                // After the pass that is running now, if one is.
                // 若目前有一輪正在執行，則在它之後。
                backend.runInMainThread {
                    children?.requestLayout()
                }
            }
        )
        return backend.tabViewChrome(of: widget)
    }
}

final class NativeTabViewChildren: ViewGraphNodeChildren {
    let page: AnyViewGraphNode<TabPage>
    /// Holds the page; the backend keeps it in its control's content area.
    /// 容納頁面；由 backend 放在其控制項的內容區域。
    let container: AnyWidget
    /// The native tab view, for ``TabViewInspection``. 原生 tab view,供 ``TabViewInspection`` 使用。
    var tabViewWidget: AnyWidget?
    var chrome = TabViewChrome(
        top: 0, leading: 0, bottom: 0, trailing: 0, minimumWidth: 0, idealWidth: 0
    )
    var requestLayout: @MainActor () -> Void = {}
    /// How far the tab view reaches down behind the keyboard.
    /// tab view 延伸到鍵盤後方的距離。
    var behindKeyboard = 0

    init<Backend: BaseAppBackend>(
        page: TabPage,
        backend: Backend,
        snapshot: ViewGraphSnapshotter.NodeSnapshot?,
        environment: EnvironmentValues
    ) {
        self.page = AnyViewGraphNode(
            for: page,
            backend: backend,
            snapshot: snapshot,
            environment: environment
        )
        let container = backend.createContainer()
        backend.insert(self.page.widget.into(), into: container, at: 0)
        self.container = AnyWidget(container)
    }

    var widgets: [AnyWidget] { [container] }
    var erasedNodes: [ErasedViewGraphNode] { [ErasedViewGraphNode(wrapping: page)] }
}

/// The native tab bars on screen, for tests.
///
/// A test app cannot otherwise tell a native bar from a drawn one, or see that a
/// badge reached it. P145 reads this.
///
/// 畫面上的原生分頁列，供測試使用。測試 app 沒有其他方式分辨原生與自繪的分頁列，也看不出徽章是否抵達。P145 讀取它。
@_spi(Backends)
@MainActor
public enum TabViewInspection {
    private struct Entry {
        weak var owner: NativeTabViewChildren?
        var state: @MainActor () -> NativeTabBarState
    }

    private static var entries: [Entry] = []

    static func register<Backend: BackendFeatures.TabViews>(
        _ owner: NativeTabViewChildren,
        widget: AnyWidget,
        backend: Backend
    ) {
        entries.removeAll { $0.owner == nil }
        // The widget through its owner only, so an entry keeps no tab view alive.
        // 只經由 owner 持有 widget,使紀錄不會讓任何 tab view 繼續存活。
        owner.tabViewWidget = widget
        entries.append(
            Entry(owner: owner) { [weak owner] in
                guard let widget = owner?.tabViewWidget?.widget as? Backend.Widget else {
                    return NativeTabBarState(control: "", items: [], hasIcon: [], selectedIndex: nil)
                }
                return backend.nativeTabBarState(of: widget)
            }
        )
    }

    /// Every native tab bar alive, in the order they were made.
    /// 所有存活中的原生分頁列，依建立順序。
    public static var nativeTabBars: [NativeTabBarState] {
        entries.filter { $0.owner != nil }.map { $0.state() }
    }
}

/// A tab view made of buttons, for a backend without ``BackendFeatures/TabViews``
/// (CursesBackend, LVGLBackend, QtBackend).
/// 以按鈕組成的 tab view,供沒有 ``BackendFeatures/TabViews`` 的 backend 使用。
struct ComposedTabView: View {
    var tabs: [Tab]
    var selected: Int
    var select: @MainActor (Int) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(Array(tabs.enumerated()), id: \.offset) { entry in
                    // The badge sits just after its button rather than over the
                    // button's corner, so it takes its own space in the strip's
                    // layout and nothing draws outside the button's frame.
                    // 徽章緊接在其按鈕之後而非蓋在按鈕角落，使它在分頁列的版面中佔有自己的空間，也沒有任何東西畫到
                    // 按鈕 frame 之外。
                    HStack(spacing: 2) {
                        Button(label(for: entry.offset, title: entry.element.title)) {
                            select(entry.offset)
                        }
                        .disabled(!entry.element.isEnabled)
                        if let badge = entry.element.badge {
                            BadgePill(label: badge, background: .red)
                        }
                    }
                }
                Spacer()
            }
            .padding(6)

            Divider()

            TabPage(tabs: tabs, selected: selected)
        }
    }

    /// The selected tab is marked in its text.
    ///
    /// Not with a colour or a border: a backend's button styling is its own,
    /// and a highlight that reads clearly on one platform can be invisible on
    /// another. Brackets are legible everywhere, including in a screenshot
    /// taken by a test -- which is what has to read it here.
    ///
    /// 被選取的分頁以文字標示。
    ///
    /// 不使用顏色或框線：各 backend 的按鈕樣式自成一格，在某個平台上清晰的強調效果，在另一個平台
    /// 上可能完全看不見。括號在任何地方都可讀，包括測試所擷取的截圖——而在此處，真正需要讀懂它的
    /// 正是截圖。
    private func label(for index: Int, title: String) -> String {
        index == selected ? "[ \(title) ]" : title
    }
}
