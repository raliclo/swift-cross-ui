import CWinRT
import Foundation
import Mutex
@_spi(Backends) import SwiftCrossUI
@_spi(WinRTInternal) import UWP
@_spi(WinRTInternal) import WinAppSDK
import WinSDK
import WinUIInterop
@_spi(WinRTInternal) import WinUI
@_spi(WinRTInternal) @preconcurrency import WindowsFoundation

private let visualEffectChildren = Mutex<[UInt: WinUIVisualEffectChild]>([:])
/// The non-opacity part of the effect each widget's graph was last built for.
/// 每個 widget 的效果圖上次建立時，效果中 opacity 以外的部分。
private let visualEffectLastFilters = Mutex<[UInt: VisualEffect]>([:])
private let visualEffectStates = Mutex<[UInt: WinUIVisualEffectState]>([:])

/// The DropShadow behind one effect container: a host Canvas under the child (ZIndex
/// -1, after it in the children so the child keeps index 0), whose child visual casts
/// a shadow masked by a surface of the child's visual -- so the shadow follows the
/// child's alpha, not its frame.
/// 一個效果容器後方的 DropShadow:子元件下方的宿主 Canvas(ZIndex -1,排在子元件之後，讓子元件保有
/// index 0),其 child visual 以子元件 visual 的表面為遮罩投出陰影——因此陰影跟著子元件的透明度，而不是它的框。
private final class WinUIShadowState: @unchecked Sendable {
    let host: WinUI.Canvas
    let surface: WinAppSDK.CompositionVisualSurface
    let dropShadow: WinAppSDK.DropShadow
    let mask: WinAppSDK.CompositionSurfaceBrush
    let sprite: WinAppSDK.SpriteVisual

    init(
        host: WinUI.Canvas,
        surface: WinAppSDK.CompositionVisualSurface,
        dropShadow: WinAppSDK.DropShadow,
        mask: WinAppSDK.CompositionSurfaceBrush,
        sprite: WinAppSDK.SpriteVisual
    ) {
        self.host = host
        self.surface = surface
        self.dropShadow = dropShadow
        self.mask = mask
        self.sprite = sprite
    }

    /// Follows the container's size: the host, and the surface the mask is cut from.
    /// 跟隨容器的尺寸：宿主，以及遮罩所取自的表面。
    @MainActor func resize(to container: WinUI.FrameworkElement) {
        let width = max(0, container.width.isNaN ? container.actualWidth : container.width)
        let height = max(0, container.height.isNaN ? container.actualHeight : container.height)
        host.width = width
        host.height = height
        surface.sourceSize = WindowsFoundation.Vector2(x: Float(width), y: Float(height))
    }
}

private let visualEffectShadows = Mutex<[UInt: WinUIShadowState]>([:])

private struct WinUIVisualEffectChild: @unchecked Sendable {
    nonisolated(unsafe) let widget: WinUI.FrameworkElement
}

private final class WinUIVisualEffectState: @unchecked Sendable {
    var sourceSurface: WinAppSDK.CompositionVisualSurface
    var sourceBrush: WinAppSDK.CompositionSurfaceBrush
    var effectFactory: WinAppSDK.CompositionEffectFactory
    var effectBrush: WinAppSDK.CompositionEffectBrush
    var spriteVisual: WinAppSDK.SpriteVisual
    var effectObjects: [Any]
    /// destinationOut's "base", the window background; nil for every other effect.
    /// destinationOut 的 "base",即視窗背景；其他效果皆為 nil。
    var baseBrush: WinAppSDK.CompositionColorBrush?

    init(
        sourceSurface: WinAppSDK.CompositionVisualSurface,
        sourceBrush: WinAppSDK.CompositionSurfaceBrush,
        effectFactory: WinAppSDK.CompositionEffectFactory,
        effectBrush: WinAppSDK.CompositionEffectBrush,
        spriteVisual: WinAppSDK.SpriteVisual,
        effectObjects: [Any]
    ) {
        self.sourceSurface = sourceSurface
        self.sourceBrush = sourceBrush
        self.effectFactory = effectFactory
        self.effectBrush = effectBrush
        self.spriteVisual = spriteVisual
        self.effectObjects = effectObjects
    }
}

extension WinUIBackend: BackendFeatures.VisualEffects {
    public func createVisualEffectContainer(wrapping child: Widget) -> Widget {
        let container = createContainer()
        insert(child, into: container, at: 0)
        visualEffectChildren.withLock { children in
            children[winUIVisualEffectKey(container)] = WinUIVisualEffectChild(widget: child)
        }
        return container
    }

    public func setVisualEffect(_ effect: VisualEffect, ofWidget widget: Widget) {
        // With a blend mode the opacity is part of the effect graph, applied to the view
        // before the blend node (D2DEffectGraph), and the container stays at 1. The
        // blend is computed against the backdrop inside the graph, so the view's
        // opacity has to be in the source it blends -- `.opacity(0.5)` and a blend mode
        // in one container -- not applied by XAML afterwards to the blended result,
        // which differs wherever a mode clamps (plusLighter, plusDarker).
        // 設有混合模式時，opacity 是效果圖的一部分，在混合節點之前套用到 view 上(D2DEffectGraph),容器則
        // 維持 1。混合是在效果圖內對著背景算出的，所以 view 的 opacity 必須在被混合的來源中——同一容器中的
        // `.opacity(0.5)` 與混合模式——而不是之後才由 XAML 套到混合結果上；在會箝制的模式(plusLighter、
        // plusDarker)兩者不同。
        let blends = effect.blendMode != .normal
        widget.opacity = blends ? 1 : effect.opacity

        let key = winUIVisualEffectKey(widget)
        // Whether this is a group with a blend inside, or a blend inside a group.
        // 這是不是裡面有混合的群組，或在群組裡的混合。
        WinUIBlendGroups.note(effect, of: widget, key: key, backend: self)
        let isGroup = WinUIBlendGroups.container(key)?.isGroup ?? false
        let inGroup = WinUIBlendGroups.container(key)?.isInside ?? false
        // shadow(color:radius:x:y:) is drawn by its own DropShadow beneath the child (see
        // applyShadow); the filter graph below never sees it. / shadow(color:radius:x:y:) 由它自己的
        // DropShadow 畫在子元件下方(見 applyShadow);下方的濾鏡圖不會看到它。
        applyShadow(effect.shadow, to: widget, key: key)
        // The container no longer fades the shadow while blending, so its host does.
        // 混合時容器不再讓陰影淡出，改由陰影的宿主自己淡出。
        visualEffectShadows.withLock { $0[key] }?.host.opacity = blends ? effect.opacity : 1
        var effect = effect
        effect.shadow = nil

        // The direct path sets the effect every frame while opacity animates
        // (EffectAnimation.swift). When only the opacity changed, the effect graph
        // built for the rest still holds: Opacity, set above, is all there is to do.
        // 直接路徑在 opacity 動畫期間每幀都設定效果(EffectAnimation.swift)。只有 opacity 改變時，為其餘
        // 部分建好的效果圖仍然適用：上面設好的 Opacity 就是全部要做的事。
        // While blending the opacity is in the graph, so it is compared too.
        // 混合時 opacity 在效果圖中，因此也要比較。
        var filters = effect
        if !blends {
            filters.opacity = 1
        }
        let unchanged = visualEffectLastFilters.withLock { last in
            let same = (isGroup || !filters.needsOnlyOpacity) && last[key] == filters
            last[key] = filters.needsOnlyOpacity && !isGroup ? nil : filters
            return same
        }
        if unchanged, let state = visualEffectStates.withLock({ $0[key] }) {
            // destinationOut's base is the window background, which the colour scheme
            // can change while the effect stays the same.
            // destinationOut 的底色是視窗背景，色彩配置可能改變它，而效果本身不變。
            state.baseBrush?.color = winUIWindowBackgroundColor(of: widget)
            return
        }
        if effect.needsOnlyOpacity && !isGroup {
            try? WinUIElementCompositionPreview.setElementChildVisual(of: widget, to: nil)
            visualEffectChildren.withLock { children in
                children[key]?.widget.opacity = 1
            }
            visualEffectStates.withLock { states in
                states[key] = nil
            }
            return
        }

        guard let child = visualEffectChildren.withLock({ $0[key] })?.widget
        else {
            return
        }

        do {
            guard let sourceVisual = try child.getVisualInternal(),
                  let compositor = sourceVisual.compositor
            else {
                throw WinUIVisualEffectError.emptyEffectGraph
            }
            guard let sourceSurface = try compositor.createVisualSurface() else {
                throw WinUIVisualEffectError.emptyEffectGraph
            }
            sourceSurface.sourceVisual = sourceVisual
            sourceSurface.sourceSize = widget.actualVectorSize

            guard let sourceBrush = try compositor.createSurfaceBrush(sourceSurface) else {
                throw WinUIVisualEffectError.emptyEffectGraph
            }
            let mask = try WinUIBlendGroups.mask(for: key, compositor: compositor)
            let behind = effect.blendMode == .destinationOut ? nil : WinUIBlendGroups.behind(for: key)
            let graph = try D2DEffectGraph(
                effect: effect, isGroup: isGroup, inGroup: inGroup, erases: mask != nil,
                overErased: behind != nil
            )
            guard let effectFactory = try compositor.createEffectFactory(graph.rootEffect),
                  let effectBrush = try effectFactory.createBrush()
            else {
                throw WinUIVisualEffectError.emptyEffectGraph
            }
            try effectBrush.setSourceParameter("source", sourceBrush)
            if let mask { try effectBrush.setSourceParameter("mask", mask.brush) }
            if let behind { try effectBrush.setSourceParameter("behind", behind.brush) }
            // blendMode(_:)'s destination: what the compositor has drawn behind the
            // sprite. The child is at opacity 0 below, so it is not part of it.
            // blendMode(_:) 的目的地：合成器在 sprite 後方已畫好的內容。子元件在下方被設為 opacity 0,所以不在其中。
            if graph.usesBackdrop {
                guard let backdrop = try compositor.createBackdropBrush() else {
                    throw WinUIVisualEffectError.emptyEffectGraph
                }
                try effectBrush.setSourceParameter("backdrop", backdrop)
            }
            // destinationOut's base: what is left once every visual under the sprite is
            // erased, the window's own background. See `BlendMode.direct2D`.
            // destinationOut 的底色：sprite 下方每個 visual 都被擦除之後剩下的，即視窗自己的背景。見
            // `BlendMode.direct2D`。
            var baseBrush: WinAppSDK.CompositionColorBrush?
            if graph.usesBase {
                guard let brush = try compositor.createColorBrush(winUIWindowBackgroundColor(of: widget))
                else {
                    throw WinUIVisualEffectError.emptyEffectGraph
                }
                try effectBrush.setSourceParameter("base", brush)
                baseBrush = brush
            }
            guard let spriteVisual = try compositor.createSpriteVisual() else {
                throw WinUIVisualEffectError.emptyEffectGraph
            }
            spriteVisual.brush = effectBrush
            spriteVisual.relativeSizeAdjustment = WindowsFoundation.Vector2(x: 0, y: 0)
            spriteVisual.size = widget.actualVectorSize
            spriteVisual.clip = try compositor.createInsetClip(0, 0, 0, 0)
            try WinUIElementCompositionPreview.setElementChildVisual(of: widget, to: spriteVisual)
            child.opacity = 0

            visualEffectStates.withLock { states in
                states[key] = WinUIVisualEffectState(
                    sourceSurface: sourceSurface,
                    sourceBrush: sourceBrush,
                    effectFactory: effectFactory,
                    effectBrush: effectBrush,
                    spriteVisual: spriteVisual,
                    effectObjects: graph.effectObjects
                )
                states[key]?.baseBrush = baseBrush
            }
            // The denominator. Logging only failures cannot distinguish "one
            // effect failed" from "only one effect was ever attempted", and a
            // run cut short by a timeout produces the second while looking
            // exactly like the first.
            // 分母。只記錄失敗，就無法分辨「有一個效果失敗」與「總共只嘗試了一個效果」，
            // 而被逾時中斷的執行會產生後者，外觀卻與前者一模一樣。
            winUIVisualEffectDebug("effect applied [\(effect.debugSummary)]")
        } catch {
            // Never fail silently here. The recovery below removes the child
            // visual, so an effect that could not be built renders as an
            // untouched view -- which looks exactly like a backend that chose
            // not to apply the effect rather than one that tried and failed.
            // P39's whole design is comparing cells against a control, and that
            // comparison reads a failed cell as "this effect does nothing".
            // 此處絕不可安靜失敗。下方的復原會移除 child visual，因此一個建不起來的效果會
            // 呈現為未經處理的畫面——而那看起來就和「backend 選擇不套用此效果」一模一樣，
            // 而非「它試了但失敗」。P39 的整個設計就是拿各格與對照組相比，而那個比較會把
            // 失敗的一格讀成「這個效果沒有作用」。
            winUIVisualEffectDebug(
                "effect failed for key \(key) [\(effect.debugSummary)]: \(error)"
            )
            try? WinUIElementCompositionPreview.setElementChildVisual(of: widget, to: nil)
            visualEffectStates.withLock { states in
                states[key] = nil
            }
        }
    }
}

