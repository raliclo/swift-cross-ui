package dev.swiftcrossui.androidbackend

import android.content.Context
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.ScrollView

/**
 * A view that can hand its child to another one without the child leaving the window.
 *
 * `removeView` clears the focus inside the child, and typing then goes nowhere: a `ScrollView` whose
 * content stops fitting when the keyboard opens lost every letter after the first (P117, 2027-01-01).
 * `detachViewFromParent` and `attachViewToParent` keep the focus, the input connection and the
 * keyboard, but are protected, hence these classes.
 *
 * 能把子 view 交給另一個 view、而子 view 不離開視窗的 view。`removeView` 會清掉子 view 內的焦點，之後打的字就沒有去處：
 * 鍵盤一開、內容變得放不下的 `ScrollView`,第一個字母之後全部遺失(P117,2027-01-01)。`detachViewFromParent` 與
 * `attachViewToParent` 會保留焦點、輸入連線與鍵盤，但它們是 protected,因此有這些類別。
 */
interface ChildMover {
    fun release(child: View)

    fun adopt(child: View, params: ViewGroup.LayoutParams)
}

class MovingScrollView(context: Context) : ScrollView(context), ChildMover {
    override fun release(child: View) = detachViewFromParent(child)

    override fun adopt(child: View, params: ViewGroup.LayoutParams) = attachViewToParent(child, -1, params)
}

class MovingHorizontalScrollView(context: Context) : HorizontalScrollView(context), ChildMover {
    override fun release(child: View) = detachViewFromParent(child)

    override fun adopt(child: View, params: ViewGroup.LayoutParams) = attachViewToParent(child, -1, params)
}

object ChildMoves {
    /**
     * Moves `child` between two views that are both in the window. `from` must forget the focus before
     * `to` announces it: a parent told of a new focused child first clears the focus in its old one.
     * 在兩個都位於視窗中的 view 之間搬移 `child`。`from` 必須先忘記焦點，`to` 才能宣告它：父 view 得知新的焦點子 view 時，
     * 會先清掉舊的那個裡面的焦點。
     */
    fun move(child: View, from: ViewGroup, to: ViewGroup) {
        val params = child.layoutParams ?: FrameLayout.LayoutParams(-1, -1)
        from.clearChildFocus(child)
        (from as ChildMover).release(child)
        (to as ChildMover).adopt(child, params)
        child.requestLayout()
    }
}
