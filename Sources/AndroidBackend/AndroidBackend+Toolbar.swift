import AndroidKit
import AndroidView
@_spi(Backends) import SwiftCrossUI
import SwiftJava

// Every JNI or WinRT call in the bindings throws, and these are calls that cannot fail at runtime, so
// force tries are allowed in this file, as in the rest of the backend.
// 綁定裡每個 JNI 或 WinRT 呼叫都會 throw,而這些呼叫在執行期不會失敗，所以本檔與 backend 其他檔一樣允許 force try。
// swiftlint:disable force_try

/// A row of buttons above the content.
///
/// **Not `android.widget.Toolbar`, and that was measured rather than assumed.**
/// Re-binding that class as a `ViewGroup` subclass and populating it through
/// `getMenu()` compiles and builds an APK, and the app dies on launch:
///
///     Fatal error: 'try!' expression unexpectedly raised an error:
///     java.lang.ClassNotFoundException: Didn't find class
///     "android.widget.Toolbar" on path: DexPathList[...]
///
/// The class is not reachable from the app's class loader on this image, so the
/// only way that route could report success is by never being run. A row built
/// from `LinearLayout` and `Button` uses the two classes this backend already
/// creates for every app, which is why it can be verified.
///
/// A real toolbar collapses items it cannot fit into a "..." menu, and so does
/// this row: ``fill(_:with:isBottom:ofWindow:)`` measures the items, hides the
/// ones that do not fit, and puts them in a `PopupMenu`. The items placed at
/// `.bottomBar` get a row of the same kind under the content.
///
/// `.toolbarVisibility(_:for: .statusBar)` is ``setStatusBarHidden(ofWindow:to:)``.
/// 一列位於內容上方的按鈕。
///
/// **不是 `android.widget.Toolbar`,而這是實測出來的、不是假設的。** 把該類別重新綁定為 `ViewGroup` 的子類別、
/// 並透過 `getMenu()` 填入內容,可以編譯、APK 也建得起來,而 app 一啟動就死:
///
///     Fatal error: 'try!' expression unexpectedly raised an error:
///     java.lang.ClassNotFoundException: Didn't find class
///     "android.widget.Toolbar" on path: DexPathList[...]
///
/// 在這個映像上,該類別從 app 的 class loader 觸及不到,因此那條路線唯一能回報成功的方式,就是永遠
/// 不被執行。以 `LinearLayout` 與 `Button` 組成的一列,用的是本 backend 每支 app 都會建立的那兩個
/// 類別,這正是它驗得起來的原因。
///
/// 框架的工具列會把塞不下的項目收進「⋯」選單;這一列由 ``fill(_:with:isBottom:ofWindow:)`` 做到同樣的事：
/// 量出每個項目的寬度，隱藏放不下的，再把它們放進 `PopupMenu`。`.bottomBar` 的項目用同一種列，
/// 位於內容之下。
extension AndroidBackend: BackendFeatures.Toolbars {
    public func setToolbar(
        ofWindow window: Window,
        to allItems: [SwiftCrossUI.ToolbarItem],
        title: String?
    ) {
        guard let stack = window.rootStack ?? Self.rootStack else { return }
        let hadTitle = hasNavigationTitle(window)
        setNavigationTitle(title, in: stack)
        if hadTitle != hasNavigationTitle(window) {
            // The title's bar takes or gives back room: lay the window out again.
            // 標題那一列佔用或讓出了空間：重新排版視窗。
            updateInsets(ofWindow: window)
            window.resizeHandler?(size(ofWindow: window))
        }

        // Rebuilt only when it looks different: that would close an open menu. The rows are asked for, since a recreated
        // activity has a new stack without them.
        // 只有外觀不同時才重建：重建會關閉打開中的選單。同時確認列存在，因為重建的 activity 會有一個沒有列的新 stack。
        let (items, isSame) = window.toolbarActions.take(allItems)
        let topItems = items.filter { $0.placement != .bottomBar }
        let bottomItems = items.filter { $0.placement == .bottomBar }
        let width = helpers.getSafeWindowWidth(activity(of: window) ?? Self.activity)
        let color = Self.activity.themeColor(AndroidAttributes.textColorPrimary) ?? 0
        if isSame, window.toolbarLook == [width, color],
            (Self.toolbarView(in: stack) != nil) == !topItems.isEmpty,
            (Self.toolbarView(in: stack, isBottom: true) != nil) == !bottomItems.isEmpty
        { return }
        window.toolbarLook = [width, color]
        setRow(topItems, isBottom: false, in: stack, ofWindow: window)
        setRow(bottomItems, isBottom: true, in: stack, ofWindow: window)
    }

