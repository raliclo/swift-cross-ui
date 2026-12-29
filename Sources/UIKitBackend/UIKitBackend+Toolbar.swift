@_spi(Backends) import SwiftCrossUI
import UIKit

// `SwiftCrossUI.ToolbarItem` throughout, qualified. Unqualified, `ToolbarItem`
// resolves to something else in this file's scope and the error arrives as
// "value of type 'any ToolbarItem' has no member 'action'", which points at the
// member rather than at the name. Same shape as P46Model's ObservableObject
// clashing with Combine's.
// 全檔使用限定寫法 `SwiftCrossUI.ToolbarItem`。不加限定時,`ToolbarItem` 在本檔的作用域中會解析到
// 別的東西,而錯誤訊息是「value of type 'any ToolbarItem' has no member 'action'」——它指向的是那個
// 成員,而不是那個名稱。與 P46Model 的 ObservableObject 和 Combine 撞名是同一種形狀。
/// A `UINavigationBar` pinned to the top of the window.
///
/// **How `Placement` is mapped, which the protocol asks each backend to state.**
/// A navigation bar has two regions and iOS users read them: `.leading` goes
/// left, `.trailing` and `.primary` go right, and `.automatic` goes right --
/// which is where a single action lands in almost every stock iOS screen.
/// Within each side, declaration order is kept.
///
/// A bar rather than a `UIToolbar`, which on iOS sits at the BOTTOM of the
/// screen. Both are real answers, and the bar was chosen because a
/// `ToolbarItem` carries a label as well as a symbol and a navigation bar shows
/// labels; a bottom toolbar with three labelled items reads as a tab bar, which
/// is a different control with different meaning.
///
/// 一條固定在視窗頂端的 `UINavigationBar`。
///
/// **`Placement` 的對應方式——協定要求每個 backend 說明這一點。** 導覽列有兩個區域，而 iOS 使用者
/// 讀得懂它們:`.leading` 靠左，`.trailing` 與 `.primary` 靠右，而 `.automatic` 也靠右——那正是
/// 幾乎每一個內建 iOS 畫面上「單一動作」所在的位置。同一側之內，維持宣告順序。
///
/// 使用導覽列而非 `UIToolbar`,後者在 iOS 上位於螢幕**底部**。兩者都是真實的答案,而此處選擇導覽列,
/// 是因為 `ToolbarItem` 除了符號之外還帶著標籤、而導覽列會顯示標籤;一條底部工具列若放三個帶標籤的
/// 項目,讀起來會像 tab bar——那是另一個控制項,意思也不同。
extension UIKitBackend: BackendFeatures.Toolbars {
    public func setToolbar(
        ofWindow window: Window,
        to items: [SwiftCrossUI.ToolbarItem],
        title: String?
    ) {
        guard let controller = window.rootViewController as? RootViewController else { return }
        controller.setToolbar(to: items, title: title)
    }
}

/// Carries one item's action across the Objective-C selector boundary.
///
/// `UIBarButtonItem`'s target is unowned, exactly as `NSToolbarItem`'s is, so
/// these are held by the bar's owner. An item whose target has gone does
/// nothing when pressed and reports nothing.
///
/// 把單一項目的動作帶過 Objective-C selector 的邊界。
///
/// `UIBarButtonItem` 的 target 是 unowned 的,與 `NSToolbarItem` 完全相同,因此這些物件由該列的擁有者
/// 持有。一個 target 已消失的項目,按下去不會有任何作用,也不會回報任何事。
final class ToolbarActionTarget: NSObject {
    private let action: @MainActor @Sendable () -> Void

    init(action: @escaping @MainActor @Sendable () -> Void) {
        self.action = action
    }

    // `@MainActor` on the method rather than `assumeIsolated` inside it. Under
    // Swift 6 the closure form is `sending 'self' risks causing data races`:
    // `assumeIsolated` takes a closure that captures `self`, and the compiler
    // cannot see that a UIKit target-action only ever arrives on the main
    // thread. `@objc` and `@MainActor` compose, so saying it directly is both
    // true and checkable.
    //
    // 把 `@MainActor` 加在方法上,而不是在方法內部使用 `assumeIsolated`。在 Swift 6 之下,閉包的寫法
    // 會得到 `sending 'self' risks causing data races`:`assumeIsolated` 收的閉包會捕捉 `self`,而
    // 編譯器看不出「UIKit 的 target-action 只會從主執行緒抵達」。`@objc` 與 `@MainActor` 可以並存,
    // 因此直接說出這件事既為真、也可被檢查。
    @MainActor @objc func fire() {
        action()
    }
}

extension RootViewController {
    func setToolbar(to allItems: [SwiftCrossUI.ToolbarItem], title: String?) {
        let (items, isSame) = toolbarActions.take(allItems)
        // New bar items would close an open menu. 換上新的項目會關閉打開中的選單。
        if isSame, toolbarModel.title == title { return }
        toolbarModel = (items, title)
        layoutToolbars()
    }

