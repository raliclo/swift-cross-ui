package dev.swiftcrossui.androidbackend

import android.content.Context
import android.util.AttributeSet
import android.view.ViewGroup
import android.widget.FrameLayout

/**
 * SwiftCrossUI's layout container: a [SwiftViewGroup] whose measure, layout, draw and touch hooks
 * are `CustomContainerHooks` in CustomContainer.swift, which also carries the notes on each of them
 * (clipping, sentinel sizes, overflow and transformed touches, content shapes, zIndex and
 * elevation). It stays a Kotlin type because RootScrollHost.kt tests `is CustomContainer` (and GeometricEffectHooks
 * checks that its parent is one), and it keeps here only what has to be a type: its LayoutParams, which carry
 * the position SwiftCrossUI assigns, and the platform defaults it had as a plain ViewGroup before
 * 2026-12-17.
 *
 * SwiftCrossUI 的版面容器：一個 [SwiftViewGroup],其 measure、layout、draw 與觸控 hook 是 CustomContainer.swift 的
 * `CustomContainerHooks`,各項說明(裁切、哨兵尺寸、溢出與經變換的觸控、content shape、zIndex 與 elevation)也在那裡。
 * 它仍是一個 Kotlin 型別，因為 RootScrollHost.kt 會檢查 `is CustomContainer`(GeometricEffectHooks 也檢查父容器是否為它);此處只
 * 保留必須是型別的部分：帶著 SwiftCrossUI 指派之位置的 LayoutParams,以及它在 2026-12-17 之前作為單純 ViewGroup 時的平台預設。
 */
class CustomContainer(context: Context, handle: SwiftObject?, hooks: Int) :
    SwiftViewGroup(context, handle, hooks) {
    init {
        // Not clipped; see `CustomContainerHooks` for why. 不裁切；原因見 `CustomContainerHooks`。
        clipChildren = false
        clipToPadding = false
    }

    // A FrameLayout.LayoutParams, because SwiftViewGroup is a FrameLayout. 是 FrameLayout.LayoutParams,因為 SwiftViewGroup 是 FrameLayout。
    class LayoutParams(width: Int, height: Int, var x: Int, var y: Int) :
        FrameLayout.LayoutParams(width, height)

    override fun checkLayoutParams(layoutParams: ViewGroup.LayoutParams?) = layoutParams is LayoutParams

    override fun generateDefaultLayoutParams() = LayoutParams(0, 0, 0, 0)

    override fun generateLayoutParams(attrs: AttributeSet?) = LayoutParams(0, 0, 0, 0)

    override fun generateLayoutParams(layoutParams: ViewGroup.LayoutParams?): ViewGroup.LayoutParams =
        LayoutParams(layoutParams!!.width, layoutParams.height, 0, 0)

    // What ViewGroup answered and FrameLayout does not: children delay their pressed state as in a
    // scroller, and TalkBack and uiautomator name this a ViewGroup.
    // ViewGroup 的回答、FrameLayout 不同的部分：子 view 如在捲動容器中一樣延後按下狀態;TalkBack 與 uiautomator 稱它為 ViewGroup。
    override fun shouldDelayChildPressedState() = true

    override fun getAccessibilityClassName(): CharSequence = ViewGroup::class.java.name
}
