import AndroidGraphics
import AndroidKit
import SwiftJava

/// A scroll reported to the view rather than performed by a scroll container: the hooks of the
/// `SwiftViewGroup` that `createScrollGestureTarget` returns. It was `ScrollGestureContainer.kt`
/// until 2026-12-17; the steps are the same, moved into Swift.
///
/// **Two input paths, because Android has two and they are not the same event.** A mouse or an
/// external trackpad sends `ACTION_SCROLL` as a generic motion event with `AXIS_VSCROLL` in notches;
/// a finger sends an ordinary touch stream. `GestureDetector.onScroll` would cover the second, and
/// it is not used: it needs an `OnTouchListener` or a `dispatchTouchEvent` override to be fed, and
/// a view's one `OnTouchListener` slot is already contended for by `ButtonPressState` and
/// `.onTapGesture(.secondary)`. A container of its own has no such contention.
///
/// **A one-finger drag, not two.** UIKitBackend made the same choice: the action file runner drags
/// with one finger, and Android's synthesiser spells `scroll` as a single-contact drag
/// (`AndroidSynthesiser.scroll`), so a two-contact requirement would make the verb undrivable here.
///
/// **Points, not pixels.** `ScrollGestureValue` is in points and a `MotionEvent` in pixels;
/// AndroidBackend lays out in points times the density (P72's `.frame(width: 340, height: 240)` is
/// 892 x 630 pixels at 2.625), so raw `event.x` would read as an over-sensitive gesture rather than
/// a unit mistake. The density and the touch slop are read on each ACTION_DOWN and kept for the
/// gesture.
///
/// **JNI per touch event, by reading the code (2026-12-17).** A MOVE that the child still holds
/// passes through `onInterceptTouchEvent`: the hook call, `getActionMasked`, `getX` and `getY`, 4
/// calls where the Kotlin class made none. A MOVE of the scroll itself reaches `onTouchEvent` with
/// the same 4, and the values go to `onChange` without crossing back; the Kotlin class made 1 call
/// (`SwiftAction`) and Swift then read five properties, 6 in all.
///
/// 一次「回報給 view」而不是「由捲動容器自己執行」的捲動:`createScrollGestureTarget` 所回傳之 `SwiftViewGroup` 的 hooks。
/// 2026-12-17 之前它是 `ScrollGestureContainer.kt`;步驟相同、移到 Swift。
///
/// **兩條輸入路徑，因為 Android 有兩條，而它們不是同一種事件。** 滑鼠或外接觸控板以 generic motion 事件送出 `ACTION_SCROLL`,
/// `AXIS_VSCROLL` 以「格」為單位;手指送的是一般的觸控事件串。`GestureDetector.onScroll` 能涵蓋第二種，而此處沒有用它：它需要
/// `OnTouchListener` 或 `dispatchTouchEvent` 覆寫來餵它，而 view 唯一的 `OnTouchListener` 插槽已經被 `ButtonPressState` 與
/// `.onTapGesture(.secondary)` 搶著用。自己的容器沒有這個爭用。
///
/// **單指拖曳，不是雙指。** UIKitBackend 做了同樣的選擇：動作檔的 runner 用一根手指拖曳,Android 的 synthesiser 也把 `scroll`
/// 寫成單一接觸點的拖曳(`AndroidSynthesiser.scroll`),要求兩個接觸點會讓那個動作在此無法被驅動。
///
/// **點，不是像素。** `ScrollGestureValue` 以點為單位,`MotionEvent` 是像素;AndroidBackend 的排版是「點乘上 density」(P72 的
/// `.frame(width: 340, height: 240)` 在 2.625 下是 892 x 630 像素),直接回報 `event.x` 看起來會像手勢太敏感，而不像單位錯誤。
/// density 與 touch slop 在每次 ACTION_DOWN 時讀取，沿用到手勢結束。
///
/// **每個觸控事件的 JNI 次數(2026-12-17 讀程式碼得出)。** 子元件仍持有觸控時的 MOVE 會經過 `onInterceptTouchEvent`:hook 呼叫、
/// `getActionMasked`、`getX` 與 `getY`,共 4 次,Kotlin 類別則是 0 次。捲動本身的 MOVE 以同樣的 4 次抵達 `onTouchEvent`,數值直接
/// 交給 `onChange`、不再跨回去;Kotlin 類別是 1 次(`SwiftAction`)之後 Swift 再讀五個屬性，共 6 次。
final class ScrollGestureHooks: SwiftViewGroupHooks {
    let hooks: SwiftHooks = [.measure, .layout, .layoutParams, .interceptTouch, .touch, .genericMotion]

    private typealias Constants = GestureContainerConstants

