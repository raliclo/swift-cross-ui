import AndroidKit
import Foundation
import SwiftJava

/// Recognises one of drag, magnify or rotate, and reports it to Swift: the hooks of the
/// `SwiftViewGroup` that the drag, magnify and rotate targets are. It was
/// `ContinuousGestureContainer.kt` until 2026-12-17; the steps are the same, moved into Swift.
///
/// **Rotation is done by hand because Android has no detector for it.** It ships `GestureDetector`
/// and `ScaleGestureDetector`, and nothing for rotation, so the two-finger angle is computed here.
/// That absence is why `BackendFeatures` declares three protocols rather than one.
///
/// **Only the drag converts pixels to points** (see `ScrollGestureHooks`); a magnification is a
/// ratio of two spans and a rotation an angle, and both cancel the units out.
///
/// **JNI per touch event, by reading the code (2026-12-17).** `onInterceptTouchEvent` answers true
/// on ACTION_DOWN, after which ViewGroup does not ask again for the gesture, so a MOVE costs the
/// `onTouchEvent` hook, `getActionMasked`, and `getX` and `getY` for a drag (4 calls) or
/// `getPointerCount` and four coordinates for magnify and rotate (7). The Kotlin class made 1 call
/// (`SwiftAction`) and Swift then read two to four properties back.
///
/// 辨識拖曳、縮放或旋轉三者之一，並回報給 Swift:拖曳、縮放與旋轉目標所用之 `SwiftViewGroup` 的 hooks。2026-12-17 之前它是
/// `ContinuousGestureContainer.kt`;步驟相同、移到 Swift。
///
/// **旋轉是手寫的，因為 Android 沒有對應的偵測器。** 它提供 `GestureDetector` 與 `ScaleGestureDetector`,旋轉什麼都沒有，因此
/// 兩指之間的角度在此計算。那個缺席正是 `BackendFeatures` 宣告三個協定而非一個的原因。
///
/// **只有拖曳把像素換算成點**(見 `ScrollGestureHooks`);縮放是兩個 span 的比值、旋轉是一個角度，兩者都把單位約掉了。
///
/// **每個觸控事件的 JNI 次數(2026-12-17 讀程式碼得出)。** `onInterceptTouchEvent` 在 ACTION_DOWN 時回答 true,之後 ViewGroup
/// 在這次手勢中不再詢問，所以一次 MOVE 的代價是 `onTouchEvent` hook、`getActionMasked`,拖曳再加 `getX` 與 `getY`(4 次),
/// 縮放與旋轉再加 `getPointerCount` 與四個座標(7 次)。Kotlin 類別是 1 次(`SwiftAction`),之後 Swift 再讀回二到四個屬性。
final class ContinuousGestureHooks: SwiftViewGroupHooks {
    enum Kind {
        case drag, magnify, rotate
    }

    let hooks: SwiftHooks = [.measure, .layout, .layoutParams, .interceptTouch, .touch]

    private typealias Constants = GestureContainerConstants

    let kind: Kind

    /// Called with each change and at the end; nil while the view is disabled.
    /// 每次變化與結束時呼叫;view 停用時為 nil。
    var onChange: ((ContinuousGestureHooks) -> Void)?
    var onEnd: ((ContinuousGestureHooks) -> Void)?

    private(set) var startX: Float = 0
    private(set) var startY: Float = 0
    private(set) var currentX: Float = 0
    private(set) var currentY: Float = 0
    private(set) var magnification: Float = 1
    private(set) var radians: Float = 0

    private var initialSpan: Float = 0
    private var initialAngle: Float = 0
    private var tracking = false
    private var density: Float = 1

    init(kind: Kind) {
        self.kind = kind
    }

    // MARK: Measure and layout: the child fills this container, as every wrapping container here does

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

