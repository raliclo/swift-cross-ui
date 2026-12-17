import AndroidGraphics
import AndroidKit
import SwiftJava

// Every JNI call in the bindings throws, and the class lookups below cannot fail at run time, so
// force tries are allowed in this file, as in the rest of the backend.
// 綁定裡每個 JNI 呼叫都會 throw,而下方的類別查找在執行期不會失敗，所以本檔與 backend 其他檔一樣允許 force try。
// swiftlint:disable force_try

/// The Swift side of `Kotlin/CustomContainer.kt`: a `SwiftViewGroup` subclass that adds only its
/// LayoutParams type. Its hooks are `CustomContainerHooks` below.
/// `Kotlin/CustomContainer.kt` 的 Swift 側：只多了 LayoutParams 型別的 `SwiftViewGroup` 子類別。其 hook 是下方的
/// `CustomContainerHooks`。
@JavaClass(
    "dev.swiftcrossui.androidbackend.CustomContainer",
    extends: SwiftViewGroup.self
)
class CustomContainer: SwiftViewGroup {
    @JavaMethod
    @_nonoverride convenience init(
        context: AndroidKit.Context?,
        handle: SwiftObject?,
        hooks: Int32,
        environment: JNIEnvironment? = nil
    )
}

extension CustomContainer {
    /// A container driven by a new `CustomContainerHooks`. 由一個新的 `CustomContainerHooks` 驅動的容器。
    static func make(_ context: AndroidKit.Context?, environment: JNIEnvironment? = nil) -> CustomContainer {
        let hooks = CustomContainerHooks()
        let handle = SwiftObject(hooks as AnyObject, environment: environment)
        return CustomContainer(context: context, handle: handle, hooks: hooks.hooks.rawValue, environment: environment)
    }

    @JavaClass(
        "dev.swiftcrossui.androidbackend.CustomContainer$LayoutParams",
        extends: AndroidKit.FrameLayout.LayoutParams.self
    )
    class LayoutParams: AndroidKit.FrameLayout.LayoutParams {
        @JavaMethod
        func getX() -> Int32

        @JavaMethod
        func setX(_ x: Int32)

        @JavaMethod
        func getY() -> Int32

        @JavaMethod
        func setY(_ y: Int32)
    }
}

/// Platform constants these containers compare against. They are `static final int`s of the
/// Android SDK, which javac inlines into every app, so they cannot differ between devices.
/// 這些容器拿來比較的平台常數。它們是 Android SDK 的 `static final int`,javac 會把它們內嵌進每個 app,所以不可能因裝置而異。
enum GestureContainerConstants {
    static let actionDown: Int32 = 0  // MotionEvent.ACTION_DOWN
    static let actionUp: Int32 = 1  // MotionEvent.ACTION_UP
    static let actionMove: Int32 = 2  // MotionEvent.ACTION_MOVE
    static let actionCancel: Int32 = 3  // MotionEvent.ACTION_CANCEL
    static let actionPointerDown: Int32 = 5  // MotionEvent.ACTION_POINTER_DOWN
    static let actionPointerUp: Int32 = 6  // MotionEvent.ACTION_POINTER_UP
    static let actionScroll: Int32 = 8  // MotionEvent.ACTION_SCROLL
    static let axisVScroll: Int32 = 9  // MotionEvent.AXIS_VSCROLL
    static let axisHScroll: Int32 = 10  // MotionEvent.AXIS_HSCROLL
    static let visible: Int32 = 0  // View.VISIBLE
    static let wrapContent: Int32 = -2  // ViewGroup.LayoutParams.WRAP_CONTENT
    static let gravityCenter: Int32 = 17  // Gravity.CENTER

    // View.MeasureSpec: the mode is the top two bits. View.MeasureSpec:模式是最高兩個位元。
    static let measureModeMask = Int32(bitPattern: 0xC000_0000)
    static let measureExactly: Int32 = 0x4000_0000
    static let measureAtMost = Int32(bitPattern: 0x8000_0000)

