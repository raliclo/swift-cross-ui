@_spi(Backends) import SwiftCrossUI
import AndroidGraphics
import AndroidKit
import Foundation
import SwiftJava

/// Compositing effects, as one `RenderEffect` over the subtree.
///
/// RenderEffect is API 31, which is why minSDK was first raised from 28 -- see
/// testapp/androidContainer/Bundler.android.toml. It is the only public way to blur or
/// colour-adjust a live View subtree; everything else on Android either rasterises the view
/// yourself or applies to a single drawable.
///
/// Until 2026-12-17 this was `VisualEffectContainer.kt`, one JNI call per update. It is now a
/// `SwiftViewGroup` driven by this object, with the same steps. The colour matrices are composed
/// here as plain arithmetic -- `ColorMatrix.setSaturation` and `postConcat` written out -- and
/// cross JNI once, as the finished 4x5 array, so an update costs one call per Android object it
/// builds (a matrix, a filter, each `RenderEffect`), not one per matrix step. An update that
/// changes only the opacity is one call (`setAlpha`), as before. No hook runs per frame unless
/// the blend mode is plusDarker, whose `draw` hook is 4 calls a frame.
///
/// 合成效果，實作為套用於整個子樹的單一 `RenderEffect`。RenderEffect 屬於 API 31,這是 minSDK 最初由 28 調升的原因——見
/// testapp/androidContainer/Bundler.android.toml。它是公開 API 中唯一能對一棵活的 View 子樹進行模糊或色彩調整的方式；其餘的做法，
/// 不是要自行把 view 光柵化，就是只能作用於單一 drawable。
///
/// 2026-12-17 之前這是 `VisualEffectContainer.kt`,每次更新一次 JNI 呼叫。現在是由這個物件驅動的 `SwiftViewGroup`,步驟相同。
/// 色彩矩陣在此以純算術組合(把 `ColorMatrix.setSaturation` 與 `postConcat` 展開寫出),以完成的 4x5 陣列跨 JNI 一次，因此一次
/// 更新的成本是每個建出的 Android 物件(矩陣、filter、每個 `RenderEffect`)一次呼叫，而非每個矩陣步驟一次。只改 opacity 的更新與
/// 先前相同是一次呼叫(`setAlpha`)。除非混合模式是 plusDarker(其 `draw` hook 每幀 4 次呼叫),沒有任何 hook 每幀執行。
final class VisualEffectHooks: SwiftViewGroupHooks {
    /// sizeChanged rebuilds the effect (the grey shader needs the size); attach sets up what
    /// needs a window. `.draw` is added while the blend mode is plusDarker.
    /// sizeChanged 重建效果(灰階 shader 需要尺寸);attach 設定需要視窗的部分。混合模式為 plusDarker 時加上 `.draw`。
    private static let baseHooks: SwiftHooks = [.sizeChanged, .attach]
    private(set) var hooks: SwiftHooks = VisualEffectHooks.baseHooks

    /// Every value of one `setVisualEffect` call but the opacity and the blend mode.
    /// 一次 `setVisualEffect` 呼叫中，除 opacity 與混合模式以外的所有數值。
    struct Filters: Equatable {
        var blurRadius: Float
        var saturation: Float
        var brightness: Float
        var contrast: Float
        var grayscale: Float
        var hueRotationDegrees: Float
        var invert: Bool
        var shadowRed: Float
        var shadowGreen: Float
        var shadowBlue: Float
        var shadowAlpha: Float
        var shadowX: Float
        var shadowY: Float
        var shadowRadius: Float
    }

    /// The filters the current RenderEffect was built from; nil before the first.
    /// 目前的 RenderEffect 所依據的數值;第一次之前為 nil。
    private var lastFilters: Filters?
    /// The blend mode ordinal applied last; 0 (normal) before the first.
    /// 上次套用的混合模式序號;第一次之前為 0(normal)。
    private var blendModeOrdinal: Int32 = 0
    /// plusDarker's paint, applied by `draw`. plusDarker 的 paint,由 `draw` 套用。
    private var runtimeBlend: AndroidGraphics.Paint?
    /// A shadow is set, kept for `attached`. 有設定陰影，供 `attached` 使用。
    private var hasShadow = false