    /// Called with each change and at the end; nil while the view is disabled.
    /// 每次變化與結束時呼叫;view 停用時為 nil。
    var onChange: ((ScrollGestureHooks) -> Void)?
    var onEnd: ((ScrollGestureHooks) -> Void)?

    private(set) var deltaX: Float = 0
    private(set) var deltaY: Float = 0
    private(set) var travelX: Float = 0
    private(set) var travelY: Float = 0
    /// True for a finger, false for a notched wheel. 手指為 true,一格一格的滾輪為 false。
    private(set) var isPrecise = true

    private var lastX: Float = 0
    private var lastY: Float = 0
    private var downX: Float = 0
    private var downY: Float = 0
    private var tracking = false
    private var density: Float = 1
    private var touchSlop: Float = 0

    /// The long-press runnable, made on the first press; it reaches the view weakly, because the
    /// view holds this object. / 長按的 runnable,於第一次按下時建立；它以弱參照找到 view,因為 view 持有本物件。
    private var longPress: JavaLang.Runnable?
    private var weakView: JavaWeakReference?

    // MARK: Measure and layout, as a plain ViewGroup that fills itself with its child

    func measure(_ view: SwiftViewGroup, widthSpec: Int32, heightSpec: Int32) {
        view.measureChildren(widthSpec, heightSpec)
        view.setMeasured(Constants.resolveZero(widthSpec), Constants.resolveZero(heightSpec))
    }

    func layout(_ view: SwiftViewGroup, changed: Bool, left: Int32, top: Int32, right: Int32, bottom: Int32) {
        for index in 0..<view.getChildCount() {
            view.getChildAt(index)?.layout(0, 0, right - left, bottom - top)
        }
    }

    /// WRAP_CONTENT, what a plain ViewGroup gave a child added without layout params.
    /// WRAP_CONTENT,即單純 ViewGroup 給未帶 layout params 之子元件的值。
    func defaultLayoutParams(_ view: SwiftViewGroup) -> AndroidKit.ViewGroup.LayoutParams? {
        AndroidKit.FrameLayout.LayoutParams(Constants.wrapContent, Constants.wrapContent)
            .as(AndroidKit.ViewGroup.LayoutParams.self)
    }

    // MARK: Touch

    private func beginGesture(_ view: SwiftViewGroup, x: Float, y: Float) {
        lastX = x
        lastY = y
        downX = x
        downY = y
        travelX = 0
        travelY = 0
        deltaX = 0
        deltaY = 0
        isPrecise = true
        // Not a scroll until the finger has travelled past the slop: a finger at rest produced a
        // stream of zero-delta changes. / 手指移動超過 slop 之前不算捲動：一根靜止的手指曾產生一連串為零的變化。
        tracking = false
        density = view.getResources().getDisplayMetrics().density
        let configuration = Constants.viewConfigurations.get(view.getContext())!
        touchSlop = Float(configuration.getScaledTouchSlop())
    }

    private func pastSlop(x: Float, y: Float) -> Bool {
        abs(x - downX) > touchSlop || abs(y - downY) > touchSlop
    }

