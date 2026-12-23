@_spi(Backends) import SwiftCrossUI
import AndroidKit
import SwiftJava

/// Geometric effects, as an animation matrix on a `SwiftViewGroup`. It was
/// `GeometricEffectContainer.kt` until 2026-12-17; the steps are the same,
/// moved into Swift.
///
/// `setAnimationMatrix` rather than the scaleX / rotation / translationX
/// family, because those cannot express a shear and SwiftUI's
/// `.transformEffect(_:)` takes an arbitrary affine. Composing the named
/// properties would also fix an order this backend does not get to choose:
/// the transform arrives already composed and already resolved about its
/// anchor.
///
/// Android's coordinate space already has its origin at the top left with y
/// increasing downwards, and `Matrix` transforms about that origin rather than
/// about a centre anchor. So neither of the two conversions AppKitBackend needs
/// applies here: the incoming transform goes across as it stands. That is worth
/// stating rather than leaving as an absence, because the AppKit file spends
/// forty lines deriving those two conversions and their absence here looks like
/// an omission.
///
/// 幾何效果，實作為 `SwiftViewGroup` 上的 animation matrix。2026-12-17 之前它是
/// `GeometricEffectContainer.kt`;步驟相同、移到 Swift。
///
/// 使用 `setAnimationMatrix` 而非 scaleX / rotation / translationX 那一族，因為後者無法表達推移
/// (shear),而 SwiftUI 的 `.transformEffect(_:)` 接受任意仿射變換。以具名屬性組合出結果，還會固定一個
/// 本 backend 無權決定的順序：傳入的 transform 已經組合完成，也已針對其錨點解析完畢。
///
/// Android 的座標空間原點本來就在左上角、y 向下遞增，而 `Matrix` 是繞該原點而非繞中心錨點做變換。
/// 因此 AppKitBackend 所需的那兩次轉換在此都不適用：傳入的 transform 原樣送過去即可。這一點值得
/// 明說而非以「沒有」呈現，因為 AppKit 那個檔案花了四十行推導那兩次轉換，而此處它們的缺席看起來
/// 會像是漏掉了。
final class GeometricEffectHooks: SwiftViewGroupHooks {
    private(set) var hooks: SwiftHooks = [.attach]

    private let matrix: AndroidGraphics.Matrix
    private var hasMatrix = false
    private var parentIsCustomContainer = false

    init(environment: JNIEnvironment? = nil) {
        matrix = AndroidGraphics.Matrix(environment: environment)
    }

    /// A container already set up as `GeometricEffectContainer`'s initialiser did.
    /// 已依 `GeometricEffectContainer` 初始化方式設定好的容器。
    static func makeContainer(_ context: AndroidKit.Context?, environment: JNIEnvironment?) -> SwiftViewGroup {
        let container = SwiftViewGroup(
            context,
            hooks: GeometricEffectHooks(environment: environment),
            environment: environment
        )
        // The transformed view's own parent, so it is the first thing that
        // would cut the overflow. See CustomContainer's note.
        // 被變換之 view 自身的父容器，因此它是第一個會把溢出切掉的東西。見 CustomContainer 的說明。
        container.setClipChildren(false)
        container.setClipToPadding(false)
        return container
    }

