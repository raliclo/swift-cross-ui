import CWinRT
import Foundation
@_spi(Backends) import SwiftCrossUI
@_spi(WinRTInternal) import UWP
@_spi(WinRTInternal) import WinAppSDK
import WinUIInterop
@_spi(WinRTInternal) import WinUI
@_spi(WinRTInternal) @preconcurrency import WindowsFoundation

// Materials and Liquid Glass: a CompositionBackdropBrush -- what the compositor has drawn
// behind the sprite -- through a Direct2D blur, a saturation matrix and a fill, cut to a mask
// drawn from the shape's own path.
//
// Not XAML's AcrylicBrush, which is this same recipe: it draws a flat colour when transparency
// effects are turned off, on battery saver and in a remote session, so a material would stop
// showing what is behind it. The graph is compiled as blendMode(_:)'s are
// (WinUIBackend+VisualEffects.swift).
//
// 材質與 Liquid Glass:CompositionBackdropBrush(合成器在該 sprite 後方已畫出的內容)經過 Direct2D 模糊、飽和度矩陣與填色，
// 再以形狀自身的路徑畫出的遮罩裁切。不使用 XAML 的 AcrylicBrush(它正是同一份配方):關閉透明效果、省電模式與遠端工作階段時它會畫成
// 平面色，材質便不再顯示後方內容。效果圖的編譯方式與 blendMode(_:) 相同。
final class BackdropCanvas: WinUI.Canvas {
    /// Carries the sprite. A child visual is drawn above the element's own content, so it is
    /// on an element of its own beneath the child. / 承載 sprite。child visual 會畫在元素自身內容之上，因此放在
    /// 子元件下方的獨立元素上。
    private let host = WinUI.Canvas()
    /// The shape in black, at opacity 0: seen by the mask's surface only.
    /// 黑色的形狀，不透明度為 0:只有遮罩的 surface 看得到。
    private let maskHost = WinUI.Canvas()
    private let maskPath = WinUI.Path()
    private let edgePath = WinUI.Path()

    private var surface: WinAppSDK.CompositionVisualSurface?
    private var sprite: WinAppSDK.SpriteVisual?
    /// What the running graph was built for, and what keeps its nodes alive.
    /// 目前的效果圖是為何而建，以及讓其節點存活的物件。
    private var builtDrawing: BackdropEffect.Drawing?
    private var graphObjects: [Any] = []

    private var effect: BackdropEffect?
    private var isPressed = false
    private var watchesPointer = false

    @MainActor init(child: WinUI.FrameworkElement?) {
        super.init()
        if let child {
            children.append(child)
            WinUIParentLinks.record(child: child, in: self)
        }
        for element in [maskHost, host, edgePath] as [WinUI.FrameworkElement] {
            element.isHitTestVisible = false
            children.append(element)
            try? Canvas.setZIndex(element, -1)
        }
        maskHost.children.append(maskPath)
        maskHost.opacity = 0
    }

    @MainActor func set(
        _ effect: BackdropEffect,
        shape: BackdropShape,
        environment: EnvironmentValues,
        backend: WinUIBackend
    ) {
        self.effect = effect
        watchPointer(effect.isInteractive && effect.isGlass)

        let size = SIMD2(Int(shape.size.width.rounded(.up)), Int(shape.size.height.rounded(.up)))
        for element in [host, maskHost, maskPath, edgePath] as [WinUI.FrameworkElement] {
            backend.setSize(of: element, to: size)
        }
        let clear = SwiftCrossUI.Color.Resolved(red: 0, green: 0, blue: 0, opacity: 0)
        let black = SwiftCrossUI.Color.Resolved(red: 0, green: 0, blue: 0)
        // The mask has a stroke too, a clear one: rendered with a width of 0 the path drew nothing,
        // and the empty mask cut every effect away (P156, run 52468495811).
        // 遮罩也有描邊，只是透明：寬度為 0 時該路徑什麼都沒畫，而空的遮罩把所有效果都裁掉了(P156,run 52468495811)。
        // A geometry has one owner, so the mask and the edge each get their own.
        // 一個 geometry 只能有一個擁有者，因此遮罩與邊緣各用一個。
        for (element, stroke, fill) in [
            (maskPath, clear, black),
            (edgePath, effect.drawing()?.edge ?? clear, clear),
        ] {
            let path = backend.createPath()
            backend.updatePath(
                path, shape.path,
                bounds: .init(x: 0, y: 0, width: shape.size.width, height: shape.size.height),
                pointsChanged: true, environment: environment
            )
            backend.renderPath(
                path, container: element, strokeColor: stroke, fillColor: fill,
                overrideStrokeStyle: StrokeStyle(width: 1)
            )
        }
        let pixels = WindowsFoundation.Vector2(x: Float(size.x), y: Float(size.y))
        update()
        surface?.sourceSize = pixels
        sprite?.size = pixels
    }

