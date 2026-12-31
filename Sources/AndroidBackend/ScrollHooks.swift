import AndroidKit
import SwiftJava

/// A `ScrollView` on Android: a `SwiftViewGroup` that moves its one child in and out of a
/// vertical `ScrollView` and a `HorizontalScrollView` as the axes change. It was
/// `ScrollContainer.kt` until 2026-12-17; the steps are the same, moved into Swift, and none of
/// them is a hook, so the container itself never crosses JNI.
///
/// The two scroll views are found by position, not kept here, while they are in the container:
/// a mounted one is a child of the container (or of the other one), so a reference to it from
/// this object would be a JNI global reference to a view whose parent holds this object. Only an
/// unmounted one, which has no parent, is kept (`spareVertical` / `spareHorizontal`), so it is the
/// same object when it comes back. `stack` records which is outermost, exactly as the Kotlin
/// `updateScroll` nested them: the axis added last wraps whatever the container held.
///
/// Android 上的 `ScrollView`:一個隨著軸向改變，把它唯一的子 view 移進、移出一個垂直 `ScrollView` 與一個
/// `HorizontalScrollView` 的 `SwiftViewGroup`。2026-12-17 之前它是 `ScrollContainer.kt`;步驟相同、移到 Swift,而且
/// 沒有任何一步是 hook,所以容器本身從不跨 JNI。兩個捲動視圖在容器裡時以位置找到，不存在這裡：掛載中的捲動視圖是容器
/// (或另一個捲動視圖)的子 view,從這個物件指向它的參照，會是一個指向「其父 view 持有這個物件」之 view 的 JNI 全域參照。
/// 只有未掛載、沒有父 view 的那個才保留在這裡(`spareVertical` / `spareHorizontal`),所以它回來時是同一個物件。
/// `stack` 記錄哪一個在最外層，與 Kotlin 的 `updateScroll` 的巢狀方式完全相同：最後加入的軸包住容器原本裝的東西。
final class ScrollHooks: SwiftViewGroupHooks {
    enum Axis {
        case vertical
        case horizontal
    }

    let hooks: SwiftHooks = []

    /// The mounted scroll views, outermost first. 掛載中的捲動視圖，最外層在前。
    private var stack: [Axis] = []
    private var spareVertical: AndroidKit.ScrollView?
    private var spareHorizontal: AndroidKit.HorizontalScrollView?

    /// Called after every scroll of either scroll view, for `ScrollOffsetReporting`
    /// (scrollTransition and co.). Each scroll view gets the listener only while this is set, so
    /// a scroll view nobody watches does not cross JNI for its scrolls.
    /// 任一捲動視圖每次捲動後呼叫，供 `ScrollOffsetReporting`(scrollTransition 等)使用。只有設定了它時捲動視圖才裝上
    /// listener,所以沒人觀察的捲動視圖不會為捲動跨 JNI。
    private var scrollAction: (() -> Void)?
    private var scrollListener: AndroidView.View.OnScrollChangeListener?

    /// A container holding `child`, as `ScrollContainer(activity, child)` was.
    /// 裝著 `child` 的容器，與 `ScrollContainer(activity, child)` 相同。
    static func makeContainer(
        _ context: AndroidKit.Context?,
        child: AndroidKit.View,
        environment: JNIEnvironment?
    ) -> SwiftViewGroup {
        let hooks = ScrollHooks()
        let container = SwiftViewGroup(context, hooks: hooks, environment: environment)
        child.setLayoutParams(container.fillLayoutParams())
        container.addView(child)

        // Nested scrolling is enabled on both, because every one of these sits
        // inside another scroll view: RootScrollHost wraps the whole page. Without
        // it the OUTER ScrollView's onInterceptTouchEvent takes any vertical drag
        // past touch slop, since it only stands back when a child has started a
        // nested scroll. P34 showed it on 2026-09-30: a drag inside its
        // 360-point list moved the whole page (header y 404 -> 109) and left
        // "Row 0" at the top of the list. With it enabled the inner view scrolls
        // first and hands what it cannot consume -- at either end -- to the page.
        //
        // 兩者都啟用 nested scrolling,因為每一個都位於另一個捲動視圖之內:RootScrollHost 包住了整個
        // 頁面。沒有它時，**外層** ScrollView 的 onInterceptTouchEvent 會搶走任何超過 touch slop 的
        // 垂直拖曳，因為只有在子元件已開始 nested scroll 時它才會讓開。P34 在 2026-09-30 呈現了這一點：
        // 在它 360 點高的清單裡拖曳，移動的是整個頁面(標題 y 404 -> 109),而清單頂端仍是「Row 0」。
        // 啟用之後，內層先捲，捲不動的部分——在任一端——再交給頁面。
        let vertical = AndroidKit.ScrollView(javaHolder: container.newScrollView(true)!.javaHolder)
        vertical.setLayoutParams(container.fillLayoutParams())
        vertical.setNestedScrollingEnabled(true)
        hooks.spareVertical = vertical

        let horizontal = AndroidKit.HorizontalScrollView(javaHolder: container.newScrollView(false)!.javaHolder)
        horizontal.setLayoutParams(container.fillLayoutParams())
        horizontal.setNestedScrollingEnabled(true)
        hooks.spareHorizontal = horizontal

        return container
    }

