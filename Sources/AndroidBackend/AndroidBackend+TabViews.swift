import AndroidGraphics
import AndroidKit
import AndroidView
@_spi(Backends) import SwiftCrossUI
import SwiftJava

// swiftlint:disable force_try

/// Tab views with Material's `BottomNavigationView` along the bottom, Android's
/// counterpart of an iPhone's tab bar. `TabLayout` is its other tab control, for
/// pages of one screen, and has no disabled tabs.
///
/// Swift through JNI only: a press arrives through each item's
/// `OnMenuItemClickListener`, which `SwiftCallback` already is. Answering `true`
/// there also stops the bar from selecting the item itself
/// (`NavigationBarMenuView`: `if (!menu.performItemAction(...)) itemData.setChecked(true)`),
/// so the framework selects it when its selection changes.
///
/// 以 Material 的 `BottomNavigationView` 在底部實作 tab view,即 iPhone 分頁列在 Android 上的對應物。Android 的另一個分頁控制項 `TabLayout` 用於
/// 同一畫面的分頁，且沒有停用的分頁。只用 Swift 經由 JNI:按下分頁經由各項目的 `OnMenuItemClickListener` 送達,`SwiftCallback` 本來就是它。
/// 在那裡回答 `true` 也會阻止分頁列自行選取該項目，因此由框架在其 selection 改變時選取。
extension AndroidBackend: BackendFeatures.TabViews {
    public func createTabView(content: Widget) -> Widget {
        let container = createContainer()
        let bar = BottomNavigationView(
            Self.activity.as(AndroidKit.Context.self), environment: Self.env
        )
        let state = AndroidTabState(bar: bar, barView: bar.as(Widget.self)!, content: content)
        // The root layout already keeps clear of the system bars; the bar's own
        // listener would add their height to its padding again.
        // 根版面已避開系統列；分頁列自己的 listener 會再把它們的高度加進內距。
        state.barView.setOnApplyWindowInsetsListener(nil)
        bar.setLabelVisibilityMode(AndroidTabState.labelled)
        state.barView.setTag(SwiftObject(state, environment: Self.env).as(JavaObject.self))
        // Before the content, so that a search for a title finds the tab first.
        // 放在內容之前，使以標題搜尋時先找到分頁。
        insert(state.barView, into: container, at: 0)
        insert(content, into: container, at: 1)
        return container
    }

    private func tabState(of tabView: Widget) -> AndroidTabState {
        tabView.as(CustomContainer.self)!.getChildAt(0)!.getTag()!.as(SwiftObject.self)!.value()
            as! AndroidTabState
    }

    public func updateTabView(
        _ tabView: Widget,
        items: [TabViewItem],
        environment: EnvironmentValues,
        onSelect: @escaping @MainActor (Int) -> Void,
        onChromeChange: @escaping @MainActor () -> Void
    ) {
        let state = tabState(of: tabView)
        state.onSelect = onSelect
        applyTint(tintColorInt(environment), to: state)
        guard state.items != items else { return }
        state.items = items
        rebuildBar(of: tabView, state)
    }

    /// Selected items in the tint, the others and the disabled ones as the theme
    /// has them. 選取的項目用 tint,其他與停用的項目依主題。
    private func applyTint(_ tint: Int32, to state: AndroidTabState) {
        guard tint != state.tint else { return }
        state.tint = tint
        guard tint != 0 else {
            state.bar.setItemIconTintList(state.themeIconTint)
            state.bar.setItemTextColor(state.themeTextColor)
            return
        }
        let checked: Int32 = 0x0101_00A0  // android.R.attr.state_checked
        let enabled: Int32 = 0x0101_009E  // android.R.attr.state_enabled
        let plain =
            Self.activity.themeColor(AndroidAttributes.textColorPrimary)
                ?? Int32(bitPattern: 0xFF00_0000)
        let colors = AndroidKit.ColorStateList(
            [[-enabled], [checked], [-checked]],
            [(plain & 0x00FF_FFFF) | 0x6100_0000, tint, plain],
            environment: Self.env
        )
        state.bar.setItemIconTintList(colors)
        state.bar.setItemTextColor(colors)
    }