    // One call carrying every value, because the protocol replaces the whole effect rather than
    // accumulating. Seven separate setters would each have to rebuild the chain from the other
    // six's remembered state, which is the same work with somewhere for the two to disagree.
    // 一次呼叫帶入所有數值，因為該 protocol 是「取代整個效果」而非累加。若拆成多個 setter,每一個都必須依據其餘的
    // 記住狀態重建整條鏈——同樣的工作量，卻多出一個讓兩者不一致的地方。
    func setVisualEffect(_ view: SwiftViewGroup, opacity: Float, blendMode: Int32, filters: Filters) {
        // Opacity through alpha, not through the colour matrix. View.setAlpha composites the
        // subtree as a group, which is what SwiftUI's .opacity does; a matrix alpha would fade
        // each descendant independently and two half-opaque siblings would show through each
        // other. AppKitBackend uses NSView.alphaValue for the same reason, and GtkBackend
        // gtk_widget_set_opacity.
        // 不透明度使用 alpha,而非色彩矩陣。View.setAlpha 會把子樹當作一個群組來合成，那正是 SwiftUI 的 .opacity 的行為；
        // 若改用矩陣中的 alpha,每個後代會各自淡出，兩個半透明的同層元件會互相透出。AppKitBackend 基於同樣理由使用
        // NSView.alphaValue,GtkBackend 則使用 gtk_widget_set_opacity。
        applyBlendMode(view, ordinal: blendMode)
        view.setAlpha(opacity)

        // The direct path sets the effect every frame while opacity animates
        // (EffectAnimation.swift). When nothing but the opacity changed, the RenderEffect already
        // set still holds, so it is not rebuilt.
        // 直接路徑在 opacity 動畫期間每幀都設定效果(EffectAnimation.swift)。除了 opacity 什麼都沒變時，已設定的
        // RenderEffect 仍然適用，因此不重建。
        if filters == lastFilters {
            return
        }
        lastFilters = filters
        let size = filters.grayscale != 0 ? (view.getWidth(), view.getHeight()) : (0, 0)
        view.setRenderEffect(buildEffect(view, filters, width: size.0, height: size.1))
    }

    func sizeChanged(_ view: SwiftViewGroup, width: Int32, height: Int32, oldWidth: Int32, oldHeight: Int32) {
        // Kotlin rebuilt here too, with no effect set as well; that set null over null.
        // Kotlin 在此也會重建，沒有效果時也是；那只是以 null 取代 null。
        guard let lastFilters else { return }
        view.setRenderEffect(buildEffect(view, lastFilters, width: width, height: height))
    }

    func attached(_ view: SwiftViewGroup, _ attached: Bool) {
        guard attached else { return }
        isolateWindowContentIfErasing(view)
        if hasShadow {
            allowShadowOutsideBounds(view)
        }
    }

    func draw(_ view: SwiftViewGroup, canvas: AndroidGraphics.Canvas) {
        guard let runtimeBlend else {
            view.superDraw(canvas)
            return
        }
        let saved = canvas.saveLayer(nil, runtimeBlend)
        view.superDraw(canvas)
        canvas.restoreToCount(saved)
    }

    // MARK: Building the RenderEffect