/// The colour of the window background behind `widget`: the brush updateWindow puts on
/// the window's root grid (ApplicationPageBackgroundThemeBrush), read from the widget's
/// XAML root; the same resource looked up directly before the widget is in a window;
/// white if neither is a solid colour.
/// `widget` 後方視窗背景的顏色:updateWindow 放在視窗根 grid 上的筆刷(ApplicationPageBackgroundThemeBrush),
/// 由 widget 的 XAML 根讀出;widget 尚未在視窗中時直接查同一個資源；兩者都不是純色時為白色。
private func winUIWindowBackgroundColor(of widget: WinUI.FrameworkElement) -> UWP.Color {
    if let root = widget.xamlRoot?.content as? WinUI.Panel,
       let brush = root.background as? WinUI.SolidColorBrush
    {
        return brush.color
    }
    if let application = WinUI.Application.current,
       let brush = application.resources.lookup("ApplicationPageBackgroundThemeBrush")
           as? WinUI.SolidColorBrush
    {
        return brush.color
    }
    return UWP.Color(a: 255, r: 255, g: 255, b: 255)
}

private extension SwiftCrossUI.BlendMode {
    /// The Direct2D node that draws this mode -- the effect kind, its mode property
    /// and the mode -- or nil for normal, which needs none.
    ///
    /// Blend's own modes cover multiply through luminosity; plusLighter is its
    /// LINEAR_DODGE, min(1, S + D), and plusDarker its LINEAR_BURN,
    /// max(0, S + D - 1). sourceAtop, destinationOver and destinationOut are
    /// Porter-Duff operators, drawn by Composite.
    ///
    /// The result is a sprite drawn over the backdrop it was computed from. Every
    /// mode but destinationOut covers the backdrop where the view is and equals it
    /// elsewhere, so drawing it over the backdrop is exact wherever the backdrop is
    /// opaque, as a window is.
    ///
    /// destinationOut erases, and Composition cannot clear the pixels under a sprite
    /// (Visual.CompositeMode has SourceOver, DestinationInvert and MinBlend, none of
    /// which removes them). Inside a group -- and in a window with no group around it,
    /// whose content then becomes the group -- the view is drawn black and the group
    /// takes the alpha off: see `WinUIBlendGroups`, and WinUIBackend+WindowTransparency
    /// for the window. Where there is neither (a sheet, a popover, or before the view
    /// is in a window), the sprite draws the erased backdrop over the "base" parameter,
    /// a CompositionColorBrush of the window's own background, so the hole shows that.
    ///
    /// 畫出此模式的 Direct2D 節點——效果種類、其模式屬性與模式值——normal 不需要節點，為 nil。
    ///
    /// Blend 自身的模式涵蓋 multiply 到 luminosity;plusLighter 是它的 LINEAR_DODGE,即 min(1, S + D),plusDarker
    /// 是它的 LINEAR_BURN,即 max(0, S + D - 1)。sourceAtop、destinationOver 與 destinationOut 是 Porter-Duff
    /// 運算子，由 Composite 繪製。
    ///
    /// 結果是一個畫在「用來計算它的背景」之上的 sprite。除了 destinationOut,每種模式的結果在 view 所在處覆蓋背景、
    /// 其餘處等於背景，因此只要背景不透明(視窗即是),畫在背景之上就完全精確。
    ///
    /// destinationOut 是擦除，而 Composition 無法清除 sprite 下方的像素(Visual.CompositeMode 只有 SourceOver、
    /// DestinationInvert 與 MinBlend,沒有一個能移除它們)。在群組內——以及沒有群組的視窗中，此時視窗內容就成為
    /// 群組——view 畫成黑色，由群組扣掉 alpha:見 `WinUIBlendGroups`,視窗部分見 WinUIBackend+WindowTransparency。
    /// 兩者皆無時(sheet、popover,或 view 尚未在視窗中),sprite 把擦除後的背景畫在 "base" 參數之上，即視窗自己背景的
    /// CompositionColorBrush,洞因此露出該顏色。
    var direct2D: (kind: Int, property: Int, mode: Int)? {
        let blend = { (mode: Int) in (SCUI_EFFECT_BLEND, SCUI_D2DBLEND_MODE, mode) }
        let composite = { (mode: Int) in (SCUI_EFFECT_COMPOSITE, SCUI_D2DCOMPOSITE_MODE, mode) }
        switch self {
            case .normal: return nil
            case .multiply: return blend(SCUI_D2DBLEND_MULTIPLY)
            case .screen: return blend(SCUI_D2DBLEND_SCREEN)
            case .overlay: return blend(SCUI_D2DBLEND_OVERLAY)
            case .darken: return blend(SCUI_D2DBLEND_DARKEN)
            case .lighten: return blend(SCUI_D2DBLEND_LIGHTEN)
            case .colorDodge: return blend(SCUI_D2DBLEND_COLOR_DODGE)
            case .colorBurn: return blend(SCUI_D2DBLEND_COLOR_BURN)
            case .softLight: return blend(SCUI_D2DBLEND_SOFT_LIGHT)
            case .hardLight: return blend(SCUI_D2DBLEND_HARD_LIGHT)
            case .difference: return blend(SCUI_D2DBLEND_DIFFERENCE)
            case .exclusion: return blend(SCUI_D2DBLEND_EXCLUSION)
            case .hue: return blend(SCUI_D2DBLEND_HUE)
            case .saturation: return blend(SCUI_D2DBLEND_SATURATION)
            case .color: return blend(SCUI_D2DBLEND_COLOR)
            case .luminosity: return blend(SCUI_D2DBLEND_LUMINOSITY)
            case .sourceAtop: return composite(SCUI_D2DCOMPOSITE_SOURCE_ATOP)
            case .destinationOver: return composite(SCUI_D2DCOMPOSITE_DESTINATION_OVER)
            case .destinationOut: return composite(SCUI_D2DCOMPOSITE_DESTINATION_OUT)
            case .plusDarker: return blend(SCUI_D2DBLEND_LINEAR_BURN)
            case .plusLighter: return blend(SCUI_D2DBLEND_LINEAR_DODGE)
        }
    }
}

private extension VisualEffect {
    var needsOnlyOpacity: Bool {
        blurRadius == 0
            && saturation == 1
            && brightness == 0
            && contrast == 1
            && grayscale == 0
            && hueRotation == .zero
            && !colorInvert
            && blendMode == .normal
    }

    /// The non-default components, for a diagnostic that names the effect.
    ///
    /// The widget key alone is a pointer value: it can prove that two of
    /// P39's nine cells failed but not which two. A failure that cannot say
    /// what it was given costs a whole run to re-derive.
    /// 列出非預設的成分，使診斷能指名是哪一個效果。
    ///
    /// 只有 widget key 時，那是一個指標值：足以證明 P39 九格中有兩格失敗，卻無法指出是哪兩格。
    /// 一個說不出自己收到什麼的失敗，要花掉一整輪執行才能重新推導出來。
    var debugSummary: String {
        var parts: [String] = []
        if blurRadius != 0 { parts.append("blur \(blurRadius)") }
        if saturation != 1 { parts.append("saturation \(saturation)") }
        if brightness != 0 { parts.append("brightness \(brightness)") }
        if contrast != 1 { parts.append("contrast \(contrast)") }
        if grayscale != 0 { parts.append("grayscale \(grayscale)") }
        if hueRotation != .zero { parts.append("hueRotation \(hueRotation.degrees)") }
        if colorInvert { parts.append("colorInvert") }
        if blendMode != .normal { parts.append("blendMode \(blendMode)") }
        return parts.isEmpty ? "identity" : parts.joined(separator: ", ")
    }
}

private typealias D2DSource = UnsafeMutablePointer<
    __x_ABI_CWindows_CGraphics_CEffects_CIGraphicsEffectSource
>?

private struct D2DEffectGraph {
    let rootEffect: UWP.AnyIGraphicsEffect
    let effectObjects: [Any]
    /// Whether the graph has a "backdrop" source to bind (blendMode(_:)).
    /// 效果圖是否有需要繫結的 "backdrop" 來源(blendMode(_:))。
    let usesBackdrop: Bool
    /// Whether the graph has a "base" source to bind: destinationOut's window background.
    /// 效果圖是否有需要繫結的 "base" 來源:destinationOut 的視窗背景。
    let usesBase: Bool

    /// The source's shape in one grey, its alpha kept: `value` 1 is white, 0 black.
    /// 來源的形狀，單一灰階、alpha 不變：`value` 為 1 是白色，0 是黑色。
    init(silhouette value: Float) throws {
        let parameter = WinAppSDK.CompositionEffectSourceParameter("source")
        guard let wrapper = __ABI_Windows_Graphics_Effects.IGraphicsEffectSourceWrapper(parameter) else {
            throw WinUIVisualEffectError.emptyEffectGraph
        }
        var source: D2DSource = nil
        try wrapper.toABI { source = $0 }
        let node = try D2DEffect(SCUI_EFFECT_COLOR_MATRIX, sources: [source])
        try node.set(
            SCUI_COLORMATRIX_MATRIX,
            .singles([
                0, 0, 0, 0,
                0, 0, 0, 0,
                0, 0, 0, 0,
                0, 0, 0, 1,
                value, value, value, 0,
            ])
        )
        try node.set(SCUI_COLORMATRIX_ALPHA_MODE, .uint(SCUI_COLORMATRIX_ALPHA_PREMULTIPLIED))
        try node.set(SCUI_COLORMATRIX_CLAMP, .boolean(true))
        let graphicsEffect: __ABI_Windows_Graphics_Effects.IGraphicsEffect =
            try node.object.QueryInterface()
        guard let root = __IMPL_Windows_Graphics_Effects.IGraphicsEffectBridge.from(
            abi: RawPointer(graphicsEffect)
        ) else {
            throw WinUIVisualEffectError.emptyEffectGraph
        }
        rootEffect = root
        effectObjects = [wrapper, node.object]
        usesBackdrop = false
        usesBase = false
    }