    private func rebuildBar(of tabView: Widget, _ state: AndroidTabState) {
        for id in 0..<state.shownCount {
            state.bar.removeBadge(Int32(id + 1))
        }
        for pill in state.pills.values {
            state.container(of: tabView).removeView(pill)
        }
        state.pills = [:]
        Self.childPositions.forget(tabView)
        let menu = state.bar.getMenu()!
        menu.clear()

        // The bar throws above five items, so the rest go into a menu on the
        // last one, as on an iPhone.
        // 超過五個項目時分頁列會丟例外，所以其餘的放進最後一個項目的選單，與 iPhone 相同。
        let overflows = state.items.count > AndroidTabState.maximumItems
        state.shownCount = min(state.items.count, AndroidTabState.maximumItems)
        let direct = overflows ? state.shownCount - 1 : state.shownCount

        for index in 0..<direct {
            let tab = state.items[index]
            let id = Int32(index + 1)
            let item = menu.add(0, id, Int32(index), Self.charSequence(from: tab.title))!
            if let icon = tabIcon(tab.symbol) {
                _ = item.setIcon(icon)
            }
            _ = item.setEnabled(tab.isEnabled)
            _ = item.setOnMenuItemClickListener(
                menuItemListener { [weak state] in state?.pressed(index) }
            )
            if let badge = tab.badge {
                showBadge(badge, on: id, in: tabView, state)
            }
        }
        if overflows {
            let id = Int32(direct + 1)
            let item = menu.add(0, id, Int32(direct), Self.charSequence(from: "More"))!
            if let icon = tabIcon(SystemSymbol.named("plus")) {
                _ = item.setIcon(icon)
            }
            _ = item.setOnMenuItemClickListener(
                menuItemListener { [weak self, weak state] in
                    guard let self, let state else { return }
                    self.showMoreMenu(state, from: direct)
                }
            )
        }
        state.selectedIndex = nil
    }

    private func menuItemListener(
        _ action: @escaping @MainActor () -> Void
    ) -> AndroidKit.MenuItem.OnMenuItemClickListener? {
        SwiftCallback(environment: Self.env) { event, _ in
            guard event == .menuItemClick else { return nil }
            MainActor.assumeIsolated { action() }
            return SwiftCallback.boolean(true)
        }.as(AndroidKit.MenuItem.OnMenuItemClickListener.self)
    }

    private func showMoreMenu(_ state: AndroidTabState, from first: Int) {
        let popup = AndroidKit.PopupMenu.construct(
            Self.activity, state.barView, environment: Self.env
        )
        popup.setGravity(AndroidTabState.gravityEnd)
        let menu: AndroidKit.Menu = popup.getMenu()
        for index in first..<state.items.count {
            let tab = state.items[index]
            let title = tab.badge.map { "\(tab.title) (\($0))" } ?? tab.title
            let item = menu.add(0, Int32(index + 1), Int32(index), Self.charSequence(from: title))!
            _ = item.setEnabled(tab.isEnabled)
            _ = item.setOnMenuItemClickListener(
                menuItemListener { [weak state] in state?.pressed(index) }
            )
        }
        popup.show()
    }

    /// A count goes into Material's own badge. Its badge has text only from
    /// Material 1.11, and Swift Bundler's Android projects have 1.10, so any
    /// other text is a pill of the same look over the icon's corner.
    ///
    /// 數字放進 Material 自己的徽章。其徽章自 Material 1.11 起才有文字，而 Swift Bundler 的 Android 專案用 1.10,所以其他文字以相同外觀的膠囊
    /// 蓋在圖示角落。
    private func showBadge(
        _ text: String, on id: Int32, in tabView: Widget, _ state: AndroidTabState
    ) {
        if let count = Int32(text), count >= 0 {
            state.bar.getOrCreateBadge(id)?.setNumber(count)
            return
        }
        let pill = AndroidKit.TextView(Self.activity, environment: Self.env)
        pill.setText(Self.charSequence(from: text))
        pill.setTextSize(11)
        pill.setTextColor(Int32(bitPattern: 0xFFFF_FFFF))
        pill.setGravity(GestureContainerConstants.gravityCenter)
        let background = GradientDrawable(environment: Self.env)
        background.setColor(Int32(bitPattern: 0xFFB3_261E))
        let density = AndroidBackend.density { pill.getResources().getDisplayMetrics().density }
        background.setCornerRadius(8 * density)
        pill.setBackground(background)
        let side = Int32((5 * density).rounded())
        pill.setPadding(side, 0, side, 0)
        // The press is the tab's. 按壓屬於分頁。
        pill.setClickable(false)
        let view = pill.as(Widget.self)!
        state.pills[Int(id) - 1] = view
        insert(view, into: tabView, at: 1 + state.pills.count)
    }

