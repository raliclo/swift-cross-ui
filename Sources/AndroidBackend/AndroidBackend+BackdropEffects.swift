import AndroidGraphics
import AndroidKit
import Foundation
@_spi(Backends) import SwiftCrossUI
import SwiftJava

// swiftlint:disable force_try

/// A material or glass: what the window has drawn behind the view, blurred.
///
/// A View's RenderEffect filters the view itself, never what is behind it, and Android has no
/// public backdrop filter inside a window (`Window.setBackgroundBlurRadius` blurs what is behind
/// the whole window). So the backdrop is recorded again into a RenderNode of our own, whose
/// RenderEffect blurs it: from the root view down to this one, each ancestor's background and the
/// children it draws before the next ancestor, in its own coordinates. `drawChild` on a hardware
/// canvas records a reference to the child's RenderNode, not a copy of its pixels, so a child
/// that redraws, moves or fades changes behind the glass in the same frame with nothing recorded
/// again. What a reference does not carry -- a child added, removed, hidden or reordered, or
/// this view moving over the backdrop -- is looked for before each frame (`backdropState`).
///
/// A SurfaceView's pixels (a video, a mesh view) are not in the window's own drawing and so are
/// not behind the glass; that is the hole `snapshotWidget` describes.
///
/// 材質或玻璃：視窗在該 view 後方已畫出的內容，經過模糊。View 的 RenderEffect 只處理 view 自己，從不處理其後方；Android 在視窗
/// 內也沒有公開的 backdrop filter(`Window.setBackgroundBlurRadius` 模糊的是整個視窗後方的內容)。因此把背景重新錄進我們自己的
/// RenderNode,由它的 RenderEffect 模糊：從 root view 往下到這個 view,依序是每個祖先的背景，以及它在下一個祖先之前所畫的子元件，
/// 都以各自的座標繪製。硬體 canvas 上的 `drawChild` 錄下的是子元件 RenderNode 的參考而不是像素副本，因此子元件重畫、移動或淡出時，
/// 玻璃後方在同一幀就跟著改變，不必重錄。參考所不涵蓋的——子元件新增、移除、隱藏或重排，或此 view 在背景上移動——則在每一幀之前檢查
/// (`backdropState`)。SurfaceView 的像素(影片、mesh view)不在視窗自己的繪製內容中，因此不會出現在玻璃後方。
final class BackdropHooks: SwiftViewGroupHooks {
    private static let baseHooks: SwiftHooks = [.dispatchDraw, .attach]
    private(set) var hooks: SwiftHooks = BackdropHooks.baseHooks

    /// One effect in pixels. / 以像素表示的一個效果。
    struct Drawing {
        var path: AndroidGraphics.Path
        var fill: Int32
        var pressedFill: Int32
        var edge: Int32
        var edgeWidth: Float
        /// The blur's standard deviation. / 模糊的標準差。
        var sigma: Float
        var saturation: Float
        var isInteractive: Bool
    }

    private var drawing: Drawing?
    private var node: AndroidGraphics.RenderNode?
    private var isPressed = false
    private var recordedState: Int?
    private var preDrawListener: AndroidView.ViewTreeObserver.OnPreDrawListener?

    func set(_ drawing: Drawing?, on view: SwiftViewGroup) {
        self.drawing = drawing
        _ = node?.setRenderEffect(drawing.map(Self.blur))
        if drawing?.isInteractive != true { isPressed = false }
        let wanted =
            drawing?.isInteractive == true ? Self.baseHooks.union(.dispatchTouch) : Self.baseHooks
        if wanted != hooks {
            hooks = wanted
            view.setHooks(wanted.rawValue)
        }
        view.invalidate()
    }

    // MARK: Drawing / 繪製

    func dispatchDraw(_ view: SwiftViewGroup, canvas: AndroidGraphics.Canvas) {
        if let drawing, view.getWidth() > 0, view.getHeight() > 0 {
            let saved = canvas.save()
            _ = canvas.clipPath(drawing.path)
            if canvas.isHardwareAccelerated() {
                drawBlurred(drawing, view, canvas)
            } else {
                drawReduced(drawing, view, canvas)
            }
            canvas.drawColor(isPressed ? drawing.pressedFill : drawing.fill)
            let edge = AndroidKit.Paint()
            edge.setStyle(try! JavaClass<AndroidKit.Paint.Style>().STROKE)
            edge.setAntiAlias(true)
            // Twice the width, of which the clip keeps the inner half.
            // 兩倍寬，裁切後保留內側的一半。
            edge.setStrokeWidth(drawing.edgeWidth * 2)
            edge.setColor(drawing.edge)
            canvas.drawPath(drawing.path, edge)
            canvas.restoreToCount(saved)
        }
        view.superDispatchDraw(canvas)
    }