    /// The source's alpha, in the grey 1 - A, A being the red of "alpha".
    /// 來源的 alpha,灰階為 1 - A,A 是 "alpha" 的紅色。
    init(silhouetteOutside: Void) throws {
        var pointers: [D2DSource] = []
        var kept: [Any] = []
        for name in ["source", "alpha"] {
            let parameter = WinAppSDK.CompositionEffectSourceParameter(name)
            guard let wrapper = __ABI_Windows_Graphics_Effects.IGraphicsEffectSourceWrapper(parameter) else {
                throw WinUIVisualEffectError.emptyEffectGraph
            }
            kept.append(wrapper)
            try wrapper.toABI { pointers.append($0) }
        }
        func matrix(_ values: [Float], from source: D2DSource) throws -> D2DSource {
            let node = try D2DEffect(SCUI_EFFECT_COLOR_MATRIX, sources: [source])
            try node.set(SCUI_COLORMATRIX_MATRIX, .singles(values))
            try node.set(SCUI_COLORMATRIX_ALPHA_MODE, .uint(SCUI_COLORMATRIX_ALPHA_PREMULTIPLIED))
            try node.set(SCUI_COLORMATRIX_CLAMP, .boolean(true))
            kept.append(node.object)
            let source: __ABI_Windows_Graphics_Effects.IGraphicsEffectSource = try node.object.QueryInterface()
            let pointer: UnsafeMutablePointer<__x_ABI_CWindows_CGraphics_CEffects_CIGraphicsEffectSource> = RawPointer(source)
            return pointer
        }
        let white = try matrix(
            [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 0], from: pointers[0]
        )
        let outside = try matrix(
            [-1, -1, -1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1], from: pointers[1]
        )
        let node = try D2DEffect(SCUI_EFFECT_ARITHMETIC_COMPOSITE, sources: [white, outside])
        try node.set(SCUI_ARITHMETIC_COEFFICIENTS, .singles([1, 0, 0, 0]))
        try node.set(SCUI_ARITHMETIC_CLAMP, .boolean(true))
        kept.append(node.object)
        let graphicsEffect: __ABI_Windows_Graphics_Effects.IGraphicsEffect = try node.object.QueryInterface()
        guard let root = __IMPL_Windows_Graphics_Effects.IGraphicsEffectBridge.from(abi: RawPointer(graphicsEffect)) else {
            throw WinUIVisualEffectError.emptyEffectGraph
        }
        rootEffect = root
        effectObjects = kept
        usesBackdrop = false
        usesBase = false
    }
    init(
        effect: VisualEffect, isGroup: Bool = false, inGroup: Bool = false, erases: Bool = false,
        overErased: Bool = false
    ) throws {
        let sourceParameter = WinAppSDK.CompositionEffectSourceParameter("source")
        guard let sourceParameterWrapper =
            __ABI_Windows_Graphics_Effects.IGraphicsEffectSourceWrapper(sourceParameter)
        else {
            throw WinUIVisualEffectError.emptyEffectGraph
        }
        var currentSource: D2DSource = nil
        var currentRoot: UWP.AnyIGraphicsEffect?
        var objects: [Any] = [sourceParameterWrapper]
        try sourceParameterWrapper.toABI { sourceParameterABI in
            currentSource = sourceParameterABI
        }

        func append(_ node: D2DEffect) throws {
            let object = node.object
            let graphicsEffect: __ABI_Windows_Graphics_Effects.IGraphicsEffect =
                try object.QueryInterface()
            currentRoot = __IMPL_Windows_Graphics_Effects.IGraphicsEffectBridge.from(
                abi: RawPointer(graphicsEffect)
            )
            let graphicsEffectSource: __ABI_Windows_Graphics_Effects.IGraphicsEffectSource =
                try object.QueryInterface()
            let sourcePointer: UnsafeMutablePointer<
                __x_ABI_CWindows_CGraphics_CEffects_CIGraphicsEffectSource
            > = RawPointer(graphicsEffectSource)
            currentSource = sourcePointer
            objects.append(object)
        }

        // A Direct2D colour matrix, row-major 5x4 (the fifth row is added), in
        // premultiplied alpha mode: the effect un-premultiplies, applies the matrix and
        // premultiplies again, so alpha is kept and edges are not darkened.
        // Direct2D 的色彩矩陣，逐列的 5x4(第五列為加上的常數),採預乘 alpha 模式：效果先解除預乘、套用矩陣、
        // 再預乘回去，因此 alpha 不變，邊緣也不會變暗。
        func colorMatrix(_ matrix: [Float], clamp: Bool, from source: D2DSource) throws -> D2DSource {
            let node = try D2DEffect(SCUI_EFFECT_COLOR_MATRIX, sources: [source])
            try node.set(SCUI_COLORMATRIX_MATRIX, .singles(matrix))
            try node.set(SCUI_COLORMATRIX_ALPHA_MODE, .uint(SCUI_COLORMATRIX_ALPHA_PREMULTIPLIED))
            try node.set(SCUI_COLORMATRIX_CLAMP, .boolean(clamp))
            try append(node)
            return currentSource
        }

        /// A source parameter of its own, for one more use of "source" or "backdrop".
        /// 一個獨立的來源參數，供 "source" 或 "backdrop" 再用一次。
        func parameter(_ name: String) throws -> D2DSource {
            let parameter = WinAppSDK.CompositionEffectSourceParameter(name)
            guard let wrapper =
                __ABI_Windows_Graphics_Effects.IGraphicsEffectSourceWrapper(parameter)
            else {
                throw WinUIVisualEffectError.emptyEffectGraph
            }
            objects.append(wrapper)
            var pointer: D2DSource = nil
            try wrapper.toABI { pointer = $0 }
            return pointer
        }

        // `content` with a mask's red taken off its alpha, colour then held within alpha:
        // at a soft edge the two need not agree to the pixel.
        // `content` 的 alpha 扣掉遮罩的紅色，顏色再限制在 alpha 之內：在柔邊處兩者未必逐像素一致。
        func subtract(_ mask: String, from content: D2DSource) throws -> D2DSource {
            let amount = try colorMatrix(
                [0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                clamp: true, from: parameter(mask)
            )
            let node = try D2DEffect(SCUI_EFFECT_ARITHMETIC_COMPOSITE, sources: [content, amount])
            try node.set(SCUI_ARITHMETIC_COEFFICIENTS, .singles([0, 1, -1, 0]))
            try node.set(SCUI_ARITHMETIC_CLAMP, .boolean(true))
            try append(node)
            return try colorMatrix(
                [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0],
                clamp: true, from: currentSource
            )
        }

        // A group with something erased inside (WinUIBlendGroups).
        // 裡面有東西被擦除的群組(WinUIBlendGroups)。
        if erases { _ = try subtract("mask", from: currentSource) }
        if effect.blurRadius != 0 {
            let blur = try D2DEffect(SCUI_EFFECT_GAUSSIAN_BLUR, sources: [currentSource])
            try blur.set(SCUI_BLUR_DEVIATION, .single(Float(effect.blurRadius)))
            try blur.set(SCUI_BLUR_OPTIMIZATION, .uint(SCUI_BLUR_OPTIMIZATION_BALANCED))
            try blur.set(SCUI_BLUR_BORDER_MODE, .uint(SCUI_BLUR_BORDER_SOFT))
            try append(blur)
        }

        if effect.saturation != 1 {
            // A colour matrix, not Direct2D's saturation effect, because that effect
            // cannot express oversaturation: its property range stops at 1, so P39's
            // "saturation 2.5" cell was rejected with 0x80070057 E_INVALIDARG while
            // "saturation 0" worked. Measured 2026-09-02: 7 effects attempted, 6
            // applied, that one failed.
            //
            // The matrix also removes a semantic dependency. SwiftCrossUI means 1 by
            // "unchanged"; written out, the meaning is whatever these coefficients
            // say and matches SwiftCrossUI by construction at every value.
            //
            // 使用色彩矩陣而非 Direct2D 的 saturation 效果，因為後者無法表達過飽和：其屬性值域止於 1,
            // 因此 P39 的「saturation 2.5」一格被以 0x80070057 E_INVALIDARG 拒絕，而「saturation 0」
            // 則正常。2026-09-02 實測：嘗試 7 個效果，6 個成功，失敗的就是那一個。
            //
            // 改用矩陣也移除了一項語意依賴。SwiftCrossUI 以 1 表示「不變」;明寫出來之後，其語意就是這些
            // 係數所述，並在每一個值上都依構造與 SwiftCrossUI 一致。
            //
            // out = s * in + (1 - s) * luma(in), with Rec. 709 weights. Oversaturation
            // drives channels past 1, so the output is clamped.
            // out = s * in + (1 - s) * luma(in)，採用 Rec. 709 權重。過飽和會使色版超過 1,因此輸出要箝制。
            let s = Float(effect.saturation)
            let inverse = 1 - s
            let r = inverse * 0.2126
            let g = inverse * 0.7152
            let b = inverse * 0.0722
            _ = try colorMatrix(
                [
                    s + r, r, r, 0,
                    g, s + g, g, 0,
                    b, b, s + b, 0,
                    0, 0, 0, 1,
                    0, 0, 0, 0,
                ],
                clamp: true,
                from: currentSource
            )
        }

        if effect.brightness != 0 {
            let amount = Float(min(max(effect.brightness, -0.99), 0.99))
            _ = try colorMatrix(
                [
                    1, 0, 0, 0,
                    0, 1, 0, 0,
                    0, 0, 1, 0,
                    0, 0, 0, 1,
                    amount, amount, amount, 0,
                ],
                clamp: true,
                from: currentSource
            )
        }

        if effect.contrast != 1 {
            // SwiftUI's contrast is linear about mid grey, c' = (c - 0.5) * k + 0.5, done
            // here as a colour matrix like brightness above. Not Direct2D's contrast
            // effect: it is its own curve, and with `k - 1` P39's contrast 0.3 cell came
            // out nearly the control: (11, 160, 215) -> (16, 147, 200), where the formula
            // gives (93, 137, 154) and GtkBackend draws it washed out.
            // SwiftUI 的 contrast 以中灰為中心呈線性,c' = (c - 0.5) * k + 0.5,此處與上面的 brightness 一樣用
            // 顏色矩陣實作。不用 Direct2D 的 contrast 效果：它是自己的曲線，傳入 `k - 1` 時 P39 的 contrast 0.3
            // 那格幾乎等於對照格:(11, 160, 215) -> (16, 147, 200),公式給的是 (93, 137, 154),GtkBackend 畫出來
            // 也是褪色的。
            let k = Float(max(effect.contrast, 0))
            let offset = 0.5 * (1 - k)
            _ = try colorMatrix(
                [
                    k, 0, 0, 0,
                    0, k, 0, 0,
                    0, 0, k, 0,
                    0, 0, 0, 1,
                    offset, offset, offset, 0,
                ],
                clamp: true,
                from: currentSource
            )
        }

        if effect.grayscale != 0 {
            // AppKit's grey, the reference for P39, which GtkBackend, UIKitBackend and
            // AndroidBackend draw too: CIColorMonochrome tinted with 0.5 grey, in
            // linear light. Not Direct2D's grayscale effect: it is the sRGB-luma grey
            // (the same as saturation 0, lighter than AppKit's) and has no amount, so
            // grayscale(0.5) drew fully grey.
            //
            //   decode   sRGB to linear, (v + 0.055) / 1.055 then the power 2.4
            //   L        linear luminance with CIColorMonochrome's weights
            //   overlay  2cL below L = 0.5, 1 - 2(1 - L)(1 - c) above, with the
            //            tint c = 0.5 grey in linear light. That is
            //            2c * L + (1 - 2c) * max(0, 2L - 1): a weighted sum
            //            whose weights add to 1, so the arithmetic composite, which
            //            works on premultiplied colour, keeps alpha as it was.
            //   amount   below 1, the grey and the decoded original are mixed
            //            in linear light, as Core Image does
            //   encode   1.055 v^(1/2.4) - 0.055
            //
            // decode and encode drop sRGB's short linear segment near black,
            // as GtkBackend's curves do: at most 3 of 255 levels, below 15.
            //
            // AppKit 的灰，是 P39 的基準,GtkBackend、UIKitBackend 與 AndroidBackend 也都這樣畫：以 0.5 灰上色的
            // CIColorMonochrome,在線性光中進行。不用 Direct2D 的 grayscale 效果：那是 sRGB 亮度的灰(與
            // saturation 0 相同，比 AppKit 的亮),而且沒有強度，所以 grayscale(0.5) 畫成全灰。
            //
            //   decode   sRGB 轉線性:(v + 0.055) / 1.055，再取 2.4 次方
            //   L        線性亮度，權重同 CIColorMonochrome
            //   overlay  L < 0.5 時為 2cL，以上為 1 - 2(1 - L)(1 - c)，上色值 c 為線性光中的 0.5 灰。
            //            也就是 2c * L + (1 - 2c) * max(0, 2L - 1):權重和為 1 的加權和，因此在預乘
            //            色彩上運算的 arithmetic composite 會讓 alpha 維持原值。
            //   amount   小於 1 時，灰圖與解碼後的原圖在線性光中混合，與 Core Image 相同
            //   encode   1.055 v^(1/2.4) - 0.055
            //
            // decode 與 encode 都略去 sRGB 在黑色附近那一小段線性區，與 GtkBackend 的曲線相同：
            // 255 階中最多 3 階，且只在 15 以下。
            let tint = Float(0.214_041) // ((0.5 + 0.055) / 1.055)^2.4

            func weightedSum(
                _ first: D2DSource, _ firstAmount: Float,
                _ second: D2DSource, _ secondAmount: Float
            ) throws -> D2DSource {
                let node = try D2DEffect(SCUI_EFFECT_ARITHMETIC_COMPOSITE, sources: [first, second])
                // multiply, source 1, source 2, offset / 相乘、來源 1、來源 2、偏移
                try node.set(SCUI_ARITHMETIC_COEFFICIENTS, .singles([0, firstAmount, secondAmount, 0]))
                try node.set(SCUI_ARITHMETIC_CLAMP, .boolean(true))
                try append(node)
                return currentSource
            }

            // A fresh copy of everything upstream of the grey: the source and
            // the adjustments before it. Composition takes only a TREE --
            // reusing one decoded node for two branches failed with
            // "Non-tree shaped effect graph" (2026-10-19) -- so each branch
            // gets its own, built by the same code with grey and hue left out.
            // 灰色上游一切的全新副本：來源與它之前的調整。Composition 只接受**樹**——讓兩個分支共用同一個
            // 解碼節點時失敗,"Non-tree shaped effect graph"(2026-10-19)——因此每個分支各有一份，以同一段
            // 程式、去掉灰階與色相建成。
            func freshPrefix() throws -> D2DSource {
                var prefix = effect
                prefix.grayscale = 0
                prefix.hueRotation = .zero
                prefix.colorInvert = false
                prefix.blendMode = .normal
                if prefix.needsOnlyOpacity, !erases {
                    let parameter = WinAppSDK.CompositionEffectSourceParameter("source")
                    guard let wrapper =
                        __ABI_Windows_Graphics_Effects.IGraphicsEffectSourceWrapper(parameter)
                    else {
                        throw WinUIVisualEffectError.emptyEffectGraph
                    }
                    objects.append(wrapper)
                    var pointer: D2DSource = nil
                    try wrapper.toABI { pointer = $0 }
                    return pointer
                }
                let graph = try D2DEffectGraph(effect: prefix, erases: erases)
                objects.append(contentsOf: graph.effectObjects)
                guard let last = graph.effectObjects.last as? WindowsFoundation.IInspectable else {
                    throw WinUIVisualEffectError.emptyEffectGraph
                }
                let source: __ABI_Windows_Graphics_Effects.IGraphicsEffectSource =
                    try last.QueryInterface()
                let pointer: UnsafeMutablePointer<__x_ABI_CWindows_CGraphics_CEffects_CIGraphicsEffectSource> = RawPointer(source)
                return pointer
            }

            // Red, green and blue through `curve`; alpha left alone. A transfer
            // effect's properties come in one group per channel, red first.
            // 紅綠藍經過 `curve`;alpha 不變。transfer 效果的屬性每個通道一組，紅色在前。
            func linearTransfer(slope: Float, intercept: Float, from source: D2DSource) throws -> D2DSource {
                let node = try D2DEffect(SCUI_EFFECT_LINEAR_TRANSFER, sources: [source])
                for base in [SCUI_LINEAR_RED_INTERCEPT, SCUI_LINEAR_GREEN_INTERCEPT, SCUI_LINEAR_BLUE_INTERCEPT] {
                    try node.set(base, .single(intercept))
                    try node.set(base + 1, .single(slope))
                    try node.set(base + 2, .boolean(false))
                }
                try node.set(SCUI_LINEAR_ALPHA_INTERCEPT, .single(0))
                try node.set(SCUI_LINEAR_ALPHA_INTERCEPT + 1, .single(1))
                try node.set(SCUI_LINEAR_ALPHA_DISABLE, .boolean(true))
                try node.set(SCUI_LINEAR_CLAMP, .boolean(false))
                try append(node)
                return currentSource
            }

            func gammaTransfer(
                amplitude: Float, exponent: Float, offset: Float, clamp: Bool,
                from source: D2DSource
            ) throws -> D2DSource {
                let node = try D2DEffect(SCUI_EFFECT_GAMMA_TRANSFER, sources: [source])
                for base in [SCUI_GAMMA_RED_AMPLITUDE, SCUI_GAMMA_GREEN_AMPLITUDE, SCUI_GAMMA_BLUE_AMPLITUDE] {
                    try node.set(base, .single(amplitude))
                    try node.set(base + 1, .single(exponent))
                    try node.set(base + 2, .single(offset))
                    try node.set(base + 3, .boolean(false))
                }
                try node.set(SCUI_GAMMA_ALPHA_AMPLITUDE, .single(1))
                try node.set(SCUI_GAMMA_ALPHA_AMPLITUDE + 1, .single(1))
                try node.set(SCUI_GAMMA_ALPHA_AMPLITUDE + 2, .single(0))
                try node.set(SCUI_GAMMA_ALPHA_DISABLE, .boolean(true))
                try node.set(SCUI_GAMMA_CLAMP, .boolean(clamp))
                try append(node)
                return currentSource
            }

            func decode(from source: D2DSource) throws -> D2DSource {
                let shifted = try linearTransfer(
                    slope: Float(1 / 1.055), intercept: Float(0.055 / 1.055), from: source
                )
                return try gammaTransfer(
                    amplitude: 1, exponent: 2.4, offset: 0, clamp: false, from: shifted
                )
            }

            // Linear luminance in every channel, CIColorMonochrome's weights.
            // 每個通道都是線性亮度，權重同 CIColorMonochrome。
            func luminance(from source: D2DSource) throws -> D2DSource {
                try colorMatrix(
                    [
                        0.2125, 0.2125, 0.2125, 0,
                        0.7154, 0.7154, 0.7154, 0,
                        0.0721, 0.0721, 0.0721, 0,
                        0, 0, 0, 1,
                        0, 0, 0, 0,
                    ],
                    clamp: false,
                    from: source
                )
            }

            // L, and max(0, 2L - 1) from a second copy of L.
            // L,以及由第二份 L 算出的 max(0, 2L - 1)。
            let lower = try luminance(from: decode(from: currentSource))
            let upper = try colorMatrix(
                [
                    2, 0, 0, 0,
                    0, 2, 0, 0,
                    0, 0, 2, 0,
                    0, 0, 0, 1,
                    -1, -1, -1, 0,
                ],
                clamp: true,
                from: luminance(from: decode(from: freshPrefix()))
            )
            var grey = try weightedSum(lower, 2 * tint, upper, 1 - 2 * tint)

            let amount = Float(min(max(effect.grayscale, 0), 1))
            if amount < 1 {
                grey = try weightedSum(grey, amount, decode(from: freshPrefix()), 1 - amount)
            }

            _ = try gammaTransfer(
                amplitude: 1.055, exponent: Float(1 / 2.4), offset: -0.055, clamp: true, from: grey
            )
        }

        if effect.hueRotation != .zero {
            // Direct2D's angle is in degrees. / Direct2D 的角度單位是度。
            let hue = try D2DEffect(SCUI_EFFECT_HUE_ROTATION, sources: [currentSource])
            try hue.set(SCUI_HUE_ANGLE, .single(Float(effect.hueRotation.degrees)))
            try append(hue)
        }

        // colorInvert() after every other colour adjustment, as on AppKit: 1 minus each
        // of red, green and blue.
        // colorInvert() 在其他所有色彩調整之後(同 AppKit):紅綠藍各自變為 1 減原值。
        if effect.colorInvert {
            _ = try colorMatrix(
                [
                    -1, 0, 0, 0,
                    0, -1, 0, 0,
                    0, 0, -1, 0,
                    0, 0, 0, 1,
                    1, 1, 1, 0,
                ],
                clamp: true,
                from: currentSource
            )
        }

        // blendMode(_:) last, after every other effect, on what the effects produced:
        // a Direct2D Blend or Composite node whose destination is the
        // "backdrop" parameter, which setVisualEffect binds to a CompositionBackdropBrush
        // -- the pixels the compositor has drawn behind this container's sprite -- and
        // whose source is the view (the input order differs; see below). See `BlendMode.direct2D` for the node
        // each mode uses.
        // blendMode(_:) 排在最後，在其他所有效果之後，作用於效果產出的結果:Direct2D 的 Blend 或 Composite 節點，
        // 其目的地是 "backdrop" 參數——setVisualEffect 把它繫結到 CompositionBackdropBrush,也就是合成器在
        // 本容器 sprite 後方已畫好的像素——來源則是 view(兩種節點的輸入順序不同，見下方)。每種模式用哪個節點，見 `BlendMode.direct2D`。
        if let blend = effect.blendMode.direct2D {
            let backdropParameter = WinAppSDK.CompositionEffectSourceParameter("backdrop")
            guard let backdropWrapper =
                __ABI_Windows_Graphics_Effects.IGraphicsEffectSourceWrapper(backdropParameter)
            else {
                throw WinUIVisualEffectError.emptyEffectGraph
            }
            objects.append(backdropWrapper)
            var backdrop: D2DSource = nil
            try backdropWrapper.toABI { backdrop = $0 }
            // Blend takes the view first and the backdrop second; Composite the other way
            // round. With the backdrop first, Blend swapped every asymmetric mode on CI
            // (run 45505727478): overlay drew as hardLight, color as luminosity, hue and
            // saturation grey over a near-white window, against AppKit and GTK. The
            // symmetric ones (multiply, screen, difference...) hid it. Composite's order
            // was right: sourceAtop and destinationOver matched AppKit.
            // Blend 先取 view、再取背景;Composite 則相反。背景放在前面時，Blend 在 CI(run 45505727478)上把每個不對稱的
            // 模式都對調了:overlay 畫成 hardLight、color 畫成 luminosity,hue 與 saturation 在近白的視窗上變成灰色，與
            // AppKit 及 GTK 不同。對稱的模式(multiply、screen、difference…)看不出來。Composite 的順序是對的:
            // sourceAtop 與 destinationOver 與 AppKit 相符。
            // The view's opacity, which setVisualEffect leaves to the graph while
            // blending: alpha scaled, colour kept.
            // view 的 opacity——混合時 setVisualEffect 把它交給效果圖:alpha 依比例縮放，顏色不變。
            if effect.opacity != 1 {
                let k = Float(min(max(effect.opacity, 0), 1))
                _ = try colorMatrix(
                    [
                        1, 0, 0, 0,
                        0, 1, 0, 0,
                        0, 0, 1, 0,
                        0, 0, 0, k,
                        0, 0, 0, 0,
                    ],
                    clamp: true,
                    from: currentSource
                )
            }
            if inGroup {
                try appendGroupedBlend()
            } else {
                let inputs = blend.kind == SCUI_EFFECT_BLEND ? [currentSource, backdrop] : [backdrop, currentSource]
                let node = try D2DEffect(blend.kind, sources: inputs)
                try node.set(blend.property, .uint(blend.mode))
                try append(node)
            }

            // Inside a group the backdrop can be translucent. The sprite is drawn over
            // it, so what it draws is X with X over D = R: R - D(1 - Sa), whose alpha is
            // Sa for every mode whose result has source-over's alpha. Drawn as R, a
            // translucent backdrop would count twice. plusLighter and plusDarker add on
            // premultiplied colour, as Core Animation and GSK do: Blend's linear dodge
            // and burn un-premultiply first. destinationOut is drawn black here and
            // subtracted by the group (WinUIBlendGroups).
            // 在群組內背景可能半透明。sprite 畫在它之上，所以畫的是使「X over D = R」成立的 X:R - D(1 - Sa);凡結果 alpha
            // 與 source-over 相同的模式，X 的 alpha 就是 Sa。若直接畫 R,半透明的背景會被算兩次。plusLighter 與
            // plusDarker 在預乘色彩上相加，與 Core Animation 及 GSK 相同;Blend 的 linear dodge 與 burn 會先解除預乘。
            // destinationOut 在此畫成黑色，由群組扣掉(WinUIBlendGroups)。
            func appendGroupedBlend() throws {
                if effect.blendMode == .destinationOut {
                    _ = try colorMatrix(
                        [
                            0, 0, 0, 0,
                            0, 0, 0, 0,
                            0, 0, 0, 0,
                            0, 0, 0, 1,
                            0, 0, 0, 0,
                        ],
                        clamp: true,
                        from: currentSource
                    )
                    return
                }
                // A node feeds one input only, so each use of the view or the backdrop is
                // built afresh, as freshPrefix does above.
                // 一個節點只能接一個輸入，所以每次用到 view 或背景都重新建立，與上方的 freshPrefix 相同。
                func freshBackdrop() throws -> D2DSource {
                    overErased ? try subtract("behind", from: parameter("backdrop")) : try parameter("backdrop")
                }
                func freshView() throws -> D2DSource {
                    var prefix = effect
                    prefix.blendMode = .normal
                    prefix.opacity = 1
                    let opacity = Float(min(max(effect.opacity, 0), 1))
                    var view: D2DSource
                    if prefix.needsOnlyOpacity, !erases {
                        view = try parameter("source")
                    } else {
                        let graph = try D2DEffectGraph(effect: prefix, erases: erases)
                        objects.append(contentsOf: graph.effectObjects)
                        guard let last = graph.effectObjects.last as? WindowsFoundation.IInspectable else {
                            throw WinUIVisualEffectError.emptyEffectGraph
                        }
                        let source: __ABI_Windows_Graphics_Effects.IGraphicsEffectSource =
                            try last.QueryInterface()
                        let pointer: UnsafeMutablePointer<__x_ABI_CWindows_CGraphics_CEffects_CIGraphicsEffectSource> = RawPointer(source)
                        view = pointer
                    }
                    if opacity != 1 {
                        view = try colorMatrix(
                            [
                                1, 0, 0, 0,
                                0, 1, 0, 0,
                                0, 0, 1, 0,
                                0, 0, 0, opacity,
                                0, 0, 0, 0,
                            ],
                            clamp: true,
                            from: view
                        )
                    }
                    return view
                }
                func arithmetic(_ first: D2DSource, _ second: D2DSource, _ a: Float, _ b: Float) throws -> D2DSource {
                    let node = try D2DEffect(SCUI_EFFECT_ARITHMETIC_COMPOSITE, sources: [first, second])
                    try node.set(SCUI_ARITHMETIC_COEFFICIENTS, .singles([0, a, b, 0]))
                    try node.set(SCUI_ARITHMETIC_CLAMP, .boolean(true))
                    try append(node)
                    return currentSource
                }
                // Colour replaced by alpha minus colour: un-premultiplied, 1 - c.
                // 以「alpha 減顏色」取代顏色：未預乘即 1 - c。
                func darkness(_ source: D2DSource) throws -> D2DSource {
                    try colorMatrix(
                        [
                            -1, 0, 0, 0,
                            0, -1, 0, 0,
                            0, 0, -1, 0,
                            0, 0, 0, 1,
                            1, 1, 1, 0,
                        ],
                        clamp: true,
                        from: source
                    )
                }
                // How much of the backdrop the sprite covers. The view's own alpha, as in
                // source-over, except where the alphas add: there the result's alpha Sa + Da is
                // reached by covering Sa / (1 - Da), so the division is done by a colour
                // matrix, which un-premultiplies: red Sa over alpha 1 - Da, Da a little short
                // of 1 so that an opaque backdrop is covered whole rather than divided by 0.
                // sprite 蓋住背景多少。與 source-over 相同，是 view 自己的 alpha;但在 alpha 相加的模式中，要得到
                // Sa + Da 必須蓋住 Sa / (1 - Da)。除法由會解除預乘的色彩矩陣完成：紅色 Sa、alpha 1 - Da;Da 略小於 1,讓不透明的背景整個被蓋住，而不是除以 0。
                func coverage() throws -> D2DSource {
                    guard effect.blendMode == .plusLighter || effect.blendMode == .plusDarker else {
                        return try freshView()
                    }
                    let view = try colorMatrix(
                        [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 1],
                        clamp: true, from: freshView()
                    )
                    let backdrop = try colorMatrix(
                        [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.995, 0, 0, 0, 0],
                        clamp: true, from: freshBackdrop()
                    )
                    return try colorMatrix(
                        [0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                        clamp: true, from: arithmetic(view, backdrop, 1, -1)
                    )
                }
                // sourceAtop keeps the backdrop's alpha, which a sprite over it cannot: it
                // covers with the view's alpha, its colour weighted by the backdrop's alpha,
                // and the group takes the excess off (WinUIBlendGroups).
                // sourceAtop 保持背景的 alpha,疊在上面的 sprite 做不到：它以 view 的 alpha 覆蓋，顏色乘上背景的 alpha,
                // 多出的由群組扣掉(WinUIBlendGroups)。
                if effect.blendMode == .sourceAtop {
                    let weight = try colorMatrix(
                        [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 0, 0, 0, 0, 1],
                        clamp: true, from: freshBackdrop()
                    )
                    let node = try D2DEffect(SCUI_EFFECT_ARITHMETIC_COMPOSITE, sources: [try freshView(), weight])
                    try node.set(SCUI_ARITHMETIC_COEFFICIENTS, .singles([1, 0, 0, 0]))
                    try node.set(SCUI_ARITHMETIC_CLAMP, .boolean(true))
                    try append(node)
                    return
                }
                let result: D2DSource
                switch effect.blendMode {
                    case .plusLighter:
                        result = try arithmetic(freshView(), freshBackdrop(), 1, 1)
                    case .plusDarker:
                        result = try darkness(
                            arithmetic(darkness(freshView()), darkness(freshBackdrop()), 1, 1)
                        )
                    default:
                        let view = try freshView()
                        let inputs = blend.kind == SCUI_EFFECT_BLEND
                            ? [view, try freshBackdrop()] : [try freshBackdrop(), view]
                        let node = try D2DEffect(blend.kind, sources: inputs)
                        try node.set(blend.property, .uint(blend.mode))
                        try append(node)
                        result = currentSource
                }
                let kept = try D2DEffect(
                    SCUI_EFFECT_COMPOSITE, sources: [try freshBackdrop(), try coverage()]
                )
                try kept.set(SCUI_D2DCOMPOSITE_MODE, .uint(SCUI_D2DCOMPOSITE_DESTINATION_OUT))
                try append(kept)
                _ = try arithmetic(result, currentSource, 1, -1)
            }

            // destinationOut: the erased backdrop over the window background, the
            // "base" parameter, so the sprite shows the hole instead of the backdrop it
            // stands over. See `BlendMode.direct2D`.
            // destinationOut:把擦除後的背景合成在視窗背景("base" 參數)之上，讓 sprite 顯示出洞，而不是它所覆蓋的背景。
            // 見 `BlendMode.direct2D`。
            if effect.blendMode == .destinationOut, !inGroup {
                let baseParameter = WinAppSDK.CompositionEffectSourceParameter("base")
                guard let baseWrapper =
                    __ABI_Windows_Graphics_Effects.IGraphicsEffectSourceWrapper(baseParameter)
                else {
                    throw WinUIVisualEffectError.emptyEffectGraph
                }
                objects.append(baseWrapper)
                var base: D2DSource = nil
                try baseWrapper.toABI { base = $0 }
                let over = try D2DEffect(SCUI_EFFECT_COMPOSITE, sources: [base, currentSource])
                try over.set(SCUI_D2DCOMPOSITE_MODE, .uint(SCUI_D2DCOMPOSITE_SOURCE_OVER))
                try append(over)
            }
        }
        usesBackdrop = effect.blendMode.direct2D != nil && !(inGroup && effect.blendMode == .destinationOut)
        usesBase = effect.blendMode == .destinationOut && !inGroup

        // A group whose only effect is opacity still needs a graph to draw its surface with.
        // 唯一效果是 opacity 的群組，仍需要一個效果圖來畫它的 surface。
        if isGroup, currentRoot == nil {
            _ = try colorMatrix(
                [
                    1, 0, 0, 0,
                    0, 1, 0, 0,
                    0, 0, 1, 0,
                    0, 0, 0, 1,
                    0, 0, 0, 0,
                ],
                clamp: true,
                from: currentSource
            )
        }
        guard let currentRoot else {
            throw WinUIVisualEffectError.emptyEffectGraph
        }
        rootEffect = currentRoot
        effectObjects = objects
    }
}

/// One Direct2D built-in effect as an IGraphicsEffect (WinUIInterop's
/// graphics_effect.cpp), so Composition compiles the graph with no Win2D.
/// 一個 Direct2D 內建效果，以 IGraphicsEffect 的形式提供(WinUIInterop 的 graphics_effect.cpp),
/// 讓 Composition 不經 Win2D 編譯效果圖。
private struct D2DEffect {
    let object: WindowsFoundation.IInspectable
    private let node: UnsafeMutableRawPointer

    init(_ kind: Int, sources: [D2DSource]) throws {
        guard let node = scui_effect_create(Int32(kind)) else {
            throw WinUIVisualEffectError.effectNotCreated(kind)
        }
        let unknown = node.assumingMemoryBound(to: C_IUnknown.self)
        // ComPtr takes a reference of its own; the one scui_effect_create returned is
        // then given back, so `object` owns the node.
        // ComPtr 自己取得一個參考；scui_effect_create 回傳的那個隨即歸還，因此由 `object` 擁有節點。
        object = WindowsFoundation.IInspectable(ComPtr(unknown))
        _ = unknown.pointee.lpVtbl.pointee.Release(unknown)
        self.node = node
        for (index, source) in sources.enumerated() {
            guard let source, scui_effect_set_source(node, UInt32(index), source) == 1 else {
                throw WinUIVisualEffectError.emptyEffectGraph
            }
        }
    }

    func set(_ index: Int, _ value: D2DPropertyValue) throws {
        let boxed = try value.make()
        guard scui_effect_set_property(node, UInt32(index), boxed.get()) == 1 else {
            throw WinUIVisualEffectError.propertyNotSet(index)
        }
    }
}

/// A Windows.Foundation.PropertyValue for an effect property, of the type Direct2D's
/// property expects: Single, a Single array (a matrix or a vector), UInt32 (an enum)
/// or Boolean.
/// 效果屬性用的 Windows.Foundation.PropertyValue,型別即 Direct2D 屬性所預期的:Single、Single 陣列
/// (矩陣或向量)、UInt32(列舉)或 Boolean。
private enum D2DPropertyValue {
    case single(Float)
    case singles([Float])
    case uint(Int)
    case boolean(Bool)

    nonisolated(unsafe) private static let statics: UnsafeMutablePointer<
        __x_ABI_CWindows_CFoundation_CIPropertyValueStatics
    >? = {
        guard let factory: WindowsFoundation.IInspectable =
            try? RoGetActivationFactory(HString("Windows.Foundation.PropertyValue"))
        else {
            return nil
        }
        // IPropertyValueStatics / IPropertyValueStatics 的 IID
        var iid = WindowsFoundation.IID(
            Data1: 0x629B_DBC8,
            Data2: 0xD932,
            Data3: 0x4FF4,
            Data4: (0x96, 0xB9, 0x8D, 0x96, 0xC5, 0xC1, 0xE8, 0x58)
        )
        var raw: UnsafeMutableRawPointer?
        try? factory.QueryInterface(&iid, &raw)
        return raw?.bindMemory(to: __x_ABI_CWindows_CFoundation_CIPropertyValueStatics.self, capacity: 1)
    }()

    func make() throws -> ComPtr<C_IInspectable> {
        guard let statics = Self.statics else {
            throw WinUIVisualEffectError.emptyEffectGraph
        }
        let table = statics.pointee.lpVtbl.pointee
        let (value) = try ComPtrs.initialize { (out: inout UnsafeMutablePointer<C_IInspectable>?) in
            switch self {
            case .single(let number):
                try CHECKED(table.CreateSingle(statics, number, &out))
            case .singles(let numbers):
                var numbers = numbers
                try numbers.withUnsafeMutableBufferPointer { buffer in
                    try CHECKED(table.CreateSingleArray(
                        statics, UInt32(buffer.count), buffer.baseAddress, &out
                    ))
                }
            case .uint(let number):
                try CHECKED(table.CreateUInt32(statics, UInt32(number), &out))
            case .boolean(let flag):
                try CHECKED(table.CreateBoolean(statics, flag ? 1 : 0, &out))
            }
        }
        guard let value else {
            throw WinUIVisualEffectError.emptyEffectGraph
        }
        return value
    }
}

private enum WinUIVisualEffectError: Swift.Error {
    case emptyEffectGraph
    case effectNotCreated(Int)
    case propertyNotSet(Int)
}

private enum WinUIElementCompositionPreview {
    static func setElementChildVisual(
        of element: WinUI.FrameworkElement,
        to visual: WinAppSDK.Visual?
    ) throws {
        let staticsInspectable: WindowsFoundation.IInspectable = try RoGetActivationFactory(HString(
            "Microsoft.UI.Xaml.Hosting.ElementCompositionPreview"
        ))
        var iidCount: ULONG = 0
        var iids: UnsafeMutablePointer<WindowsFoundation.IID>?
        try staticsInspectable.GetIids(&iidCount, &iids)
        guard let iids, iidCount > 0 else {
            throw WinUIVisualEffectError.emptyEffectGraph
        }
        defer { CoTaskMemFree(iids) }

        var iid = iids[0]
        var rawStatics: UnsafeMutableRawPointer?
        try staticsInspectable.QueryInterface(&iid, &rawStatics)
        guard let rawStatics else {
            throw WinUIVisualEffectError.emptyEffectGraph
        }
        let statics = rawStatics.bindMemory(
            to: __x_ABI_CMicrosoft_CUI_CXaml_CHosting_CIElementCompositionPreviewStatics.self,
            capacity: 1
        )
        defer { _ = statics.pointee.lpVtbl.pointee.Release(statics) }

        let uiElement: __ABI_Microsoft_UI_Xaml.IUIElement = try element.thisPtr.QueryInterface()
        try uiElement.perform(as: __x_ABI_CMicrosoft_CUI_CXaml_CIUIElement.self) { pElement in
            let rawVisual: UnsafeMutablePointer<
                __x_ABI_CMicrosoft_CUI_CComposition_CIVisual
            >? = RawPointer(visual)
            try CHECKED(statics.pointee.lpVtbl.pointee.SetElementChildVisual(
                statics,
                pElement,
                rawVisual
            ))
        }
    }
}

private extension WinUI.FrameworkElement {
    /// The size it was given, or the laid-out one: a Canvas this backend sizes can
    /// report an actual size of zero. / 被設定的尺寸，否則為排版後的尺寸：本 backend 設定大小的 Canvas 可能回報實際尺寸為零。
    var drawnSize: WindowsFoundation.Vector2 {
        WindowsFoundation.Vector2(
            x: Float(max(0, width.isNaN ? actualWidth : width)),
            y: Float(max(0, height.isNaN ? actualHeight : height))
        )
    }
    var actualVectorSize: WindowsFoundation.Vector2 {
        WindowsFoundation.Vector2(
            x: Float(max(0, actualWidth)),
            y: Float(max(0, actualHeight))
        )
    }
}

/// Appends a line to `winui-visual-effects-debug.log`, next to the executable,
/// when `SCUI_DEBUG_VISUAL_EFFECTS=1`.
///
/// Kept when the rest of this file's debug scaffolding was removed, because the
/// two are not the same thing. The scaffolding drew stand-in visuals -- a
/// magenta block, the unfiltered source -- to answer "does anything reach the
/// screen at all", and that question is settled. This writes down failures, and
/// without it an effect graph that cannot be built renders as an ordinary view,
/// which is indistinguishable from the effect being unsupported.
///
/// 當 `SCUI_DEBUG_VISUAL_EFFECTS=1` 時，於執行檔旁的 `winui-visual-effects-debug.log`
/// 附加一行。
///
/// 本檔其餘的除錯鷹架被移除時保留了它，因為兩者並非同一回事。那些鷹架會畫出替身畫面——洋紅色
/// 方塊、未經處理的來源——用以回答「究竟有沒有任何東西送上螢幕」，而那個問題已經有答案了。
/// 這一個記錄的是失敗；少了它，一個建不起來的效果圖會呈現為一般畫面，與「該效果未受支援」
/// 無從分辨。
private func winUIVisualEffectDebug(_ message: @autoclosure () -> String) {
    if ProcessInfo.processInfo.environment["SCUI_DEBUG_VISUAL_EFFECTS"] == "1" {
        guard let executable = CommandLine.arguments.first else {
            return
        }
        let directory = URL(fileURLWithPath: executable).deletingLastPathComponent()
        let url = directory.appendingPathComponent("winui-visual-effects-debug.log")
        let line = "[WinUIBackend.VisualEffects] \(message())\n"
        if let data = line.data(using: .utf8) {
            if FileManager.default.fileExists(atPath: url.path),
               let handle = try? FileHandle(forWritingTo: url)
            {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
                try? handle.close()
            } else {
                try? data.write(to: url)
            }
        }
    }
}

private func winUIVisualEffectKey(_ widget: WinUI.FrameworkElement) -> UInt {
    let pointer: UnsafeMutablePointer<__x_ABI_CMicrosoft_CUI_CXaml_CIFrameworkElement>? =
        widget._getABI()
    return UInt(bitPattern: pointer)
}

extension WinUIBackend {
    /// shadow(color:radius:x:y:) for one effect container; `nil` makes the shadow
    /// transparent and keeps its host for the next one. The DropShadow's blurRadius is
    /// a CSS-style blur, twice the Gaussian spread SwiftUI's radius names, as on GTK.
    /// 一個效果容器的 shadow(color:radius:x:y:);`nil` 讓陰影變透明並保留其宿主供下次使用。DropShadow 的
    /// blurRadius 是 CSS 式的模糊，是 SwiftUI radius 所指高斯擴散的兩倍，與 GTK 相同。
    fileprivate func applyShadow(_ shadow: VisualEffect.Shadow?, to widget: Widget, key: UInt) {
        let existing = visualEffectShadows.withLock { $0[key] }
        guard let shadow else {
            existing?.dropShadow.opacity = 0
            return
        }
        let state: WinUIShadowState
        if let existing {
            state = existing
        } else {
            guard let container = widget as? Canvas,
                  let child = visualEffectChildren.withLock({ $0[key] })?.widget,
                  let sourceVisual = try? child.getVisualInternal(),
                  let compositor = sourceVisual.compositor,
                  let surface = try? compositor.createVisualSurface(),
                  let mask = try? compositor.createSurfaceBrush(surface),
                  let dropShadow = try? compositor.createDropShadow(),
                  let sprite = try? compositor.createSpriteVisual()
            else {
                winUIVisualEffectDebug("shadow could not be built for key \(key)")
                return
            }
            surface.sourceVisual = sourceVisual
            dropShadow.mask = mask
            sprite.relativeSizeAdjustment = WindowsFoundation.Vector2(x: 1, y: 1)
            sprite.shadow = dropShadow
            let host = Canvas()
            host.isHitTestVisible = false
            container.children.append(host)
            try? Canvas.setZIndex(host, -1)
            try? WinUIElementCompositionPreview.setElementChildVisual(of: host, to: sprite)
            state = WinUIShadowState(
                host: host, surface: surface, dropShadow: dropShadow, mask: mask, sprite: sprite
            )
            visualEffectShadows.withLock { $0[key] = state }
            container.sizeChanged.addHandler { [weak container] _, _ in
                MainActor.assumeIsolated {
                    guard let container, let state = visualEffectShadows.withLock({ $0[key] })
                    else { return }
                    state.resize(to: container)
                }
            }
        }
        state.resize(to: widget)
        state.dropShadow.color = shadow.color.uwpColor
        state.dropShadow.opacity = 1
        state.dropShadow.blurRadius = Float(2 * shadow.radius)
        state.dropShadow.offset = WindowsFoundation.Vector3(x: Float(shadow.x), y: Float(shadow.y), z: 0)
    }
}

// MARK: Blending inside a group

/// Which containers are groups with a blend inside, and the erase masks of those
/// groups.
///
/// A blend's destination is a CompositionBackdropBrush. Under XAML's own opacity that
/// brush reads through the group to the window, so nothing inside a group was isolated
/// (measured on P132, 2026-12-01: ½ plusDarker (36, 1, 1) where the group gives
/// (140, 0, 93)). Inside a CompositionVisualSurface it reads only what that surface has
/// drawn, so a group -- opacity below 1, a filter, or a blend of its own -- with a blend
/// inside is drawn through its own surface and sprite, which a filter's container does
/// anyway. A group with no blend inside keeps the plain XAML opacity.
///
/// destinationOut also has to lower the group's alpha, which no sprite can do to what
/// is under it. Inside a group its view is drawn black, which leaves the premultiplied
/// colour exactly right and only the alpha too high, by the part of the view still
/// visible. That part is drawn in a visual tree of its own -- the view's silhouette in
/// white, everything drawn after it in black -- and the group's graph subtracts it.
/// sourceAtop keeps the alpha it stands on, so where that is below 1 its excess goes
/// into the same tree. A blend standing over something erased earlier has the excess so
/// far taken off its backdrop first, from a tree of its own (`behind`).
///
/// 哪些容器是「裡面有混合的群組」，以及那些群組的擦除遮罩。
///
/// 混合的目的地是 CompositionBackdropBrush。在 XAML 自己的 opacity 之下，該筆刷會看穿群組、讀到視窗，所以群組內沒有
/// 任何東西被隔離(2026-12-01 於 P132 量得:½ plusDarker 為 (36, 1, 1),群組應得 (140, 0, 93))。在
/// CompositionVisualSurface 之內，它只讀到該 surface 已畫好的內容，所以裡面有混合的群組(opacity 小於 1、濾鏡，或自己
/// 就有混合)改由自己的 surface 與 sprite 畫出，濾鏡的容器本來就是這樣。裡面沒有混合的群組維持一般的 XAML opacity。
///
/// destinationOut 還必須降低群組的 alpha,而沒有 sprite 能對它下方的東西這麼做。在群組內，它的 view 畫成黑色，預乘色彩
/// 因此剛好正確，只有 alpha 偏高，高出的正是該 view 仍露出的部分。那個部分畫在自己的 visual 樹裡——view 的輪廓為白色，
/// 在它之後畫的一切為黑色——再由群組的效果圖扣掉。
/// sourceAtop 保持其下方的 alpha,所以在該 alpha 小於 1 之處，多出的也放進同一棵樹。站在先前被擦除之處的混合，其背景
/// 會先扣掉到那時為止的多餘量，取自它自己的樹(`behind`)。
@MainActor
private enum WinUIBlendGroups {
    final class Container {
        weak var widget: WinUI.FrameworkElement?
        weak var backend: WinUIBackend?
        var effect: VisualEffect
        /// A blend mode is inside this group. / 這個群組裡面有混合模式。
        var isGroup = false
        /// This blend mode is inside a group. / 這個混合模式在某個群組裡面。
        var isInside = false
        var mask: EraseMask?
        /// See `WinUIBlendGroups.behind(for:)`. / 見 `WinUIBlendGroups.behind(for:)`。
        var behind: EraseMask?
        var watching = false
        /// The window's content, when this is a window's group. / 這是視窗的群組時，該視窗的內容。
        weak var windowRoot: WinUI.FrameworkElement?

        init(widget: WinUI.FrameworkElement, backend: WinUIBackend, effect: VisualEffect) {
            self.widget = widget
            self.backend = backend
            self.effect = effect
        }
    }

    /// The offscreen tree a group's graph subtracts, and what it was built from.
    /// 群組效果圖所扣掉的離屏樹，以及它的組成。
    final class EraseMask {
        let root: WinAppSDK.ContainerVisual
        let surface: WinAppSDK.CompositionVisualSurface
        let brush: WinAppSDK.CompositionSurfaceBrush
        var signature: [String] = []
        /// Keeps the silhouettes' effect objects alive. / 讓輪廓的效果物件存活。
        var retained: [Any] = []

        init(compositor: WinAppSDK.Compositor) throws {
            guard let root = try compositor.createContainerVisual(),
                let surface = try compositor.createVisualSurface()
            else { throw WinUIVisualEffectError.emptyEffectGraph }
            surface.sourceVisual = root
            guard let brush = try compositor.createSurfaceBrush(surface) else {
                throw WinUIVisualEffectError.emptyEffectGraph
            }
            self.root = root
            self.surface = surface
            self.brush = brush
        }
    }

    static var containers: [UInt: Container] = [:]
    /// The groups that are windows, by the key of the window's content. / 身為視窗的群組，以視窗內容的 key 索引。
    static var windowGroups: [UInt: Container] = [:]
    static var resolveScheduled = false

    static func container(_ key: UInt) -> Container? {
        guard let found = containers[key], found.widget != nil else { return nil }
        return found
    }

    static func note(_ effect: VisualEffect, of widget: WinUI.FrameworkElement, key: UInt, backend: WinUIBackend) {
        if let found = container(key) {
            let changed =
                found.effect.isGroup != effect.isGroup || found.effect.blendMode != effect.blendMode
            found.effect = effect
            if changed { schedule() }
            return
        }
        guard effect.isGroup else { return }
        containers = containers.filter { $0.value.widget != nil }
        containers[key] = Container(widget: widget, backend: backend, effect: effect)
        widget.loaded.addHandler { _, _ in schedule() }
        schedule()
    }

    /// On the next main-queue turn: a child's effect is set before its container is in
    /// the tree, so the group above it is only known once the commit is over.
    /// 在主佇列的下一輪：子 view 的效果設定時，它的容器還不在樹中，所以要等 commit 結束才知道它上方的群組。
    static func schedule() {
        guard !resolveScheduled, containers.values.contains(where: { $0.effect.blendMode != .normal })
        else { return }
        resolveScheduled = true
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                resolveScheduled = false
                resolve()
            }
        }
    }

