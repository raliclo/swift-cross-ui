@_spi(Backends) import SwiftCrossUI
import AndroidKit
import SwiftJava

/// `onContinuousHover(perform:)` on Android: where the pointer is, and the meta state, on every
/// hover sample. It was `PointerHoverContainer.kt` until 2026-12-17; the steps are the same, moved
/// into Swift.
///
/// The same route as `HoverHooks` -- `dispatchHoverEvent`, because a listener would fall silent
/// over any clickable child -- but level-reported rather than edge-triggered: every
/// `ACTION_HOVER_MOVE` is a new position, which is the point. Positions are in points (pixels /
/// density), the unit SwiftCrossUI lays out in.
///
/// Android 上的 `onContinuousHover(perform:)`:每個 hover 取樣時指標的位置與 meta 狀態。2026-12-17 之前它是
/// `PointerHoverContainer.kt`;步驟相同、移到 Swift。走與 `HoverHooks` 相同的路——`dispatchHoverEvent`,因為 listener
/// 在任何可點擊的子元件上方會沉默——但每次都回報，而不是邊緣觸發：每個 `ACTION_HOVER_MOVE` 都是新位置。位置以點計
/// (像素 / density),也就是 SwiftCrossUI 排版的單位。
final class PointerHoverHooks: SwiftViewGroupHooks {
    /// What the action is told: whether the pointer is inside, its position in points, the meta state.
    /// 告訴 action 的內容：指標是否在內、以點計的位置、meta 狀態。
    typealias Action = (_ inside: Bool, _ x: Float, _ y: Float, _ metaState: Int32) -> Void

    private(set) var hooks: SwiftHooks = [.hover]

    private var changeAction: Action?
    private var inside = false
    private var pointX: Float = 0
    private var pointY: Float = 0
    private var metaState: Int32 = 0

    /// The touch hook runs only while there is an action: without one the Kotlin override
    /// returned what `super` did.
    /// 只有在有 action 時才設觸控 hook:沒有 action 時 Kotlin 覆寫回傳的就是 `super` 的結果。
    func setChangeAction(_ action: Action?, view: SwiftViewGroup) {
        changeAction = action
        let newHooks: SwiftHooks = action == nil ? [.hover] : [.hover, .dispatchTouch]
        if newHooks != hooks {
            hooks = newHooks
            view.setHooks(newHooks.rawValue)
        }
    }

    private func report() {
        changeAction?(inside, pointX, pointY, metaState)
    }

    private static func density(_ view: SwiftViewGroup) -> Float {
        AndroidBackend.cachedDensity ?? view.getResources().getDisplayMetrics().density
    }