    private func drawBlurred(
        _ drawing: Drawing, _ view: SwiftViewGroup, _ canvas: AndroidGraphics.Canvas
    ) {
        let node: AndroidGraphics.RenderNode
        if let current = self.node {
            node = current
        } else {
            node = AndroidGraphics.RenderNode("backdrop")
            _ = node.setRenderEffect(Self.blur(drawing))
            self.node = node
        }
        // The blur at the edge needs what lies three standard deviations past it.
        // 邊緣處的模糊需要其外三個標準差以內的內容。
        let margin = Int32((drawing.sigma * 3).rounded(.up))
        let width = view.getWidth() + 2 * margin
        let height = view.getHeight() + 2 * margin
        _ = node.setPosition(0, 0, width, height)
        let recording = node.beginRecording(width, height)!
        recording.translate(Float(margin), Float(margin))
        Self.drawBackdrop(of: view, on: recording)
        node.endRecording()
        canvas.translate(Float(-margin), Float(-margin))
        canvas.drawRenderNode(node)
        canvas.translate(Float(margin), Float(margin))
    }

    /// For a bitmap canvas (`snapshotWidget`), which can draw no RenderNode: the backdrop drawn
    /// small and stretched back, which averages it over about the same distance.
    /// 用於 bitmap canvas(`snapshotWidget`),它無法繪製 RenderNode:把背景縮小繪製再拉回原尺寸，平均的距離大致相同。
    private func drawReduced(
        _ drawing: Drawing, _ view: SwiftViewGroup, _ canvas: AndroidGraphics.Canvas
    ) {
        let step = max(drawing.sigma * 2, 1)
        let width = Float(view.getWidth())
        let height = Float(view.getHeight())
        let bitmap = try! JavaClass<AndroidKit.Bitmap>().createBitmap(
            Int32((width / step).rounded(.up)),
            Int32((height / step).rounded(.up)),
            try! JavaClass<AndroidKit.Bitmap.Config>().ARGB_8888,
            true
        )!
        let small = AndroidGraphics.Canvas(bitmap)
        small.scale(Float(bitmap.getWidth()) / width, Float(bitmap.getHeight()) / height)
        Self.drawBackdrop(of: view, on: small)
        let paint = AndroidKit.Paint()
        paint.setFilterBitmap(true)
        _ = paint.setColorFilter(
            AndroidGraphics.ColorMatrixColorFilter(Self.saturationMatrix(drawing.saturation))
        )
        let source: AndroidGraphics.Rect? = nil
        canvas.drawBitmap(bitmap, source, AndroidGraphics.RectF(0, 0, width, height), paint)
    }

    private static func blur(_ drawing: Drawing) -> AndroidGraphics.RenderEffect {
        let effects = try! JavaClass<AndroidGraphics.RenderEffect>()
        // Android turns the radius into a standard deviation of 0.57735 r + 0.5.
        // Android 把半徑換算成 0.57735 r + 0.5 的標準差。
        let radius = max((drawing.sigma - 0.5) / 0.57735, 0.1)
        let blur: AndroidGraphics.RenderEffect = effects.createBlurEffect(
            radius, radius, try! JavaClass<AndroidGraphics.Shader.TileMode>().CLAMP
        )
        return effects.createColorFilterEffect(
            AndroidGraphics.ColorMatrixColorFilter(saturationMatrix(drawing.saturation)), blur
        )
    }

    /// The alpha is scaled up for the pixels beside the window's edge, where the blur averages in
    /// the nothing outside it; see gtk_backdrop.c.
    /// 為視窗邊緣旁的像素放大 alpha,該處的模糊會把視窗外的「空無」平均進來；見 gtk_backdrop.c。
    private static func saturationMatrix(_ s: Float) -> [Float] {
        let red: Float = 0.213 * (1 - s)
        let green: Float = 0.715 * (1 - s)
        let blue: Float = 0.072 * (1 - s)
        return [
            red + s, green, blue, 0, 0,
            red, green + s, blue, 0, 0,
            red, green, blue + s, 0, 0,
            0, 0, 0, 16, 0,
        ]
    }