    /// `MeasureSpec.makeMeasureSpec(size, EXACTLY)` as Android computes it for apps targeting API
    /// 17 and later. 與 Android 為目標 API 17 以上的 app 所算的 `MeasureSpec.makeMeasureSpec(size, EXACTLY)` 相同。
    static func exactly(_ size: Int32) -> Int32 {
        (size & ~measureModeMask) | measureExactly
    }

    /// `MeasureSpec.getSize`. `MeasureSpec.getSize`。
    static func specSize(_ spec: Int32) -> Int32 {
        spec & ~measureModeMask
    }

    /// `View.resolveSize(0, spec)`: the spec's size when EXACTLY, else 0 (AT_MOST keeps the smaller
    /// of 0 and the size; UNSPECIFIED keeps 0).
    /// `View.resolveSize(0, spec)`:EXACTLY 時為 spec 的尺寸，否則為 0(AT_MOST 取 0 與尺寸中較小者;UNSPECIFIED 取 0)。
    static func resolveZero(_ spec: Int32) -> Int32 {
        spec & measureModeMask == measureExactly ? specSize(spec) : 0
    }

    /// Class objects kept, because each `JavaClass` construction is a class-loader lookup.
    /// 保留類別物件，因為每次建構 `JavaClass` 都要經過一次 class loader 查找。
    nonisolated(unsafe) static let motionEvents = try! JavaClass<AndroidView.MotionEvent>()
    nonisolated(unsafe) static let viewConfigurations = try! JavaClass<AndroidView.ViewConfiguration>()
    nonisolated(unsafe) static let hitTesting = try! JavaClass<ContainerHitTesting>()
    nonisolated(unsafe) static let contentShapes = try! JavaClass<ContainerContentShapes>()
}

/// `HitTesting.kt`'s query, bound here for the container's dispatch. 為容器的分派在此綁定 `HitTesting.kt` 的查詢。
@JavaClass("dev.swiftcrossui.androidbackend.HitTesting")
class ContainerHitTesting: JavaObject {}

extension JavaClass<ContainerHitTesting> {
    @JavaStaticMethod
    func isDisabled(_ view: AndroidKit.View?) -> Bool
}

/// `ContentShapes.kt`'s queries, bound here for the container's dispatch. 為容器的分派在此綁定 `ContentShapes.kt` 的查詢。
@JavaClass("dev.swiftcrossui.androidbackend.ContentShapes")
class ContainerContentShapes: JavaObject {}

extension JavaClass<ContainerContentShapes> {
    @JavaStaticMethod
    func isEmpty() -> Bool

    @JavaStaticMethod
    func hasShape(_ view: AndroidKit.View?) -> Bool

    @JavaStaticMethod
    func contains(_ view: AndroidKit.View?, _ x: Float, _ y: Float) -> Bool
}

/// `View.setStateListAnimator`, which AndroidKit does not bind (AndroidView does not import
/// AndroidAnimation). / AndroidKit 沒有綁定 `View.setStateListAnimator`(AndroidView 沒有引入 AndroidAnimation)。
@JavaClass("android.animation.StateListAnimator")
class ContainerStateListAnimator: JavaObject {}

@JavaClass("android.view.View")
class ContainerElevatedView: JavaObject {
    @JavaMethod
    func setStateListAnimator(_ animator: ContainerStateListAnimator?)
}