    /// Shows what fits of the last toolbar given. Again when the width changes. 顯示最近一次工具列中放得下的部分；寬度改變時再做一次。
    func layoutToolbars() {
        let (allItems, title) = toolbarModel
        let screen = view.safeAreaLayoutGuide.layoutFrame.width
        toolbarWidth = screen
        // Before the first layout there is no width yet, and everything counts as fitting. 首次排版前還沒有寬度，視為全部放得下。
        let barWidth = screen > 0 ? Double(screen) - 2 * Self.barMargin : .infinity
        #if os(tvOS)
            // tvOS has no UIToolbar; its one bar takes every item. tvOS 沒有 UIToolbar,唯一的列收下所有項目。
            let items = allItems
        #else
            setBottomToolbar(to: allItems.filter { $0.placement == .bottomBar }, barWidth: barWidth)
            let items = allItems.filter { $0.placement != .bottomBar }
        #endif
        // The bar exists when EITHER was asked for.
        //
        // A bar built only when `!items.isEmpty` leaves a view with a title and
        // no toolbar with no bar to put the title in: the string reaches
        // `UINavigationItem` and `rootViewController.title`, nothing fails,
        // and `.navigationTitle` draws nothing on iOS.
        //
        // 只要**其中之一**被要求了,那條列就存在。
        //
        // 若只在 `!items.isEmpty` 時才建立那條列，一個「有標題、沒有工具列」的 view 就沒有一條列可以
        // 放標題：字串抵達了 `UINavigationItem` 與 `rootViewController.title`,沒有任何東西失敗，
        // 而 `.navigationTitle` 在 iOS 上什麼都不畫。
        let heading = (title?.isEmpty ?? true) ? nil : title
        guard !items.isEmpty || heading != nil else {
            navigationBar?.removeFromSuperview()
            navigationBar = nil
            toolbarTargets = []
            setContentTopInset(0)
            return
        }

        let bar = navigationBar ?? {
            let bar = UINavigationBar()
            bar.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(bar)
            NSLayoutConstraint.activate([
                bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                bar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            ])
            navigationBar = bar
            // The content starts below the bar rather than under it.
            //
            // Measured on the simulator before this line existed: the app's
            // first line was invisible and the second was cut through the
            // middle of its glyphs. A bar drawn over the top of the content is
            // not a bar that failed -- it renders perfectly -- so the failure
            // reads as "the app is missing a line", which is the wrong thing to
            // go looking for.
            //
            // `intrinsicContentSize` rather than a constant: a navigation bar
            // is 44pt tall in the usual case and taller with a prompt, and
            // hard-coding 44 would put the content back under it the first time
            // anything changed that.
            //
            // 內容從那條列的下方開始,而不是從它的底下穿過去。
            //
            // 在這一行存在之前於模擬器上實測:app 的第一行完全看不見,第二行則被從字符中間切斷。
            // 一條畫在內容上方的列並不是一條「失敗的」列——它繪製得完美無缺——因此那個失敗讀起來
            // 像是「這支 app 少了一行」,而那是完全錯誤的追查方向。
            //
            // 使用 `intrinsicContentSize` 而非常數:導覽列在一般情況下高 44pt,帶有 prompt 時更高,
            // 而寫死 44 會在任何改變它的情況第一次發生時,就把內容重新塞回它底下。
            setContentTopInset(bar.intrinsicContentSize.height)
            return bar
        }()

        var targets: [ToolbarActionTarget] = []
        let navigationItem = UINavigationItem(title: heading ?? "")
        // Leading first, then the rest from the bar's trailing edge inwards; the overflow button is outermost.
        // 先是前緣，其餘由列的後緣向內排列；溢位按鈕在最外側。
        let leading = items.filter { $0.placement == .leading }
        let trailing = items.filter { $0.placement != .leading }
        let titleWidth = heading.map { min(Self.width(ofBarLabel: $0), barWidth / 3) } ?? 0
        let shown = shownItems(leading + trailing, in: barWidth - titleWidth)
        navigationItem.leftBarButtonItems =
            zip(leading, shown).filter(\.1).map { Self.barButton(for: $0.0, targets: &targets) }
        navigationItem.rightBarButtonItems =
            overflowButton(for: zip(leading + trailing, shown).filter { !$0.1 }.map(\.0), targets: &targets)
                + zip(trailing, shown.dropFirst(leading.count)).filter(\.1).map { Self.barButton(for: $0.0, targets: &targets) }
        bar.setItems([navigationItem], animated: false)

        toolbarTargets = targets
        view.setNeedsLayout()
    }

    private static let barMargin = 16.0
    private static let moreWidth = 52.0

    /// A button's width by its text, on the generous side: UIKit tells no width before it has laid the bar out.
    /// 由文字估計的按鈕寬度，取寬鬆值:UIKit 在排版該列之前不會提供寬度。
    private static func width(ofBarLabel label: String) -> Double {
        let font = UIFont.preferredFont(forTextStyle: .body)
        return Double((label as NSString).size(withAttributes: [.font: font]).width) + 28
    }

    private static func image(for item: SwiftCrossUI.ToolbarItem) -> UIImage? {
        guard let name = item.systemImage, let symbol = SystemSymbol.named(name), !symbol.sfSymbol.isEmpty else {
            return nil
        }
        return UIImage(systemName: symbol.sfSymbol)
    }