    /// The nearest group above `widget`, the window's own last.
    /// `widget` 上方最近的群組，最後才是視窗本身。
    static func group(above widget: WinUI.FrameworkElement) -> Container? {
        var top = widget
        while let element = WinUIParentLinks.parent(of: top) {
            if let found = container(winUIVisualEffectKey(element)), found.effect.isGroup {
                return found
            }
            top = element
        }
        guard let found = windowGroups[winUIVisualEffectKey(top)], found.widget != nil else { return nil }
        return found
    }

    /// Makes `widget`'s window see-through, with its content as a group. Not for a
    /// sheet or popover, which is not a window root.
    /// 讓 `widget` 所在的視窗可看穿，其內容成為群組。sheet 或 popover 不是視窗根，不在此列。
    static func openWindow(above widget: WinUI.FrameworkElement, _ backend: WinUIBackend?) {
        var top = widget
        while let element = WinUIParentLinks.parent(of: top) { top = element }
        guard WinUIParentLinks.isWindowRoot(top), let backend,
            let window = backend.windows.first(where: { $0.child.map(winUIVisualEffectKey) == winUIVisualEffectKey(top) }),
            let (container, content) = window.seeThroughContent()
        else { return }
        let key = winUIVisualEffectKey(container)
        let entry = Container(widget: container, backend: backend, effect: VisualEffect())
        entry.windowRoot = top
        containers[key] = entry
        windowGroups = windowGroups.filter { $0.value.widget != nil }
        windowGroups[winUIVisualEffectKey(top)] = entry
        visualEffectChildren.withLock { $0[key] = WinUIVisualEffectChild(widget: content) }
        container.sizeChanged.addHandler { [weak container] _, _ in
            MainActor.assumeIsolated {
                guard let container, let state = visualEffectStates.withLock({ $0[key] }) else { return }
                state.sourceSurface.sourceSize = container.actualVectorSize
                state.spriteVisual.size = container.actualVectorSize
            }
        }
        try? container.updateLayout()
    }
    static func resolve() {
        // destinationOut with no group erases the window, which then becomes the group.
        // 沒有群組的 destinationOut 擦除視窗，視窗於是成為那個群組。
        for entry in containers.values where entry.effect.blendMode == .destinationOut {
            if let widget = entry.widget, group(above: widget) == nil { openWindow(above: widget, entry.backend) }
        }
        var groups: Set<UInt> = []
        var changed: [Container] = []
        for entry in containers.values {
            guard let widget = entry.widget else { continue }
            let above = entry.effect.blendMode == .normal ? nil : group(above: widget)
            if let groupWidget = above?.widget { groups.insert(winUIVisualEffectKey(groupWidget)) }
            if entry.isInside != (above != nil) {
                entry.isInside = above != nil
                changed.append(entry)
            }
        }
        for (key, entry) in containers where entry.isGroup != groups.contains(key) {
            entry.isGroup = groups.contains(key)
            if !changed.contains(where: { $0 === entry }) { changed.append(entry) }
        }
        for entry in containers.values where entry.isGroup {
            let masked = needsMask(entry)
            if masked != (entry.mask != nil), !changed.contains(where: { $0 === entry }) {
                changed.append(entry)
            }
            if masked { watch(entry) }
            let over = masked ? overErased(units(of: entry)).map(\.blend) : []
            for blend in blends(in: entry) {
                let needed = over.contains { $0 === blend }
                guard needed != (blend.behind != nil), let compositor = try? blend.widget?.getVisualInternal()?.compositor
                else { continue }
                blend.behind = needed ? try? EraseMask(compositor: compositor) : nil
                if !changed.contains(where: { $0 === blend }) { changed.append(blend) }
            }
        }
        for entry in changed {
            guard let widget = entry.widget, let backend = entry.backend else { continue }
            visualEffectLastFilters.withLock { $0[winUIVisualEffectKey(widget)] = nil }
            backend.setVisualEffect(entry.effect, ofWidget: widget)
        }
        for entry in containers.values where entry.isGroup { rebuild(entry) }
    }

