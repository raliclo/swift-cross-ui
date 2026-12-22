@_spi(Backends) import SwiftCrossUI
import UWP
import WinUI
import WindowsFoundation

/// Tab views as a `NavigationView` with its items along the top, which is what
/// Windows uses for an app's top-level pages. WinUI's own `TabView` is for
/// documents: its tabs close, tear off and are added by the user.
///
/// 以項目排在上方的 `NavigationView` 實作 tab view,那是 Windows 用於 app 頂層頁面的控制項。WinUI 自己的 `TabView` 是給文件使用的：
/// 其分頁可由使用者關閉、拖出與新增。
extension WinUIBackend: BackendFeatures.TabViews {
    public func createTabView(content: Widget) -> Widget {
        let tabView = WinUITabView(content: content)
        WinUIParentLinks.record(child: content, in: tabView)
        return tabView
    }

    public func updateTabView(
        _ tabView: Widget,
        items: [TabViewItem],
        environment: EnvironmentValues,
        onSelect: @escaping @MainActor (Int) -> Void,
        onChromeChange: @escaping @MainActor () -> Void
    ) {
        let tabView = tabView as! WinUITabView
        tabView.onSelect = onSelect
        let theme: WinUI.ElementTheme = environment.colorScheme == .dark ? .dark : .light
        if tabView.navigation.requestedTheme != theme {
            tabView.navigation.requestedTheme = theme
        }
        tabView.setItems(items)
        applyTint(
            environment.tint?.resolve(in: environment),
            to: tabView.navigation,
            keys: ["NavigationViewSelectionIndicatorForeground"]
        )
    }

    public func setSelectedTab(ofTabView tabView: Widget, to index: Int) {
        (tabView as! WinUITabView).select(index)
    }

    public func tabViewChrome(of tabView: Widget) -> TabViewChrome {
        TabViewChrome(
            top: WinUITabView.barHeight,
            leading: 0,
            bottom: 0,
            trailing: 0,
            // Items that do not fit go into the bar's "More" menu.
            // 放不下的項目會進入分頁列的「More」選單。
            minimumWidth: 0,
            idealWidth: (tabView as! WinUITabView).idealWidth
        )
    }

    public func nativeTabBarState(of tabView: Widget) -> NativeTabBarState {
        (tabView as! WinUITabView).state
    }
}

/// A `NavigationView` that is only its top bar, above the content.
///
/// The content is not the `NavigationView`'s `content`: that would put it in a
/// frame with its own margins and corner, at a place the framework would have to
/// guess, and give every control in it the `NavigationView`'s theme.
///
/// 只有上方分頁列的 `NavigationView`,下方為內容。內容不是 `NavigationView` 的 `content`:那會把內容放進一個有自己的邊界與圓角的框裡，位置要由
/// 框架去猜，而且會讓其中每個控制項都套用 `NavigationView` 的主題。
final class WinUITabView: WinUI.Canvas {
    /// `NavigationViewTopPaneHeight`. / 即 `NavigationViewTopPaneHeight`。
    static let barHeight = 48

    let navigation = NavigationView()
    private(set) var tabs: [WinUITabItem] = []
    private var items: [TabViewItem] = []
    private var selectedIndex: Int?
    var onSelect: (@MainActor (Int) -> Void)?

    init(content: WinUI.FrameworkElement) {
        super.init()
        navigation.paneDisplayMode = .top
        navigation.isSettingsVisible = false
        navigation.isBackButtonVisible = .collapsed
        navigation.isPaneToggleButtonVisible = false
        navigation.isTitleBarAutoPaddingEnabled = false
        navigation.alwaysShowHeader = false
        navigation.height = Double(Self.barHeight)
        children.append(navigation)
        children.append(content)
        try? Canvas.setTop(content, Double(Self.barHeight))
        sizeChanged.addHandler { [weak self] _, args in
            guard let self, let args else { return }
            self.navigation.width = Double(args.newSize.width)
        }

        // The items do not select themselves (`selectsOnInvoked`): the framework
        // selects one when the selection it is given changes.
        // 項目不會自行被選取(`selectsOnInvoked`):由框架在其 selection 改變時選取。
        navigation.itemInvoked.addHandler { [weak self] _, args in
            guard let self, let name = args?.invokedItemContainer?.name,
                let index = self.tabs.firstIndex(where: { $0.item.name == name })
            else { return }
            let onSelect = self.onSelect
            MainActor.assumeIsolated { onSelect?(index) }
        }
    }

