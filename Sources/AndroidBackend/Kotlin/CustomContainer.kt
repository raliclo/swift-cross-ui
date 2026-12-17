package dev.swiftcrossui.androidbackend

import android.app.Activity
import android.graphics.Matrix
import android.util.AttributeSet
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup

class CustomContainer(val activity: Activity) : ViewGroup(activity) {
    init {
        // Android is the only one of these backends that clips a child to its
        // parent by default. `UIView.clipsToBounds` is false, an `NSView` does not
        // clip, and GTK draws outside an allocation; `ViewGroup.clipChildren` is
        // true. So a view the layout system deliberately moved outside its cell --
        // an offset, a rotation, a scale -- was drawn correctly and then cut at the
        // cell edge, on Android and nowhere else.
        //
        // Measured 2026-09-03 on P40: the offset tile translated to exactly the
        // right place and lost 106 pixels on its right and 53 at its bottom; the
        // rotated and sheared tiles both stopped at x 675, which is the right edge
        // of their pre-transform frames. P40's own header says the overflow and the
        // overlap are the correct behaviour.
        //
        // Nothing else relies on this default. `BackendFeatures.Clipping` turns
        // `clipChildren` back on for the one container asked to clip, and
        // `CornerRadiusContainer` clips with `canvas.clipPath` inside its own draw.
        //
        // Android 是這些 backend 之中唯一「預設會把子元件裁切到父元件範圍內」的。
        // `UIView.clipsToBounds` 為 false，`NSView` 不裁切，GTK 會畫到 allocation 之外；而
        // `ViewGroup.clipChildren` 為 true。因此一個被版面系統刻意移到其格位之外的 view——offset、
        // 旋轉、縮放——會被正確地繪製，然後在格位邊緣被切掉；只在 Android 上如此，其他平台都不會。
        //
        // 2026-09-03 於 P40 上實測：offset 磚被平移到完全正確的位置，然後右側失去 106 像素、底部失去
        // 53 像素；旋轉與傾斜的磚都止於 x 675，那正是它們變換前方框的右緣。P40 自己的表頭寫明，溢出
        // 與重疊才是正確的行為。
        //
        // 此處沒有其他東西依賴這個預設。`BackendFeatures.Clipping` 為被要求裁切的那一個容器重新開啟 `clipChildren`
        // (AndroidBackend+Clipping.swift);`CornerRadiusContainer` 則在它自己的 draw 之中以 `canvas.clipPath` 裁切，不經由這個旗標。
        clipChildren = false
        clipToPadding = false
    }

    class LayoutParams(width: Int, height: Int, var x: Int, var y: Int) :
        ViewGroup.LayoutParams(width, height) {}

    override fun checkLayoutParams(layoutParams: ViewGroup.LayoutParams?): Boolean {
        return layoutParams is LayoutParams
    }

    override fun generateDefaultLayoutParams(): ViewGroup.LayoutParams? {
        return LayoutParams(0, 0, 0, 0)
    }

    override fun generateLayoutParams(attrs: AttributeSet?): ViewGroup.LayoutParams? {
        return LayoutParams(0, 0, 0, 0)
    }

    override fun generateLayoutParams(
        layoutParams: ViewGroup.LayoutParams?
    ): ViewGroup.LayoutParams {
        return LayoutParams(layoutParams!!.width, layoutParams!!.height, 0, 0)
    }