    static func watch(_ entry: Container) {
        guard !entry.watching, let widget = entry.widget else { return }
        entry.watching = true
        widget.layoutUpdated.addHandler { [weak entry] _, _ in
            MainActor.assumeIsolated {
                guard let entry, entry.isGroup else { return }
                rebuild(entry)
            }
        }
    }

    /// The blends whose nearest group is `entry`. / 最近的群組為 `entry` 的混合。
    static func blends(in entry: Container) -> [Container] {
        containers.values.filter { candidate in
            guard candidate.effect.blendMode != .normal, let widget = candidate.widget else { return false }
            return group(above: widget) === entry
        }
    }

    /// Whether something in the group leaves its alpha too high. A window is opaque
    /// beneath everything, so sourceAtop changes nothing there.
    /// 群組中是否有東西讓 alpha 偏高。視窗在一切之下都不透明，所以 sourceAtop 在那裡不改變什麼。
    static func needsMask(_ entry: Container) -> Bool {
        blends(in: entry).contains {
            $0.effect.blendMode == .destinationOut
                || ($0.effect.blendMode == .sourceAtop && entry.windowRoot == nil)
        }
    }

    /// The group's erase mask, built if something in it needs one.
    /// 群組的擦除遮罩；群組內有東西需要時才建立。
    static func mask(for key: UInt, compositor: WinAppSDK.Compositor) throws -> EraseMask? {
        guard let entry = container(key), entry.isGroup, needsMask(entry) else {
            containers[key]?.mask = nil
            return nil
        }
        if let mask = entry.mask { return mask }
        let mask = try EraseMask(compositor: compositor)
        entry.mask = mask
        rebuild(entry)
        return mask
    }