    /// Keeps the bottom row above the system's navigation bar. 讓底部那一列位於系統導覽列之上。
    private func padBottom(of stack: AndroidKit.LinearLayout, ofWindow window: Window) {
        var bottom: Int32 = 0
        if Self.toolbarView(in: stack, isBottom: true) != nil {
            let density = AndroidBackend.density { stack.getResources().getDisplayMetrics().density }
            let inset = helpers.getSafeAreaBottomInset(activity(of: window) ?? Self.activity)
            bottom = Int32((Float(inset) * density).rounded(.up))
        }
        stack.setPadding(stack.getPaddingLeft(), stack.getPaddingTop(), stack.getPaddingRight(), bottom)
    }

    private func setRow(
        _ items: [SwiftCrossUI.ToolbarItem],
        isBottom: Bool,
        in stack: AndroidKit.LinearLayout,
        ofWindow window: Window
    ) {
        // Found in this window's stack by tag, not kept in a static: one static
        // row was shared by every window -- a second window's toolbar moved the
        // first one's -- and outlived a recreated activity, whose new stack it was
        // never part of. 以 tag 在這個視窗自己的堆疊中尋找，而不是存在 static 裡：單一的 static 列由所有視窗共用——
        // 第二個視窗的工具列會把第一個的搬走——而且活過了重建的 activity,而它從來不屬於新的堆疊。
        let existing = Self.toolbarView(in: stack, isBottom: isBottom)
        guard !items.isEmpty else {
            if let bar = existing {
                stack.removeView(bar)
                if isBottom { padBottom(of: stack, ofWindow: window) }
                updateInsets(ofWindow: window)
                window.resizeHandler?(size(ofWindow: window))
            }
            return
        }

        let bar: AndroidKit.LinearLayout
        if let existing {
            bar = existing
            bar.removeAllViews()
        } else {
            bar = AndroidKit.LinearLayout(Self.activity, environment: Self.env)
            bar.setOrientation(try! JavaClass<AndroidKit.LinearLayout>().HORIZONTAL)
            let matchParent = try! JavaClass<AndroidKit.ViewGroup.LayoutParams>().MATCH_PARENT
            let wrapContent = try! JavaClass<AndroidKit.ViewGroup.LayoutParams>().WRAP_CONTENT
            // Index 0: above the scroll host, which `setChild(ofWindow:to:)` put
            // in at weight 1. Appending instead would put the row under the
            // content and off the bottom of a full-height scroll view, where it
            // renders correctly and is never on screen.
            // 索引 0:位於 scroll host 之上,而後者是 `setChild(ofWindow:to:)` 以 weight 1 放進去的。
            // 若改用附加,這一列會落在內容之下、被推出滿高捲動視圖的底端之外——它會正確地繪製出來,
            // 但永遠不會出現在畫面上。
            // The bottom row goes after the scroll host, which gives it room by its weight.
            // 底部那一列排在 scroll host 之後，後者依 weight 讓出空間。
            stack.addView(
                bar,
                isBottom ? -1 : 0,
                AndroidKit.LinearLayout.LayoutParams(
                    matchParent,
                    wrapContent,
                    environment: Self.env
                )
                .as(AndroidKit.ViewGroup.LayoutParams.self)
            )
            let tag = isBottom ? Self.bottomToolbarTag : Self.toolbarTag
            bar.setTag(JavaString(tag, environment: Self.env).as(JavaObject.self))
            if isBottom { padBottom(of: stack, ofWindow: window) }
        }

        // Leading items on the left, the rest on the right, as UIKit's bar places
        // them; within a side the order is the one the other backends use. The
        // symbol goes through the same table `Image(systemName:)` uses.
        // 前導項目靠左、其餘靠右，與 UIKit 的導覽列相同；同一側之內的順序沿用其他 backend 的順序。符號走的是
        // 與 `Image(systemName:)` 相同的那張表。
        helpers.styleToolbar(Self.activity, bar)
        fill(bar, with: items, isBottom: isBottom, ofWindow: window)
        if existing == nil {
            // A new row takes room from the content (`size(ofWindow:)` measures
            // it, now that it has its items): lay the window out again.
            // 新的一列從內容那裡佔走空間(`size(ofWindow:)` 會量它，此時它已有項目):重新排版視窗。
            updateInsets(ofWindow: window)
            window.resizeHandler?(size(ofWindow: window))
        }
    }

    /// `View.GONE`.
    private static let gone: Int32 = 8

