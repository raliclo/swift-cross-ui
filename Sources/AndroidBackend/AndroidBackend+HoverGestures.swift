@_spi(Backends) import SwiftCrossUI
import AndroidKit
import SwiftJava

/// The Kotlin `ContentShapes` object's hit test, for the hover hooks.
/// Kotlin `ContentShapes` 物件的命中判斷，給懸停 hooks 使用。
@JavaClass("dev.swiftcrossui.androidbackend.ContentShapes")
class KotlinContentShapes: JavaObject {}

extension JavaClass<KotlinContentShapes> {
    @JavaStaticMethod
    func contains(_ view: AndroidKit.View?, _ x: Float, _ y: Float) -> Bool
}

extension KotlinContentShapes {
    /// Looked up once: hover hooks ask on every pointer sample.
    /// 只查找一次：懸停 hooks 在每個指標取樣時都會問。
    nonisolated(unsafe) private static var javaClass: JavaClass<KotlinContentShapes>?

    /// Whether (x, y), in `view`'s pixels, is inside its content shape (or it has none).
    /// (x, y)(`view` 的像素座標)是否在它的 content shape 之內(沒有 shape 時為是)。
    static func contains(_ view: AndroidKit.View, _ x: Float, _ y: Float) -> Bool {
        // swiftlint:disable:next force_try
        let javaClass = Self.javaClass ?? (try! JavaClass<KotlinContentShapes>())
        Self.javaClass = javaClass
        return javaClass.contains(view, x, y)
    }
}

/// `MotionEvent` action values the hover and touch hooks compare against.
/// 懸停與觸控 hooks 比對的 `MotionEvent` action 值。
enum MotionEventAction {
    static let down: Int32 = 0
    static let up: Int32 = 1
    static let move: Int32 = 2
    static let cancel: Int32 = 3
    static let hoverMove: Int32 = 7
    static let hoverEnter: Int32 = 9
    static let hoverExit: Int32 = 10
}

/// `onHover(perform:)` on Android: a `SwiftViewGroup` with the hover hook. It was
/// `HoverContainer.kt` until 2026-12-17; the steps are the same, moved into Swift.
///
/// Without this conformance `OnHoverModifier`'s `@CastBackend` expands to `fatalError`, so
/// `.onHover` would kill the process on Android rather than go unhandled.
///
/// Android does have hover. It arrives as three `MotionEvent` actions -- `ACTION_HOVER_ENTER`,
/// `ACTION_HOVER_MOVE` and `ACTION_HOVER_EXIT` -- on a stream separate from the touch stream, and
/// it is produced by a mouse, by a stylus held within detection range, and by an accessibility
/// explore-by-touch pass. On a phone with no mouse nothing is delivered, so the closure is never
/// called: a pointer that is never over the view is not a missing feature.
///
/// **Why a wrapper and not `View.setOnHoverListener`.** The listener is consulted only inside
/// `View.dispatchHoverEvent`, which `ViewGroup` overrides: a `ViewGroup` walks its children first
/// and only falls through to its own listener when no child handled the event, and
/// `View.onHoverEvent` returns true for any clickable view, which every `Button` is. A listener on
/// a wrapper around a button would go quiet exactly where the pointer is. Overriding
/// `dispatchHoverEvent` runs before that fork.
///
/// `superDispatchHoverEvent(event) || hovering`, so a container that is hovered reports itself as
/// having handled the event: the parent keeps its hovered children in a list and synthesises the
/// `ACTION_HOVER_EXIT` from it, and a child that always answers false is not reliably kept there --
/// the symptom is a hover that turns on and never turns off.
///
/// The two actions are Swift closures held here; they do not capture the view, so nothing holds
/// the view from Swift.
///
/// Not handled, and shared with the other backends: a view removed from the window while the
/// pointer is inside it gets no exit, so its last reported state stays `true`. `NSTrackingArea`
/// behaves the same way in `AppKitBackend`.
///
/// Android 上的 `onHover(perform:)`:一個帶懸停 hook 的 `SwiftViewGroup`。2026-12-17 之前它是 `HoverContainer.kt`;
/// 步驟相同、移到 Swift。少了此 conformance,`OnHoverModifier` 的 `@CastBackend` 會展開為 `fatalError`。Android 確實
/// 有 hover:以 `ACTION_HOVER_ENTER`、`ACTION_HOVER_MOVE` 與 `ACTION_HOVER_EXIT` 三種 action 走與觸控分離的串流，
/// 產生者為滑鼠、偵測範圍內的觸控筆與無障礙的 explore-by-touch;沒有滑鼠的手機收不到任何事件,closure 永遠不會被呼叫。
/// **為何用外層容器而非 `View.setOnHoverListener`。** 那個 listener 只在 `View.dispatchHoverEvent` 中被查詢，而
/// `ViewGroup` 覆寫了它：先走訪子元件，沒有子元件處理時才落到自己的 listener;`View.onHoverEvent` 對任何可點擊的 view
/// 都回傳 true,每顆 `Button` 都是。掛在按鈕外層的 listener 會恰好在指標所在之處沉默。覆寫 `dispatchHoverEvent` 在那個
/// 分岔之前執行。使用 `superDispatchHoverEvent(event) || hovering`,讓正被懸停的容器回報自己已處理：父 `ViewGroup`
/// 以被懸停子元件的清單合成 `ACTION_HOVER_EXIT`,總是回答 false 的子元件不會被可靠地留在清單中，症狀是懸停打開後再也
/// 關不掉。兩個 action 是存在這裡的 Swift closure,不捕獲 view。此處未處理、且與其他 backend 共通：指標仍在其內時被移出
/// 視窗的 view 收不到 exit,最後回報的狀態停在 `true`;`AppKitBackend` 的 `NSTrackingArea` 也一樣。
final class HoverHooks: SwiftViewGroupHooks {
    let hooks: SwiftHooks = [.hover]