    // Grayscale through a shader, so it is the grey AppKitBackend draws: CIColorMonochrome tinted
    // 0.5 grey in Core Image's linear working space, which maps luminance through an overlay and
    // comes out darker than saturation 0 -- AppKit's grey is the reference (P39, 2026-10-16). A
    // ColorMatrix is linear in the sRGB values and cannot draw that curve. Hue rotation then has
    // to come after the shader, as on AppKit, so it moves to a matrix of its own. Kotlin checked
    // for API 33 here and fell back to the matrix's desaturation below it; minSdk is 36 since
    // 2026-12-01 (Bundler.android.toml), so that branch could not run and is not carried over.
    //
    // 以 shader 繪製灰階，使它成為 AppKitBackend 畫出的那種灰：在 Core Image 線性工作空間中以 0.5 灰上色的
    // CIColorMonochrome,會把亮度經過 overlay 映射，比 saturation 0 更暗——以 AppKit 為準(P39,2026-10-16)。ColorMatrix
    // 對 sRGB 數值是線性的，畫不出那條曲線。色相旋轉必須在 shader 之後(與 AppKit 相同),所以改用它自己的矩陣。Kotlin
    // 在此檢查 API 33、低於它時退回矩陣的去飽和;minSdk 自 2026-12-01 起為 36(Bundler.android.toml),那個分支不可能執行，
    // 因此未搬過來。
    private func buildEffect(
        _ view: SwiftViewGroup,
        _ filters: Filters,
        width: Int32,
        height: Int32
    ) -> AndroidGraphics.RenderEffect? {
        // swiftlint:disable:next force_try
        let effects = try! JavaClass<AndroidGraphics.RenderEffect>()
        func colourFilter(_ matrix: [Float]) -> AndroidGraphics.RenderEffect {
            effects.createColorFilterEffect(AndroidGraphics.ColorMatrixColorFilter(matrix))
        }
        /// createChainEffect(outer, inner), or `outer` alone when there is no inner.
        /// createChainEffect(outer, inner);沒有 inner 時只有 `outer`。
        func chain(_ outer: AndroidGraphics.RenderEffect, after inner: AndroidGraphics.RenderEffect?)
            -> AndroidGraphics.RenderEffect
        {
            guard let inner else { return outer }
            return effects.createChainEffect(outer, inner)
        }

        var colourEffect: AndroidGraphics.RenderEffect?
        if filters.grayscale != 0 {
            let greyShader = AndroidGraphics.RuntimeShader(Self.greyShader)
            greyShader.setFloatUniform("amount", filters.grayscale)
            greyShader.setFloatUniform("size", Float(width), Float(height))
            if let matrix = Self.colourMatrix(
                saturation: filters.saturation,
                brightness: filters.brightness,
                contrast: filters.contrast,
                grayscale: 0,
                hueRotationDegrees: 0
            ) {
                colourEffect = colourFilter(matrix)
            }
            let grey: AndroidGraphics.RenderEffect = effects.createRuntimeShaderEffect(greyShader, "content")
            colourEffect = chain(grey, after: colourEffect)
            if filters.hueRotationDegrees != 0 {
                colourEffect = chain(colourFilter(Self.hueRotationMatrix(filters.hueRotationDegrees)), after: colourEffect)
            }
        } else if let matrix = Self.colourMatrix(
            saturation: filters.saturation,
            brightness: filters.brightness,
            contrast: filters.contrast,
            grayscale: 0,
            hueRotationDegrees: filters.hueRotationDegrees
        ) {
            colourEffect = colourFilter(matrix)
        }

        // colorInvert() after every other colour adjustment, as on AppKit: 255 minus each of red,
        // green and blue on unpremultiplied colour; alpha is kept.
        // colorInvert() 在其他所有色彩調整之後(同 AppKit):在未預乘的顏色上，紅綠藍各自變為 255 減原值;alpha 不變。
        if filters.invert {
            let inversion = colourFilter([
                -1, 0, 0, 0, 255,
                0, -1, 0, 0, 255,
                0, 0, -1, 0, 255,
                0, 0, 0, 1, 0,
            ])
            colourEffect = chain(inversion, after: colourEffect)
        }

        // Blur before colour, so the blur reads the original pixels rather than recoloured ones --
        // the order SwiftUI's .blur(radius:).saturation(0) produces by nesting.
        // createChainEffect(outer, inner) runs inner first, so the blur is the inner one.
        // 模糊排在色彩之前，使模糊讀到的是原始像素而非已重新上色的像素——那正是 SwiftUI 的 .blur(radius:).saturation(0)
        // 透過巢狀所產生的順序。createChainEffect(outer, inner) 會先執行 inner,因此模糊是 inner 的那一個。
        var content = colourEffect
        if filters.blurRadius > 0 {
            // swiftlint:disable:next force_try
            let clamp = try! JavaClass<AndroidGraphics.Shader.TileMode>().CLAMP
            let blur: AndroidGraphics.RenderEffect =
                effects.createBlurEffect(filters.blurRadius, filters.blurRadius, clamp)
            content = colourEffect.map { chain($0, after: blur) } ?? blur
        }
        return withShadow(view, content, filters, effects: effects)
    }

    // The content with a drop shadow beneath it: the content tinted to the shadow colour through
    // its alpha, blurred, offset, and the content blended over it. The shadow is cast by the
    // content as the other effects leave it. An alpha of 0 returns the content unchanged.
    // 下方帶有投影的內容：把內容依其透明度染成陰影色、模糊、位移，再把內容疊在上面。陰影由套用其他效果之後的內容投出。
    // alpha 為 0 時原樣回傳內容。
    private func withShadow(
        _ view: SwiftViewGroup,
        _ content: AndroidGraphics.RenderEffect?,
        _ filters: Filters,
        effects: JavaClass<AndroidGraphics.RenderEffect>
    ) -> AndroidGraphics.RenderEffect? {
        hasShadow = filters.shadowAlpha > 0
        guard hasShadow else { return content }
        allowShadowOutsideBounds(view)
        let tintMatrix: [Float] = [
            0, 0, 0, 0, filters.shadowRed * 255,
            0, 0, 0, 0, filters.shadowGreen * 255,
            0, 0, 0, 0, filters.shadowBlue * 255,
            0, 0, 0, filters.shadowAlpha, 0,
        ]
        let tint = AndroidGraphics.ColorMatrixColorFilter(tintMatrix)
        var shadow: AndroidGraphics.RenderEffect
        if let content {
            shadow = effects.createColorFilterEffect(tint, content)
        } else {
            shadow = effects.createColorFilterEffect(tint)
        }
        if filters.shadowRadius > 0 {
            // swiftlint:disable:next force_try
            let decal = try! JavaClass<AndroidGraphics.Shader.TileMode>().DECAL
            shadow = effects.createBlurEffect(filters.shadowRadius, filters.shadowRadius, shadow, decal)
        }
        shadow = effects.createOffsetEffect(filters.shadowX, filters.shadowY, shadow)
        let top: AndroidGraphics.RenderEffect
        if let content {
            top = content
        } else {
            top = effects.createOffsetEffect(0, 0)
        }
        // swiftlint:disable:next force_try
        let sourceOver = try! JavaClass<AndroidGraphics.BlendMode>().SRC_OVER
        return effects.createBlendModeEffect(shadow, top, sourceOver)
    }