    // A touch arriving the usual way, while a matrix is set and the parent is a
    // CustomContainer, was hit-tested against the place the content has left,
    // and is refused so the parent carries on to whatever is drawn there. The
    // parent hands over a touch it has mapped through this matrix itself
    // (CustomContainer's claimTransformed) by calling superDispatchTouchEvent,
    // which this hook does not see. The parent is checked on attach, the only
    // time it can change, and the hook is set only while both hold, so other
    // touches through this container do not cross JNI.
    // 設有矩陣且父容器是 CustomContainer 時，以一般方式到達的觸控是以內容已經離開的位置判定的，因此拒收，讓父容器
    // 繼續交給那裡畫著的東西。父容器自己以本矩陣換算過的觸控(CustomContainer 的 claimTransformed)是經由
    // superDispatchTouchEvent 交出的，這個 hook 看不到。父容器在 attach 時檢查(只有那時會變),而且只有兩個條件都
    // 成立時才設這個 hook,所以經過本容器的其他觸控不會跨 JNI。
    func dispatchTouchEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        if hasMatrix && parentIsCustomContainer {
            return false
        }
        return view.superDispatchTouchEvent(event)
    }

    func attached(_ view: SwiftViewGroup, _ attached: Bool) {
        guard attached else { return }
        parentIsCustomContainer = view.getParent()?.as(CustomContainer.self) != nil
        updateHooks(view)
    }

    // The animation matrix lives in the RenderNode, which only a hardware canvas draws through. On a software canvas --
    // `snapshotWidget`, or a parent with a software layer -- the content was drawn where it would be without the effect
    // (P89, CI run 51342861313), so the matrix is applied here. A display list is recorded once and reused while the
    // matrix changes, so this hook does not cross JNI for each frame of an animation.
    // animation matrix 存在 RenderNode 裡，只有硬體 canvas 會經由它繪製。在軟體 canvas 上(`snapshotWidget`,或父容器用軟體圖層)
    // 內容會畫在沒有效果時的位置(P89,CI run 51342861313),所以在這裡套用矩陣。display list 只錄一次，矩陣改變時沿用，
    // 所以動畫的每一幀不會因這個 hook 跨 JNI。
    func dispatchDraw(_ view: SwiftViewGroup, canvas: AndroidGraphics.Canvas) {
        guard hasMatrix, !canvas.isHardwareAccelerated() else { return view.superDispatchDraw(canvas) }
        let save = canvas.save()
        canvas.concat(matrix)
        view.superDispatchDraw(canvas)
        canvas.restoreToCount(save)
    }

    /// Sets the hooks this container needs now, and no others. / 只設定此容器現在需要的 hook。
    private func updateHooks(_ view: SwiftViewGroup) {
        var newHooks: SwiftHooks = hasMatrix ? [.attach, .dispatchDraw] : [.attach]
        if hasMatrix && parentIsCustomContainer { newHooks.insert(.dispatchTouch) }
        if newHooks != hooks {
            hooks = newHooks
            view.setHooks(newHooks.rawValue)
        }
    }

    // The six values of a 3x3 affine, in Android's own order.
    //
    // Matrix.setValues wants nine and the last row of an affine is always
    // (0, 0, 1). Android's MSCALE_X, MSKEW_X, MTRANS_X, MSKEW_Y, MSCALE_Y,
    // MTRANS_Y map to CoreGraphics' (a, c, tx, b, d, ty) -- note the
    // interleaving, which is the thing to get wrong here. The caller passes
    // them already in this order.
    //
    // 3x3 仿射矩陣的六個值，依 Android 自身的順序排列。Matrix.setValues 需要九個值，而仿射矩陣的最後一列恆為
    // (0, 0, 1)。Android 的 MSCALE_X、MSKEW_X、MTRANS_X、MSKEW_Y、MSCALE_Y、MTRANS_Y 對應 CoreGraphics 的
    // (a, c, tx, b, d, ty)——請注意其交錯順序，那正是此處容易寫錯的地方。呼叫端傳入時即已依此順序排列。
    func setAffineTransform(
        _ view: SwiftViewGroup,
        scaleX: Float,
        skewX: Float,
        translateX: Float,
        skewY: Float,
        scaleY: Float,
        translateY: Float
    ) {
        matrix.setValues([scaleX, skewX, translateX, skewY, scaleY, translateY, 0, 0, 1])
        view.setAnimationMatrix(matrix)
        hasMatrix = true
        updateHooks(view)
        invalidateParent(of: view)
    }

    func clearAffineTransform(_ view: SwiftViewGroup) {
        view.setAnimationMatrix(nil)
        hasMatrix = false
        updateHooks(view)
        invalidateParent(of: view)
    }

    // The parent has to redraw, not just this view. An animation matrix
    // moves pixels outside this container's own bounds -- that is what a
    // rotation or an offset does -- and only the parent's invalidate
    // repaints the area the view has left behind.
    // 需要重繪的是父容器，而非只有本 view。animation matrix 會把像素移動到本容器自身邊界之外
    // ——旋轉或位移正是如此——而唯有父容器的 invalidate 才會重繪該 view 所離開的那塊區域。
    private func invalidateParent(of view: SwiftViewGroup) {
        view.getParent()?.as(AndroidKit.ViewGroup.self)?.invalidate()
    }
}

extension AndroidBackend: BackendFeatures.GeometricEffects {
    public func createGeometricEffectContainer(wrapping child: Widget) -> Widget {
        let container = GeometricEffectHooks.makeContainer(Self.activity, environment: Self.env)
        container.addView(child)
        return container.as(AndroidKit.View.self)!
    }

    public func setGeometricEffect(
        _ transform: SwiftCrossUI.AffineTransform,
        ofWidget widget: Widget
    ) {
        // Native controls created at regular size have no effect container.
        // Named scale/translation properties participate in Android's normal hit testing.
        // regular 尺寸建立的原生控制項沒有效果容器；具名縮放與位移會參與 Android 原生的命中判斷。
        guard let container = widget.as(SwiftViewGroup.self),
            let hooks = container.hooksObject(as: GeometricEffectHooks.self)
        else {
            let m = transform.linearTransform
            guard m.y == 0, m.z == 0 else { return }
            let density = AndroidBackend.density { widget.getResources().getDisplayMetrics().density }
            widget.setPivotX(0)
            widget.setPivotY(0)
            widget.setScaleX(Float(m.x))
            widget.setScaleY(Float(m.w))
            widget.setTranslationX(Float(transform.translation.x) * density)
            widget.setTranslationY(Float(transform.translation.y) * density)
            return
        }

        guard transform != .identity else {
            hooks.clearAffineTransform(container)
            return
        }

        // Read as GtkBackend and AppKitBackend read it: `linearTransform` is a
        // 2x2 stored row-major as (x y / z w), and the graphics frameworks take
        // its transpose, so the pairs are (m.x, m.z) and (m.y, m.w).
        // 讀法與 GtkBackend、AppKitBackend 相同：`linearTransform` 是以 row-major 儲存的 2x2 矩陣
        // (x y / z w)，而各圖形框架取其轉置，因此配對為 (m.x, m.z) 與 (m.y, m.w)。
        let m = transform.linearTransform
        let t = transform.translation

        // Only the translation is scaled by density. The linear part is a pure
        // ratio -- a scale of 1.6 is 1.6 on every screen -- while the
        // translation is a length in points and has to become pixels, the same
        // conversion `setSize` does.
        // 只有平移量需要乘上密度。線性部分是純比值——1.6 倍的縮放在任何螢幕上都是 1.6——而平移量是
        // 以點為單位的長度，必須換算為像素，與 `setSize` 所做的是同一種換算。
        let density = AndroidBackend.density { widget.getResources().getDisplayMetrics().density }

        hooks.setAffineTransform(
            container,
            scaleX: Float(m.x),
            skewX: Float(m.y),
            translateX: Float(t.x) * density,
            skewY: Float(m.z),
            scaleY: Float(m.w),
            translateY: Float(t.y) * density
        )
    }
}