/// What `CustomContainer.kt` did until 2026-12-17, step for step, as the hooks of its
/// `SwiftViewGroup`.
///
/// **Not clipped.** Android is the only one of these backends that clips a child to its parent by
/// default. `UIView.clipsToBounds` is false, an `NSView` does not clip, and GTK draws outside an
/// allocation; `ViewGroup.clipChildren` is true. So a view the layout system deliberately moved
/// outside its cell -- an offset, a rotation, a scale -- was drawn correctly and then cut at the
/// cell edge. Measured 2026-09-03 on P40: the offset tile lost 106 pixels on its right and 53 at
/// its bottom; the rotated and sheared tiles stopped at x 675, the right edge of their
/// pre-transform frames. `BackendFeatures.Clipping` turns `clipChildren` back on for the one
/// container asked to clip. The Kotlin init sets both flags.
///
/// **不裁切。** Android 是這些 backend 中唯一預設把子元件裁切到父元件範圍內的:`UIView.clipsToBounds` 為 false,`NSView`
/// 不裁切,GTK 會畫到 allocation 之外;而 `ViewGroup.clipChildren` 為 true。因此被版面系統刻意移出格位的 view(offset、旋轉、
/// 縮放)會被正確繪製，然後在格位邊緣被切掉。2026-09-03 於 P40 實測:offset 磚右側失去 106 像素、底部失去 53 像素;旋轉與傾斜
/// 的磚止於 x 675,即變換前方框的右緣。`BackendFeatures.Clipping` 為被要求裁切的那一個容器重新開啟 `clipChildren`。兩個旗標
/// 由 Kotlin 的 init 設定。
///
/// **JNI per touch event, measured by reading the code (2026-12-17).** Every container a touch
/// passes through costs, on a MOVE, the hook call, `HitTesting.isDisabled`, `getActionMasked` and
/// `superDispatchTouchEvent`: 4 calls into Java where the Kotlin class made none. A DOWN adds the
/// content-shape checks and a walk of the children (about 6 calls per child visited); an UP or
/// CANCEL is the same as a MOVE.
///
/// **每個觸控事件的 JNI 次數(2026-12-17 讀程式碼得出)。** 觸控經過的每個容器，在 MOVE 時要付出 hook 呼叫、
/// `HitTesting.isDisabled`、`getActionMasked` 與 `superDispatchTouchEvent`:4 次進入 Java,Kotlin 類別則是 0 次。DOWN 另加
/// content shape 檢查與子元件走訪(每個走訪到的子元件約 6 次);UP 或 CANCEL 與 MOVE 相同。
final class CustomContainerHooks: SwiftViewGroupHooks {
    private static let baseHooks: SwiftHooks = [.measure, .layout, .dispatchDraw, .dispatchTouch]

    private(set) var hooks: SwiftHooks = CustomContainerHooks.baseHooks

    private typealias Constants = GestureContainerConstants

    /// Child indices back to front, or nil for declaration order; see `setDrawingOrder`.
    /// 由後到前的子元件索引,nil 表示宣告順序；見 `setDrawingOrder`。
    private var drawingOrder: [Int32]?

    /// The child a touch outside its bounds was handed to, until the gesture ends.
    /// 一次觸控落在其邊界之外、卻被交給它的那個子元件，直到手勢結束。
    private var overflowTarget: AndroidKit.View?

    /// The child drawn through an animation matrix that took this gesture, and the mapping from
    /// this container's coordinates into it, kept for the rest of the gesture.
    /// 接下這次手勢、經 animation matrix 繪製的子元件，以及由本容器座標換算到它的矩陣，沿用到手勢結束。
    private var transformedTarget: SwiftViewGroup?
    private var transformedMapping: AndroidGraphics.Matrix?

    // MARK: Measure and layout

    /// **Sentinels resolved against the spec.** MATCH_PARENT is -1 and WRAP_CONTENT is -2; they
    /// are sentinels in layoutParams, and setMeasuredDimension takes a dimension. Passing one
    /// through gave the root container `self=-1x-1` with a child of 1078x2207, and the window drew
    /// nothing: nine presses of P12's "Increment counter" left the page intact and the tenth, where
    /// the number needs a second digit, took the non-white pixel count from 378953 to 0. A negative
    /// request means "as big as the parent offered"; children get explicit sizes from the layout
    /// system (`setSize(of:to:)`), so each is measured EXACTLY at its own layoutParams size. A
    /// child with odd sizes there (1073741822, or <= 0) is one SwiftCrossUI never sized.
    ///
    /// **哨兵值依 spec 解析。** MATCH_PARENT 是 -1、WRAP_CONTENT 是 -2,在 layoutParams 中是哨兵值，而 setMeasuredDimension
    /// 要的是尺寸。直接傳過去曾讓根容器得到 `self=-1x-1`、子元件卻是 1078x2207,視窗什麼都不畫:P12 的「Increment counter」按九次
    /// 頁面完好，第十次(數字需要第二位數)把非白像素數從 378953 變成 0。負的請求值意味著「與父容器提供的一樣大」;子元件由版面系統
    /// 指派明確尺寸(`setSize(of:to:)`),所以各自以 layoutParams 的尺寸做 EXACTLY 量測。那裡尺寸怪異(1073741822 或 <= 0)的
    /// 子元件，是 SwiftCrossUI 從未設定尺寸的。
    func measure(_ view: SwiftViewGroup, widthSpec: Int32, heightSpec: Int32) {
        let own = view.getLayoutParams()
        let width = own.map { $0.width } ?? -1
        let height = own.map { $0.height } ?? -1
        view.setMeasured(
            width >= 0 ? width : Constants.specSize(widthSpec),
            height >= 0 ? height : Constants.specSize(heightSpec)
        )
        for index in 0..<view.getChildCount() {
            guard let child = view.getChildAt(index), let params = child.getLayoutParams() else {
                continue
            }
            child.measure(Constants.exactly(params.width), Constants.exactly(params.height))
        }
    }