    func setItems(_ newItems: [TabViewItem]) {
        guard newItems != items else { return }
        items = newItems
        while tabs.count > newItems.count {
            navigation.menuItems.removeAtEnd()
            tabs.removeLast()
        }
        while tabs.count < newItems.count {
            let tab = WinUITabItem(name: "scui-tab-\(tabs.count)")
            navigation.menuItems.append(tab.item)
            tabs.append(tab)
        }
        for (tab, item) in zip(tabs, newItems) {
            tab.update(item)
        }
        if let selectedIndex, !newItems.indices.contains(selectedIndex) {
            self.selectedIndex = nil
        }
    }

    func select(_ index: Int) {
        guard index != selectedIndex, tabs.indices.contains(index) else { return }
        selectedIndex = index
        // NavigationView takes back a selection set in code on an item with
        // `selectsOnInvoked` off, so it is on for the assignment.
        // 項目的 `selectsOnInvoked` 為 off 時,NavigationView 會撤回以程式設定的選取，因此在指派期間設為 on。
        let item = tabs[index].item
        item.selectsOnInvoked = true
        navigation.selectedItem = item
        item.selectsOnInvoked = false
    }

    var idealWidth: Int {
        // 12 DIPs of padding on each side of an item's content and 4 between
        // items, plus the bar's own edges. 每個項目內容兩側各 12 DIP 的內距、項目之間 4,另加分頁列自己的邊緣。
        tabs.reduce(16) { $0 + $1.contentWidth + 28 }
    }

    var state: NativeTabBarState {
        NativeTabBarState(
            control: "NavigationView",
            items: tabs.map { tab in
                TabViewItem(
                    title: tab.title.text,
                    badge: tab.badge.visibility == .visible ? tab.badgeText.text : nil,
                    isEnabled: tab.item.isEnabled
                )
            },
            hasIcon: tabs.map { $0.icon.visibility == .visible && !$0.icon.text.isEmpty },
            selectedIndex: tabs.firstIndex { $0.item.isSelected }
        )
    }
}

/// One `NavigationViewItem` holding an icon, a title and a badge.
///
/// `NavigationViewItem.infoBadge` shows numbers only, so a badge that says "New"
/// needs its own capsule; one kind for both keeps them alike.
///
/// 一個容納圖示、標題與徽章的 `NavigationViewItem`。`NavigationViewItem.infoBadge` 只能顯示數字，所以寫著「New」的徽章需要自己的膠囊；兩者用同一種，
/// 外觀才一致。
final class WinUITabItem {
    let item = NavigationViewItem()
    let icon = TextBlock()
    let title = TextBlock()
    let badge = Border()
    let badgeText = TextBlock()
    private let row = StackPanel()

    init(name: String) {
        item.name = name
        item.selectsOnInvoked = false
        icon.fontFamily = FontFamily(WinUIBackend.iconFontFamilies)
        icon.fontSize = 16
        icon.verticalAlignment = .center
        title.verticalAlignment = .center
        badgeText.fontSize = 11
        badgeText.foreground = SolidColorBrush(UWP.Color(a: 255, r: 255, g: 255, b: 255))
        badge.background = SolidColorBrush(UWP.Color(a: 255, r: 196, g: 43, b: 28))
        badge.cornerRadius = CornerRadius(topLeft: 8, topRight: 8, bottomRight: 8, bottomLeft: 8)
        badge.padding = Thickness(left: 5, top: 0, right: 5, bottom: 1)
        badge.verticalAlignment = .center
        badge.child = badgeText
        row.orientation = .horizontal
        row.spacing = 8
        row.children.append(icon)
        row.children.append(title)
        row.children.append(badge)
        item.content = row
    }

    func update(_ tab: TabViewItem) {
        title.text = tab.title
        let glyph = tab.symbol.flatMap { $0.segoeScalar == 0 ? nil : $0.segoeGlyph }
        icon.text = glyph ?? ""
        icon.visibility = glyph == nil ? .collapsed : .visible
        badgeText.text = tab.badge ?? ""
        badge.visibility = tab.badge == nil ? .collapsed : .visible
        item.isEnabled = tab.isEnabled
        try? AutomationProperties.setName(
            item, tab.badge.map { "\(tab.title), \($0)" } ?? tab.title
        )
    }

    var contentWidth: Int {
        try? row.measure(WindowsFoundation.Size(width: .infinity, height: .infinity))
        return Int(row.desiredSize.width.rounded(.up))
    }
}