    // A parent clips its children to their bounds by default, which would cut the shadow off where
    // it leaves this view, so the parent is told not to.
    // 父容器預設會把子 view 裁到其範圍內，陰影離開此 view 的部分會被切掉，因此告訴父容器不要裁切。
    private func allowShadowOutsideBounds(_ view: SwiftViewGroup) {
        view.getParent()?.as(AndroidKit.ViewGroup.self)?.setClipChildren(false)
    }

    // MARK: Blend modes

    // blendMode(_:) as a hardware layer whose paint carries the blend mode: the container, effects
    // and all, is drawn into its own layer, and the layer is composited onto what the parent has
    // drawn behind it with the paint's mode -- View.setLayerPaint's documented use of the paint's
    // blend mode. Normal removes the layer. plusDarker has no android.graphics.BlendMode: it is a
    // RuntimeXfermode with PLUS_DARKER_BLENDER's formula, exact over any backdrop. That needs
    // API 36, the minSdk since 2026-12-01 (the user's decision).
    // blendMode(_:) 以一個 hardware layer 實作，其 paint 帶有混合模式：容器(連同效果)畫進它自己的 layer,該 layer 再以
    // paint 的模式合成到父容器在其後方已畫好的內容上——即 View.setLayerPaint 文件所述的用途。normal 會移除該 layer。
    // plusDarker 沒有對應的 android.graphics.BlendMode:它是使用 PLUS_DARKER_BLENDER 公式的 RuntimeXfermode,對任何背景
    // 都精確。這需要 API 36,即自 2026-12-01 起的 minSdk(使用者的決定)。
    private func applyBlendMode(_ view: SwiftViewGroup, ordinal: Int32) {
        if ordinal == blendModeOrdinal {
            return
        }
        blendModeOrdinal = ordinal
        // swiftlint:disable:next force_try
        let viewClass = try! JavaClass<AndroidKit.View>()
        let index = Int(ordinal)
        guard index > 0, index < Self.blendModeCount else {
            runtimeBlend = nil
            setDrawHook(view, false)
            view.setLayerType(viewClass.LAYER_TYPE_NONE, nil)
            return
        }
        let paint = AndroidGraphics.Paint()
        runtimeBlend = nil
        if let mode = Self.blendMode(at: index) {
            paint.setBlendMode(mode)
            setDrawHook(view, false)
            isolateWindowContentIfErasing(view)
        } else {
            let blend = AndroidGraphics.Paint()
            _ = blend.setXfermode(RuntimeXfermode(Self.plusDarkerBlender))
            runtimeBlend = blend
            // A FrameLayout without a background is willNotDraw: View.draw is skipped and only
            // dispatchDraw runs, so the saveLayer in draw() never happened and the square was drawn
            // unblended (P132 PLUSDARKER read (230, 51, 128) where (22, 0, 84) belongs, 2026-12-01).
            // 沒有背景的 FrameLayout 是 willNotDraw:View.draw 被略過、只執行 dispatchDraw,因此 draw() 中的 saveLayer
            // 從未發生，方塊未經混合(P132 PLUSDARKER 在應為 (22, 0, 84) 處讀到 (230, 51, 128),2026-12-01)。
            view.setWillNotDraw(false)
            setDrawHook(view, true)
        }
        view.setLayerType(runtimeBlend == nil ? viewClass.LAYER_TYPE_HARDWARE : viewClass.LAYER_TYPE_NONE, paint)
        view.invalidate()
    }

    // plusDarker's paint is applied by the draw hook. A RuntimeXfermode as the layer paint of
    // setLayerType was ignored on API 36 (P132: the overlap kept the square's colour, 2026-12-01);
    // a saveLayer with that paint, inside the parent's canvas, blends. The hook is on only then.
    // plusDarker 的 paint 由 draw hook 套用。RuntimeXfermode 當成 setLayerType 的 layer paint 在 API 36 上被忽略
    // (P132:重疊處保留方塊的顏色,2026-12-01);在父容器 canvas 內以該 paint 做 saveLayer 才會混合。只有此時才開啟該 hook。
    private func setDrawHook(_ view: SwiftViewGroup, _ on: Bool) {
        let wanted = on ? Self.baseHooks.union(.draw) : Self.baseHooks
        guard wanted != hooks else { return }
        hooks = wanted
        view.setHooks(wanted.rawValue)
    }