    /// Each child at the position and size SwiftCrossUI assigned it.
    /// 每個子元件放在 SwiftCrossUI 指派給它的位置與尺寸。
    func layout(_ view: SwiftViewGroup, changed: Bool, left: Int32, top: Int32, right: Int32, bottom: Int32) {
        for index in 0..<view.getChildCount() {
            guard let child = view.getChildAt(index) else { continue }
            let params = child.getLayoutParams().as(CustomContainer.LayoutParams.self)!
            let x = params.getX()
            let y = params.getY()
            child.layout(x, y, x + params.width, y + params.height)
        }
    }

    // MARK: Drawing order and elevation

    /// **zIndex.** ViewGroup draws in getChildDrawingOrder's order and offers touches in its
    /// reverse, so drawing and touch follow it together, and the children keep their indices. The
    /// touch loops below walk it through `drawingIndex` too. The hook bit is set only while an
    /// order is, so a container without one does not cross JNI for it.
    ///
    /// **zIndex。** ViewGroup 依 getChildDrawingOrder 的順序繪製、以其反序交出觸控，所以繪製與觸控一起跟著它走，子元件保留
    /// 自己的索引。下方的觸控迴圈也經由 `drawingIndex` 走它。只有設了順序時才設定此 hook 位元，沒有順序的容器不必為它跨 JNI。
    func setDrawingOrder(_ order: [Int32], of view: SwiftViewGroup) {
        let next = order.isEmpty ? nil : order
        if next == nil && drawingOrder == nil { return }
        drawingOrder = next
        let wanted =
            next == nil ? Self.baseHooks : Self.baseHooks.union(.childDrawingOrder)
        if wanted != hooks {
            hooks = wanted
            // The Kotlin setter also turns isChildrenDrawingOrderEnabled on or off with the bit.
            // Kotlin 的 setter 也會隨這個位元開關 isChildrenDrawingOrderEnabled。
            view.setHooks(wanted.rawValue)
        }
        view.invalidate()
    }

    /// The index of the child drawn at `position`, counting from the back.
    /// 由後往前數，第 `position` 個被畫出的子元件的索引。
    private func drawingIndex(_ position: Int32, count: Int32) -> Int32 {
        if let order = drawingOrder, order.count == Int(count) { order[Int(position)] } else { position }
    }

    func childDrawingOrder(_ view: SwiftViewGroup, childCount: Int32, drawingPosition: Int32) -> Int32 {
        drawingIndex(drawingPosition, count: childCount)
    }