    /// What has to come off the backdrop's alpha for the blend `key`, which stands over
    /// something erased earlier in its group.
    /// 混合 `key` 站在其群組中先前被擦除的東西之上時，背景的 alpha 必須扣掉的量。
    static func behind(for key: UInt) -> EraseMask? {
        guard let entry = container(key), entry.isInside else { return nil }
        return entry.behind
    }

    /// One thing the group draws. `alpha` is its effect on the group's alpha: `cover` as
    /// source-over, `erase` as destinationOut, `atop` none at all.
    /// 群組所畫的一樣東西。`kind` 是它對群組 alpha 的影響:`cover` 如 source-over、`erase` 如 destinationOut、
    /// `atop` 完全不影響。
    struct Unit {
        enum Kind { case cover, erase, atop }
        var element: WinUI.FrameworkElement
        var kind: Kind
        var opacity: Double
        var blend: Container?
        var x: Float = 0
        var y: Float = 0
        /// In the group; nil when the element has no size of its own. / 在群組中的位置；元素沒有自己的尺寸時為 nil。
        var bounds: (x: Float, y: Float, width: Float, height: Float)?

        func meets(_ other: Unit) -> Bool {
            guard let a = bounds, let b = other.bounds else { return true }
            return a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
        }
    }

    /// What the group draws, in drawing order; each blend is a unit of its own.
    /// 群組依繪製順序所畫的東西；每個混合自成一個單元。
    static func units(of entry: Container) -> [Unit] {
        guard let widget = entry.widget,
            let content = entry.windowRoot ?? visualEffectChildren.withLock({ $0[winUIVisualEffectKey(widget)] })?.widget
        else { return [] }
        let inside = blends(in: entry)
        var onPath: Set<UInt> = []
        for blend in inside {
            var current = blend.widget
            while let element = current, element !== widget {
                onPath.insert(winUIVisualEffectKey(element))
                current = WinUIParentLinks.parent(of: element)
            }
        }
        var result: [Unit] = []
        func add(_ element: WinUI.FrameworkElement, _ kind: Unit.Kind, _ opacity: Double, _ blend: Container? = nil) {
            var unit = Unit(element: element, kind: kind, opacity: opacity, blend: blend)
            func origin(_ of: WinUI.FrameworkElement) -> WindowsFoundation.Point? {
                try? of.transformToVisual(widget).transformPoint(WindowsFoundation.Point(x: 0, y: 0))
            }
            let place = origin(element)
            unit.x = place?.x ?? 0
            unit.y = place?.y ?? 0
            let box = blend?.widget ?? element
            let size = box.drawnSize
            if size.x > 0, size.y > 0, let corner = origin(box) {
                unit.bounds = (corner.x, corner.y, size.x, size.y)
            }
            result.append(unit)
        }
        func visit(_ element: WinUI.FrameworkElement) {
            let key = winUIVisualEffectKey(element)
            if let blend = inside.first(where: { $0.widget.map(winUIVisualEffectKey) == key }) {
                guard let child = visualEffectChildren.withLock({ $0[key] })?.widget else { return }
                let kind: Unit.Kind = switch blend.effect.blendMode {
                    case .destinationOut: .erase
                    case .sourceAtop: .atop
                    default: .cover
                }
                add(child, kind, blend.effect.opacity, blend)
                return
            }
            guard onPath.contains(key) else {
                add(element, .cover, element.opacity)
                return
            }
            let children = scuiChildren(of: element).compactMap { $0 as? WinUI.FrameworkElement }
            let ordered = children.enumerated().sorted { first, second in
                let a = (try? WinUI.Canvas.getZIndex(first.element)) ?? 0
                let b = (try? WinUI.Canvas.getZIndex(second.element)) ?? 0
                return a == b ? first.offset < second.offset : a < b
            }
            for child in ordered { visit(child.element) }
        }
        visit(content)
        // Over a window, sourceAtop covers as usual unless something was erased there.
        // 在視窗之上，除非該處先前被擦除過，否則 sourceAtop 就是一般的覆蓋。
        if entry.windowRoot != nil {
            for index in result.indices where result[index].kind == .atop {
                let unit = result[index]
                if !result[..<index].contains(where: { $0.kind == .erase && $0.meets(unit) }) {
                    result[index].kind = .cover
                }
            }
        }
        return result
    }