    // destinationOut erases what is behind the view. With no group around it, the destination is
    // the whole window, and the window is see-through there: the user's decision (2026-12-01), as
    // AppKit's window reads alpha 0 in the hole. Drawn inline, the erase went through to an opaque
    // window surface and the hole was black (P132, 2026-12-01). So, once a destinationOut container
    // is attached, the window is made translucent and its own background transparent, and the
    // content view is drawn in a hardware layer whose base is a copy of the window background.
    // Every blend still has that background as its destination (P132 DIFFERENCE / DESTINATIONOVER
    // OVER WINDOW), and the hole erases the copy to nothing, so what is behind the window shows
    // through (P132 DESTINATIONOUT: the home screen). A group below (opacity < 1, an effect) has a
    // layer of its own, so a hole there shows what is under the group (P132 DSTOUT).
    // destinationOut 擦除 view 後方的內容。外面沒有群組時目的地是整個視窗，而視窗在該處透明：使用者的決定(2026-12-01),
    // 與 AppKit 相同(洞中 alpha 為 0)。直接繪製時擦除穿透到不透明的視窗 surface,洞成為黑色。因此一旦有 destinationOut
    // 容器附加上來，視窗改為 translucent、其自身背景透明，內容 view 畫在 hardware layer 中，以視窗背景的複本為底。各種混合
    // 仍以該背景為目的地(P132 的兩個 OVER WINDOW 檢查),洞把複本擦成空無，視窗後方便透出來(P132 DESTINATIONOUT:桌面)。
    // 其下的群組有自己的 layer,那裡的洞露出群組底下的內容(P132 DSTOUT)。
    private func isolateWindowContentIfErasing(_ view: SwiftViewGroup) {
        guard Int(blendModeOrdinal) == Self.destinationOutOrdinal, view.isAttachedToWindow() else { return }
        // swiftlint:disable:next force_try
        let viewClass = try! JavaClass<AndroidKit.View>()
        guard let rootView = view.getRootView() else { return }
        // swiftlint:disable:next force_try
        guard let content = rootView.findViewById(try! JavaClass<AndroidKit.R.id>().content) else { return }
        if content.getLayerType() == viewClass.LAYER_TYPE_HARDWARE {
            return
        }
        if content.getBackground() == nil {
            content.setBackground(rootView.getBackground()?.getConstantState()?.newDrawable()?.mutate())
        }
        content.setLayerType(viewClass.LAYER_TYPE_HARDWARE, nil)
        guard let activity = view.getContext()?.as(AndroidKit.Activity.self),
              let window = activity.getWindow()
        else { return }
        if rootView.equals(window.getDecorView()) {
            // swiftlint:disable:next force_try
            window.setFormat(try! JavaClass<AndroidGraphics.PixelFormat>().TRANSLUCENT)
            // swiftlint:disable:next force_try
            let transparent = try! JavaClass<AndroidGraphics.Color>().TRANSPARENT
            window.setBackgroundDrawable(AndroidGraphics.ColorDrawable(transparent))
            _ = activity.setTranslucent(true)
        }
    }

    /// SwiftCrossUI's BlendMode cases in declaration order (the ordinal Swift passes) as Android's
    /// BlendMode; nil for normal, which needs no layer, and for plusDarker, which Android has no
    /// BlendMode for (see applyBlendMode). The table of VisualEffectContainer.kt's BLEND_MODES.
    /// SwiftCrossUI BlendMode 依宣告順序(即傳入的序號)對應的 Android BlendMode;normal 不需要 layer、plusDarker 在 Android
    /// 沒有對應的 BlendMode(見 applyBlendMode),兩者為 nil。即 VisualEffectContainer.kt 的 BLEND_MODES 表。
    private static func blendMode(at index: Int) -> AndroidGraphics.BlendMode? {
        // swiftlint:disable:next force_try
        let modes = try! JavaClass<AndroidGraphics.BlendMode>()
        switch index {
            case 1: return modes.MULTIPLY
            case 2: return modes.SCREEN
            case 3: return modes.OVERLAY
            case 4: return modes.DARKEN
            case 5: return modes.LIGHTEN
            case 6: return modes.COLOR_DODGE
            case 7: return modes.COLOR_BURN
            case 8: return modes.SOFT_LIGHT
            case 9: return modes.HARD_LIGHT
            case 10: return modes.DIFFERENCE
            case 11: return modes.EXCLUSION
            case 12: return modes.HUE
            case 13: return modes.SATURATION
            case 14: return modes.COLOR
            case 15: return modes.LUMINOSITY
            case 16: return modes.SRC_ATOP
            case 17: return modes.DST_OVER
            case 18: return modes.DST_OUT
            case 20: return modes.PLUS
            default: return nil
        }
    }

