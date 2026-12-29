import AndroidKit
@_spi(Backends) import SwiftCrossUI
import SwiftJava

extension AndroidBackend: BackendFeatures.ReorderGestures {
    public func createReorderTarget(wrapping child: Widget) -> Widget {
        let container = SwiftViewGroup(
            Self.activity,
            hooks: ReorderHooks(),
            environment: Self.env
        )
        container.addView(child)
        return container.as(AndroidKit.View.self)!
    }

    public func updateReorderTarget(
        _ target: Widget,
        environment: EnvironmentValues,
        shouldBegin: @escaping (SIMD2<Double>, SIMD2<Double>) -> Bool,
        onMove: @escaping (SIMD2<Double>) -> Void,
        onEnd: @escaping (Bool) -> Void
    ) {
        let hooks = target.as(SwiftViewGroup.self)!.hooksObject(as: ReorderHooks.self)!
        hooks.tracker.shouldBegin = shouldBegin
        hooks.tracker.onMove = onMove
        hooks.tracker.onEnd = onEnd
    }

    public func scrollForReordering(
        in target: Widget,
        at location: SIMD2<Double>
    ) -> SIMD2<Double>? {
        let container = target.as(SwiftViewGroup.self)!
        return container.hooksObject(as: ReorderHooks.self)!.scroll(at: location, in: container)
    }
}

/// Long presses around the items. The press is only watched until it has been held long
/// enough; from then on every move is taken from the child, which gets an ACTION_CANCEL, and
/// no scroll view around may take it. A mouse starts by moving.
///
/// 圍繞各項目的長按。在按住夠久之前只是觀察這次按壓；之後每次移動都會從子元件手上取走(它會收到 ACTION_CANCEL),外圍的捲動視圖也不得取走。
/// 滑鼠則以移動開始。
final class ReorderHooks: SwiftViewGroupHooks {
    let hooks: SwiftHooks = [.measure, .layout, .layoutParams, .interceptTouch, .touch]

    private typealias Constants = GestureContainerConstants

    let tracker = ReorderTracker()
    private var density: Float = 1
    private var longPress: JavaLang.Runnable?
    private var weakView: JavaWeakReference?

