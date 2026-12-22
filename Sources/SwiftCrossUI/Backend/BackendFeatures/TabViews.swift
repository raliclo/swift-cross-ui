/// One tab as a backend draws it in its native tab bar.
/// backend 在其原生分頁列中所畫的一個分頁。
public struct TabViewItem: Equatable, Sendable {
    /// The tab's title. 分頁標題。
    public var title: String
    /// The tab's icon, if it has one. 分頁的圖示(若有)。
    public var symbol: SystemSymbol?
    /// What the tab's badge says; `nil` for no badge. 徽章的文字;`nil` 表示沒有徽章。
    public var badge: String?
    /// Whether the user can choose the tab. 使用者能否選取此分頁。
    public var isEnabled: Bool

    public init(
        title: String,
        symbol: SystemSymbol? = nil,
        badge: String? = nil,
        isEnabled: Bool = true
    ) {
        self.title = title
        self.symbol = symbol
        self.badge = badge
        self.isEnabled = isEnabled
    }
}

/// The room a native tab view keeps for itself around its content.
/// 原生 tab view 在其內容周圍為自己保留的空間。
public struct TabViewChrome: Equatable, Sendable {
    /// The space between the tab view's edges and its content, in points. The
    /// tab bar is in the top or the bottom inset, depending on the platform.
    /// tab view 的邊緣與其內容之間的空間(點)。分頁列位於上或下內縮之中，依平台而定。
    public var top: Int
    public var leading: Int
    public var bottom: Int
    public var trailing: Int
    /// The narrowest the tab view can be, or 0 when the platform's bar squeezes
    /// its tabs, or moves some into a menu, at any width.
    /// tab view 的最小寬度；平台的分頁列在任何寬度下都能擠進分頁、或把部分移入選單時為 0。
    public var minimumWidth: Int
    /// The width at which every tab shows in full, used when none is offered.
    /// 每個分頁都完整顯示的寬度，用於沒有給定寬度時。
    public var idealWidth: Int

    public init(
        top: Int, leading: Int, bottom: Int, trailing: Int, minimumWidth: Int, idealWidth: Int
    ) {
        self.top = top
        self.leading = leading
        self.bottom = bottom
        self.trailing = trailing
        self.minimumWidth = minimumWidth
        self.idealWidth = idealWidth
    }
}

/// What a native tab bar holds, read back from the platform's own control.
///
/// For tests: it answers "did the badge reach the native bar", which neither the
/// view's own state nor a layout can. See ``TabViewInspection``.
///
/// 原生分頁列的內容，由平台自己的控制項讀回。供測試使用：它能回答「徽章有沒有抵達原生分頁列」，而 view 自己的狀態與版面
/// 都做不到。見 ``TabViewInspection``。
public struct NativeTabBarState: Equatable, Sendable {
    /// The platform class that draws the bar, such as `UITabBar`.
    /// 畫出分頁列的平台類別，例如 `UITabBar`。
    public var control: String
    /// The tabs as the control holds them. `symbol` is not read back; see ``hasIcon``.
    /// 控制項所持有的分頁。`symbol` 不會讀回；見 ``hasIcon``。
    public var items: [TabViewItem]
    /// For each tab, whether the control holds an icon for it.
    /// 每個分頁在控制項中是否有圖示。
    public var hasIcon: [Bool]
    /// The index the control shows as selected, or `nil` for none.
    /// 控制項顯示為選取的索引；沒有時為 `nil`。
    public var selectedIndex: Int?

    public init(control: String, items: [TabViewItem], hasIcon: [Bool], selectedIndex: Int?) {
        self.control = control
        self.items = items
        self.hasIcon = hasIcon
        self.selectedIndex = selectedIndex
    }
}

extension BackendFeatures {
    /// Backend methods for ``TabView``, drawn with the platform's own tab control.
    ///
    /// | Backend | Control |
    /// | --- | --- |
    /// | AppKitBackend | `NSTabView` with an `NSSegmentedControl` above it, as `NSTabViewController` arranges them |
    /// | UIKitBackend | `UITabBarController` |
    /// | GtkBackend | `GtkNotebook` |
    /// | WinUIBackend | `NavigationView` with its items along the top |
    /// | AndroidBackend | `BottomNavigationView` |
    ///
    /// The framework owns the content: it gives the backend one container, which
    /// the backend keeps in its control's content area, and puts the selected
    /// tab's view inside that container. The backend draws the bar, says how much
    /// room it takes (``tabViewChrome(of:)``) and reports the user's choices.
    ///
    /// GtkBackend, WinUIBackend, AppKitBackend, UIKitBackend and AndroidBackend
    /// implement this protocol (`CLAUDE.md`: no feature is left unsupported on a
    /// shipped backend). On a backend outside that set that does not conform,
    /// ``TabView`` draws its tabs as a row of buttons.
    ///
    /// ``TabView`` 的 backend 方法，以平台自己的分頁控制項繪製(見上表)。內容屬於框架：框架給 backend 一個容器，由 backend 放在
    /// 其控制項的內容區域，框架再把被選取分頁的 view 放進該容器。backend 繪製分頁列、回報它佔用多少空間
    /// (``tabViewChrome(of:)``),並回報使用者的選擇。五個已發布的 backend 都實作本協定；其他未實作的 backend 上,
    /// ``TabView`` 把分頁畫成一列按鈕。
    @MainActor
    public protocol TabViews: Core {
        /// Creates a tab view without tabs, showing `content` in its content area.
        /// 建立一個沒有分頁的 tab view,在其內容區域顯示 `content`。
        func createTabView(content: Widget) -> Widget

        /// Sets the tabs and the handlers.
        ///
        /// Called during layout, before ``tabViewChrome(of:)``, so it may run
        /// several times per update; a backend changes only what differs.
        ///
        /// - Parameters:
        ///   - tabView: The tab view.
        ///   - items: The tabs, in order.
        ///   - environment: Its `tint` colours the selected tab, its `isEnabled`
        ///     is already in `items`, and its `tabBarMinimizeBehavior` applies
        ///     where the platform's bar can minimise.
        ///   - onSelect: Called with an index when the user chooses a tab. Not
        ///     called for ``setSelectedTab(ofTabView:to:)``.
        ///   - onChromeChange: Called when ``tabViewChrome(of:)`` has changed by
        ///     itself, for example when the bar first joins a window.
        ///
        /// 設定分頁與 handler。在排版期間、``tabViewChrome(of:)`` 之前呼叫，所以每次更新可能執行數次;backend 只改變不同之處。
        /// `onSelect` 在使用者選取分頁時以索引呼叫,``setSelectedTab(ofTabView:to:)`` 不會觸發它。`onChromeChange` 在
        /// ``tabViewChrome(of:)`` 自行改變時呼叫，例如分頁列第一次加入視窗時。
        func updateTabView(
            _ tabView: Widget,
            items: [TabViewItem],
            environment: EnvironmentValues,
            onSelect: @escaping @MainActor (Int) -> Void,
            onChromeChange: @escaping @MainActor () -> Void
        )

        /// Shows a tab as selected. 將某個分頁顯示為選取。
        func setSelectedTab(ofTabView tabView: Widget, to index: Int)

        /// The room the control takes around the content, with its present tabs.
        /// 控制項以目前的分頁在內容周圍所佔的空間。
        func tabViewChrome(of tabView: Widget) -> TabViewChrome

        /// Reads the bar's state back from the native control. For tests.
        /// 由原生控制項讀回分頁列的狀態。供測試使用。
        func nativeTabBarState(of tabView: Widget) -> NativeTabBarState
    }
}