    var enterAction: (() -> Void)?
    var exitAction: (() -> Void)?

    private var hovering = false

    // ACTION_HOVER_MOVE is treated as an enter as well as ACTION_HOVER_ENTER, and that is not
    // belt-and-braces. The touch stream interrupts hover: pressing a mouse button sends
    // ACTION_HOVER_EXIT immediately before ACTION_DOWN, so a click reports false and the pointer is
    // still over the view when the moves resume. Only ACTION_HOVER_ENTER after that would leave
    // the state stuck at false for the rest of the gesture.
    // ACTION_HOVER_MOVE 與 ACTION_HOVER_ENTER 一樣被視為進入，並非多此一舉。觸控串流會中斷 hover:按下滑鼠按鍵會在
    // ACTION_DOWN 之前立即送出 ACTION_HOVER_EXIT,所以一次點擊會回報 false,而 move 恢復時指標仍在 view 之上;若此後
    // 只認 ACTION_HOVER_ENTER,狀態會在該手勢其餘期間卡在 false。
    func hoverEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        switch event.getActionMasked() {
            case MotionEventAction.hoverEnter, MotionEventAction.hoverMove:
                // Inside only where the content shape is: a move from the shape to a corner of the
                // frame is an exit, and back an entry.
                // 只有在 content shape 之處才算在內：從形狀移到 frame 的角落即為離開，移回來則為進入。
                setHovering(KotlinContentShapes.contains(view, event.getX(), event.getY()))
            case MotionEventAction.hoverExit:
                setHovering(false)
            default:
                break
        }
        return view.superDispatchHoverEvent(event) || hovering
    }

    // Edge-triggered. SwiftCrossUI calls commit on every update, and a hover that re-reported true
    // on every ACTION_HOVER_MOVE would run the caller's closure once per pointer sample.
    // 邊緣觸發。SwiftCrossUI 每次更新都會呼叫 commit,每個 ACTION_HOVER_MOVE 都重新回報 true 的懸停，會讓呼叫端的
    // closure 依指標取樣頻率反覆執行。
    private func setHovering(_ newValue: Bool) {
        guard newValue != hovering else { return }
        hovering = newValue
        (newValue ? enterAction : exitAction)?()
    }
}

extension AndroidBackend: BackendFeatures.HoverGestures {
    public func createHoverTarget(wrapping child: Widget) -> Widget {
        let container = SwiftViewGroup(Self.activity, hooks: HoverHooks(), environment: Self.env)
        container.addView(child)
        return container.as(AndroidKit.View.self)!
    }

    public func updateHoverTarget(
        _ hoverTarget: Widget,
        environment: EnvironmentValues,
        action: @escaping (Bool) -> Void
    ) {
        guard let hooks = hoverTarget.as(SwiftViewGroup.self)?.hooksObject(as: HoverHooks.self)
        else { return }

        // The check is inside the closure rather than around the assignment,
        // which is what GtkBackend and WinUIBackend both do. Clearing the
        // actions instead would leave the edge detector in `HoverHooks` holding
        // whatever it last saw, so a view disabled while the pointer was inside
        // it would report the exit late -- on the next enter -- rather than not
        // at all.
        //
        // 此檢查放在 closure 之內而非包在指派之外,GtkBackend 與 WinUIBackend 兩者都是這樣做的。
        // 若改為清空這兩個 action,`HoverHooks` 的邊緣偵測器就會停留在它最後看到的狀態，於是一個「在
        // 指標仍在其內時被停用」的 view 會延遲回報離開——延到下一次進入時——而不是完全不回報。
        let isEnabled = environment.isEnabled

        hooks.enterAction = {
            guard isEnabled else { return }
            action(true)
        }

        hooks.exitAction = {
            guard isEnabled else { return }
            action(false)
        }
    }
}