    private static let blendModeCount = 21
    private static let destinationOutOrdinal = 18

    // MARK: Colour matrices, as ColorMatrix computes them

    /// `ColorMatrix()`: the identity. `ColorMatrix()`:單位矩陣。
    private static let identity: [Float] = [
        1, 0, 0, 0, 0,
        0, 1, 0, 0, 0,
        0, 0, 1, 0, 0,
        0, 0, 0, 1, 0,
    ]

    /// `ColorMatrix.setSaturation`, as android.graphics.ColorMatrix writes it.
    /// `ColorMatrix.setSaturation`,與 android.graphics.ColorMatrix 的寫法相同。
    private static func saturationMatrix(_ sat: Float) -> [Float] {
        var m = identity
        let invSat: Float = 1 - sat
        let r: Float = 0.213 * invSat
        let g: Float = 0.715 * invSat
        let b: Float = 0.072 * invSat
        m[0] = r + sat
        m[1] = g
        m[2] = b
        m[5] = r
        m[6] = g + sat
        m[7] = b
        m[10] = r
        m[11] = g
        m[12] = b + sat
        return m
    }

    /// `this.postConcat(post)`, which is `setConcat(post, this)`: `post` applied after `this`, in
    /// the same order of operations as android.graphics.ColorMatrix.setConcat.
    /// `this.postConcat(post)`,即 `setConcat(post, this)`:在 `this` 之後套用 `post`,運算順序與
    /// android.graphics.ColorMatrix.setConcat 相同。
    private static func postConcat(_ this: [Float], _ post: [Float]) -> [Float] {
        let a = post
        let b = this
        var result = [Float](repeating: 0, count: 20)
        var index = 0
        for j in stride(from: 0, to: 20, by: 5) {
            for i in 0..<4 {
                let first: Float = a[j + 0] * b[i + 0] + a[j + 1] * b[i + 5]
                result[index] = first + a[j + 2] * b[i + 10] + a[j + 3] * b[i + 15]
                index += 1
            }
            let first: Float = a[j + 0] * b[4] + a[j + 1] * b[9]
            result[index] = first + a[j + 2] * b[14] + a[j + 3] * b[19] + a[j + 4]
            index += 1
        }
        return result
    }

    // nil when every input is its identity, so the common case attaches no colour filter at all
    // rather than an identity one.
    // 當每一個輸入都是單位值時回傳 nil,使常見情況完全不附加色彩 filter,而非附加一個單位 filter。
    private static func colourMatrix(
        saturation: Float,
        brightness: Float,
        contrast: Float,
        grayscale: Float,
        hueRotationDegrees: Float
    ) -> [Float]? {
        if saturation == 1, brightness == 0, contrast == 1, grayscale == 0, hueRotationDegrees == 0 {
            return nil
        }

        var result = identity

        if saturation != 1 {
            result = postConcat(result, saturationMatrix(saturation))
        }

        // Grayscale is a partial desaturation and is kept separate from saturation on purpose.
        // SwiftUI's .grayscale(_:) takes an amount, so it has to be able to land halfway, and
        // folding it into setSaturation would make a view asking for both get one value instead of
        // two effects. 1 - amount is the saturation that leaves `amount` of the way to grey.
        // 灰階是「部分去飽和」,刻意與 saturation 分開。SwiftUI 的 .grayscale(_:) 接受一個程度值，因此必須能停在中途；
        // 若把它折進 setSaturation,同時要求兩者的 view 會只得到一個數值，而非兩個效果。1 - amount 即是「朝灰色走了
        // amount 的比例」所對應的飽和度。
        if grayscale != 0 {
            result = postConcat(result, saturationMatrix(1 - grayscale))
        }

        // Contrast about mid-grey, which is what SwiftUI and CSS both mean by it: scale each
        // channel by `contrast` and shift so 0.5 stays put.
        // 對比以中灰為中心，那正是 SwiftUI 與 CSS 對它的共同定義：把每個通道乘以 contrast,並平移使 0.5 保持不動。
        if contrast != 1 {
            let shift: Float = (0.5 - 0.5 * contrast) * 255
            result = postConcat(result, [
                contrast, 0, 0, 0, shift,
                0, contrast, 0, 0, shift,
                0, 0, contrast, 0, shift,
                0, 0, 0, 1, 0,
            ])
        }

        // Additive, because SwiftUI's .brightness(_:) adds to each channel. CSS filter:
        // brightness() is multiplicative and centred on 1, which is why GtkBackend converts and
        // this does not.
        // 加法式，因為 SwiftUI 的 .brightness(_:) 是加到每個通道上。CSS 的 filter: brightness() 是以 1 為中心的乘法，
        // 那正是 GtkBackend 需要換算、而此處不需要的原因。
        if brightness != 0 {
            let offset: Float = brightness * 255
            result = postConcat(result, [
                1, 0, 0, 0, offset,
                0, 1, 0, 0, offset,
                0, 0, 1, 0, offset,
                0, 0, 0, 1, 0,
            ])
        }

        if hueRotationDegrees != 0 {
            result = postConcat(result, hueRotationMatrix(hueRotationDegrees))
        }

        return result
    }

