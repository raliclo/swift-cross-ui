package dev.swiftcrossui.androidbackend

import android.content.Context
import android.graphics.Canvas
import android.view.Gravity
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.ViewGroup
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.FrameLayout
import dev.swiftcrossui.androidbackend.SwiftHooks.ACCESSIBILITY
import dev.swiftcrossui.androidbackend.SwiftHooks.ATTACH
import dev.swiftcrossui.androidbackend.SwiftHooks.CHILD_DRAWING_ORDER
import dev.swiftcrossui.androidbackend.SwiftHooks.DISPATCH_DRAW
import dev.swiftcrossui.androidbackend.SwiftHooks.DISPATCH_TOUCH
import dev.swiftcrossui.androidbackend.SwiftHooks.DRAW
import dev.swiftcrossui.androidbackend.SwiftHooks.GENERIC_MOTION
import dev.swiftcrossui.androidbackend.SwiftHooks.HOVER
import dev.swiftcrossui.androidbackend.SwiftHooks.INTERCEPT_TOUCH
import dev.swiftcrossui.androidbackend.SwiftHooks.KEY
import dev.swiftcrossui.androidbackend.SwiftHooks.LAYOUT
import dev.swiftcrossui.androidbackend.SwiftHooks.LAYOUT_PARAMS
import dev.swiftcrossui.androidbackend.SwiftHooks.MEASURE
import dev.swiftcrossui.androidbackend.SwiftHooks.ON_DRAW
import dev.swiftcrossui.androidbackend.SwiftHooks.SCROLL_CHANGED
import dev.swiftcrossui.androidbackend.SwiftHooks.SIZE_CHANGED
import dev.swiftcrossui.androidbackend.SwiftHooks.TOUCH

/**
 * A logic-free container whose hooks are implemented in Swift (plan-android-jni.md, section 2).
 *
 * JNI cannot subclass a Java class, so Kotlin keeps this one subclass and forwards each override to
 * an `external fun` that Swift implements (`SwiftViewGroup.swift`). [hooks] is a bit mask set from
 * Swift: a hook whose bit is clear calls `super` and never leaves Kotlin, so a container that only
 * clips does not cross JNI for every touch. Every forwarded call passes [handlePointer], the
 * `SwiftObject`'s pointer, so Swift reaches its hooks object without calling back into Java first.
 *
 * Swift chains to the platform behaviour through the `super*` methods below; a forwarded hook that
 * wants the default calls the matching one.
 *
 * The base is FrameLayout, not bare ViewGroup: ViewGroup.onLayout is abstract, so an unmasked
 * layout hook needs a `super` to fall back to, and every container this class replaces was a
 * FrameLayout whose children fill it (`generateDefaultLayoutParams` below, as each of them had).
 *
 * 一個不含邏輯的容器，其 hook 由 Swift 實作(plan-android-jni.md 第 2 節)。JNI 無法繼承 Java 類別，所以 Kotlin
 * 保留這一個子類別，把每個覆寫轉給 Swift 實作的 `external fun`(`SwiftViewGroup.swift`)。[hooks] 是由 Swift 設定的
 * 位元遮罩：位元未設的 hook 直接呼叫 `super`、不離開 Kotlin,所以只做裁切的容器不必為每個觸碰跨 JNI。每次轉送都帶上
 * [handlePointer](`SwiftObject` 的指標),讓 Swift 不必先回呼 Java 就能找到它的 hooks 物件。Swift 透過下方的
 * `super*` 方法接回平台行為。基底是 FrameLayout 而非 ViewGroup:ViewGroup.onLayout 是抽象的，未設遮罩的 layout hook
 * 需要可退回的 `super`;而這個類別要取代的每個容器都是子 view 填滿自己的 FrameLayout(下方的
 * `generateDefaultLayoutParams`,與它們各自的寫法相同)。
 *
 * Open so that a type other Kotlin code tests with `is` can stay a type while its logic moves to
 * Swift: `CustomContainer` is a subclass that adds only its LayoutParams type (2026-12-17).
 * 設為 open,讓其他 Kotlin 程式以 `is` 檢查的型別在邏輯移到 Swift 之後仍是一個型別:`CustomContainer` 是只多了
 * 它的 LayoutParams 型別的子類別(2026-12-17)。
 */