    private func shownItems(_ items: [SwiftCrossUI.ToolbarItem], in available: Double) -> [Bool] {
        let widths = items.map { item in
            switch item.kind {
                case .button: Self.image(for: item) == nil ? Self.width(ofBarLabel: item.label) : 48
                case .spacer(.fixed): 16.0
                case .spacer: 0.0
            }
        }
        return ToolbarOverflow.shown(items, widths: widths, available: available, moreWidth: Self.moreWidth)
    }

    /// The "More" button with a menu of `items`, or nothing when there are none.
    ///
    /// iOS 27 has `UIBarButtonItem.visibilityPriority`, for a bar in a navigation controller; this bar stands alone, and
    /// iOS versions before 27 have no overflow of their own.
    ///
    /// 帶有 `items` 選單的「More」按鈕；沒有項目時什麼都不給。iOS 27 有 `UIBarButtonItem.visibilityPriority`,供 navigation
    /// controller 內的列使用；這條列是獨立的，而 iOS 27 之前的版本沒有自己的溢位處理。
    private func overflowButton(
        for items: [SwiftCrossUI.ToolbarItem],
        targets: inout [ToolbarActionTarget]
    ) -> [UIBarButtonItem] {
        let buttons = items.filter { $0.kind == .button }
        guard !buttons.isEmpty else { return [] }
        #if os(tvOS)
            return buttons.map { Self.barButton(for: $0, targets: &targets) }
        #else
            let menu = UIMenu(
                children: buttons.map { item in
                    UIAction(
                        title: item.label,
                        image: Self.image(for: item),
                        attributes: item.isEnabled ? [] : .disabled
                    ) { _ in item.action() }
                }
            )
            let more = UIBarButtonItem(image: UIImage(systemName: "ellipsis"), menu: menu)
            more.accessibilityLabel = "More"
            return [more]
        #endif
    }

    #if !os(tvOS)
        /// A `UIToolbar` at the bottom of the safe area, with the content above it.
        /// 位於 safe area 底部的 `UIToolbar`,內容在它上方。
        private func setBottomToolbar(to items: [SwiftCrossUI.ToolbarItem], barWidth: Double) {
            guard !items.isEmpty else {
                guard let bar = bottomToolbar else { return }
                bar.removeFromSuperview()
                bottomToolbar = nil
                bottomToolbarTargets = []
                setContentBottomInset(0)
                return
            }
            let bar = bottomToolbar ?? {
                // A frame wide enough from the start: UIToolbar logs broken constraints when it begins at zero width.
                // 一開始就給足夠寬的 frame:UIToolbar 從零寬度開始時會記錄約束衝突。
                let bar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 400, height: 44))
                bar.translatesAutoresizingMaskIntoConstraints = false
                view.addSubview(bar)
                NSLayoutConstraint.activate([
                    bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                    bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                    bar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
                ])
                bottomToolbar = bar
                setContentBottomInset(max(44, bar.intrinsicContentSize.height))
                return bar
            }()
            var targets: [ToolbarActionTarget] = []
            let shown = shownItems(items, in: barWidth)
            bar.items =
                zip(items, shown).filter(\.1).map { Self.barButton(for: $0.0, targets: &targets) }
                    + overflowButton(for: zip(items, shown).filter { !$0.1 }.map(\.0), targets: &targets)
            bottomToolbarTargets = targets
        }
    #endif

    private static func barButton(
        for item: SwiftCrossUI.ToolbarItem,
        targets: inout [ToolbarActionTarget]
    ) -> UIBarButtonItem {
        switch item.kind {
            case .button: break
            case .spacer(.fixed): return .fixedSpace(16)
            case .spacer: return .flexibleSpace()
        }
        let target = ToolbarActionTarget(action: item.action)
        targets.append(target)

        // The symbol goes through the same table `Image(systemName:)` uses, so a toolbar and a button asking for "trash"
        // get one glyph. With no symbol, or an unrecognised name, the label is shown instead -- which a bar does natively,
        // unlike a macOS toolbar item that already shows its label underneath.
        // 符號走的是與 `Image(systemName:)` 相同的那張表,因此「工具列」與「按鈕」要求 "trash" 時會得到同一個字符。若沒有符號、
        // 或名稱無法辨識,則改為顯示標籤——這種列原生就會這麼做,與「本來就會在下方顯示標籤」的 macOS 工具列項目不同。
        let button: UIBarButtonItem
        if let image = image(for: item) {
            button = UIBarButtonItem(
                image: image,
                style: .plain,
                target: target,
                action: #selector(ToolbarActionTarget.fire)
            )
            button.accessibilityLabel = item.label
        } else {
            button = UIBarButtonItem(
                title: item.label,
                style: .plain,
                target: target,
                action: #selector(ToolbarActionTarget.fire)
            )
        }
        button.isEnabled = item.isEnabled
        return button
    }
}

extension UIKitBackend: BackendFeatures.StatusBars {
    public func setStatusBarHidden(ofWindow window: Window, to hidden: Bool) {
        (window.rootViewController as? RootViewController)?.hidesStatusBar = hidden
    }
}