    // MATCH_PARENT is -1 and WRAP_CONTENT is -2. They are sentinels in
    // layoutParams, not dimensions, and setMeasuredDimension takes a dimension.
    // Passing one straight through gives the view a negative size: measured on
    // the emulator, the root container reported `self=-1x-1` with a child of
    // 1078x2207, so the children were alive and correctly sized inside a parent
    // that had no size, and the window drew nothing.
    //
    // That is the blanking. Pressing anything that made the content need more
    // width emptied the page -- nine presses of P12's "Increment counter" left
    // it intact and the tenth, where the number needs a second digit, took the
    // non-white pixel count from 378953 to 0 -- because widening is what makes
    // SwiftCrossUI re-assign the root container MATCH_PARENT and re-measure.
    //
    // Resolved against the spec instead. A negative request means "as big as
    // the parent offered", which is what both sentinels mean here: this
    // container's children are given explicit sizes by the layout system, so
    // WRAP_CONTENT never has to mean "as big as my contents".
    //
    // MATCH_PARENT 是 -1，WRAP_CONTENT 是 -2。它們在 layoutParams 中是哨兵值，不是尺寸，而
    // setMeasuredDimension 接受的是尺寸。把哨兵值直接傳過去，會讓該 view 得到一個負的尺寸：
    // 於 emulator 上實測，根容器回報 `self=-1x-1`，而它的子元件是 1078x2207——也就是子元件活著
    // 且尺寸正確，卻位在一個沒有尺寸的父容器裡，於是整個視窗什麼都不畫。
    //
    // 那就是清空的成因。按下任何「讓內容需要更多寬度」的東西都會清空頁面——按 P12 的
    // 「Increment counter」九次頁面完好，第十次（數字需要第二位數時）把非白像素數從 378953 變成 0
    // ——因為「變寬」正是讓 SwiftCrossUI 重新把根容器指派為 MATCH_PARENT 並重新量測的原因。
    //
    // 改為依 spec 解析。負的請求值意味著「與父容器所提供的一樣大」，而在此處兩個哨兵值都是這個
    // 意思：本容器的子元件是由版面系統指派明確尺寸的，因此 WRAP_CONTENT 永遠不必表示「與我的內容
    // 一樣大」。
    private fun resolveDimension(requested: Int, spec: Int): Int {
        return if (requested >= 0) requested else View.MeasureSpec.getSize(spec)
    }

    override protected fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        setMeasuredDimension(
            resolveDimension(layoutParams.width, widthMeasureSpec),
            resolveDimension(layoutParams.height, heightMeasureSpec),
        )