    // MARK: What is behind the view / view 後方的內容

    /// One step of the way down to the glass. / 往下到玻璃途中的一步。
    private struct Step {
        var parent: AndroidKit.ViewGroup
        var child: AndroidKit.View
        /// Where the parent keeps `child` among its children. / `child` 在父元件子項中的索引。
        var index: Int32
        /// Whether the parent's own drawing is behind the glass: not inside its glass group.
        /// 父元件自己的繪製是否位於玻璃後方：在其玻璃群組之內則否。
        var isBackdrop: Bool
    }

    /// From the root view to the glass. / 由 root view 到玻璃。
    private static func steps(to view: SwiftViewGroup) -> [Step] {
        var steps: [Step] = []
        var child: AndroidKit.View = view
        while let parent = child.getParent()?.as(AndroidKit.ViewGroup.self) {
            steps.append(
                Step(parent: parent, child: child, index: parent.indexOfChild(child), isBackdrop: true)
            )
            if parent.as(SwiftViewGroup.self)?.hooksObject(as: GlassGroupHooks.self) != nil {
                for index in steps.indices { steps[index].isBackdrop = false }
            }
            child = parent
        }
        return steps.reversed()
    }

    /// From the child's coordinates to its parent's, as the renderer composes them: the matrix of
    /// the view's own properties, then an animation matrix, then its place and the scroll offset.
    /// 由子元件座標到父元件座標，順序與 renderer 相同：view 自身屬性的矩陣，再來是 animation matrix,最後是位置與捲動位移。
    private static func matrix(of step: Step) -> AndroidGraphics.Matrix {
        let matrix = AndroidGraphics.Matrix()
        matrix.set(step.child.getMatrix())
        let animation: AndroidGraphics.Matrix? = step.child.getAnimationMatrix()
        if let animation { _ = matrix.postConcat(animation) }
        _ = matrix.postTranslate(
            Float(step.child.getLeft() - step.parent.getScrollX()),
            Float(step.child.getTop() - step.parent.getScrollY())
        )
        return matrix
    }

    /// Draws what is behind `view` on a canvas in `view`'s coordinates.
    /// 在座標為 `view` 的 canvas 上畫出它後方的內容。
    private static func drawBackdrop(of view: SwiftViewGroup, on canvas: AndroidGraphics.Canvas) {
        let steps = steps(to: view)
        let toRoot = AndroidGraphics.Matrix()
        for step in steps.reversed() { _ = toRoot.postConcat(matrix(of: step)) }
        let fromRoot = AndroidGraphics.Matrix()
        guard toRoot.invert(fromRoot) else { return }
        canvas.concat(fromRoot)
        let time = view.getDrawingTime()
        for step in steps {
            guard step.isBackdrop else { return }
            let background: AndroidKit.Drawable? = step.parent.getBackground()
            background?.draw(canvas)
            let saved = canvas.save()
            canvas.translate(Float(-step.parent.getScrollX()), Float(-step.parent.getScrollY()))
            for child in earlierChildren(of: step) {
                _ = step.parent.drawChild(canvas, child, time)
            }
            canvas.restoreToCount(saved)
            canvas.concat(matrix(of: step))
        }
    }

    /// The visible children the parent draws before the one on the way to the glass.
    /// 父元件在通往玻璃的那個子元件之前所畫的可見子元件。
    private static func earlierChildren(of step: Step) -> [AndroidKit.View] {
        var children: [AndroidKit.View] = []
        for position in 0..<step.parent.getChildCount() {
            let index = step.parent.getChildDrawingOrder(position)
            if index == step.index { break }
            guard let child = step.parent.getChildAt(index), child.getVisibility() == 0 else {
                continue
            }
            children.append(child)
        }
        return children
    }

    /// Everything `drawBackdrop` records that is not a live reference.
    /// `drawBackdrop` 所錄下、且不是即時參考的一切。
    private static func backdropState(of view: SwiftViewGroup) -> Int {
        var hasher = Hasher()
        for step in steps(to: view) {
            hasher.combine(matrix(of: step).toShortString())
            guard step.isBackdrop else { continue }
            for child in earlierChildren(of: step) { hasher.combine(child.hashCode()) }
        }
        return hasher.finalize()
    }