    /// Builds the graph for the effect and the press, unless the running one is that already.
    /// 依效果與按壓狀態建立效果圖；目前的已相同時不重建。
    private func update() {
        let drawing = effect?.drawing(isPressed: isPressed)
        guard drawing != builtDrawing else { return }
        guard let drawing else {
            try? WinUIElementCompositionPreview.setElementChildVisual(of: host, to: nil)
            builtDrawing = nil
            sprite = nil
            surface = nil
            graphObjects = []
            return
        }
        do {
            guard let maskVisual = try maskHost.getVisualInternal(),
                let compositor = maskVisual.compositor,
                let surface = try self.surface ?? compositor.createVisualSurface(),
                let mask = try compositor.createSurfaceBrush(surface),
                let backdrop = try compositor.createBackdropBrush(),
                let sprite = try self.sprite ?? compositor.createSpriteVisual()
            else {
                throw WinUIVisualEffectError.emptyEffectGraph
            }
            surface.sourceVisual = maskVisual
            let graph = try Self.graph(for: drawing)
            guard let brush = try compositor.createEffectFactory(graph.root)?.createBrush() else {
                throw WinUIVisualEffectError.emptyEffectGraph
            }
            try brush.setSourceParameter("backdrop", backdrop)
            try brush.setSourceParameter("mask", mask)
            sprite.brush = brush
            try WinUIElementCompositionPreview.setElementChildVisual(of: host, to: sprite)
            self.surface = surface
            self.sprite = sprite
            graphObjects = graph.objects
            builtDrawing = drawing
            winUIVisualEffectDebug("backdrop effect applied")
        } catch {
            // Always said: a material that is not there looks like one nobody asked for.
            // 一律說出來：沒有出現的材質看起來就像沒有人要求過它。
            logger.warning("a material or glass could not be drawn: \(error)")
        }
    }

    private static func graph(
        for drawing: BackdropEffect.Drawing
    ) throws -> (root: UWP.AnyIGraphicsEffect, objects: [Any]) {
        var objects: [Any] = []
        func parameter(_ name: String) throws -> D2DSource {
            guard let wrapper = __ABI_Windows_Graphics_Effects.IGraphicsEffectSourceWrapper(
                WinAppSDK.CompositionEffectSourceParameter(name)
            ) else {
                throw WinUIVisualEffectError.emptyEffectGraph
            }
            objects.append(wrapper)
            var source: D2DSource = nil
            try wrapper.toABI { source = $0 }
            return source
        }
        func source(of node: D2DEffect) throws -> D2DSource {
            objects.append(node.object)
            let source: __ABI_Windows_Graphics_Effects.IGraphicsEffectSource =
                try node.object.QueryInterface()
            let pointer: UnsafeMutablePointer<
                __x_ABI_CWindows_CGraphics_CEffects_CIGraphicsEffectSource
            > = RawPointer(source)
            return pointer
        }
        func matrix(_ values: [Float], from input: D2DSource) throws -> D2DSource {
            let node = try D2DEffect(SCUI_EFFECT_COLOR_MATRIX, sources: [input])
            try node.set(SCUI_COLORMATRIX_MATRIX, .singles(values))
            try node.set(SCUI_COLORMATRIX_ALPHA_MODE, .uint(SCUI_COLORMATRIX_ALPHA_STRAIGHT))
            try node.set(SCUI_COLORMATRIX_CLAMP, .boolean(true))
            return try source(of: node)
        }

        let blur = try D2DEffect(SCUI_EFFECT_GAUSSIAN_BLUR, sources: [parameter("backdrop")])
        try blur.set(SCUI_BLUR_DEVIATION, .single(Float(drawing.blurRadius)))
        try blur.set(SCUI_BLUR_OPTIMIZATION, .uint(SCUI_BLUR_OPTIMIZATION_BALANCED))
        try blur.set(SCUI_BLUR_BORDER_MODE, .uint(SCUI_BLUR_BORDER_SOFT))
        // Both matrices work on the premultiplied values as they are; saturation is linear, so
        // that changes nothing for it.
        // 兩個矩陣都直接作用於預乘後的數值；飽和度是線性的，因此不受影響。
        let s = Float(drawing.saturation)
        let saturated = try matrix(
            [
                0.213 + 0.787 * s, 0.213 - 0.213 * s, 0.213 - 0.213 * s, 0,
                0.715 - 0.715 * s, 0.715 + 0.285 * s, 0.715 - 0.715 * s, 0,
                0.072 - 0.072 * s, 0.072 - 0.072 * s, 0.072 + 0.928 * s, 0,
                0, 0, 0, 1,
                0, 0, 0, 0,
            ],
            from: source(of: blur)
        )
        let fill = drawing.fill
        let keep = 1 - fill.opacity
        // Beside the window's edge the blur averages in the nothing outside it. What is missing
        // of its alpha is made up with the fill's colour: left translucent, the sharp backdrop
        // would show through.
        // 在視窗邊緣旁，模糊會把視窗外的「空無」平均進來。其 alpha 不足的部分以填色補上：若維持半透明，清晰的背景就會透出來。
        let filled = try matrix(
            [
                keep, 0, 0, 0,
                0, keep, 0, 0,
                0, 0, keep, 0,
                -keep * fill.red, -keep * fill.green, -keep * fill.blue, 0,
                fill.red, fill.green, fill.blue, 1,
            ],
            from: saturated
        )
        let cut = try D2DEffect(SCUI_EFFECT_COMPOSITE, sources: [filled, parameter("mask")])
        try cut.set(SCUI_D2DCOMPOSITE_MODE, .uint(SCUI_D2DCOMPOSITE_DESTINATION_IN))
        objects.append(cut.object)
        let interface: __ABI_Windows_Graphics_Effects.IGraphicsEffect =
            try cut.object.QueryInterface()
        guard let root = __IMPL_Windows_Graphics_Effects.IGraphicsEffectBridge.from(
            abi: RawPointer(interface)
        ) else {
            throw WinUIVisualEffectError.emptyEffectGraph
        }
        return (root, objects)
    }

