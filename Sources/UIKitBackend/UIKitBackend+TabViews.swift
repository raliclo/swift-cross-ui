@_spi(Backends) import SwiftCrossUI
import UIKit

/// Tab views as `UITabBarController`, which brings the system's bar: along the
/// bottom on an iPhone (Liquid Glass from iOS 26, with its minimise behaviour),
/// at the top of an iPad from iOS 18, with a "More" list when there are too many
/// tabs for the width.
///
/// 以 `UITabBarController` 實作 tab view,隨之而來的是系統的分頁列:iPhone 上位於底部(iOS 26 起為 Liquid Glass,並具備縮小行為),
/// iOS 18 起在 iPad 上位於上方，寬度放不下所有分頁時會有「更多」清單。
extension UIKitBackend: BackendFeatures.TabViews {
    public func createTabView(content: Widget) -> Widget {
        TabWidget(content: content)
    }

    public func updateTabView(
        _ tabView: Widget,
        items: [TabViewItem],
        environment: EnvironmentValues,
        onSelect: @escaping @MainActor (Int) -> Void,
        onChromeChange: @escaping @MainActor () -> Void
    ) {
        let tabView = tabView as! TabWidget
        tabView.onSelect = onSelect
        tabView.onChromeChange = onChromeChange
        tabView.child.tabBar.tintColor = environment.tint?.resolve(in: environment).uiColor
        tabView.setItems(items)
        #if os(iOS)
            if #available(iOS 26, *) {
                let behavior: UITabBarController.MinimizeBehavior =
                    switch environment.tabBarMinimizeBehavior.kind {
                        case .automatic: .automatic
                        case .onScrollDown: .onScrollDown
                        case .onScrollUp: .onScrollUp
                        case .never: .never
                    }
                if tabView.child.tabBarMinimizeBehavior != behavior {
                    tabView.child.tabBarMinimizeBehavior = behavior
                }
            }
        #endif
    }

    public func setSelectedTab(ofTabView tabView: Widget, to index: Int) {
        (tabView as! TabWidget).select(index)
    }

    public func tabViewChrome(of tabView: Widget) -> TabViewChrome {
        (tabView as! TabWidget).chrome
    }

    public func nativeTabBarState(of tabView: Widget) -> NativeTabBarState {
        (tabView as! TabWidget).state
    }
}

/// A `UITabBarController` whose selected page holds the content.
/// 由被選取頁面容納內容的 `UITabBarController`。
final class TabWidget: WrapperControllerWidget<UITabBarController>, UITabBarControllerDelegate {
    /// One page; it only tells when it is about to show. 一個頁面；只回報自己即將顯示。
    final class Page: UIViewController {
        var willShow: (() -> Void)?
        var didChangeInsets: (() -> Void)?

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            willShow?()
        }

