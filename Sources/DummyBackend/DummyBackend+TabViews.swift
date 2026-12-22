@_spi(Backends) import SwiftCrossUI

/// A tab view for layout tests: a bar 30 points high above the content, 40 points
/// wide per tab, which a test can press through ``DummyBackend/TabView/onSelect``.
/// 供排版測試使用的 tab view:內容上方有高 30 點、每個分頁寬 40 點的分頁列，測試可經由 ``DummyBackend/TabView/onSelect`` 按下它。
extension DummyBackend: BackendFeatures.TabViews {
    public final class TabView: Widget {
        public var content: Widget
        public var items: [TabViewItem] = []
        public var selectedIndex: Int?
        public var onSelect: (@MainActor (Int) -> Void)?

        init(content: Widget) {
            self.content = content
        }

        override public func getChildren() -> [Widget] {
            [content]
        }
    }

    public func createTabView(content: Widget) -> Widget {
        TabView(content: content)
    }

    public func updateTabView(
        _ tabView: Widget,
        items: [TabViewItem],
        environment: EnvironmentValues,
        onSelect: @escaping @MainActor (Int) -> Void,
        onChromeChange: @escaping @MainActor () -> Void
    ) {
        let tabView = tabView as! TabView
        tabView.items = items
        tabView.onSelect = onSelect
    }

    public func setSelectedTab(ofTabView tabView: Widget, to index: Int) {
        (tabView as! TabView).selectedIndex = index
    }

    public func tabViewChrome(of tabView: Widget) -> TabViewChrome {
        let width = 40 * (tabView as! TabView).items.count
        return TabViewChrome(
            top: 30, leading: 0, bottom: 0, trailing: 0, minimumWidth: width, idealWidth: width
        )
    }

    public func nativeTabBarState(of tabView: Widget) -> NativeTabBarState {
        let tabView = tabView as! TabView
        return NativeTabBarState(
            control: "DummyBackend.TabView",
            items: tabView.items,
            hasIcon: tabView.items.map { $0.symbol != nil },
            selectedIndex: tabView.selectedIndex
        )
    }
}