    /// Follows presses on interactive glass. A Canvas with no background is not hit where it
    /// has no child, and one with a transparent background is.
    /// 追蹤互動玻璃上的按壓。沒有背景的 Canvas 在沒有子元件處不會被點中，背景透明的則會。
    private func watchPointer(_ isInteractive: Bool) {
        if isInteractive {
            background = WinUI.SolidColorBrush(UWP.Color(a: 0, r: 0, g: 0, b: 0))
        } else {
            background = nil
            isPressed = false
        }
        guard isInteractive, !watchesPointer else { return }
        watchesPointer = true
        func follow(_ canvas: BackdropCanvas?, _ pressed: Bool) {
            guard let canvas, canvas.effect?.isInteractive == true, canvas.isPressed != pressed else { return }
            canvas.isPressed = pressed
            canvas.update()
        }
        pointerPressed.addHandler { [weak self] _, _ in
            guard self != nil else { return }
            follow(self, true)
        }
        pointerReleased.addHandler { [weak self] _, _ in
            guard self != nil else { return }
            follow(self, false)
        }
        pointerExited.addHandler { [weak self] _, _ in
            guard self != nil else { return }
            follow(self, false)
        }
    }
}

extension WinUIBackend: BackendFeatures.BackdropEffects {
    public func createBackdropContainer(wrapping child: Widget?) -> Widget {
        BackdropCanvas(child: child)
    }

    public func setBackdropEffect(
        _ effect: BackdropEffect,
        shape: BackdropShape,
        ofContainer container: Widget,
        environment: EnvironmentValues
    ) {
        (container as! BackdropCanvas).set(
            effect, shape: shape, environment: environment, backend: self
        )
    }

    /// A backdrop brush reads whatever is drawn before it, so where two pieces of glass in a
    /// group are closer than the blur reaches, the later one also takes in the edge of the
    /// earlier one. Composition has no way to leave a visual out of the backdrop.
    /// backdrop brush 會讀到在它之前畫好的一切，因此群組中兩片玻璃的距離小於模糊範圍時，較晚的那片也會取到較早那片的邊緣。
    /// Composition 沒有辦法把某個 visual 排除在背景之外。
    public func createGlassGroup(wrapping child: Widget) -> Widget {
        let container = createContainer()
        insert(child, into: container, at: 0)
        return container
    }

    /// Glass here does not merge, so the spacing changes nothing.
    /// 此處的玻璃不會融合，因此間距不影響任何東西。
    public func setGlassGroupSpacing(_ spacing: Double, ofGroup group: Widget) {}
}
