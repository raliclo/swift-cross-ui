package dev.swiftcrossui.androidbackend

import android.content.Context
import android.view.KeyEvent
import android.view.View
import android.widget.LinearLayout
import dev.swiftcrossui.androidbackend.SwiftHooks.ATTACH
import dev.swiftcrossui.androidbackend.SwiftHooks.CHILD_CHANGED
import dev.swiftcrossui.androidbackend.SwiftHooks.KEY

/**
 * A logic-free LinearLayout whose hooks are implemented in Swift (`SwiftLinearLayout.swift`); the
 * same arrangement as [SwiftViewGroup], for the one container that has to stack its children with
 * weights: the window's root stack (`ShortcutHostLayout` until 2026-12-17). [SwiftViewGroup] is a
 * FrameLayout, and redoing LinearLayout's measure and layout in Swift would put both on JNI for
 * every pass of the whole window, so this class keeps LinearLayout's and forwards only what that
 * stack changed: keys, attach / detach, and a child added or removed.
 *
 * 一個不含邏輯、hook 由 Swift 實作的 LinearLayout(`SwiftLinearLayout.swift`);與 [SwiftViewGroup] 的安排相同，給唯一
 * 必須以 weight 堆疊子 view 的容器使用：視窗的根堆疊(2026-12-17 之前是 `ShortcutHostLayout`)。[SwiftViewGroup] 是
 * FrameLayout,而在 Swift 重做 LinearLayout 的量測與排版，會讓整個視窗的每一次排版都經過 JNI,所以這個類別保留
 * LinearLayout 的量測與排版，只轉送那個堆疊改過的部分：按鍵、attach / detach,以及子 view 的加入與移除。
 */
class SwiftLinearLayout(context: Context, val handle: SwiftObject?, hooks: Int) :
    LinearLayout(context) {
    /** 0 when there is no Swift object; every hook then calls `super`. 沒有 Swift 物件時為 0,所有 hook 都呼叫 `super`。 */
    private val handlePointer: Long = handle?.pointerValue ?: 0L

    var hooks: Int = 0
        set(value) {
            field = if (handlePointer == 0L) 0 else value
        }

    init {
        this.hooks = hooks
    }

    private fun on(bit: Int) = hooks and bit != 0

    override fun dispatchKeyEvent(event: KeyEvent): Boolean =
        if (on(KEY)) swiftKeyEvent(handlePointer, event) else super.dispatchKeyEvent(event)

    fun superDispatchKeyEvent(event: KeyEvent) = super.dispatchKeyEvent(event)

    // Swift runs after super, as in SwiftViewGroup. 與 SwiftViewGroup 相同，Swift 在 super 之後執行。
    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        if (on(ATTACH)) swiftAttached(handlePointer, true)
    }

    override fun onDetachedFromWindow() {
        super.onDetachedFromWindow()
        if (on(ATTACH)) swiftAttached(handlePointer, false)
    }

    override fun onViewAdded(child: View?) {
        super.onViewAdded(child)
        if (on(CHILD_CHANGED)) swiftChildChanged(handlePointer, child, true)
    }

    override fun onViewRemoved(child: View?) {
        super.onViewRemoved(child)
        if (on(CHILD_CHANGED)) swiftChildChanged(handlePointer, child, false)
    }

    // Implemented in SwiftLinearLayout.swift. 實作於 SwiftLinearLayout.swift。
    private external fun swiftKeyEvent(handle: Long, event: KeyEvent): Boolean

    private external fun swiftAttached(handle: Long, attached: Boolean)

    private external fun swiftChildChanged(handle: Long, child: View?, added: Boolean)
}
