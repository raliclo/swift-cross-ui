package dev.swiftcrossui.androidbackend

import android.app.Activity
import android.view.MotionEvent
import android.view.ViewConfiguration
import com.google.android.material.slider.Slider
import kotlin.math.abs

/**
 * The Material Slider of `Slider`. Its listeners, bounds and tint are set from Swift
 * (AndroidBackend+Sliders.swift, since 2026-12-17). Kotlin keeps three things: the touch override
 * below, the label formatter (it runs on every draw of the value label, so it does not cross JNI),
 * and [listen], which adds one SwiftCallback as both listeners because `addOnChangeListener` takes
 * a generic parameter whose erased JNI signature is not worth pinning from Swift.
 *
 * `Slider` 的 Material Slider。listener、範圍與 tint 由 Swift 設定(AndroidBackend+Sliders.swift,自 2026-12-17)。
 * Kotlin 保留三件事：下方的觸控覆寫、標籤格式器(數值標籤每次繪製都會執行，所以不跨 JNI),以及 [listen]——它把一個
 * SwiftCallback 同時加為兩個 listener,因為 `addOnChangeListener` 的參數是泛型，其抹除後的 JNI 簽章不值得從 Swift 釘死。
 */
class CustomSlider(activity: Activity) : Slider(activity) {
    /** Decimal places of the value label; set with the bounds. 數值標籤的小數位數，隨範圍設定。 */
    var places = 7

    init {
        isTickVisible = false

        setLabelFormatter { String.format("%.${places}f", it.toDouble()) }
    }

    fun listen(callback: SwiftCallback) {
        addOnChangeListener(callback)
        addOnSliderTouchListener(callback)
    }

    private var downX = 0f
    private var downY = 0f
    private var handedBack = false

    /// **Claims the gesture from the scrolling ancestor, or the slider never
    /// moves at all.**
    ///
    /// Measured on 2026-09-17, emulator-5554, with
    /// `actions/android/P11-drag-the-first-slider.actions`: press on the first
    /// thumb, drag 160 points right. Without it, the readout still said
    /// `minimum 20`, `uiautomator` put the thumb at 319..445 against a track
    /// starting at 368 -- the very start, unmoved -- and the PAGE had scrolled
    /// right instead. The root is a `HorizontalScrollView`; it takes any
    /// gesture that travels one touch slop horizontally, which is the same 8dp
    /// theft that was taking pinch and rotate from
    /// `ContinuousGestureContainer` the same day.
    ///
    /// Material's `BaseSlider` does call `requestDisallowInterceptTouchEvent`
    /// itself, and it was not enough: its own call comes after it decides the
    /// drag is horizontal, by which time a horizontally scrolling parent has
    /// already taken it.
    ///
    /// **Handed back when the drag turns out to be vertical**, so a list that
    /// scrolls under a slider still scrolls when the finger starts on one. That
    /// is why this is not an unconditional disallow on ACTION_DOWN.
    ///
    /// **從會捲動的祖先手中把手勢要回來,否則這個滑桿根本不會動。**
    ///
    /// 2026-09-17 於 emulator-5554 以 `actions/android/P11-drag-the-first-slider.actions` 實測:
    /// 按在第一個滑塊上,向右拖 160 點。少了它,讀數仍是 `minimum 20`,`uiautomator` 給出滑塊
    /// 位於 319..445、而軌道起於 368——也就是最起點、完全沒動——而**整頁**反而向右捲了。根部是一個
    /// `HorizontalScrollView`;任何水平移動達一個 touch slop 的手勢它都會拿走,而那正是同一天把縮放與
    /// 旋轉從 `ContinuousGestureContainer` 手中拿走的那個 8dp 奪取。
    ///
    /// Material 的 `BaseSlider` 確實會自己呼叫 `requestDisallowInterceptTouchEvent`,而那不夠:
    /// 它那次呼叫發生在它判定這是一次水平拖曳**之後**,而那時水平捲動的父節點已經把手勢拿走了。
    ///
    /// **當這次拖曳最後看起來是垂直的,就把手勢還回去**,如此「滑桿底下會捲動的清單」在手指起於滑桿上
    /// 時仍然捲得動。這正是此處不在 ACTION_DOWN 無條件 disallow 的理由。
    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                downX = event.x
                downY = event.y
                handedBack = false
                parent?.requestDisallowInterceptTouchEvent(true)
            }

            MotionEvent.ACTION_MOVE ->
                if (!handedBack) {
                    val slop = ViewConfiguration.get(context).scaledTouchSlop
                    val dx = abs(event.x - downX)
                    val dy = abs(event.y - downY)
                    if (dy > dx && dy > slop) {
                        handedBack = true
                        parent?.requestDisallowInterceptTouchEvent(false)
                    }
                }
        }
        return super.onTouchEvent(event)
    }
}
