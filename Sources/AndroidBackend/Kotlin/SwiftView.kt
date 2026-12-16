package dev.swiftcrossui.androidbackend

import android.content.Context
import android.graphics.Canvas
import android.view.MotionEvent
import android.view.View
import android.view.accessibility.AccessibilityNodeInfo
import dev.swiftcrossui.androidbackend.SwiftHooks.ACCESSIBILITY
import dev.swiftcrossui.androidbackend.SwiftHooks.ATTACH
import dev.swiftcrossui.androidbackend.SwiftHooks.HOVER
import dev.swiftcrossui.androidbackend.SwiftHooks.MEASURE
import dev.swiftcrossui.androidbackend.SwiftHooks.ON_DRAW
import dev.swiftcrossui.androidbackend.SwiftHooks.SIZE_CHANGED
import dev.swiftcrossui.androidbackend.SwiftHooks.TOUCH

/**
 * A logic-free leaf view whose hooks are implemented in Swift (`SwiftView.swift`); the same
 * arrangement as [SwiftViewGroup], for views that draw themselves and hold no children.
 *
 * 一個不含邏輯、hook 由 Swift 實作的葉 view(`SwiftView.swift`);與 [SwiftViewGroup] 的安排相同，給自己繪製、
 * 沒有子 view 的 view 使用。
 */
class SwiftView(context: Context, val handle: SwiftObject?, hooks: Int) : View(context) {
    private val handlePointer: Long = handle?.pointerValue ?: 0L

    var hooks: Int = 0
        set(value) {
            field = if (handlePointer == 0L) 0 else value
        }

    init {
        this.hooks = hooks
    }

    private fun on(bit: Int) = hooks and bit != 0

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        if (on(MEASURE)) swiftMeasure(handlePointer, widthMeasureSpec, heightMeasureSpec)
        else super.onMeasure(widthMeasureSpec, heightMeasureSpec)
    }

    fun superOnMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) =
        super.onMeasure(widthMeasureSpec, heightMeasureSpec)

    fun setMeasured(width: Int, height: Int) = setMeasuredDimension(width, height)

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        if (on(SIZE_CHANGED)) swiftSizeChanged(handlePointer, w, h, oldw, oldh)
    }

    override fun onDraw(canvas: Canvas) {
        if (on(ON_DRAW)) swiftOnDraw(handlePointer, canvas) else super.onDraw(canvas)
    }

    fun superOnDraw(canvas: Canvas) = super.onDraw(canvas)

    override fun onTouchEvent(event: MotionEvent): Boolean =
        if (on(TOUCH)) swiftTouchEvent(handlePointer, event) else super.onTouchEvent(event)

    fun superOnTouchEvent(event: MotionEvent) = super.onTouchEvent(event)

    override fun dispatchHoverEvent(event: MotionEvent): Boolean =
        if (on(HOVER)) swiftHoverEvent(handlePointer, event) else super.dispatchHoverEvent(event)

    fun superDispatchHoverEvent(event: MotionEvent) = super.dispatchHoverEvent(event)

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        if (on(ATTACH)) swiftAttached(handlePointer, true)
    }

    override fun onDetachedFromWindow() {
        super.onDetachedFromWindow()
        if (on(ATTACH)) swiftAttached(handlePointer, false)
    }

    override fun onInitializeAccessibilityNodeInfo(info: AccessibilityNodeInfo) {
        super.onInitializeAccessibilityNodeInfo(info)
        if (on(ACCESSIBILITY)) swiftAccessibilityNodeInfo(handlePointer, info)
    }

    // Implemented in SwiftView.swift. 實作於 SwiftView.swift。
    private external fun swiftMeasure(handle: Long, widthMeasureSpec: Int, heightMeasureSpec: Int)

    private external fun swiftSizeChanged(handle: Long, w: Int, h: Int, oldw: Int, oldh: Int)

    private external fun swiftOnDraw(handle: Long, canvas: Canvas)

    private external fun swiftTouchEvent(handle: Long, event: MotionEvent): Boolean

    private external fun swiftHoverEvent(handle: Long, event: MotionEvent): Boolean

    private external fun swiftAttached(handle: Long, attached: Boolean)

    private external fun swiftAccessibilityNodeInfo(handle: Long, info: AccessibilityNodeInfo)
}