    private func tabIcon(_ symbol: SystemSymbol?) -> AndroidKit.Drawable? {
        guard let symbol else { return nil }
        let density = AndroidBackend.density { Self.activity.getResources().getDisplayMetrics().density }
        let side = Int32((24 * density).rounded())
        // Any opaque colour: the bar tints it. 任何不透明的顏色皆可：分頁列會為它上色。
        guard let view = SwiftView.materialSymbol(
            symbol.name,
            color: Int32(bitPattern: 0xFF00_0000),
            context: Self.activity,
            environment: Self.env
        ) else {
            guard !symbol.androidDrawable.isEmpty else { return nil }
            let id = Self.activity.getResources()
                .getIdentifier(symbol.androidDrawable, "drawable", "android")
            return id == 0 ? nil : Self.activity.getDrawable(id)
        }
        view.layout(0, 0, side, side)
        let bitmap = try! JavaClass<AndroidKit.Bitmap>().createBitmap(
            side, side, try! JavaClass<AndroidKit.Bitmap.Config>().ARGB_8888, true
        )!
        view.draw(AndroidGraphics.Canvas(bitmap))
        return BitmapDrawable(Self.activity.getResources(), bitmap, environment: Self.env)
            .as(AndroidKit.Drawable.self)
    }

    public func setSelectedTab(ofTabView tabView: Widget, to index: Int) {
        let state = tabState(of: tabView)
        placeBar(of: tabView, state)
        guard index != state.selectedIndex, state.items.indices.contains(index) else { return }
        state.selectedIndex = index
        let shown = min(index, state.shownCount - 1)
        _ = state.bar.getMenu()!.findItem(Int32(shown + 1))?.setChecked(true)
    }

    /// Along the bottom edge, with the text badges over their icons' corners.
    /// 沿下緣放置，文字徽章則位於各自圖示的角落。
    private func placeBar(of tabView: Widget, _ state: AndroidTabState) {
        guard let size = Self.widgetSizes.value(for: tabView) else { return }
        let height = barHeight(state)
        setSize(of: state.barView, to: SIMD2(size.x, height))
        setPosition(ofChildAt: 0, in: tabView, to: SIMD2(0, size.y - height))
        guard state.shownCount > 0 else { return }
        let width = Double(size.x) / Double(state.shownCount)
        for (index, pill) in state.pills {
            let natural = naturalSize(of: pill)
            let pillSize = SIMD2(max(natural.x, 16), 16)
            setSize(of: pill, to: pillSize)
            guard let position = state.container(of: tabView).childIndex(of: pill) else { continue }
            setPosition(
                ofChildAt: position,
                in: tabView,
                to: SIMD2(
                    Int((width * (Double(index) + 0.5)).rounded()) + 4,
                    size.y - height + 8
                )
            )
        }
    }

    private func barHeight(_ state: AndroidTabState) -> Int {
        if let height = state.height { return height }
        // Its minimum height, 80 in Material 3: measured without limits it says less,
        // because `BottomNavigationView` caps its minimum by the size it is offered.
        // 其最小高度,Material 3 為 80:不給限制時量出來較小，因為 `BottomNavigationView` 以所得到的大小限制自己的最小值。
        let density = AndroidBackend.density { state.barView.getResources().getDisplayMetrics().density }
        let minimum = Int((Float(state.barView.getMinimumHeight()) / density).rounded(.up))
        let height = max(naturalSize(of: state.barView).y, minimum, 56)
        state.height = height
        return height
    }

    public func tabViewChrome(of tabView: Widget) -> TabViewChrome {
        let state = tabState(of: tabView)
        return TabViewChrome(
            top: 0,
            leading: 0,
            bottom: barHeight(state),
            trailing: 0,
            minimumWidth: 0,
            // Material's narrowest item. Material 最窄的項目寬度。
            idealWidth: 80 * max(state.shownCount, 1)
        )
    }