    // The standard luminance-preserving hue rotation. ColorMatrix has no built-in for it --
    // setRotate rotates one channel about an axis, which is a different operation and is the easy
    // thing to reach for by mistake. cos and sin in Double, then Float, as Kotlin's Math did.
    // 標準的、保留亮度的色相旋轉。ColorMatrix 沒有對應的內建方法——setRotate 旋轉的是單一通道繞某軸，那是不同的運算，
    // 也正是容易誤用的那一個。cos 與 sin 以 Double 計算再轉 Float,與 Kotlin 的 Math 相同。
    private static func hueRotationMatrix(_ degrees: Float) -> [Float] {
        let radians = Double(degrees) * (Double.pi / 180)
        let cosine = Float(cos(radians))
        let sine = Float(sin(radians))
        let lumR: Float = 0.213
        let lumG: Float = 0.715
        let lumB: Float = 0.072
        let row0: [Float] = [
            lumR + cosine * (1 - lumR) - sine * lumR,
            lumG - cosine * lumG - sine * lumG,
            lumB - cosine * lumB + sine * (1 - lumB),
            0,
            0,
        ]
        let row1: [Float] = [
            lumR - cosine * lumR + sine * 0.143,
            lumG + cosine * (1 - lumG) + sine * 0.140,
            lumB - cosine * lumB - sine * 0.283,
            0,
            0,
        ]
        let row2: [Float] = [
            lumR - cosine * lumR - sine * (1 - lumR),
            lumG - cosine * lumG + sine * lumG,
            lumB + cosine * (1 - lumB) + sine * lumB,
            0,
            0,
        ]
        return row0 + row1 + row2 + [0, 0, 0, 1, 0]
    }

    // MARK: Shaders

    // plusDarker on premultiplied colour, the mirror of PLUS (plusLighter): alpha
    // Ra = min(1, Sa + Da), and the "darkness" Sa - S and Da - D adds up, so
    // R = max(0, Ra - (Sa - S) - (Da - D)). Where D is opaque this is max(0, S + D - Sa), Core
    // Graphics' max(0, 1 - ((1 - D) + (1 - S))) for S over white, as before; a transparent S leaves
    // D as it is. GtkBackend draws the same formula (scui_plus_node), for any backdrop alpha.
    // 預乘色彩上的 plusDarker,為 PLUS(plusLighter)的鏡像:alpha Ra = min(1, Sa + Da),「暗度」Sa - S 與 Da - D 相加，
    // 因此 R = max(0, Ra - (Sa - S) - (Da - D))。D 不透明時即 max(0, S + D - Sa),也就是 S 疊在白色上時 Core Graphics 的
    // max(0, 1 - ((1 - D) + (1 - S))),與先前相同；透明的 S 讓 D 維持原樣。GtkBackend 畫的是同一個公式(scui_plus_node)。
    private static let plusDarkerBlender = """
        half4 main(half4 src, half4 dst) {
            half alpha = min(src.a + dst.a, 1.0);
            half3 darkness = (half3(src.a) - src.rgb) + (half3(dst.a) - dst.rgb);
            return half4(max(half3(0.0), half3(alpha) - darkness), alpha);
        }
        """

    // CIColorMonochrome as Core Image runs it in a linear working space: decode sRGB, take
    // luminance with its weights, overlay it against the tint c (0.5 grey, linear 0.21404) --
    // 2Lc below 0.5, 1 - 2(1 - L)(1 - c) above -- blend by `amount` in linear light, encode.
    // Colours arrive premultiplied, so the curve runs on the unpremultiplied values.
    // 依 Core Image 在線性工作空間中的方式實作 CIColorMonochrome:解碼 sRGB,以其權重取亮度，對上色值 c(0.5 灰，線性
    // 0.21404)做 overlay——0.5 以下為 2Lc,以上為 1 - 2(1 - L)(1 - c)——在線性光中依 `amount` 混合，再編碼。顏色是預乘過的，
    // 所以曲線作用於還原後的數值。
    private static let greyShader = """
        uniform shader content;
        uniform float amount;

        float decode(float v) {
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4);
        }

        float encode(float v) {
            return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1.0 / 2.4) - 0.055;
        }

        uniform float2 size;
        half4 main(float2 position) {
            // API 33/34 may evaluate beyond the input instead of returning transparent.
            // API 33/34 可能在輸入範圍之外繼續求值，必須明確輸出透明。
            if (position.x < 0.0 || position.y < 0.0 || position.x >= size.x || position.y >= size.y) {
                return half4(0.0);
            }
            half4 colour = content.eval(position);
            if (colour.a == 0.0) {
                return colour;
            }
            float3 rgb = float3(colour.rgb) / float(colour.a);
            float3 lin = float3(decode(rgb.r), decode(rgb.g), decode(rgb.b));
            float luminance = dot(lin, float3(0.2125, 0.7154, 0.0721));
            const float tint = 0.21404;
            float grey = luminance < 0.5
                ? 2.0 * luminance * tint
                : 1.0 - 2.0 * (1.0 - luminance) * (1.0 - tint);
            float3 mixed = mix(lin, float3(grey), amount);
            float3 result = float3(encode(mixed.r), encode(mixed.g), encode(mixed.b));
            return half4(half3(result * float(colour.a)), colour.a);
        }
        """
}