    /// Adds the views of `items` to `bar`, hides those that do not fit, and puts them in a popup menu behind a "More" item.
    /// 把 `items` 的 view 加入 `bar`,隱藏放不下的，並把它們放進「More」項目的彈出選單。
    private func fill(
        _ bar: AndroidKit.LinearLayout,
        with items: [SwiftCrossUI.ToolbarItem],
        isBottom: Bool,
        ofWindow window: Window
    ) {
        let density = Double(AndroidBackend.density { bar.getResources().getDisplayMetrics().density })
        let sorted = items.sorted { Self.order(of: $0.placement) < Self.order(of: $1.placement) }
        var placedSpacer = isBottom
        var views: [AndroidKit.View?] = []
        var widths: [Double] = []
        for item in sorted {
            if !placedSpacer, item.placement != .leading {
                helpers.addToolbarSpacer(Self.activity, bar)
                placedSpacer = true
            }
            switch item.kind {
                case .button:
                    addButton(for: item, to: bar)
                    let view = bar.getChildAt(bar.getChildCount() - 1)
                    // A symbol's width is in its layout parameters, a label's in its text.
                    // 符號的寬度在 layout parameters 中，標籤的寬度來自文字。
                    var width = view?.getLayoutParams()?.width ?? 0
                    if width <= 0 {
                        view?.measure(0, 0)
                        width = view?.getMeasuredWidth() ?? 0
                    }
                    views.append(view)
                    widths.append(Double(width))
                case .spacer(.fixed):
                    let view = AndroidKit.View(Self.activity, environment: Self.env)
                    let width = Int32(16 * density)
                    bar.addView(
                        view,
                        AndroidKit.LinearLayout.LayoutParams(width, 1, environment: Self.env)
                            .as(AndroidKit.ViewGroup.LayoutParams.self)
                    )
                    views.append(view)
                    widths.append(Double(width))
                case .spacer:
                    helpers.addToolbarSpacer(Self.activity, bar)
                    views.append(bar.getChildAt(bar.getChildCount() - 1))
                    widths.append(0)
            }
        }

        let sizeActivity = activity(of: window) ?? Self.activity
        let shown = ToolbarOverflow.shown(
            sorted,
            widths: widths,
            // Less the row's padding (styleToolbar). 扣掉這一列的 padding(styleToolbar)。
            available: (Double(helpers.getSafeWindowWidth(sizeActivity)) - 16) * density,
            moreWidth: 44 * density
        )
        for (view, isShown) in zip(views, shown) where !isShown {
            view?.setVisibility(Self.gone)
        }
        let overflow = zip(sorted, shown).filter { !$0.1 && $0.0.kind == .button }.map(\.0)
        guard !overflow.isEmpty else { return }

        // The popup is made on each press, and kept while it is up; it holds its own listeners.
        // 每次按下時才建立彈出選單，顯示期間保留它;listener 由它自己持有。
        let holder = PopupHolder()
        helpers.addToolbarItem(
            Self.activity, bar, "\u{22EE}", nil, true,
            SwiftAction(environment: Self.env) { [weak self] in
                guard let self else { return }
                let popup = AndroidKit.PopupMenu.construct(sizeActivity, holder.anchor, environment: Self.env)
                Menu.realizeMenu(
                    menu: popup.getMenu(),
                    items: overflow.map { item in
                        .modifiedEnvironment(.button(item.label, item.action)) { environment in
                            environment.with(\.isEnabled, item.isEnabled)
                        }
                    },
                    environment: self.computeRootEnvironment(
                        defaultEnvironment: EnvironmentValues(backend: self)
                    )
                )
                holder.popup = popup
                popup.show()
            }
        )
        holder.anchor = bar.getChildAt(bar.getChildCount() - 1)
        holder.anchor?.setContentDescription(Self.charSequence(from: "More"))
    }

    private final class PopupHolder {
        var anchor: AndroidKit.View?
        var popup: AndroidKit.PopupMenu?
    }

    private func addButton(for item: SwiftCrossUI.ToolbarItem, to bar: AndroidKit.LinearLayout) {
        let action = item.action
        // The symbol in the primary text colour, as the Kotlin helper resolved it until 2026-12-17
        // (black when the theme has none); nil, and the label shows.
        // 以主要文字色畫的符號，與 2026-12-17 之前 Kotlin helper 的解析相同(主題沒有時為黑色);nil 時顯示標籤。
        let glyph = item.systemImage.flatMap { SystemSymbol.named($0)?.name }.flatMap { name in
            SwiftView.materialSymbol(
                name,
                color: Self.activity.themeColor(AndroidAttributes.textColorPrimary)
                    ?? Int32(bitPattern: 0xFF00_0000),
                context: Self.activity,
                environment: Self.env
            )
        }
        helpers.addToolbarItem(
            Self.activity,
            bar,
            item.label,
            glyph,
            item.isEnabled,
            SwiftAction(environment: Self.env) { action() }
        )
    }