    /// The view at `depth` below the container: 0 is the container's child.
    /// 容器底下第 `depth` 層的 view:0 是容器的子 view。
    private func view(atDepth depth: Int, in container: SwiftViewGroup) -> AndroidKit.View? {
        var node: AndroidKit.View? = container.getChildAt(0)
        for _ in 0..<depth {
            guard let current = node else { return nil }
            // A scroll view at a depth `stack` records; no instance check needed.
            // `stack` 記錄的那一層必是捲動視圖，不需要型別檢查。
            node = AndroidKit.FrameLayout(javaHolder: current.javaHolder).getChildAt(0)
        }
        return node
    }

    private func vertical(in container: SwiftViewGroup) -> AndroidKit.ScrollView? {
        guard let depth = stack.firstIndex(of: .vertical) else { return nil }
        return view(atDepth: depth, in: container).map { AndroidKit.ScrollView(javaHolder: $0.javaHolder) }
    }

    private func horizontal(in container: SwiftViewGroup) -> AndroidKit.HorizontalScrollView? {
        guard let depth = stack.firstIndex(of: .horizontal) else { return nil }
        return view(atDepth: depth, in: container).map { AndroidKit.HorizontalScrollView(javaHolder: $0.javaHolder) }
    }

    func setScrollAction(_ action: (() -> Void)?, view container: SwiftViewGroup) {
        scrollAction = action
        let listener: AndroidView.View.OnScrollChangeListener?
        if action == nil {
            listener = nil
        } else if let scrollListener {
            listener = scrollListener
        } else {
            let callback = SwiftCallback { [weak self] event, _ in
                if event == .scrollChange {
                    self?.scrollAction?()
                }
                return nil
            }
            scrollListener = callback.as(AndroidView.View.OnScrollChangeListener.self)
            listener = scrollListener
        }
        (vertical(in: container) ?? spareVertical)?.setOnScrollChangeListener(listener)
        (horizontal(in: container) ?? spareHorizontal)?.setOnScrollChangeListener(listener)
    }

    /// Pixels; 0 on an axis that is not scrolling. 像素；未捲動的軸為 0。
    func contentOffset(in container: SwiftViewGroup) -> (x: Int32, y: Int32) {
        var offset: (x: Int32, y: Int32) = (0, 0)
        var node: AndroidKit.View? = container.getChildAt(0)
        for (depth, axis) in stack.enumerated() {
            if depth > 0, let current = node {
                node = AndroidKit.FrameLayout(javaHolder: current.javaHolder).getChildAt(0)
            }
            guard let scrollView = node else { break }
            switch axis {
                case .vertical: offset.y = scrollView.getScrollY()
                case .horizontal: offset.x = scrollView.getScrollX()
            }
        }
        return offset
    }

    func updateScroll(vertical wantsVertical: Bool, horizontal wantsHorizontal: Bool, in container: SwiftViewGroup) {
        if !wantsHorizontal, let depth = stack.firstIndex(of: .horizontal),
            let scrollView = horizontal(in: container)
        {
            unmount(scrollView, depth: depth, in: container)
            spareHorizontal = scrollView
        }

        if !wantsVertical, let depth = stack.firstIndex(of: .vertical),
            let scrollView = vertical(in: container)
        {
            unmount(scrollView, depth: depth, in: container)
            spareVertical = scrollView
        }

        if wantsHorizontal, !stack.contains(.horizontal), let scrollView = spareHorizontal {
            mount(scrollView, as: .horizontal, in: container)
            spareHorizontal = nil
        }

        if wantsVertical, !stack.contains(.vertical), let scrollView = spareVertical {
            mount(scrollView, as: .vertical, in: container)
            spareVertical = nil
        }
    }