    /// **Declaration order over theme elevation.** Android orders siblings by Z first and by index
    /// second; SwiftCrossUI by index alone. Measured 2026-09-03 on P10, whose ZStack is `Button`
    /// then an opaque `Color.orange`: the button still drew on top, because the platform button
    /// style gives it `elevation=5.25` (2dp at density 2.625). Only where the orders disagree are
    /// the children flattened -- the state-list animator first, because it owns translationZ on a
    /// platform button and puts its own value back (a pass that set it to zero still read
    /// `Button z=5.25`). Checked in dispatchDraw, not layout: the animator sets the elevation after
    /// layout and before the first draw. Converges in one extra frame.
    ///
    /// **宣告順序優先於主題 elevation。** Android 先依 Z、再依索引排序同層元件;SwiftCrossUI 只依索引。2026-09-03 於 P10
    /// 實測，其 ZStack 為 `Button` 之後接不透明的 `Color.orange`:按鈕仍畫在上面，因為平台按鈕樣式給它 `elevation=5.25`
    /// (density 2.625 下的 2dp)。只有兩種順序衝突時才壓平子元件——先清 state-list animator,因為平台按鈕上的 translationZ
    /// 歸它所有、它會把自己的值放回去(一次把它設為零的處理之後仍讀到 `Button z=5.25`)。在 dispatchDraw 而非 layout 中檢查:
    /// animator 在 layout 之後、首次繪製之前才設定 elevation。多一個影格即收斂。
    func dispatchDraw(_ view: SwiftViewGroup, canvas: AndroidGraphics.Canvas) {
        enforceDeclarationOrder(view)
        view.superDispatchDraw(canvas)
    }

    private func enforceDeclarationOrder(_ view: SwiftViewGroup) {
        let count = view.getChildCount()
        guard count >= 2 else { return }
        var highest: Float = 0
        var disagrees = false
        for position in 0..<count {
            guard let child = view.getChildAt(drawingIndex(position, count: count)) else { continue }
            let z = child.getZ()
            if z < highest {
                disagrees = true
                break
            }
            if z > highest { highest = z }
        }
        guard disagrees else { return }
        for index in 0..<count {
            guard let child = view.getChildAt(index) else { continue }
            child.as(ContainerElevatedView.self)!.setStateListAnimator(nil)
            child.setTranslationZ(0)
            child.setElevation(0)
        }
    }

    // MARK: Touch