open class SwiftViewGroup(context: Context, val handle: SwiftObject?, hooks: Int) :
    FrameLayout(context), ChildMover {
    /** 0 when there is no Swift object; every hook then calls `super`. 沒有 Swift 物件時為 0,所有 hook 都呼叫 `super`。 */
    private val handlePointer: Long = handle?.pointerValue ?: 0L

    var hooks: Int = 0
        set(value) {
            field = if (handlePointer == 0L) 0 else value
            // onDraw runs only for a view that draws; the other two draw hooks need nothing.
            // onDraw 只在會繪製的 view 上執行;另外兩個繪製 hook 不需要這一步。
            if (field and ON_DRAW != 0) setWillNotDraw(false)
            isChildrenDrawingOrderEnabled = field and CHILD_DRAWING_ORDER != 0
        }

    init {
        this.hooks = hooks
    }

    private fun on(bit: Int) = hooks and bit != 0

    // ---- measure / layout
    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        if (on(MEASURE)) swiftMeasure(handlePointer, widthMeasureSpec, heightMeasureSpec)
        else super.onMeasure(widthMeasureSpec, heightMeasureSpec)
    }

    fun superOnMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) =
        super.onMeasure(widthMeasureSpec, heightMeasureSpec)

    fun setMeasured(width: Int, height: Int) = setMeasuredDimension(width, height)

    override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
        if (on(LAYOUT)) swiftLayout(handlePointer, changed, left, top, right, bottom)
        else super.onLayout(changed, left, top, right, bottom)
    }

    fun superOnLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) =
        super.onLayout(changed, left, top, right, bottom)

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        if (on(SIZE_CHANGED)) swiftSizeChanged(handlePointer, w, h, oldw, oldh)
    }

    // FrameLayout narrows the return type, so what Swift returns has to be a FrameLayout.LayoutParams
    // (the cast fails loudly otherwise). CI caught the wider type on 2026-12-17.
    // FrameLayout 把回傳型別收窄了，所以 Swift 回傳的必須是 FrameLayout.LayoutParams(否則轉型會明確失敗)。
    // 2026-12-17 由 CI 抓到較寬的型別。
    override fun generateDefaultLayoutParams(): FrameLayout.LayoutParams =
        (if (on(LAYOUT_PARAMS)) swiftDefaultLayoutParams(handlePointer) else fillLayoutParams())
            as FrameLayout.LayoutParams

    // ---- a child handed over with its focus, see ChildMover
    // ---- 連同焦點一起交出的子 view,見 ChildMover
    override fun release(child: android.view.View) = detachViewFromParent(child)

    override fun adopt(child: android.view.View, params: ViewGroup.LayoutParams) =
        attachViewToParent(child, -1, params)

    fun newScrollView(vertical: Boolean): FrameLayout =
        if (vertical) MovingScrollView(context) else MovingHorizontalScrollView(context)

    fun moveChild(child: android.view.View, from: ViewGroup, to: ViewGroup) = ChildMoves.move(child, from, to)

    fun fillLayoutParams(): ViewGroup.LayoutParams =
        FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.MATCH_PARENT,
            Gravity.FILL,
        )

    // ---- drawing
    override fun draw(canvas: Canvas) {
        if (on(DRAW)) swiftDraw(handlePointer, canvas) else super.draw(canvas)
    }

    fun superDraw(canvas: Canvas) = super.draw(canvas)

    override fun dispatchDraw(canvas: Canvas) {
        if (on(DISPATCH_DRAW)) swiftDispatchDraw(handlePointer, canvas) else super.dispatchDraw(canvas)
    }

    fun superDispatchDraw(canvas: Canvas) = super.dispatchDraw(canvas)

    override fun onDraw(canvas: Canvas) {
        if (on(ON_DRAW)) swiftOnDraw(handlePointer, canvas) else super.onDraw(canvas)
    }

    fun superOnDraw(canvas: Canvas) = super.onDraw(canvas)

    override fun getChildDrawingOrder(childCount: Int, drawingPosition: Int): Int =
        if (on(CHILD_DRAWING_ORDER)) swiftChildDrawingOrder(handlePointer, childCount, drawingPosition)
        else super.getChildDrawingOrder(childCount, drawingPosition)

    // ---- touch, generic motion, hover, keys
    override fun dispatchTouchEvent(event: MotionEvent): Boolean =
        if (on(DISPATCH_TOUCH)) swiftDispatchTouchEvent(handlePointer, event)
        else super.dispatchTouchEvent(event)

    fun superDispatchTouchEvent(event: MotionEvent) = super.dispatchTouchEvent(event)

    override fun onInterceptTouchEvent(event: MotionEvent): Boolean =
        if (on(INTERCEPT_TOUCH)) swiftInterceptTouchEvent(handlePointer, event)
        else super.onInterceptTouchEvent(event)

    fun superOnInterceptTouchEvent(event: MotionEvent) = super.onInterceptTouchEvent(event)

    override fun onTouchEvent(event: MotionEvent): Boolean =
        if (on(TOUCH)) swiftTouchEvent(handlePointer, event) else super.onTouchEvent(event)

    fun superOnTouchEvent(event: MotionEvent) = super.onTouchEvent(event)

    override fun dispatchGenericMotionEvent(event: MotionEvent): Boolean =
        if (on(GENERIC_MOTION)) swiftGenericMotionEvent(handlePointer, event)
        else super.dispatchGenericMotionEvent(event)

    fun superDispatchGenericMotionEvent(event: MotionEvent) = super.dispatchGenericMotionEvent(event)

    override fun dispatchHoverEvent(event: MotionEvent): Boolean =
        if (on(HOVER)) swiftHoverEvent(handlePointer, event) else super.dispatchHoverEvent(event)

    fun superDispatchHoverEvent(event: MotionEvent) = super.dispatchHoverEvent(event)

    override fun dispatchKeyEvent(event: KeyEvent): Boolean =
        if (on(KEY)) swiftKeyEvent(handlePointer, event) else super.dispatchKeyEvent(event)

    fun superDispatchKeyEvent(event: KeyEvent) = super.dispatchKeyEvent(event)

    // ---- attach / detach, scroll, accessibility (Swift runs after super)
    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        if (on(ATTACH)) swiftAttached(handlePointer, true)
    }

    override fun onDetachedFromWindow() {
        super.onDetachedFromWindow()
        if (on(ATTACH)) swiftAttached(handlePointer, false)
    }

    override fun onScrollChanged(l: Int, t: Int, oldl: Int, oldt: Int) {
        super.onScrollChanged(l, t, oldl, oldt)
        if (on(SCROLL_CHANGED)) swiftScrollChanged(handlePointer, l, t, oldl, oldt)
    }

    override fun onInitializeAccessibilityNodeInfo(info: AccessibilityNodeInfo) {
        super.onInitializeAccessibilityNodeInfo(info)
        if (on(ACCESSIBILITY)) swiftAccessibilityNodeInfo(handlePointer, info)
    }

    // Implemented in SwiftViewGroup.swift. 實作於 SwiftViewGroup.swift。
    private external fun swiftMeasure(handle: Long, widthMeasureSpec: Int, heightMeasureSpec: Int)

    private external fun swiftLayout(
        handle: Long,
        changed: Boolean,
        left: Int,
        top: Int,
        right: Int,
        bottom: Int,
    )

    private external fun swiftSizeChanged(handle: Long, w: Int, h: Int, oldw: Int, oldh: Int)

    private external fun swiftDefaultLayoutParams(handle: Long): ViewGroup.LayoutParams

    private external fun swiftDraw(handle: Long, canvas: Canvas)

    private external fun swiftDispatchDraw(handle: Long, canvas: Canvas)

    private external fun swiftOnDraw(handle: Long, canvas: Canvas)

    private external fun swiftChildDrawingOrder(handle: Long, childCount: Int, drawingPosition: Int): Int

    private external fun swiftDispatchTouchEvent(handle: Long, event: MotionEvent): Boolean

    private external fun swiftInterceptTouchEvent(handle: Long, event: MotionEvent): Boolean

    private external fun swiftTouchEvent(handle: Long, event: MotionEvent): Boolean

    private external fun swiftGenericMotionEvent(handle: Long, event: MotionEvent): Boolean

    private external fun swiftHoverEvent(handle: Long, event: MotionEvent): Boolean

    private external fun swiftKeyEvent(handle: Long, event: KeyEvent): Boolean

    private external fun swiftAttached(handle: Long, attached: Boolean)

    private external fun swiftScrollChanged(handle: Long, l: Int, t: Int, oldl: Int, oldt: Int)

    private external fun swiftAccessibilityNodeInfo(handle: Long, info: AccessibilityNodeInfo)
}