    // MARK: Layout / 排版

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
        density = view.getResources().getDisplayMetrics().density
        if let configuration = Constants.viewConfigurations.get(view.getContext()) {
            tracker.threshold = Double(Float(configuration.getScaledTouchSlop()) / density)
        }
        let isMouse = event.getToolType(0) == 3  // MotionEvent.TOOL_TYPE_MOUSE
        tracker.press(at: location(event), needsHold: !isMouse)
        stopWaiting(view)
        if !isMouse {
            _ = view.postDelayed(
                longPressRunnable(view),
                Int64(Constants.viewConfigurations.getLongPressTimeout())
            )
        }
    }

    private func move(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        switch tracker.move(to: location(event)) {
            case .claimed:
                view.getParent()?.requestDisallowInterceptTouchEvent(true)
            case .refused:
                stopWaiting(view)
            case .undecided, .following:
                break
        }
        return tracker.isFollowing
    }

    private func location(_ event: AndroidView.MotionEvent) -> SIMD2<Double> {
        SIMD2(Double(event.getX() / density), Double(event.getY() / density))
    }

    func interceptTouchEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        switch event.getActionMasked() {
            case Constants.actionDown:
                press(view, event)
                return false
            case Constants.actionMove:
                return move(view, event)
            case Constants.actionUp:
                stopWaiting(view)
                // Let go without a move after the hold: nothing else may act on the press.
                // 按住之後未移動就放開：其他東西不得對這次按壓行動。
                return tracker.release()
            case Constants.actionCancel:
                stopWaiting(view)
                tracker.cancel()
                return false
            default:
                return false
        }
    }

    func touchEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        switch event.getActionMasked() {
            case Constants.actionMove:
                _ = move(view, event)
            case Constants.actionUp:
                stopWaiting(view)
                tracker.release()
            case Constants.actionCancel:
                stopWaiting(view)
                tracker.cancel()
            default:
                break
        }
        return true
    }

    private func stopWaiting(_ view: SwiftViewGroup) {
        if let longPress { _ = view.removeCallbacks(longPress) }
    }

    /// Holds its view weakly: the message queue keeps it until it runs.
    /// 以弱參考持有其 view:訊息佇列會保留它直到執行。
    private func longPressRunnable(_ view: SwiftViewGroup) -> JavaLang.Runnable? {
        if let longPress { return longPress }
        weakView = JavaWeakReference(view)
        let callback = SwiftCallback { [weak self] event, _ in
            guard event == .run, let self,
                let view = self.weakView?.get()?.as(AndroidKit.View.self),
                self.tracker.hold()
            else { return nil }
            view.getParent()?.requestDisallowInterceptTouchEvent(true)
            _ = view.performHapticFeedback(0)  // HapticFeedbackConstants.LONG_PRESS
            return nil
        }
        longPress = callback.as(JavaLang.Runnable.self)
        return longPress
    }

    // MARK: Scrolling / 捲動

    func scroll(at location: SIMD2<Double>, in container: SwiftViewGroup) -> SIMD2<Double>? {
        guard let target = container.as(AndroidKit.View.self) else { return nil }
        let point = SIMD2(Float(location.x) * density, Float(location.y) * density)
        let size = SIMD2(Float(target.getWidth()), Float(target.getHeight()))
        guard size.x > 0, size.y > 0 else { return nil }

        // Inside: the views under the pointer, innermost first, each with the pointer's place
        // in it. Dragged out of the target, the pointer counts as at its nearest point.
        // 內部：指標之下的各 view,最內層在前，並附上指標在其中的位置。指標被拖出目標時，視為位於最近之點。
        var inside: [(view: AndroidKit.View, point: SIMD2<Float>)] = []
        var probe = SIMD2(min(max(point.x, 0), size.x - 1), min(max(point.y, 0), size.y - 1))
        var actual = point
        var group = container.as(AndroidKit.ViewGroup.self)
        while let current = group {
            group = nil
            for index in (0..<current.getChildCount()).reversed() {
                guard let child = current.getChildAt(index) else { continue }
                let origin = SIMD2(
                    Float(child.getLeft() - current.getScrollX()),
                    Float(child.getTop() - current.getScrollY())
                )
                let local = probe - origin
                guard local.x >= 0, local.y >= 0, local.x < Float(child.getWidth()),
                    local.y < Float(child.getHeight()), Self.canHaveScrollers(child)
                else { continue }
                probe = local
                actual -= origin
                inside.insert((child, actual), at: 0)
                group = child.as(AndroidKit.ViewGroup.self)
                break
            }
        }
        for (view, point) in inside where scroll(view, at: point) != nil { return location }

        var outer = point
        var child = target
        while let parent = child.getParent()?.as(AndroidKit.View.self) {
            outer += SIMD2(
                Float(child.getLeft() - parent.getScrollX()),
                Float(child.getTop() - parent.getScrollY())
            )
            if let moved = scroll(parent, at: outer) {
                // The finger stays; content scrolled by `moved` puts it that much further on.
                // 手指不動；內容捲動了 `moved`,就等於手指在內容中前進了那麼多。
                return location
                    + SIMD2(Double(moved.x / density), Double(moved.y / density))
            }
            child = parent
        }
        return nil
    }

    /// The picture of the lifted item lies over everything else. / 被拿起項目的圖像位於其他一切之上。
    private static func canHaveScrollers(_ view: AndroidKit.View) -> Bool {
        view.as(AndroidKit.ViewGroup.self) != nil
    }

    /// Scrolls one view near its edges. Returns how far, in pixels; `nil` when it cannot move.
    /// 在靠近邊緣時捲動一個 view。回傳捲動了多少像素；無法移動時為 `nil`。
    private func scroll(_ view: AndroidKit.View, at point: SIMD2<Float>) -> SIMD2<Float>? {
        func step(_ position: Float, _ length: Int32) -> Int32 {
            Int32(
                Float(
                    ReorderAutoScroll.step(
                        at: Double(position / density), in: Double(Float(length) / density)
                    )
                ) * density
            )
        }
        var across = step(point.x, view.getWidth())
        var down = step(point.y, view.getHeight())
        if across != 0, !view.canScrollHorizontally(across) { across = 0 }
        if down != 0, !view.canScrollVertically(down) { down = 0 }
        guard across != 0 || down != 0 else { return nil }
        if let list = view.as(AndroidKit.AbsListView.self) {
            guard down != 0 else { return nil }
            list.scrollListBy(down)
            return SIMD2(0, Float(down))
        }
        let before = SIMD2(view.getScrollX(), view.getScrollY())
        // ScrollView keeps the offset between its ends. / ScrollView 會把位移限制在兩端之間。
        view.scrollBy(across, down)
        let moved = SIMD2(view.getScrollX(), view.getScrollY()) &- before
        return moved == .zero ? nil : SIMD2(Float(moved.x), Float(moved.y))
    }
}