    func attached(_ view: SwiftViewGroup, _ attached: Bool) {
        guard attached else {
            if let preDrawListener {
                view.getViewTreeObserver()?.removeOnPreDrawListener(preDrawListener)
            }
            preDrawListener = nil
            recordedState = nil
            return
        }
        let environment = view.javaEnvironment
        let weakView = JavaWeakReference(view, environment: environment)
        let listener = SwiftCallback(environment: environment) { [weak self] event, _ in
            guard event == .preDraw else { return nil }
            if let self, self.drawing != nil, let view = weakView.get()?.as(SwiftViewGroup.self) {
                let state = Self.backdropState(of: view)
                if state != self.recordedState {
                    self.recordedState = state
                    view.invalidate()
                }
            }
            // False would cancel the frame. / 回答 false 會取消這一幀。
            return SwiftCallback.answer(true, environment: environment)
        }.as(AndroidView.ViewTreeObserver.OnPreDrawListener.self)
        preDrawListener = listener
        view.getViewTreeObserver()?.addOnPreDrawListener(listener)
    }

    // MARK: Pressing interactive glass / 按壓互動玻璃

    /// Glass takes a touch nothing on it wanted, so that it hears the release; but not one that
    /// belongs to a control or a tap gesture around it.
    /// 玻璃會接下其上沒有任何元件要的觸控，以便收到放開事件；但不會接下屬於其外層控制項或點按手勢的觸控。
    func dispatchTouchEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        let handled = view.superDispatchTouchEvent(event)
        switch event.getActionMasked() {
            case 0:
                if !handled {
                    var ancestor = view.getParent()?.as(AndroidKit.View.self)
                    while let current = ancestor {
                        if current.isClickable() { return false }
                        ancestor = current.getParent()?.as(AndroidKit.View.self)
                    }
                }
                setPressed(true, view)
                return true
            case 1, 3:
                setPressed(false, view)
                return true
            default:
                return true
        }
    }

    private func setPressed(_ pressed: Bool, _ view: SwiftViewGroup) {
        guard pressed != isPressed else { return }
        isPressed = pressed
        view.invalidate()
    }
}

/// Marks the container of a glass group: the glass inside shows what is behind this container.
/// 標記玻璃群組的容器：其中的玻璃顯示此容器後方的內容。
final class GlassGroupHooks: SwiftViewGroupHooks {
    let hooks: SwiftHooks = []
}

extension AndroidBackend: BackendFeatures.BackdropEffects {
    public func createBackdropContainer(wrapping child: Widget?) -> Widget {
        let container = SwiftViewGroup(Self.activity, hooks: BackdropHooks(), environment: Self.env)
        if let child { container.addView(child) }
        return container.as(AndroidKit.View.self)!
    }

    public func setBackdropEffect(
        _ effect: BackdropEffect,
        shape: BackdropShape,
        ofContainer container: Widget,
        environment: EnvironmentValues
    ) {
        guard let view = container.as(SwiftViewGroup.self),
            let hooks = view.hooksObject(as: BackdropHooks.self)
        else { return }
        guard let drawing = effect.drawing(), let pressed = effect.drawing(isPressed: true) else {
            hooks.set(nil, on: view)
            return
        }
        let path = createPath()
        updatePath(
            path,
            shape.path,
            bounds: .init(x: 0, y: 0, width: shape.size.width, height: shape.size.height),
            pointsChanged: true,
            environment: environment
        )
        let density = Float(environment.windowScaleFactor)
        hooks.set(
            BackdropHooks.Drawing(
                path: path.path,
                fill: drawing.fill.asColorInt(),
                pressedFill: pressed.fill.asColorInt(),
                edge: drawing.edge.asColorInt(),
                edgeWidth: density,
                sigma: Float(drawing.blurRadius) * density,
                saturation: Float(drawing.saturation),
                isInteractive: effect.isInteractive && effect.isGlass
            ),
            on: view
        )
    }

    public func createGlassGroup(wrapping child: Widget) -> Widget {
        let container = SwiftViewGroup(Self.activity, hooks: GlassGroupHooks(), environment: Self.env)
        container.addView(child)
        return container.as(AndroidKit.View.self)!
    }

    /// Glass here does not merge, so the spacing changes nothing.
    /// 此處的玻璃不會融合，因此間距不影響任何東西。
    public func setGlassGroupSpacing(_ spacing: Double, ofGroup group: Widget) {}
}