    func interceptTouchEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        true
    }

    /// **A scrolling ancestor steals this gesture at eight dp of travel, and the theft looks exactly
    /// like a gesture that stopped early.** Measured on 2026-09-17 with P65 and a synthesised
    /// two-contact stream, at 420 dpi where one touch slop is 8dp = 21 px: a pinch asked to double
    /// reported 1.194 and stopped at step 12 of 62, where the first contact had moved 20.3 px; a
    /// rotation asked for 45 degrees reported 0.633 rad at step 25 of 31, 20.4 px. Two gestures, one
    /// threshold: the root scroll view passed the slop, took the gesture, and this view got
    /// `ACTION_CANCEL`, which it reports as an end. `requestDisallowInterceptTouchEvent` is the API
    /// for this; the framework clears the flag on the next `ACTION_DOWN`.
    ///
    /// **會捲動的祖先會在八個 dp 的位移處奪走這個手勢，而那次奪取看起來與「提早停止的手勢」完全相同。** 2026-09-17 以 P65 與合成
    /// 的雙接觸點事件串實測,420 dpi 下一個 touch slop 是 8dp = 21 px:要求放大兩倍的縮放停在 1.194,即 62 步中的第 12 步，此時
    /// 第一個接觸點移動了 20.3 px;要求 45 度的旋轉停在 0.633 rad,31 步中的第 25 步,20.4 px。兩個手勢、同一個門檻：根部的 scroll
    /// view 越過 slop、接管手勢，本 view 收到 `ACTION_CANCEL`,並把它當成結束回報。`requestDisallowInterceptTouchEvent` 正是為此
    /// 而存在的 API;框架會在下一個 `ACTION_DOWN` 時清除該旗標。
    func touchEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        switch event.getActionMasked() {
            case Constants.actionDown:
                view.getParent()?.requestDisallowInterceptTouchEvent(true)
                density = view.getResources().getDisplayMetrics().density
                startX = event.getX() / density
                startY = event.getY() / density
                currentX = startX
                currentY = startY
                tracking = kind == .drag
            case Constants.actionPointerDown:
                if kind != .drag && event.getPointerCount() >= 2 {
                    initialSpan = span(event)
                    initialAngle = angle(event)
                    magnification = 1
                    radians = 0
                    tracking = initialSpan > 0
                }
            case Constants.actionMove:
                guard tracking else { return true }
                switch kind {
                    case .drag:
                        currentX = event.getX() / density
                        currentY = event.getY() / density
                    case .magnify:
                        if event.getPointerCount() >= 2 && initialSpan > 0 {
                            magnification = span(event) / initialSpan
                        }
                    case .rotate:
                        // Android's y grows downward, so a positive change in atan2 is already
                        // clockwise -- no flip, unlike the AppKit side.
                        // Android 的 y 向下增加，因此 atan2 的正向改變本來就是順時針——不需要翻轉，這與 AppKit 那一側不同。
                        if event.getPointerCount() >= 2 {
                            radians = angle(event) - initialAngle
                        }
                }
                onChange?(self)
            case Constants.actionUp, Constants.actionCancel, Constants.actionPointerUp:
                if tracking {
                    if kind == .drag {
                        currentX = event.getX() / density
                        currentY = event.getY() / density
                    }
                    tracking = false
                    onEnd?(self)
                }
            default:
                break
        }
        return true
    }

    // In Double and rounded to Float, as kotlin.math.hypot and atan2 on Float compute (JVM Math).
    // 以 Double 計算再轉成 Float,與 kotlin.math 對 Float 的 hypot、atan2(JVM 的 Math)相同。
    private func span(_ event: AndroidView.MotionEvent) -> Float {
        Float(hypot(Double(event.getX(1) - event.getX(0)), Double(event.getY(1) - event.getY(0))))
    }

    private func angle(_ event: AndroidView.MotionEvent) -> Float {
        Float(atan2(Double(event.getY(1) - event.getY(0)), Double(event.getX(1) - event.getX(0))))
    }
}