    /// The blends that stand over something erased before them. / 站在先前被擦除之處的混合。
    static func overErased(_ units: [Unit]) -> [(index: Int, blend: Container)] {
        units.indices.compactMap { index in
            let unit = units[index]
            guard let blend = unit.blend, unit.kind != .erase,
                units[..<index].contains(where: { $0.kind != .cover && $0.meets(unit) })
            else { return nil }
            return (index, blend)
        }
    }

    static func rebuild(_ entry: Container) {
        guard let mask = entry.mask, let widget = entry.widget, let compositor = mask.root.compositor else { return }
        let size = widget.drawnSize
        let units = units(of: entry)
        let signature = ["\(size.x)x\(size.y)"] + units.map {
            let s = $0.element.drawnSize
            return "\(winUIVisualEffectKey($0.element)) \($0.kind) \($0.opacity) \($0.x),\($0.y) \(s.x)x\(s.y) \($0.blend?.behind == nil)"
        }
        guard signature != mask.signature else { return }
        mask.signature = signature
        mask.retained = []
        // The colours a silhouette is drawn in, made once per unit. / 輪廓所用的顏色，每個單元只建立一次。
        var brushes: [String: WinAppSDK.CompositionBrush] = [:]

        /// A sprite of unit `index` in one grey, its alpha kept. / 單元 `index` 的單一灰階 sprite,alpha 不變。
        func sprite(_ index: Int, _ grey: Float) throws -> WinAppSDK.SpriteVisual? {
            let unit = units[index]
            let name = "\(index) \(grey)"
            if brushes[name] == nil {
                guard let source = try surface(of: unit) else { return nil }
                let graph = try D2DEffectGraph(silhouette: grey)
                guard let factory = try compositor.createEffectFactory(graph.rootEffect),
                    let brush = try factory.createBrush()
                else { return nil }
                try brush.setSourceParameter("source", source)
                brushes[name] = brush
                mask.retained.append(contentsOf: [graph.effectObjects, factory, brush] as [Any])
            }
            return try sprite(unit, brushes[name])
        }
        func surface(of unit: Unit) throws -> WinAppSDK.CompositionSurfaceBrush? {
            guard let visual = try unit.element.getVisualInternal(),
                let surface = try compositor.createVisualSurface()
            else { return nil }
            // As large as the group: a wrapper here can be zero-sized with its content
            // reaching past it (P132: 0x0). / 與群組一樣大：此處的包裝可能尺寸為零而內容超出它(P132 為 0x0)。
            surface.sourceVisual = visual
            surface.sourceSize = size
            mask.retained.append(surface)
            return try compositor.createSurfaceBrush(surface)
        }
        func sprite(_ unit: Unit, _ brush: WinAppSDK.CompositionBrush?) throws -> WinAppSDK.SpriteVisual? {
            guard let sprite = try compositor.createSpriteVisual() else { return nil }
            sprite.brush = brush
            sprite.size = size
            sprite.offset = WindowsFoundation.Vector3(x: unit.x, y: unit.y, z: 0)
            sprite.opacity = Float(unit.opacity)
            return sprite
        }
        func fill(_ root: WinAppSDK.ContainerVisual, _ base: UInt8, _ sprites: [WinAppSDK.SpriteVisual?]) throws {
            try root.children.removeAll()
            root.size = size
            guard let backing = try compositor.createSpriteVisual() else { return }
            backing.size = size
            backing.brush = try compositor.createColorBrush(UWP.Color(a: 255, r: base, g: base, b: base))
            try root.children.insertAtTop(backing)
            for case let sprite? in sprites { try root.children.insertAtTop(sprite) }
        }
        /// The group's true alpha before unit `end`, as grey. / 單元 `end` 之前群組真正的 alpha,以灰階表示。
        func trueAlpha(before end: Int) throws -> [WinAppSDK.SpriteVisual?] {
            try units[..<end].indices.compactMap { index in
                switch units[index].kind {
                    case .cover: try sprite(index, 1)
                    case .erase: try sprite(index, 0)
                    case .atop: nil
                }
            }
        }
        /// How much the drawn alpha is too high before unit `end`, as grey.
        /// 單元 `end` 之前，畫出的 alpha 高出多少，以灰階表示。
        func excess(before end: Int) throws -> [WinAppSDK.SpriteVisual?] {
            guard let first = units[..<end].firstIndex(where: { $0.kind != .cover }) else { return [] }
            return try (first..<end).map { index in
                switch units[index].kind {
                    case .cover: return try sprite(index, 0)
                    case .erase: return try sprite(index, 1)
                    // Drawn as the view's alpha where there was only A of it: 1 - A too much.
                    // 以 view 的 alpha 畫出，而該處原本只有 A:高出 1 - A。
                    case .atop:
                        let unit = units[index]
                        let alpha = try EraseMask(compositor: compositor)
                        try fill(alpha.root, entry.windowRoot == nil ? 0 : 255, trueAlpha(before: index))
                        alpha.surface.sourceSize = size
                        alpha.surface.sourceOffset = WindowsFoundation.Vector2(x: unit.x, y: unit.y)
                        let graph = try D2DEffectGraph(silhouetteOutside: ())
                        guard let source = try surface(of: unit),
                            let factory = try compositor.createEffectFactory(graph.rootEffect),
                            let brush = try factory.createBrush()
                        else { return nil }
                        try brush.setSourceParameter("source", source)
                        try brush.setSourceParameter("alpha", alpha.brush)
                        mask.retained.append(contentsOf: [graph.effectObjects, factory, brush, alpha] as [Any])
                        return try sprite(unit, brush)
                }
            }
        }
        do {
            mask.surface.sourceSize = size
            try fill(mask.root, 0, excess(before: units.count))
            for (index, blend) in overErased(units) {
                guard let behind = blend.behind, let box = blend.widget else { continue }
                let corner = try? box.transformToVisual(widget).transformPoint(WindowsFoundation.Point(x: 0, y: 0))
                behind.surface.sourceOffset = WindowsFoundation.Vector2(x: corner?.x ?? 0, y: corner?.y ?? 0)
                behind.surface.sourceSize = box.actualVectorSize
                try fill(behind.root, 0, excess(before: index))
            }
        } catch {
            winUIVisualEffectDebug("erase mask failed: \(error)")
        }
    }
}

private extension VisualEffect {
    /// Draws its content as one unit, so a blend inside blends with that unit only.
    /// 把內容畫成一個整體，裡面的混合因此只與這個整體混合。
    var isGroup: Bool {
        opacity < 1 || !needsOnlyOpacity
    }
}