    /// **Takes the touch only once it has MOVED past the touch slop.** Returning true for every
    /// event kept the child from ever seeing a touch: P72's context menu -- a long-click listener on
    /// the mesh view this container wraps -- could not be raised, and a stationary press counted as
    /// 31 scroll changes of zero. Until the finger travels, the child keeps the touch; a drag past
    /// the slop is taken from it (it gets ACTION_CANCEL). A child that wants no touches sends
    /// ACTION_DOWN straight to `touchEvent` below.
    ///
    /// **只在觸控「移動」超過 touch slop 之後才把它拿走。** 對每個事件都回傳 true 曾讓子元件完全收不到觸控:P72 的 context menu
    /// (本容器所包住之 mesh view 上的長按 listener)叫不出來，一次靜止的按壓還被算成 31 次為零的捲動變化。手指移動之前觸控歸子元件;
    /// 超過 slop 的拖曳會從子元件手上拿走(它收到 ACTION_CANCEL)。完全不收觸控的子元件會把 ACTION_DOWN 直接交給下面的 `touchEvent`。
    func interceptTouchEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        switch event.getActionMasked() {
            case Constants.actionDown:
                beginGesture(view, x: event.getX(), y: event.getY())
                return false
            case Constants.actionMove:
                guard pastSlop(x: event.getX(), y: event.getY()) else { return false }
                view.getParent()?.requestDisallowInterceptTouchEvent(true)
                tracking = true
                return true
            default:
                return false
        }
    }

    func touchEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        switch event.getActionMasked() {
            case Constants.actionDown:
                // A scrolling ancestor takes this gesture at eight dp of travel unless told not to;
                // `ContinuousGestureHooks` carries the measurement that found it.
                // 除非明講，否則會捲動的祖先會在八個 dp 的位移處奪走這個手勢；那次量測記在 `ContinuousGestureHooks`。
                view.getParent()?.requestDisallowInterceptTouchEvent(true)
                beginGesture(view, x: event.getX(), y: event.getY())
                _ = view.postDelayed(
                    longPressRunnable(view),
                    Int64(Constants.viewConfigurations.getLongPressTimeout())
                )
            case Constants.actionMove:
                let x = event.getX()
                let y = event.getY()
                if !tracking {
                    if !pastSlop(x: x, y: y) { return true }
                    _ = view.removeCallbacks(longPress)
                    tracking = true
                }
                // **The sign is the content's, not the finger's.** `ScrollGestureValue` defines
                // delta.y positive as moving FORWARD through the content, and dragging a finger UP
                // moves forward -- so the delta is last minus current.
                // **符號依循內容，不依循手指。** `ScrollGestureValue` 定義 delta.y 為正即「在內容中向前」,而把手指往上拖就是
                // 向前——因此差值是「上一個減目前」。
                deltaX = (lastX - x) / density
                deltaY = (lastY - y) / density
                lastX = x
                lastY = y
                travelX += deltaX
                travelY += deltaY
                onChange?(self)
            case Constants.actionUp, Constants.actionCancel:
                if let longPress { _ = view.removeCallbacks(longPress) }
                if tracking {
                    tracking = false
                    deltaX = 0
                    deltaY = 0
                    onEnd?(self)
                }
            default:
                break
        }
        return true
    }

    /// **A press held still for the long-press timeout goes to the nearest ancestor that takes long
    /// clicks.** This container consumes the touch, so an ancestor's long-click listener -- P72's
    /// `.contextMenu`, applied outside `.onScrollGesture` -- would otherwise never see one.
    /// **靜止按住到長按逾時的按壓，交給最近一個接受長按的祖先。** 本容器會吃掉觸控，因此祖先上的長按 listener(P72 套在
    /// `.onScrollGesture` 外面的 `.contextMenu`)否則永遠收不到。
    private func longPressRunnable(_ view: SwiftViewGroup) -> JavaLang.Runnable? {
        if let longPress { return longPress }
        weakView = JavaWeakReference(view)
        let callback = SwiftCallback { [weak self] event, _ in
            guard event == .run, let view = self?.weakView?.get()?.as(AndroidKit.View.self) else {
                return nil
            }
            var ancestor = view.getParent()
            while let parent = ancestor?.as(AndroidKit.View.self) {
                if parent.isLongClickable() {
                    _ = parent.performLongClick()
                    break
                }
                ancestor = parent.getParent()
            }
            return nil
        }
        longPress = callback.as(JavaLang.Runnable.self)
        return longPress
    }

    /// **The wheel.** Each notch is a scroll of its own: a change and then an end -- the shape
    /// AppKitBackend reached, because a wheel sends no phases. Handled after the children and any
    /// generic-motion listener have declined the event, where `onGenericMotionEvent` ran.
    /// AXIS_VSCROLL is positive when the wheel turns away from the user, which moves content
    /// BACKWARD, so it is negated; the scroll factors turn notches into pixels as Android's own
    /// scroll views do.
    ///
    /// **滾輪。** 每一格都是一次獨立的捲動:一次 change,然後一次 end——AppKitBackend 得到的同一個形狀，因為滾輪不送 phase。在子元件
    /// 與 generic motion listener 都不接之後處理，也就是 `onGenericMotionEvent` 原本執行的位置。AXIS_VSCROLL 在滾輪往遠離使用者的
    /// 方向轉時為正，那是在內容中向後，因此取負號;scroll factor 把「格」換算成像素，與 Android 自家捲動視圖相同。
    func genericMotionEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        if view.superDispatchGenericMotionEvent(event) { return true }
        guard event.getActionMasked() == Constants.actionScroll, let onChange else { return false }
        let configuration = Constants.viewConfigurations.get(view.getContext())!
        let density = view.getResources().getDisplayMetrics().density
        deltaY =
            -event.getAxisValue(Constants.axisVScroll)
            * configuration.getScaledVerticalScrollFactor() / density
        deltaX =
            event.getAxisValue(Constants.axisHScroll)
            * configuration.getScaledHorizontalScrollFactor() / density
        travelX = deltaX
        travelY = deltaY
        isPrecise = false
        onChange(self)
        deltaX = 0
        deltaY = 0
        onEnd?(self)
        return true
    }
}
