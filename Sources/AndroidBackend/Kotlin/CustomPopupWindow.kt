package dev.swiftcrossui.androidbackend

import android.app.Activity
import android.graphics.Canvas
import android.graphics.ColorFilter
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.drawable.Drawable
import android.view.View
import android.widget.PopupWindow

/**
 * The popover's `PopupWindow`. What it does -- remembering the side asked for, choosing the side
 * that fits, placing a panel beside its anchor and sizing the tail -- is Swift's
 * (`AndroidPopover.swift`, since 2026-12-17). Kotlin keeps what Swift cannot do through JNI:
 *
 * - the two overrides that register the popup with [FrontWindows] while shown, because the
 *   platform calls [dismiss] itself on an outside touch, and every `showAsDropDown` overload ends
 *   in the four-argument one;
 * - [locationOnScreen], because `View.getLocationOnScreen` writes into an array and a Swift array
 *   passed through JNI is a copy that is never written back.
 *
 * popover 的 `PopupWindow`。它做的事——記住被要求的一側、選出放得下的一側、把面板放在錨點旁、決定尾巴——都在 Swift
 * (`AndroidPopover.swift`,自 2026-12-17)。Kotlin 只保留 Swift 經 JNI 做不到的：顯示期間向 [FrontWindows] 登記的兩個
 * 覆寫(點擊外側時平台自己呼叫 [dismiss],而每個 `showAsDropDown` 多載最終都走四參數那一個);以及 [locationOnScreen],
 * 因為 `View.getLocationOnScreen` 把結果寫進陣列，而經 JNI 傳入的 Swift 陣列是一份不會被寫回的複本。
 */
class CustomPopupWindow(activity: Activity) : PopupWindow(activity) {
    override fun showAsDropDown(anchor: View?, xoff: Int, yoff: Int, gravity: Int) {
        super.showAsDropDown(anchor, xoff, yoff, gravity)
        contentView?.rootView?.let { FrontWindows.add(it) }
    }

    override fun dismiss() {
        contentView?.rootView?.let { FrontWindows.remove(it) }
        super.dismiss()
    }

    /** [view]'s position on the screen, x then y. [view] 在螢幕上的位置，先 x 後 y。 */
    fun locationOnScreen(view: View): IntArray = IntArray(2).also { view.getLocationOnScreen(it) }
}

/**
 * The panel and its tail, drawn as one shape; built by `AndroidPopover.swift`, which computes
 * every argument. A Drawable subclass, which Swift cannot write, and drawn on every frame the
 * popover shows, so it stays in Kotlin rather than crossing JNI per draw.
 *
 * `getPadding` is what keeps the content off the tail: `PopupWindow` insets its content view by
 * the background's padding, so reporting the tail's height on its own side is what reserves the
 * strip it is drawn in. [edge] is 1 top, 2 bottom, 3 leading, 4 trailing: the side of the anchor
 * the panel is on.
 *
 * 面板與它的尾巴，畫成同一個形狀；由 `AndroidPopover.swift` 建立，每個參數都由它算出。這是 Swift 寫不出來的 Drawable
 * 子類別，而且 popover 顯示時每一幀都要畫，所以留在 Kotlin,不為每次繪製跨 JNI。讓內容不會壓到尾巴的是 `getPadding`:
 * `PopupWindow` 會依背景的 padding 內縮它的 content view,因此在尾巴那一側回報它的高度，就是為它所在的那一條預留空間。
 * [edge] 是 1 上、2 下、3 前緣、4 後緣：面板位於錨點的哪一側。
 */
class PopoverBackground(
    private val edge: Int,
    color: Int,
    private val arrow: Int,
    private val corner: Float,
    private val along: Int,
) : Drawable() {
    private val paint =
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            this.color = color
        }

    override fun getPadding(padding: Rect): Boolean {
        when (edge) {
            1 -> padding.set(0, 0, 0, arrow)
            2 -> padding.set(0, arrow, 0, 0)
            3 -> padding.set(0, 0, arrow, 0)
            else -> padding.set(arrow, 0, 0, 0)
        }
        return true
    }

    override fun draw(canvas: Canvas) {
        val b = bounds
        val body =
            RectF(
                (b.left + if (edge == 4) arrow else 0).toFloat(),
                (b.top + if (edge == 2) arrow else 0).toFloat(),
                (b.right - if (edge == 3) arrow else 0).toFloat(),
                (b.bottom - if (edge == 1) arrow else 0).toFloat(),
            )
        canvas.drawRoundRect(body, corner, corner, paint)

        val tail = Path()
        when (edge) {
            1 -> {
                tail.moveTo(b.left + along - arrow.toFloat(), body.bottom)
                tail.lineTo(b.left + along + arrow.toFloat(), body.bottom)
                tail.lineTo(b.left + along.toFloat(), body.bottom + arrow)
            }
            2 -> {
                tail.moveTo(b.left + along - arrow.toFloat(), body.top)
                tail.lineTo(b.left + along + arrow.toFloat(), body.top)
                tail.lineTo(b.left + along.toFloat(), body.top - arrow)
            }
            3 -> {
                tail.moveTo(body.right, b.top + along - arrow.toFloat())
                tail.lineTo(body.right, b.top + along + arrow.toFloat())
                tail.lineTo(body.right + arrow, b.top + along.toFloat())
            }
            else -> {
                tail.moveTo(body.left, b.top + along - arrow.toFloat())
                tail.lineTo(body.left, b.top + along + arrow.toFloat())
                tail.lineTo(body.left - arrow, b.top + along.toFloat())
            }
        }
        tail.close()
        canvas.drawPath(tail, paint)
    }

    override fun setAlpha(alpha: Int) {
        paint.alpha = alpha
    }

    override fun setColorFilter(colorFilter: ColorFilter?) {
        paint.colorFilter = colorFilter
    }

    @Deprecated("Deprecated in Java", ReplaceWith("PixelFormat.TRANSLUCENT"))
    override fun getOpacity(): Int = PixelFormat.TRANSLUCENT
}