        override func viewSafeAreaInsetsDidChange() {
            super.viewSafeAreaInsetsDidChange()
            didChangeInsets?()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            didChangeInsets?()
        }
    }

    /// Holds the content and moves from page to page with it, so that the view
    /// controllers inside the content always have the same parent.
    /// 容納內容並隨之在頁面間移動，使內容裡的 view controller 永遠有同一個 parent。
    private let holder = BaseControllerWidget()
    private let content: any WidgetProtocol
    private var pages: [Page] = []
    private var items: [TabViewItem] = []
    private var selectedIndex: Int?
    private var reportedChrome: TabViewChrome?
    var onSelect: (@MainActor (Int) -> Void)?
    var onChromeChange: (@MainActor () -> Void)?

    init(content: any WidgetProtocol) {
        self.content = content
        super.init(child: UITabBarController())
        child.delegate = self
        holder.view.backgroundColor = nil
        holder.add(childWidget: content)
    }

    func setItems(_ newItems: [TabViewItem]) {
        guard newItems != items else { return }
        items = newItems
        if pages.count != newItems.count {
            while pages.count > newItems.count {
                pages.removeLast()
            }
            while pages.count < newItems.count {
                let index = pages.count
                let page = Page()
                page.willShow = { [weak self] in self?.pageWillShow(index) }
                page.didChangeInsets = { [weak self] in self?.pageInsetsChanged(index) }
                pages.append(page)
            }
            if let selectedIndex, selectedIndex >= pages.count {
                detachHolder()
                self.selectedIndex = nil
            }
            child.setViewControllers(pages, animated: false)
        }
        for (page, item) in zip(pages, newItems) {
            let barItem = page.tabBarItem!
            barItem.title = item.title
            barItem.image = item.symbol.flatMap { symbol in
                symbol.sfSymbol.isEmpty ? nil : UIImage(systemName: symbol.sfSymbol)
            }
            barItem.badgeValue = item.badge
            barItem.isEnabled = item.isEnabled
        }
    }

    func select(_ index: Int) {
        guard pages.indices.contains(index), index != selectedIndex else { return }
        selectedIndex = index
        child.selectedIndex = index
        detachHolder()
        let page = pages[index]
        page.addChild(holder)
        page.view.addSubview(holder.view)
        holder.view.translatesAutoresizingMaskIntoConstraints = false
        let guide = page.view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            holder.view.topAnchor.constraint(equalTo: guide.topAnchor),
            holder.view.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            holder.view.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
            holder.view.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
        ])
        holder.didMove(toParent: page)
        pageInsetsChanged(index)
    }

    private func detachHolder() {
        guard holder.parent != nil else { return }
        holder.willMove(toParent: nil)
        holder.view.removeFromSuperview()
        holder.removeFromParent()
    }

    /// The space the bar takes, which UIKit reports as the page's safe area.
    /// Before the page is in a window, the bar's own height.
    /// 分頁列佔用的空間,UIKit 以頁面的 safe area 回報。頁面加入視窗之前則為分頁列自己的高度。
    var chrome: TabViewChrome {
        let ideal = Int(child.tabBar.sizeThatFits(.zero).width.rounded(.up))
        guard let page = selectedIndex.map({ pages[$0] }), page.viewIfLoaded?.window != nil else {
            let height = child.tabBar.sizeThatFits(.zero).height
            return TabViewChrome(
                top: 0,
                leading: 0,
                bottom: Int(height.rounded(.up)),
                trailing: 0,
                minimumWidth: 0,
                idealWidth: ideal
            )
        }
        let insets = page.view.safeAreaInsets
        return TabViewChrome(
            top: Int(insets.top.rounded(.up)),
            leading: Int(insets.left.rounded(.up)),
            bottom: Int(insets.bottom.rounded(.up)),
            trailing: Int(insets.right.rounded(.up)),
            minimumWidth: 0,
            idealWidth: ideal
        )
    }

    private func pageInsetsChanged(_ index: Int) {
        guard index == selectedIndex, pages[index].viewIfLoaded?.window != nil else { return }
        extendScrollViewUnderBar(of: pages[index])
        let chrome = chrome
        guard chrome != reportedChrome else { return }
        reportedChrome = chrome
        onChromeChange?()
    }

    /// Lets a scroll view that ends at the bar run on under it, as SwiftUI's do,
    /// so that the glass shows the content and the bar can minimise as it scrolls.
    /// Its content is inset by the bar's height through the safe area.
    ///
    /// 讓終止於分頁列的 scroll view 延伸到其下方，與 SwiftUI 相同，使玻璃能透出內容，分頁列也能隨捲動而縮小。其內容經由 safe area 內縮
    /// 分頁列的高度。
    private func extendScrollViewUnderBar(of page: Page) {
        let bar = page.view.safeAreaInsets.bottom
        let scroll = bar > 0 ? scrollWidgetAtBottom(in: content, of: page.view, bar: bar) : nil
        scroll?.bottomUnderlap = bar
        guard scroll !== underlapping else { return }
        underlapping?.bottomUnderlap = 0
        underlapping = scroll
        page.setContentScrollView(scroll?.scrollView, for: .bottom)
    }

    private weak var underlapping: ScrollWidget?

    private func scrollWidgetAtBottom(
        in widget: any WidgetProtocol, of view: UIView, bar: CGFloat
    ) -> ScrollWidget? {
        for candidate in widget.childWidgets {
            if let scroll = candidate as? ScrollWidget {
                let frame = scroll.view.convert(scroll.view.bounds, to: view)
                let end = frame.maxY - scroll.bottomUnderlap
                if scroll.scrollView.showsVerticalScrollIndicator,
                    abs(end - (view.bounds.maxY - bar)) < 1.5
                {
                    return scroll
                }
            }
            if let found = scrollWidgetAtBottom(in: candidate, of: view, bar: bar) {
                return found
            }
        }
        return nil
    }

    // The selection is the framework's: a press asks for it, and `select(_:)`
    // moves the bar when the binding has taken the new value.
    // 選取狀態屬於框架：按下分頁只是提出要求，binding 接受新值之後由 `select(_:)` 移動分頁列。
    func tabBarController(
        _ tabBarController: UITabBarController,
        shouldSelect viewController: UIViewController
    ) -> Bool {
        guard let index = pages.firstIndex(where: { $0 === viewController }) else {
            // The "More" list. 「更多」清單。
            return true
        }
        if index != selectedIndex, items[index].isEnabled {
            onSelect?(index)
        }
        return false
    }

    /// A row of the "More" list shows its page without asking.
    /// 「更多」清單的列不經詢問就顯示其頁面。
    private func pageWillShow(_ index: Int) {
        if index != selectedIndex, child.selectedViewController === child.moreNavigationController {
            onSelect?(index)
        }
    }

    var state: NativeTabBarState {
        let barItems = (child.viewControllers ?? []).map { $0.tabBarItem! }
        return NativeTabBarState(
            control: "UITabBar",
            items: barItems.map { item in
                TabViewItem(
                    title: item.title ?? "", badge: item.badgeValue, isEnabled: item.isEnabled
                )
            },
            hasIcon: barItems.map { $0.image != nil },
            selectedIndex: child.selectedIndex == NSNotFound ? nil : child.selectedIndex
        )
    }
}
