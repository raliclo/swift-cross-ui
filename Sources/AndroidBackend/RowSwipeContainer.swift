import AndroidKit
@_spi(Backends) import SwiftCrossUI
import SwiftJava

/// Dragging a list row sideways, for
/// ``SwiftCrossUI/View/swipeActions(edge:allowsFullSwipe:content:)``.
///
/// `ListView` has no row actions, and `ItemTouchHelper`, which has a swipe,
/// belongs to `RecyclerView`. So the row's content sits in a container that takes
/// the touch once it has moved further sideways than up or down.
///
/// 將清單列往旁邊拖動。`ListView` 沒有列動作，而有滑動功能的 `ItemTouchHelper` 屬於 `RecyclerView`。因此列內容放在一個容器裡，
/// 當觸控橫向移動得比縱向多時由它接手。
extension AndroidBackend: BackendFeatures.RowSwipeGestures {
    public func createRowSwipeTarget(wrapping child: Widget) -> Widget {
        let container = SwiftViewGroup(
            Self.activity,
            hooks: RowSwipeHooks(),
            environment: Self.env
        )
        container.addView(child)
        return container.as(AndroidKit.View.self)!
    }

    public func updateRowSwipeTarget(
        _ target: Widget,
        environment: EnvironmentValues,
        shouldBegin: @escaping (Double) -> Bool,
        onChange: @escaping (Double) -> Void,
        onEnd: @escaping (Double, Bool) -> Void,
        onTap: @escaping () -> Bool
    ) {
        let hooks = target.as(SwiftViewGroup.self)!.hooksObject(as: RowSwipeHooks.self)!
        hooks.isEnabled = environment.isEnabled
        hooks.tracker.shouldBegin = shouldBegin
        hooks.tracker.onChange = onChange
        hooks.tracker.onEnd = onEnd
        hooks.tracker.onTap = onTap
    }
}

/// The touches of one row.
///
/// The container has to answer `true` to a press to be sent the moves after it,
/// and a `ListView` whose child took the press does not click that row. So a
/// press that ends without moving is handed to the list from here.
///
/// 一列的觸控。容器必須對按下回答 `true`,才會收到之後的移動；而子元件接下按壓後，`ListView` 就不會點擊該列。因此沒有移動
/// 就結束的按壓，由這裡交給清單。
final class RowSwipeHooks: SwiftViewGroupHooks {
    let hooks: SwiftHooks = [.measure, .layout, .layoutParams, .interceptTouch, .touch]

    private typealias Constants = GestureContainerConstants

    let tracker = RowSwipeTracker()
    var isEnabled = true

    private var downX: Float = 0
    private var downY: Float = 0
    private var density: Float = 1

    // MARK: Layout / 版面

    func measure(_ view: SwiftViewGroup, widthSpec: Int32, heightSpec: Int32) {
        view.measureChildren(widthSpec, heightSpec)
        view.setMeasured(Constants.resolveZero(widthSpec), Constants.resolveZero(heightSpec))
    }

    func layout(_ view: SwiftViewGroup, changed: Bool, left: Int32, top: Int32, right: Int32, bottom: Int32) {
        for index in 0..<view.getChildCount() {
            view.getChildAt(index)?.layout(0, 0, right - left, bottom - top)
        }
    }

    func defaultLayoutParams(_ view: SwiftViewGroup) -> AndroidKit.ViewGroup.LayoutParams? {
        AndroidKit.FrameLayout.LayoutParams(Constants.wrapContent, Constants.wrapContent)
            .as(AndroidKit.ViewGroup.LayoutParams.self)
    }

    // MARK: Touch / 觸控

    private func press(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) {
        downX = event.getX()
        downY = event.getY()
        density = view.getResources().getDisplayMetrics().density
        if let configuration = Constants.viewConfigurations.get(view.getContext()) {
            tracker.threshold = Double(Float(configuration.getScaledTouchSlop()) / density)
        }
        tracker.press()
        // Held until it is clear whose the touch is: a horizontal scroller around the
        // list has the same slop and would otherwise take every swipe first.
        // 在確定觸控歸誰之前先保留：清單外圍的水平捲動容器有相同的 slop,否則每次滑動都會先被它拿走。
        view.getParent()?.requestDisallowInterceptTouchEvent(true)
    }

    /// Whether the row has the touch now. / 觸控現在是否歸該列。
    private func move(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        let decision = tracker.move(
            dx: Double((event.getX() - downX) / density),
            dy: Double((event.getY() - downY) / density)
        )
        if decision == .refused {
            // The list's, or its scroller's; they see the next move.
            // 歸清單或其捲動容器所有；它們會看到下一次移動。
            view.getParent()?.requestDisallowInterceptTouchEvent(false)
        }
        return tracker.isFollowing
    }

    /// Sees the touches of a button inside the row before the button does, and
    /// takes them when they turn into a swipe.
    /// 在列中的按鈕之前看到它的觸控，當觸控變成滑動時接手。
    func interceptTouchEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        switch event.getActionMasked() {
            case Constants.actionDown:
                press(view, event)
                return false
            case Constants.actionMove:
                return move(view, event)
            default:
                return false
        }
    }

    func touchEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        switch event.getActionMasked() {
            case Constants.actionMove:
                _ = move(view, event)
            case Constants.actionUp:
                // A press that went anywhere but sideways is neither a tap nor a
                // swipe; `release` is false for it too. / 往橫向以外移動的按壓既不是點擊也不是滑動；`release` 對它也回傳 false。
                let isTap = abs(event.getX() - downX) <= slop && abs(event.getY() - downY) <= slop
                if !tracker.release(), isTap { clickRow(view) }
            case Constants.actionCancel:
                tracker.cancel()
            default:
                break
        }
        return true
    }

    private var slop: Float { Float(tracker.threshold) * density }

    /// Clicks this row the way `ListView` does for a touch it kept.
    /// 以 `ListView` 對它自己留住的觸控所用的方式點擊這一列。
    private func clickRow(_ view: SwiftViewGroup) {
        guard isEnabled, let row = view.as(AndroidKit.View.self) else { return }
        var ancestor = view.getParent()
        while let parent = ancestor?.as(AndroidKit.View.self) {
            if let list = parent.as(AndroidKit.AdapterView.self) {
                let position = list.getPositionForView(row)
                guard position >= 0 else { return }
                _ = list.performItemClick(row, position, Int64(position))
                return
            }
            ancestor = parent.getParent()
        }
    }
}

extension AndroidKit.AdapterView {
    @JavaMethod
    func getPositionForView(_ view: AndroidKit.View?) -> Int32

    @JavaMethod
    func performItemClick(_ view: AndroidKit.View?, _ position: Int32, _ id: Int64) -> Bool
}