    func hoverEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        switch event.getActionMasked() {
            case MotionEventAction.hoverEnter, MotionEventAction.hoverMove:
                let x = event.getX()
                let y = event.getY()
                // Outside the content shape the pointer has left, even inside the frame; the
                // change is reported once.
                // 在 content shape 之外，即使仍在 frame 內，指標也算已經離開；只回報一次變化。
                if !KotlinContentShapes.contains(view, x, y) {
                    if inside {
                        inside = false
                        report()
                    }
                } else {
                    let density = Self.density(view)
                    inside = true
                    pointX = x / density
                    pointY = y / density
                    metaState = event.getMetaState()
                    report()
                }
            case MotionEventAction.hoverExit:
                inside = false
                report()
            default:
                break
        }
        return view.superDispatchHoverEvent(event) || inside
    }

    /// A finger hovers by holding still for the system's long-press timeout
    /// (`ViewConfiguration.getLongPressTimeout()`: 400 ms by default, longer when the user sets
    /// the touch-and-hold delay in Accessibility); from then on, until it lifts, every move is
    /// reported, and the lift ends it. This matches the iPhone's 0.5 s hold, the same gesture on
    /// both phones. A mouse is left to `hoverEvent`, which already reports it. The touch still goes
    /// to the children first; the hold only watches.
    ///
    /// 手指靜止按住系統的長按逾時(`ViewConfiguration.getLongPressTimeout()`:預設 400 毫秒，使用者在無障礙設定裡
    /// 調整「觸控並按住的延遲」時會更長)即開始 hover;此後到放開為止，每次移動都回報，放開即結束。這與 iPhone 的 0.5 秒
    /// 按住相對應。滑鼠交給 `hoverEvent`,它已經會回報。觸控仍先送到子元件;按住只是在旁觀察。
    private var holding = false
    private var downX: Float = 0
    private var downY: Float = 0
    /// The posted hold, kept so the same object can be removed. It does not capture the view.
    /// 已排程的按住動作，保留下來才能移除同一個物件。它不捕獲 view。
    private var beginHold: Runnable?

    private func beginHoldRunnable() -> Runnable? {
        if let beginHold { return beginHold }
        let callback = SwiftCallback { [weak self] event, _ in
            if event == .run, let self {
                self.holding = true
                self.inside = true
                self.report()
            }
            return nil
        }
        beginHold = callback.as(Runnable.self)
        return beginHold
    }

    func dispatchTouchEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        let handled = view.superDispatchTouchEvent(event)
        guard changeAction != nil, event.getToolType(0) != toolTypeMouse else {
            return handled
        }
        switch event.getActionMasked() {
            case MotionEventAction.down:
                let x = event.getX()
                let y = event.getY()
                if KotlinContentShapes.contains(view, x, y) {
                    let density = Self.density(view)
                    downX = x
                    downY = y
                    pointX = x / density
                    pointY = y / density
                    metaState = event.getMetaState()
                    // swiftlint:disable:next force_try
                    let timeout = try! JavaClass<AndroidView.ViewConfiguration>().getLongPressTimeout()
                    _ = view.postDelayed(beginHoldRunnable(), Int64(timeout))
                }
            case MotionEventAction.move:
                let x = event.getX()
                let y = event.getY()
                if holding && !KotlinContentShapes.contains(view, x, y) {
                    // A held finger that slides off the content shape stops hovering.
                    // 按住的手指滑出 content shape 時，懸停即結束。
                    holding = false
                    inside = false
                    report()
                } else if holding {
                    let density = Self.density(view)
                    pointX = x / density
                    pointY = y / density
                    metaState = event.getMetaState()
                    report()
                } else {
                    // swiftlint:disable:next force_try
                    let configuration = try! JavaClass<AndroidView.ViewConfiguration>().get(view.getContext())
                    let slop = Double(configuration?.getScaledTouchSlop() ?? 0)
                    let dx = Double(x - downX)
                    let dy = Double(y - downY)
                    if (dx * dx + dy * dy).squareRoot() > slop {
                        _ = view.removeCallbacks(beginHold)
                    }
                }
            case MotionEventAction.up, MotionEventAction.cancel:
                _ = view.removeCallbacks(beginHold)
                if holding {
                    holding = false
                    inside = false
                    report()
                }
            default:
                break
        }
        // Keep receiving the gesture even when no child took the down.
        // 即使沒有子元件接下 down,也要繼續收到這個手勢。
        return true
    }

    /// `MotionEvent.TOOL_TYPE_MOUSE`.
    private let toolTypeMouse: Int32 = 3
}

extension AndroidBackend: BackendFeatures.PointerHover {
    public func createPointerHoverTarget(wrapping child: Widget) -> Widget {
        let container = SwiftViewGroup(Self.activity, hooks: PointerHoverHooks(), environment: Self.env)
        container.addView(child)
        return container.as(AndroidKit.View.self)!
    }

    public func updatePointerHoverTarget(
        _ target: Widget,
        environment: EnvironmentValues,
        action: @escaping (PointerHoverPhase) -> Void
    ) {
        guard let container = target.as(SwiftViewGroup.self),
            let hooks = container.hooksObject(as: PointerHoverHooks.self)
        else { return }
        // The values come with the call, so the action holds nothing of the container.
        // 數值隨呼叫一起送來，所以 action 不持有容器的任何東西。
        let report = { @MainActor (inside: Bool, x: Float, y: Float, metaState: Int32) in
            if inside {
                action(
                    .active(
                        location: SIMD2(Double(x), Double(y)),
                        modifiers: Self.modifiers(fromMetaState: metaState)))
            } else {
                action(.ended)
            }
        }
        let changeAction: PointerHoverHooks.Action?
        if environment.isEnabled {
            changeAction = { inside, x, y, metaState in
                MainActor.assumeIsolated { report(inside, x, y, metaState) }
            }
        } else {
            changeAction = nil
        }
        hooks.setChangeAction(changeAction, view: container)
    }
}