    /// **Refusing, not consuming.** Returning false lets the ViewGroup above carry on to the child
    /// underneath, which is the whole of what `allowsHitTesting(false)` promises (HitTesting.kt);
    /// checked here because this is the one call the whole subtree passes through. A down outside
    /// this container's own content shape is refused the same way.
    ///
    /// **拒收，而非吃掉。** 回傳 false 讓上層 ViewGroup 繼續交給下方的子元件，那就是 `allowsHitTesting(false)` 承諾的全部
    /// (HitTesting.kt);在此檢查，因為這是整棵子樹都要經過的那一個呼叫。落在本容器自身 content shape 外的 down 也同樣拒收。
    func dispatchTouchEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        if Constants.hitTesting.isDisabled(view) { return false }
        let action = event.getActionMasked()
        let isDown = action == Constants.actionDown
        let ends = action == Constants.actionUp || action == Constants.actionCancel
        if isDown {
            if !Constants.contentShapes.contains(view, event.getX(), event.getY()) { return false }
            overflowTarget = nil
            transformedTarget = nil
        }
        if let target = transformedTarget {
            let handled = forwardTransformed(target, event)
            if ends { transformedTarget = nil }
            return handled
        }
        if isDown && claimTransformed(view, event) { return true }
        if let target = overflowTarget {
            let handled = forward(view, target, event)
            if ends { overflowTarget = nil }
            return handled
        }
        if isDown, let handled = dispatchPastContentShapes(view, event) { return handled }
        if view.superDispatchTouchEvent(event) { return true }
        if !isDown || view.getClipChildren() { return false }
        return claimOverflow(view, event)
    }

    private func forward(
        _ view: SwiftViewGroup,
        _ child: AndroidKit.View,
        _ event: AndroidView.MotionEvent
    ) -> Bool {
        let copy = Constants.motionEvents.obtain(event)!
        copy.offsetLocation(
            Float(view.getScrollX()) - child.getX(),
            Float(view.getScrollY()) - child.getY()
        )
        let handled = child.dispatchTouchEvent(copy)
        copy.recycle()
        return handled
    }

    /// **A child drawn through an animation matrix is touched where it is drawn.** A
    /// geometric-effect SwiftViewGroup carrying .offset, .scaleEffect, .rotationEffect or a transition
    /// draws through an animation matrix, which Android's hit test (layout bounds and getMatrix())
    /// ignores: a card thrown 300 points took touches where it had been and none where it was (P108
    /// on the tablet AVD, 2026-10-19). On ACTION_DOWN the point is mapped through each such child's
    /// inverse, topmost first, stopping at the first child that holds the point; the mapping is kept
    /// for the gesture, because remapping through a dragged view's new matrix would make every drag
    /// distance zero. `Matrix.mapRect` of a zero-size rectangle maps the point: `mapPoints` writes
    /// into a Java array, which swift-java passes as a copy.
    ///
    /// **經 animation matrix 繪製的子元件，畫在哪裡就在哪裡被觸碰。** 帶著 .offset、.scaleEffect、.rotationEffect 或轉場的
    /// 幾何效果的 SwiftViewGroup 經 animation matrix 繪製，而 Android 的觸控判定(版面邊界與 getMatrix())不看它:一張被拋出 300
    /// 點的卡片，在原處收得到觸控、在所在之處卻收不到(P108,平板 AVD,2026-10-19)。ACTION_DOWN 時把觸控點經每個這種子元件的反矩陣
    /// 換算(最上層的先),停在第一個包含該點的子元件;換算沿用到手勢結束，因為以被拖曳 view 的新矩陣重算會讓每段拖曳距離都是零。
    /// 以零尺寸矩形呼叫 `Matrix.mapRect` 來換算點:`mapPoints` 寫進 Java 陣列，而 swift-java 傳的是複本。
    private func claimTransformed(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        let count = view.getChildCount()
        guard count > 0 else { return false }
        let eventX = event.getX() + Float(view.getScrollX())
        let eventY = event.getY() + Float(view.getScrollY())
        var inverse: AndroidGraphics.Matrix?
        for position in stride(from: count - 1, through: 0, by: -1) {
            guard let child = view.getChildAt(drawingIndex(position, count: count)) else { continue }
            if child.getVisibility() != Constants.visible { continue }
            let childX = child.getX()
            let childY = child.getY()
            let x = eventX - childX
            let y = eventY - childY
            let width = Float(child.getWidth())
            let height = Float(child.getHeight())
            // Only a geometric-effect SwiftViewGroup (GeometricEffectHooks) sets an animation matrix.
            // 只有幾何效果的 SwiftViewGroup(GeometricEffectHooks)會設定 animation matrix。
            let transformed = child.as(SwiftViewGroup.self)
            let drawn: AndroidGraphics.Matrix? = transformed?.getAnimationMatrix()
            guard let transformed, let drawn else {
                if x >= 0 && y >= 0 && x < width && y < height { return false }
                continue
            }
            let candidate = inverse ?? AndroidGraphics.Matrix()
            inverse = candidate
            if !drawn.invert(candidate) { continue }
            let point = AndroidGraphics.RectF(x, y, x, y)
            _ = candidate.mapRect(point)
            let mappedX = point.left
            let mappedY = point.top
            if mappedX < 0 || mappedY < 0 || mappedX >= width || mappedY >= height { continue }
            // Outside a content shape on the container itself, mapped as the bounds are: the next
            // child underneath is asked. / 落在容器本身的 content shape 之外(與邊界一樣換算):改問下方的下一個子元件。
            if !Constants.contentShapes.contains(child, mappedX, mappedY) { continue }
            let mapping = transformedMapping ?? AndroidGraphics.Matrix()
            transformedMapping = mapping
            mapping.setTranslate(Float(view.getScrollX()) - childX, Float(view.getScrollY()) - childY)
            _ = mapping.postConcat(candidate)
            if forwardTransformed(transformed, event) {
                transformedTarget = transformed
                return true
            }
            return false
        }
        return false
    }

    private func forwardTransformed(_ child: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        let copy = Constants.motionEvents.obtain(event)!
        copy.transform(transformedMapping)
        // superDispatchTouchEvent: past the child's own refusal of a touch hit-tested at its layout
        // bounds (GeometricEffectHooks.dispatchTouchEvent), as CustomContainer.kt did (ajni-containers-simple).
        // superDispatchTouchEvent:越過子元件對「以版面邊界判定之觸控」的拒收(GeometricEffectHooks.dispatchTouchEvent),
        // 與 CustomContainer.kt 的做法相同(ajni-containers-simple)。
        let handled = child.superDispatchTouchEvent(copy)
        copy.recycle()
        return handled
    }

    /// **Content that overflows a container is touched where it is drawn.** `clipChildren` is
    /// false so such content draws, but a ViewGroup only offers a touch to a child whose bounds
    /// hold the point: P41's second column, beyond the window's default width, took no taps on
    /// Android while UIKitBackend's did (2026-10-10). A down no child claimed is offered to each
    /// child container the point lies outside of, topmost first; the one that takes it gets the
    /// rest of the gesture.
    ///
    /// **溢出容器的內容，畫在哪裡就在哪裡被觸碰。** `clipChildren` 為 false 所以這種內容畫得出來，但 ViewGroup 只把觸控交給
    /// 邊界包含該點的子元件:P41 的第二欄在視窗預設寬度之外，在 Android 上收不到點擊,UIKitBackend 的收得到(2026-10-10)。沒有
    /// 子元件接下的 down,交給該點落在其外的每個子容器(最上層的先);接下的那個取得這次手勢的其餘事件。
    private func claimOverflow(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        let count = view.getChildCount()
        let eventX = event.getX() + Float(view.getScrollX())
        let eventY = event.getY() + Float(view.getScrollY())
        for position in stride(from: count - 1, through: 0, by: -1) {
            guard let child = view.getChildAt(drawingIndex(position, count: count)),
                let container = child.as(CustomContainer.self),
                child.getVisibility() == Constants.visible
            else { continue }
            if container.getClipChildren() || !child.getMatrix().isIdentity() { continue }
            let x = eventX - child.getX()
            let y = eventY - child.getY()
            // Inside its bounds it has already been offered the touch. 在它邊界內的話，已經交給過它了。
            if x >= 0 && y >= 0 && x < Float(child.getWidth()) && y < Float(child.getHeight()) { continue }
            if forward(view, child, event) {
                overflowTarget = child
                return true
            }
        }
        return false
    }

    /// **contentShape.** A down in a child's rectangle but outside its content shape goes on to the
    /// next child underneath. ViewGroup's own dispatch cannot skip a child, so when such a child
    /// exists the down is dispatched here, topmost first, passing it over; the child that takes it
    /// becomes `overflowTarget`. Nil when no child is passed over, so the ordinary dispatch runs.
    ///
    /// **contentShape。** 落在子元件矩形內、卻在其 content shape 外的 down,要繼續交給下方的下一個子元件。ViewGroup 自己的
    /// 分派無法略過子元件，因此存在這種子元件時,down 改由此處由最上層往下分派並略過它；接下的子元件成為 `overflowTarget`。沒有
    /// 子元件被略過時回傳 nil,一般分派照常執行。
    private func dispatchPastContentShapes(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool? {
        let shapes = Constants.contentShapes
        if shapes.isEmpty() { return nil }
        let count = view.getChildCount()
        let eventX = event.getX() + Float(view.getScrollX())
        let eventY = event.getY() + Float(view.getScrollY())
        var passesOver = false
        for position in stride(from: count - 1, through: 0, by: -1) {
            guard let child = view.getChildAt(drawingIndex(position, count: count)),
                child.getVisibility() == Constants.visible, shapes.hasShape(child)
            else { continue }
            let x = eventX - child.getX()
            let y = eventY - child.getY()
            if x >= 0 && y >= 0 && x < Float(child.getWidth()) && y < Float(child.getHeight())
                && !shapes.contains(child, x, y)
            {
                passesOver = true
                break
            }
        }
        if !passesOver { return nil }
        for position in stride(from: count - 1, through: 0, by: -1) {
            guard let child = view.getChildAt(drawingIndex(position, count: count)),
                child.getVisibility() == Constants.visible
            else { continue }
            let x = eventX - child.getX()
            let y = eventY - child.getY()
            if x < 0 || y < 0 || x >= Float(child.getWidth()) || y >= Float(child.getHeight()) { continue }
            if !shapes.contains(child, x, y) { continue }
            if forward(view, child, event) {
                overflowTarget = child
                return true
            }
        }
        // No child took it: this container itself, as ViewGroup does. 沒有子元件接下：交給本容器自己，與 ViewGroup 相同。
        return view.onTouchEvent(event)
    }
}
// swiftlint:enable force_try