    private static func order(of placement: SwiftCrossUI.ToolbarItem.Placement) -> Int {
        switch placement {
            case .leading: 0
            case .automatic: 1
            case .primary: 2
            case .trailing: 3
            case .bottomBar: 4
        }
    }

    /// The heading `.navigationTitle` asked for, as a row above the content.
    ///
    /// A `TextView` in the root stack rather than an ActionBar. This backend's
    /// activity has no ActionBar to set a title on, and the root
    /// stack is where `.toolbar` and `.refreshable` already put their rows, so
    /// a third one costs nothing new.
    ///
    /// Index 0, so a title sits above a toolbar row rather than beside it. That
    /// is the order Android's own app bar uses, and it is also the order that
    /// survives one of the two being removed.
    ///
    /// `.navigationTitle` 所要求的標題,以一列的形式置於內容之上。
    ///
    /// 使用 root stack 中的一個 `TextView`,而不是 ActionBar。本 backend 的 activity 沒有可供設定標題的
    /// ActionBar,而
    /// root stack 已經是 `.toolbar` 與 `.refreshable` 擺放它們那幾列的地方,因此第三列不會多付出任何代價。
    ///
    /// 放在索引 0,好讓標題位於工具列那一列**之上**而非其旁。那是 Android 自家 app bar 所採用的順序,
    /// 也是「兩者之一被移除時仍然成立」的順序。
    private func setNavigationTitle(_ title: String?, in stack: AndroidKit.LinearLayout) {
        let existing = Self.navigationTitleView(in: stack)
        guard let title, !title.isEmpty else {
            if let existing { stack.removeView(existing) }
            return
        }

        if let existing {
            existing.setText(Self.charSequence(from: title))
            return
        }

        let label = AndroidKit.TextView(Self.activity, environment: Self.env)
        label.setText(Self.charSequence(from: title))
        label.setTag(JavaString(Self.navigationTitleTag, environment: Self.env)
            .as(JavaObject.self))
        helpers.styleNavigationTitle(Self.activity, label)
        stack.addView(
            label, 0,
            AndroidKit.LinearLayout.LayoutParams(-1, -2, environment: Self.env)
                .as(AndroidKit.ViewGroup.LayoutParams.self)
        )
    }

    /// Found by tag, not by position or by text.
    ///
    /// Position moves as the toolbar and refresh rows come and go, and text is
    /// the title itself -- searching for it would fail the moment the title
    /// changed, which is the only time this lookup runs.
    ///
    /// 以 tag 尋找,而不是以位置或以文字。
    ///
    /// 位置會隨著工具列與 refresh 那兩列的來去而改變,而文字就是標題本身——以它搜尋,會在標題改變的
    /// 那一刻失效,而那正是這個查找唯一會執行的時機。
    private static let navigationTitleTag = "scui.navigationTitle"

    /// The toolbar row's tag, found the same way as the title's.
    /// 工具列那一列的 tag,以與標題相同的方式尋找。
    private static let toolbarTag = "scui.toolbar"

    /// The tag of the row under the content. 內容下方那一列的標籤。
    private static let bottomToolbarTag = "scui.bottomToolbar"

    static func toolbarView(
        in stack: AndroidKit.LinearLayout,
        isBottom: Bool = false
    ) -> AndroidKit.LinearLayout? {
        let tag = isBottom ? bottomToolbarTag : toolbarTag
        for index in 0..<stack.getChildCount() {
            guard let child = stack.getChildAt(index),
                child.getTag()?.toString() == tag,
                let row = child.as(AndroidKit.LinearLayout.self)
            else { continue }
            return row
        }
        return nil
    }

    static func navigationTitleView(
        in stack: AndroidKit.LinearLayout
    ) -> AndroidKit.TextView? {
        for index in 0..<stack.getChildCount() {
            guard let child = stack.getChildAt(index),
                let label = child.as(AndroidKit.TextView.self),
                label.getTag()?.toString() == navigationTitleTag
            else { continue }
            return label
        }
        return nil
    }
}

extension AndroidBackend: BackendFeatures.StatusBars {
    public func setStatusBarHidden(ofWindow window: Window, to hidden: Bool) {
        let target = activity(of: window) ?? Self.activity
        guard let controller = target?.getWindow()?.getInsetsController() else { return }
        let statusBars = try! JavaClass<WindowInsetsType>(environment: Self.env).statusBars()
        if hidden {
            controller.hide(statusBars)
        } else {
            controller.show(statusBars)
        }
    }
}
// swiftlint:enable force_try