    /// The scroll view's child goes back to the scroll view's parent in its place.
    /// 捲動視圖的子 view 回到捲動視圖的父 view 中、取代它的位置。
    private func unmount(_ scrollView: AndroidKit.FrameLayout, depth: Int, in container: SwiftViewGroup) {
        let parent: AndroidKit.ViewGroup =
            depth == 0
                ? container
                : AndroidKit.FrameLayout(javaHolder: view(atDepth: depth - 1, in: container)!.javaHolder)
        guard let child = scrollView.getChildAt(0) else { return }
        defer { stack.remove(at: depth) }
        // Taking out the child that holds the focus would clear it: the letters typed next
        // reached nothing once the keyboard changed the height (P117). Both views are in the
        // window at that moment, so the child never leaves it.
        // 把持有焦點的子 view 拿出來會清掉焦點：鍵盤一改變高度，接著打的字就沒有去處(P117)。那一刻兩個 view 都在視窗裡，
        // 所以子 view 從不離開視窗。
        if child.hasFocus() {
            container.moveChild(child, scrollView, parent)
            parent.removeView(scrollView)
        } else {
            scrollView.removeView(child)
            parent.removeView(scrollView)
            parent.addView(child)
        }
    }

    /// The scroll view wraps whatever the container holds. 捲動視圖包住容器原本裝的東西。
    private func mount(_ scrollView: AndroidKit.FrameLayout, as axis: Axis, in container: SwiftViewGroup) {
        guard let ownChild = container.getChildAt(0) else { return }
        // As in `unmount`. 與 `unmount` 相同。
        if ownChild.hasFocus() {
            container.addView(scrollView)
            container.moveChild(ownChild, container, scrollView)
        } else {
            container.removeView(ownChild)
            scrollView.addView(ownChild)
            container.addView(scrollView)
        }
        stack.insert(axis, at: 0)
    }

    /// Scrolls so that `child` is visible, optionally placing it at `anchorX` / `anchorY`
    /// within the viewport. A negative anchor means "no anchor" -- take the shortest scroll that
    /// makes the child visible.
    ///
    /// A no-op on an axis whose scroll view is not mounted: a container that is not scrolling
    /// vertically has no vertical position to move to.
    ///
    /// `requestRectangleOnScreen` rather than arithmetic for the anchorless case: it is the
    /// platform's own "make this visible", it already knows about padding and insets, and it
    /// takes the shortest path.
    ///
    /// 捲動使 `child` 可見，並可選擇性地把它放在視口中 `anchorX` / `anchorY` 的位置。負值的 anchor 代表「沒有
    /// anchor」——採取讓該子元件可見的最短捲動。對於捲動視圖未被掛載的那個軸，這是一個 no-op:一個並未垂直捲動的容器，
    /// 沒有垂直位置可移動。無 anchor 的情況使用 `requestRectangleOnScreen` 而非自行計算：那是該平台自己的「讓這個可見」,
    /// 它已經知道 padding 與 inset 的存在，而且採取的是最短路徑。
    func scrollToChild(_ child: AndroidKit.View, anchorX: Float, anchorY: Float, in container: SwiftViewGroup) {
        if anchorX < 0 && anchorY < 0 {
            let rect = AndroidGraphics.Rect(0, 0, child.getWidth(), child.getHeight())
            _ = child.requestRectangleOnScreen(rect, true)
            return
        }

        if anchorY >= 0, let scrollView = vertical(in: container) {
            let top = Self.offset(of: child, within: scrollView, vertical: true)
            let viewport = scrollView.getHeight()
            let target = Int32(Float(top) - Float(viewport - child.getHeight()) * anchorY)
            scrollView.scrollTo(scrollView.getScrollX(), max(target, 0))
        }

        if anchorX >= 0, let scrollView = horizontal(in: container) {
            let left = Self.offset(of: child, within: scrollView, vertical: false)
            let viewport = scrollView.getWidth()
            let target = Int32(Float(left) - Float(viewport - child.getWidth()) * anchorX)
            scrollView.scrollTo(max(target, 0), scrollView.getScrollY())
        }
    }

    /// The child's offset inside `ancestor`, summed up the parent chain.
    ///
    /// Not `getLocationOnScreen`, whose answer moves with the window, the status bar and any
    /// parent that is itself scrolled -- and this is called precisely when a parent IS scrolled,
    /// so those two differ by exactly the amount being corrected for.
    ///
    /// 該子元件在 `ancestor` 之內的位移，沿著 parent 鏈累加而得。不使用 `getLocationOnScreen`,它的答案會隨著視窗、
    /// 狀態列、以及任何本身正被捲動的 parent 而改變——而這裡被呼叫的時機，正是某個 parent **正在**被捲動的時候。
    private static func offset(of child: AndroidKit.View, within ancestor: AndroidKit.View, vertical: Bool) -> Int32 {
        var offset: Int32 = 0
        var current = child
        while !current.equals(ancestor) {
            offset += vertical ? current.getTop() : current.getLeft()
            guard let parent = current.getParent()?.as(AndroidKit.View.self) else { return offset }
            current = parent
        }
        return offset
    }
}