        for (i in 0..<childCount) {
            val child = getChildAt(i)
            // If you're debugging this implementation and see a child with
            // strange layoutParams dimensions (such as 1073741822, or <= 0),
            // then it's likely that there is a widget that SwiftCrossUI
            // mistakenly hasn't assigned an explicit size via
            // AndroidBackend.setSize(of:to:). This often leads to views
            // within such a view not being visible at all.
            val layoutParams = child.layoutParams
            val widthSpec =
                View.MeasureSpec.makeMeasureSpec(layoutParams.width, View.MeasureSpec.EXACTLY)
            val heightSpec =
                View.MeasureSpec.makeMeasureSpec(layoutParams.height, View.MeasureSpec.EXACTLY)
            child.measure(widthSpec, heightSpec)
        }
    }

    // Refusing, not consuming. Returning false is what lets the ViewGroup above
    // carry on to the child underneath, which is the whole of what
    // `allowsHitTesting(false)` promises; see HitTesting.kt. Checked here rather
    // than on every descendant because this is the one call the entire subtree
    // has to pass through.
    //
    // 拒收，而非吃掉。回傳 false 正是讓上層 ViewGroup 繼續往下一個子元件走的原因，而那就是
    // `allowsHitTesting(false)` 所承諾的全部；見 HitTesting.kt。在此處檢查而非標記每一個後代，
    // 是因為這是整棵子樹都必須經過的那一個呼叫。
    // The child container a touch outside its bounds was handed to, until the
    // gesture ends. 一次觸控落在其邊界之外、卻被交給它的那個子容器，直到手勢結束。
    private var overflowTarget: View? = null

    private fun forward(child: View, ev: MotionEvent): Boolean {
        val copy = MotionEvent.obtain(ev)
        copy.offsetLocation(scrollX - child.x, scrollY - child.y)
        val handled = child.dispatchTouchEvent(copy)
        copy.recycle()
        return handled
    }

    // Also: content that overflows a container is touched where it is drawn.
    // `clipChildren` is false here so that such content draws, but a ViewGroup
    // only offers a touch to a child whose bounds hold the point, so a view
    // laid out past its parent's edge was visible and dead: P41's second
    // column, which starts beyond the window's default width, took no taps
    // on Android while UIKitBackend's took them (2026-10-10). When no child
    // claims an ACTION_DOWN the usual way, it is offered to each child
    // container the point lies outside of, topmost first; that container
    // does the same for its own children, and the one that takes it gets
    // the rest of the gesture.
    // 另外：溢出容器的內容，畫在哪裡就能在哪裡被觸碰。這裡的 `clipChildren` 是 false,所以這種內容畫得出來，但 ViewGroup
    // 只把觸控交給邊界包含該點的子元件，所以排到父容器邊緣之外的 view 看得到卻點不到:P41 的第二欄起點在視窗預設寬度之外,
    // 在 Android 上收不到點擊,UIKitBackend 的收得到(2026-10-10)。沒有子元件以一般方式接下 ACTION_DOWN 時，就把它交給
    // 該點落在其外的每個子容器(最上層的先);那個容器對自己的子元件做同樣的事，接下的那個取得這次手勢的其餘事件。
    // A child drawn through an animation matrix -- a geometric-effect SwiftViewGroup
    // carrying .offset, .scaleEffect, .rotationEffect or a transition -- is
    // touched where it is drawn. Android hit-tests a child by its layout bounds
    // and getMatrix(), and the animation matrix is in neither, so a card thrown
    // 300 points along took touches at the place it had left and none where it
    // was (P108 on the tablet AVD, 2026-10-19). On ACTION_DOWN the point is
    // mapped through each such child's inverse matrix, topmost first, and a
    // child drawn under it gets the touch in its own coordinates. The mapping
    // is kept for the rest of the gesture: a dragged view moves under the
    // finger, and remapping through its new matrix would make every drag
    // distance zero.
    // 經由 animation matrix 畫出的子元件——帶著 .offset、.scaleEffect、.rotationEffect 或轉場的
    // 幾何效果的 SwiftViewGroup——畫在哪裡就在哪裡被觸碰。Android 以子元件的版面邊界與 getMatrix() 判定觸控，
    // 而 animation matrix 不在兩者之中，所以一張被拋到 300 點外的卡片，在它離開的地方收得到觸控，在它所在之處
    // 卻收不到(P108,平板 AVD,2026-10-19)。ACTION_DOWN 時，把觸控點經由每個這種子元件的反矩陣換算(最上層的先),
    // 點落在其畫出範圍內的子元件以它自己的座標接下觸控。這次手勢的其餘事件沿用同一個換算：被拖曳的 view 會在手指下
    // 移動，若改用它新的矩陣換算，每一段拖曳距離都會是零。
    private var transformedTarget: SwiftViewGroup? = null
    private val transformedMapping = Matrix()

    private fun forwardTransformed(child: SwiftViewGroup, ev: MotionEvent): Boolean {
        val copy = MotionEvent.obtain(ev)
        copy.transform(transformedMapping)
        // superDispatchTouchEvent: past the child's own refusal of a touch hit-tested at its layout
        // bounds (GeometricEffectHooks).
        // superDispatchTouchEvent:越過子元件對「以版面邊界判定之觸控」的拒收(GeometricEffectHooks)。
        val handled = child.superDispatchTouchEvent(copy)
        copy.recycle()
        return handled
    }

    // Stops at the first child, from the top, that holds the point: a child
    // without an animation matrix there leaves the touch to the usual dispatch.
    // 從最上層往下，停在第一個包含該點的子元件：那裡若是沒有 animation matrix 的子元件，就交回一般的分派。
    private fun claimTransformed(ev: MotionEvent): Boolean {
        val point = FloatArray(2)
        val inverse = Matrix()
        for (i in childCount - 1 downTo 0) {
            val child = getChildAt(drawingIndex(i))
            if (child.visibility != View.VISIBLE) continue
            val x = ev.x + scrollX - child.x
            val y = ev.y + scrollY - child.y
            val transformed = child as? SwiftViewGroup
            // Only a geometric-effect SwiftViewGroup has one. 帶 animation matrix 的 SwiftViewGroup 只有幾何效果的那一種。
            val drawn = transformed?.animationMatrix
            if (transformed == null || drawn == null) {
                if (x >= 0 && y >= 0 && x < child.width && y < child.height) return false
                continue
            }
            if (!drawn.invert(inverse)) continue
            point[0] = x
            point[1] = y
            inverse.mapPoints(point)
            if (point[0] < 0 || point[1] < 0 || point[0] >= child.width || point[1] >= child.height) continue
            // Outside a content shape on the container itself, mapped through
            // its matrix as the bounds are: the next child underneath is asked.
            // 落在容器本身的 content shape 之外(與邊界一樣經其矩陣換算):改問下方的下一個子元件。
            if (!ContentShapes.contains(child, point[0], point[1])) continue
            transformedMapping.setTranslate(scrollX - child.x, scrollY - child.y)
            transformedMapping.postConcat(inverse)
            if (forwardTransformed(transformed, ev)) {
                transformedTarget = transformed
                return true
            }
            return false
        }
        return false
    }

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (HitTesting.isDisabled(this)) {
            return false
        }
        // Outside this container's own content shape a down is refused, so the parent offers it
        // to the next child underneath. / 落在本容器自身 content shape 外的 down 會被拒收，讓父容器改交給下方的下一個子元件。
        if (ev.actionMasked == MotionEvent.ACTION_DOWN && !ContentShapes.contains(this, ev.x, ev.y)) {
            return false
        }
        val action = ev.actionMasked
        if (action == MotionEvent.ACTION_DOWN) {
            overflowTarget = null
        }
        if (action == MotionEvent.ACTION_DOWN) {
            transformedTarget = null
        }
        transformedTarget?.let { target ->
            val handled = forwardTransformed(target, ev)
            if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) {
                transformedTarget = null
            }
            return handled
        }
        if (action == MotionEvent.ACTION_DOWN && claimTransformed(ev)) {
            return true
        }
        overflowTarget?.let { target ->
            val handled = forward(target, ev)
            if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) {
                overflowTarget = null
            }
            return handled
        }
        if (action == MotionEvent.ACTION_DOWN) {
            dispatchPastContentShapes(ev)?.let { return it }
        }
        if (super.dispatchTouchEvent(ev)) {
            return true
        }
        if (action != MotionEvent.ACTION_DOWN || clipChildren) {
            return false
        }
        for (i in childCount - 1 downTo 0) {
            val child = getChildAt(drawingIndex(i))
            if (child !is CustomContainer || child.visibility != View.VISIBLE) continue
            if (child.clipChildren || !child.matrix.isIdentity) continue
            val x = ev.x + scrollX - child.x
            val y = ev.y + scrollY - child.y
            // Inside its bounds it has already been offered the touch above.
            // 在它邊界內的話，上面已經交給過它了。
            if (x >= 0 && y >= 0 && x < child.width && y < child.height) continue
            if (forward(child, ev)) {
                overflowTarget = child
                return true
            }
        }
        return false
    }

    // zIndex: the order children are drawn in, back to front, as indices; null
    // for declaration order. ViewGroup draws in getChildDrawingOrder's order
    // and offers touches in its reverse, so drawing and touch follow it
    // together, and the children keep their indices. The loops here that pick
    // a child for a touch themselves walk it through drawingIndex too, and the
    // elevation check below compares Z along this order rather than the index,
    // because this is the order that is drawn.
    //
    // zIndex:子元件由後到前的繪製順序(索引);null 表示宣告順序。ViewGroup 依 getChildDrawingOrder
    // 的順序繪製，並以其反序交出觸控，所以繪製與觸控一起跟著它走，而子元件保留它們的索引。此處自行為觸控挑選子
    // 元件的迴圈也經由 drawingIndex 走它。下方的 elevation 檢查沿著這個順序(而非索引)比較 Z,因為畫出來的
    // 就是這個順序。
    // contentShape: a down that lands in a child's rectangle but outside its content shape must
    // go on to the next child underneath. ViewGroup's own dispatch cannot skip a child, so when
    // such a child exists the down is dispatched here, topmost first, passing it over; the child
    // that takes it becomes `overflowTarget`, which the rest of the gesture already follows. Null
    // when no child is passed over, so the ordinary dispatch runs unchanged. See ContentShapes.kt.
    //
    // contentShape:落在子元件矩形內、卻在其 content shape 外的 down,必須繼續交給下方的下一個子元件。
    // ViewGroup 自己的分派無法略過子元件，因此存在這種子元件時，down 改由此處由最上層往下分派並略過它；接下它的
    // 子元件成為 `overflowTarget`,手勢其餘部分本來就跟隨它。沒有子元件被略過時回傳 null,一般分派照常執行。
    // 見 ContentShapes.kt。
    private fun dispatchPastContentShapes(ev: MotionEvent): Boolean? {
        if (ContentShapes.isEmpty()) return null
        var passesOver = false
        for (i in childCount - 1 downTo 0) {
            val child = getChildAt(drawingIndex(i))
            if (child.visibility != View.VISIBLE || !ContentShapes.hasShape(child)) continue
            val x = ev.x + scrollX - child.x
            val y = ev.y + scrollY - child.y
            if (x >= 0 && y >= 0 && x < child.width && y < child.height &&
                !ContentShapes.contains(child, x, y)) {
                passesOver = true
                break
            }
        }
        if (!passesOver) return null
        for (i in childCount - 1 downTo 0) {
            val child = getChildAt(drawingIndex(i))
            if (child.visibility != View.VISIBLE) continue
            val x = ev.x + scrollX - child.x
            val y = ev.y + scrollY - child.y
            if (x < 0 || y < 0 || x >= child.width || y >= child.height) continue
            if (!ContentShapes.contains(child, x, y)) continue
            if (forward(child, ev)) {
                overflowTarget = child
                return true
            }
        }
        // No child took it: this container itself, as ViewGroup does.
        // 沒有子元件接下：交給本容器自己，與 ViewGroup 的做法相同。
        return onTouchEvent(ev)
    }

    private var drawingOrder: IntArray? = null

    fun setDrawingOrder(order: IntArray) {
        val next = if (order.isEmpty()) null else order
        if (next == null && drawingOrder == null) return
        drawingOrder = next
        isChildrenDrawingOrderEnabled = next != null
        invalidate()
    }

    // The index of the child drawn at `position`, counting from the back.
    // 由後往前數，第 `position` 個被畫出的子元件的索引。
    private fun drawingIndex(position: Int): Int {
        val order = drawingOrder
        return if (order != null && order.size == childCount) order[position] else position
    }

    override fun getChildDrawingOrder(childCount: Int, drawingPosition: Int): Int {
        val order = drawingOrder
        return if (order != null && order.size == childCount) order[drawingPosition] else drawingPosition
    }

    // Android orders siblings by Z first and by child index second. SwiftCrossUI
    // orders them by index alone: a ZStack's later child covers its earlier one,
    // and that is the whole of what a ZStack promises. When a native widget
    // carries a theme elevation, the two orderings disagree and Android's wins.
    //
    // Measured 2026-09-03 on P10, whose ZStack is `Button` then an opaque
    // `Color.orange`. The tree was built correctly -- Button at index 0, the
    // orange's container at index 1 -- and the button still drew on top, because
    // the platform button style gives it `elevation=5.25` (2dp at density 2.625)
    // against the orange's 0. On iOS and macOS the button is invisible, which is
    // what P10's own comment says it is for; on Android it was legible through
    // an opaque rectangle.
    //
    // Only when they disagree. A container whose Z values already rise with the
    // index is left alone, which is nearly all of them -- a button usually sits
    // alone in its wrapper, and its shadow is a real part of how Android looks.
    // The flattening is applied where a later sibling is being covered by an
    // earlier one, and there a shadow cast through the thing on top would be
    // wrong anyway.
    //
    // Android 先依 Z、再依子元件索引來排序同層元件。SwiftCrossUI 只依索引排序：ZStack 中較晚的
    // 子元件覆蓋較早的，而那就是 ZStack 所承諾的全部。當一個原生 widget 帶有來自主題的 elevation
    // 時，兩種排序就會衝突，而勝出的是 Android 的。
    //
    // 2026-09-03 於 P10 上實測，其 ZStack 為一個 `Button` 之後接一個不透明的 `Color.orange`。
    // 該樹是正確建構的——Button 在索引 0、橘色的容器在索引 1——而按鈕依然畫在上面，因為平台的按鈕
    // 樣式給了它 `elevation=5.25`（density 2.625 下的 2dp），而橘色是 0。在 iOS 與 macOS 上那顆
    // 按鈕是看不見的，那正是 P10 自己的註解所說的用途；在 Android 上它卻透過一個不透明矩形清晰可讀。
    //
    // 僅在兩者衝突時才處理。Z 值本來就隨索引遞增的容器完全不受影響，而那幾乎是全部——一顆按鈕通常
    // 獨自位於它自己的外層中，而它的陰影是 Android 外觀真實的一部分。此處的壓平只施加於「較晚的
    // 同層元件正被較早的蓋住」之處，而在那裡，一道穿過上方物件投下的陰影本來就是錯的。
    private fun enforceDeclarationOrder() {
        if (childCount < 2) {
            return
        }

        var highest = 0f
        var disagrees = false
        for (i in 0..<childCount) {
            val z = getChildAt(drawingIndex(i)).z
            if (z < highest) {
                disagrees = true
                break
            }
            if (z > highest) {
                highest = z
            }
        }

        if (!disagrees) {
            return
        }

        // The state-list animator first, and that ordering is not incidental.
        // Cancelling translationZ alone was measured to do nothing: the
        // animator owns that property on a platform button and puts its own
        // value back, so the tree still read `Button z=5.25` after a pass that
        // had just set it to zero. Clearing the animator, then the two
        // properties, is what holds.
        //
        // 先處理 state-list animator，而這個順序不是偶然的。實測顯示，只取消 translationZ 什麼也
        // 做不到：在平台按鈕上，那個屬性是由該 animator 所擁有的，它會把自己的值放回去，因此在一次
        // 剛把它設為零的處理之後，樹狀結構讀到的仍是 `Button z=5.25`。先清除 animator、再清除那兩個
        // 屬性，才站得住。
        for (i in 0..<childCount) {
            val child = getChildAt(i)
            child.stateListAnimator = null
            child.translationZ = 0f
            child.elevation = 0f
        }
    }

    override protected fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        for (i in 0..<childCount) {
            val child = getChildAt(i)
            val layoutParams = child.layoutParams as LayoutParams
            child.layout(
                layoutParams.x,
                layoutParams.y,
                layoutParams.x + layoutParams.width,
                layoutParams.y + layoutParams.height,
            )
        }
    }

    // Checked here rather than in onLayout, because at layout time the value
    // this has to correct does not exist yet. A platform button gets its
    // elevation from the state-list animator, which runs when the view's
    // drawable state is first set -- after layout, before the first draw. Run
    // in onLayout, the check sees every child at z=0, finds nothing to correct
    // and leaves the button on top; a tree dump then still reads
    // `Button z=5.25 tz=0.0`, which is what a check that runs too early looks
    // like.
    //
    // Converges in one extra frame: the correcting pass invalidates, the next
    // pass finds the orders agree and changes nothing.
    //
    // 在此處檢查而非在 onLayout 中，因為在版面計算的時點，這個機制所要修正的那個值根本還不存在。
    // 平台按鈕的 elevation 來自 state-list animator，而它是在該 view 的 drawable state 首次被設定時
    // 執行的——晚於版面、早於首次繪製。若在 onLayout 中執行，檢查看到的每個子元件都是
    // z=0，因而認定沒有東西需要修正，於是按鈕依然在上面；此時的樹狀 dump 仍讀作
    // `Button z=5.25 tz=0.0`，而那正是「一個執行得太早的檢查」的模樣。
    //
    // 一個額外的影格即收斂：進行修正的那一輪會觸發 invalidate，而下一輪會發現兩種排序已一致，
    // 因此不做任何改變。
    override protected fun dispatchDraw(canvas: android.graphics.Canvas) {
        enforceDeclarationOrder()
        super.dispatchDraw(canvas)
    }
}