/// `android.graphics.RuntimeXfermode` (API 36), which AndroidKit does not bind.
/// `android.graphics.RuntimeXfermode`(API 36),AndroidKit 沒有綁定它。
@JavaClass("android.graphics.RuntimeXfermode", extends: AndroidGraphics.Xfermode.self)
class RuntimeXfermode: AndroidGraphics.Xfermode {
    @JavaMethod
    @_nonoverride convenience init(_ sksl: String, environment: JNIEnvironment? = nil)
}

extension AndroidBackend: BackendFeatures.VisualEffects {
    public func createVisualEffectContainer(wrapping child: Widget) -> Widget {
        let container = SwiftViewGroup(Self.activity, hooks: VisualEffectHooks(), environment: Self.env)
        container.addView(child)
        return container.as(AndroidKit.View.self)!
    }

    public func setVisualEffect(_ effect: VisualEffect, ofWidget widget: Widget) {
        guard let container = widget.as(SwiftViewGroup.self),
              let hooks = container.hooksObject(as: VisualEffectHooks.self)
        else { return }

        // The blur radius is scaled by display density; the rest are ratios and
        // are not.
        //
        // `blurRadius` is in points, and `RenderEffect.createBlurEffect` takes
        // pixels -- the same conversion `setSize` and `setCornerRadius` already
        // do in this backend. Saturation, brightness, contrast, grayscale and
        // hue have no length in them, so scaling any of those would be a
        // density-dependent colour, which is the kind of bug that only shows up
        // on one device.
        //
        // 只有模糊半徑需要乘上顯示密度，其餘皆為比值，不需要。
        //
        // `blurRadius` 的單位是點，而 `RenderEffect.createBlurEffect` 接受的是像素——這與本 backend
        // 中 `setSize` 與 `setCornerRadius` 已在做的是同一種換算。飽和度、亮度、對比、灰階與色相
        // 都不含長度量綱，因此對其中任何一個做縮放，都會造成「隨密度而變的顏色」——那正是只會在某一種
        // 裝置上才顯現的那類缺陷。
        let density = AndroidBackend.density { widget.getResources().getDisplayMetrics().density }

        hooks.setVisualEffect(
            container,
            opacity: Float(effect.opacity),
            // blendMode(_:) as its ordinal in BlendMode's declaration order, which
            // VisualEffectHooks.blendMode(at:) follows. / blendMode(_:) 以它在 BlendMode 宣告順序中的序號傳入，
            // VisualEffectHooks.blendMode(at:) 依同一順序。
            blendMode: Int32(SwiftCrossUI.BlendMode.allCases.firstIndex(of: effect.blendMode) ?? 0),
            filters: VisualEffectHooks.Filters(
                blurRadius: Float(effect.blurRadius) * density,
                saturation: Float(effect.saturation),
                brightness: Float(effect.brightness),
                contrast: Float(effect.contrast),
                grayscale: Float(effect.grayscale),
                hueRotationDegrees: Float(effect.hueRotation.degrees),
                invert: effect.colorInvert,
                // shadow(color:radius:x:y:), in pixels like the blur radius; alpha 0 is none.
                // shadow(color:radius:x:y:),與模糊半徑一樣以像素表示;alpha 為 0 表示沒有陰影。
                shadowRed: effect.shadow?.color.red ?? 0,
                shadowGreen: effect.shadow?.color.green ?? 0,
                shadowBlue: effect.shadow?.color.blue ?? 0,
                shadowAlpha: effect.shadow?.color.opacity ?? 0,
                shadowX: Float(effect.shadow?.x ?? 0) * density,
                shadowY: Float(effect.shadow?.y ?? 0) * density,
                shadowRadius: Float(effect.shadow?.radius ?? 0) * density
            )
        )
    }
}