    public func nativeTabBarState(of tabView: Widget) -> NativeTabBarState {
        let state = tabState(of: tabView)
        let menu = state.bar.getMenu()!
        let shown = (0..<menu.size()).map { menu.getItem($0)! }
        return NativeTabBarState(
            control: "BottomNavigationView",
            items: shown.enumerated().map { index, item in
                let badge = state.bar.getBadge(Int32(index + 1))
                let count = badge.flatMap { $0.hasNumber() ? String($0.getNumber()) : nil }
                let pill = state.pills[index]?.as(AndroidKit.TextView.self)?.getText().toString()
                return TabViewItem(
                    title: item.getTitle()?.toString() ?? "",
                    badge: count ?? pill,
                    isEnabled: item.isEnabled()
                )
            },
            hasIcon: shown.map { $0.getIcon() != nil },
            selectedIndex: shown.firstIndex { $0.isChecked() }
        )
    }
}

extension AndroidKit.Context {
    /// AndroidKit leaves it out. AndroidKit 沒有綁定它。
    @JavaMethod
    func getDrawable(_ id: Int32) -> AndroidKit.Drawable?
}

/// What a tab view's bar shows, kept in the bar's tag.
/// tab view 分頁列所顯示的內容，保存在分頁列的 tag 中。
final class AndroidTabState {
    /// `LabelVisibilityMode.LABEL_VISIBILITY_LABELED`.
    static let labelled: Int32 = 1
    /// `BottomNavigationView.MAX_ITEM_COUNT`.
    static let maximumItems = 5
    /// `Gravity.END`.
    static let gravityEnd: Int32 = 0x0080_0005

    let bar: BottomNavigationView
    let barView: AndroidKit.View
    let content: AndroidKit.View
    let themeIconTint: AndroidKit.ColorStateList?
    let themeTextColor: AndroidKit.ColorStateList?
    var items: [TabViewItem] = []
    var shownCount = 0
    var selectedIndex: Int?
    var tint: Int32 = 0
    var height: Int?
    /// The text badges, by tab. 文字徽章，依分頁。
    var pills: [Int: AndroidKit.View] = [:]
    var onSelect: (@MainActor (Int) -> Void)?

    init(bar: BottomNavigationView, barView: AndroidKit.View, content: AndroidKit.View) {
        self.bar = bar
        self.barView = barView
        self.content = content
        themeIconTint = bar.getItemIconTintList()
        themeTextColor = bar.getItemTextColor()
    }

    @MainActor
    func pressed(_ index: Int) {
        if index != selectedIndex, items.indices.contains(index), items[index].isEnabled {
            onSelect?(index)
        }
    }

    func container(of tabView: AndroidKit.View) -> CustomContainer {
        tabView.as(CustomContainer.self)!
    }
}

extension CustomContainer {
    fileprivate func childIndex(of view: AndroidKit.View) -> Int? {
        let index = indexOfChild(view)
        return index < 0 ? nil : Int(index)
    }
}

/// The parts of `BottomNavigationView` used here, from Material 1.10.
/// 此處用到的 `BottomNavigationView` 部分，來自 Material 1.10。
@JavaClass("com.google.android.material.bottomnavigation.BottomNavigationView")
class BottomNavigationView: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(_ context: AndroidKit.Context?, environment: JNIEnvironment? = nil)

    @JavaMethod
    func getMenu() -> AndroidKit.Menu?

    @JavaMethod
    func setLabelVisibilityMode(_ mode: Int32)

    @JavaMethod
    func getItemIconTintList() -> AndroidKit.ColorStateList?

    @JavaMethod
    func setItemIconTintList(_ tint: AndroidKit.ColorStateList?)

    @JavaMethod
    func getItemTextColor() -> AndroidKit.ColorStateList?

    @JavaMethod
    func setItemTextColor(_ color: AndroidKit.ColorStateList?)

    @JavaMethod
    func getBadge(_ menuItemId: Int32) -> MaterialBadge?

    @JavaMethod
    func getOrCreateBadge(_ menuItemId: Int32) -> MaterialBadge?

    @JavaMethod
    func removeBadge(_ menuItemId: Int32)
}

@JavaClass("com.google.android.material.badge.BadgeDrawable")
class MaterialBadge: JavaObject {
    @JavaMethod
    func setNumber(_ number: Int32)

    @JavaMethod
    func getNumber() -> Int32

    @JavaMethod
    func hasNumber() -> Bool
}
// swiftlint:enable force_try
