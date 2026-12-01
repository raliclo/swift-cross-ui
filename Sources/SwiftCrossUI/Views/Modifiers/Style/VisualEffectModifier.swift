extension View {
    /// Sets the transparency of this view.
    ///
    /// - Parameter opacity: 0 is invisible, 1 leaves the view unchanged.
    /// 設定此 view 的透明度。0 為完全不可見，1 為維持原樣。
    public func opacity(_ opacity: Double) -> some View {
        visualEffect(VisualEffect(opacity: opacity))
    }

    /// Applies a Gaussian blur to this view.
    ///
    /// - Parameter radius: The blur radius, in points. 0 leaves it sharp.
    /// 對此 view 套用高斯模糊。radius 的單位為點，0 表示不模糊。
    public func blur(radius: Double) -> some View {
        visualEffect(VisualEffect(blurRadius: radius))
    }

    /// Adjusts the colour intensity of this view.
    ///
    /// - Parameter amount: 0 is fully desaturated, 1 leaves it unchanged.
    /// 調整此 view 的色彩濃度。0 為完全去飽和，1 為維持原樣。
    public func saturation(_ amount: Double) -> some View {
        visualEffect(VisualEffect(saturation: amount))
    }

    /// Brightens this view by adding to each colour channel.
    ///
    /// - Parameter amount: 0 leaves the view unchanged.
    /// 藉由對每個色彩通道做加法來提亮此 view。0 為維持原樣。
    public func brightness(_ amount: Double) -> some View {
        visualEffect(VisualEffect(brightness: amount))
    }

    /// Adjusts the contrast of this view.
    ///
    /// - Parameter amount: 1 leaves the view unchanged, 0 flattens it to grey.
    /// 調整此 view 的對比。1 為維持原樣，0 會把它壓平為灰色。
    public func contrast(_ amount: Double) -> some View {
        visualEffect(VisualEffect(contrast: amount))
    }

    /// Pushes this view towards grey.
    ///
    /// - Parameter amount: 0 leaves it unchanged, 1 is fully grey.
    /// 把此 view 推向灰階。0 為維持原樣，1 為完全灰階。
    public func grayscale(_ amount: Double) -> some View {
        visualEffect(VisualEffect(grayscale: amount))
    }

    /// Rotates the hues of this view around the colour wheel.
    /// 讓此 view 的色相繞色輪旋轉。
    public func hueRotation(_ angle: Angle) -> some View {
        visualEffect(VisualEffect(hueRotation: angle))
    }

    /// Inverts the colours of this view, as SwiftUI's `colorInvert()`: each of red,
    /// green and blue becomes one minus itself; alpha is kept.
    /// 反轉此 view 的顏色，即 SwiftUI 的 `colorInvert()`:紅、綠、藍各自變為 1 減去原值；alpha 不變。
    public func colorInvert() -> some View {
        visualEffect(VisualEffect(colorInvert: true))
    }

    /// Sets how this view composites with what is drawn behind it, as SwiftUI's
    /// `blendMode(_:)`: `.multiply` darkens the backdrop by the view's colour,
    /// `.screen` lightens it, `.difference` subtracts, and so on (see ``BlendMode``).
    /// The view's layout is unchanged; only how its pixels meet the backdrop is.
    ///
    /// - Important: `.destinationOut` with no group around it erases the window itself, so
    ///   what is behind the window shows through. That makes the whole window one
    ///   offscreen group on WinUI, whose memory and GPU cost grow with the window's area:
    ///   19 MB more at 420 x 760 points and 35 MB at 1521 x 778, GPU use 1.2 to 1.6 % and
    ///   1.3 to 3.3 %, with one square moving (P132's bench, 2026-12-02). With no GPU it
    ///   is CPU instead: 4 to 20 % of a core on CI. If performance matters, do not
    ///   use it that way: put the content in a small group, with `.opacity(0.999)` around
    ///   it, and the hole shows what is under the group.
    ///
    /// 設定此 view 如何與後方已畫好的內容合成，即 SwiftUI 的 `blendMode(_:)`:`.multiply` 以 view 的顏色壓暗
    /// 背景、`.screen` 提亮、`.difference` 相減，其餘見 ``BlendMode``。view 的版面不變，改變的只是其像素與
    /// 背景相遇的方式。
    ///
    /// - Important: 沒有群組的 `.destinationOut` 擦除的是視窗本身，因此露出視窗後方。在 WinUI 上，這會讓整個視窗成為一個
    ///   離屏群組，其記憶體與 GPU 成本隨視窗面積增加:420 x 760 點多 19 MB、1521 x 778 點多 35 MB,GPU 使用率分別由 1.2 升到
    ///   1.6 %、由 1.3 升到 3.3 %,只有一個方塊移動(P132 的 bench,2026-12-02)。沒有 GPU 時改由 CPU 負擔:CI 上由一個核心的
    ///   4 % 升到 20 %。在意效能時不要這樣用：把內容放進小群組，外面加上 `.opacity(0.999)`,洞露出的就是群組底下的東西。
    public func blendMode(_ blendMode: BlendMode) -> some View {
        visualEffect(VisualEffect(blendMode: blendMode))
    }

    /// Applies several compositing effects in one container.
    ///
    /// Public because the nine modifiers above each wrap separately, so
    /// `.saturation(0).brightness(0.2)` builds two containers. That is correct
    /// and matches SwiftUI, but when several effects are known together this
    /// says so in one.
    ///
    /// 以單一容器套用多種合成效果。
    ///
    /// 之所以公開：上方九個 modifier 各自會包一層，因此 `.saturation(0).brightness(0.2)` 會建立兩個
    /// 容器。那是正確的、也與 SwiftUI 一致，但當多種效果本來就是一起決定的，此處可用一個容器表達。
    /// Casts a drop shadow of this view's content, as SwiftUI's
    /// `shadow(color:radius:x:y:)`. The shadow follows the content's shape, is drawn
    /// beneath it, and leaves the layout alone.
    ///
    /// - Parameters:
    ///   - color: The shadow's colour; SwiftUI's default, black at 33%.
    ///   - radius: How far the shadow is blurred, in points.
    ///   - x: The shadow's offset to the right, in points.
    ///   - y: The shadow's offset downwards, in points.
    ///
    /// 為此 view 的內容投出陰影，即 SwiftUI 的 `shadow(color:radius:x:y:)`。陰影跟著內容的形狀，畫在內容下方，
    /// 且不影響版面。
    public func shadow(
        color: Color = Color.black.opacity(0.33),
        radius: Double,
        x: Double = 0,
        y: Double = 0
    ) -> some View {
        VisualEffectModifier(
            content: self,
            effect: VisualEffect(
                shadow: VisualEffect.Shadow(
                    color: Color.Resolved(red: 0, green: 0, blue: 0, opacity: 0.33),
                    radius: radius,
                    x: x,
                    y: y
                )
            ),
            shadowColor: color
        )
    }

    public func visualEffect(_ effect: VisualEffect) -> some View {
        VisualEffectModifier(content: self, effect: effect)
    }
}

struct VisualEffectModifier<Content: View>: View, TypeSafeView {
    var content: Content
    var effect: VisualEffect
    /// The colour of `effect.shadow`, resolved against the environment at commit:
    /// a backend receives the shadow with its colour already resolved.
    /// `effect.shadow` 的顏色，在 commit 時依環境解析:backend 收到的陰影顏色已經解析好。
    var shadowColor: Color? = nil

    var body: TupleView1<Content> { content }

    /// TupleView1's children with this modifier's tween (the direct path, see
    /// EffectAnimation.swift). / TupleView1 的 children,加上本 modifier 的補間(直接路徑，見 EffectAnimation.swift)。
    typealias Children = EffectModifierChildren<Content, VisualEffect>

    func children<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> Children {
        Children(content, backend: backend, snapshots: snapshots, environment: environment)
    }

    // Degrades to the unmodified view rather than aborting the process.
    //
    // `@CastBackend` expands to `fatalError("'X' does not implement ...")`, which
    // is right where there is nothing to fall back to -- GtkBackend's WebView
    // and AngularGradient both rely on it. A compositing effect is not that
    // case. It changes what pixels look like and never what they mean, so a
    // backend without one can show the view plainly and the app keeps working.
    //
    // All five shipped backends implement this, so the degraded path is for
    // backends outside that set. Aborting there would do more damage than the
    // missing feature -- one `.blur` anywhere in an app would take the whole
    // app down, and the app could not fall back to anything because it never got to run.
    //
    // This is what the rest of the tree already does. `dismissWindow`,
    // `openURL` and the file dialogs all warn once and carry on;
    // `datePickerStyle(_:)` downgrades an unsupported style to `.automatic`.
    //
    // 降級為未經修飾的 view，而非中止行程。
    //
    // `@CastBackend` 會展開為 `fatalError("'X' does not implement ...")`，而在沒有任何退路可言之處，
    // 那是對的——GtkBackend 的 WebView 與 AngularGradient 都倚賴它。合成效果不屬於那種情況。它改變
    // 的是像素的外觀，從不改變其意義，因此沒有該功能的 backend 可以平實地顯示該 view，而 app 仍能繼續運作。
    //
    // 五個已發布的 backend 都實作了本項，因此降級路徑是給該集合以外的 backend 用的。在那裡中止所造成的
    // 損害會大於缺失功能本身——app 中任何一處的一個 `.blur` 就會拖垮整個 app,而 app 也無從退回任何
    // 替代方案，因為它根本沒有機會執行。
    //
    // 這也正是這棵樹其餘部分已經在做的事。`dismissWindow`、`openURL` 與各個檔案對話框都是警告一次
    // 後繼續；`datePickerStyle(_:)` 則把不支援的樣式降級為 `.automatic`。
    func asWidget<Backend: BaseAppBackend>(
        _ children: Children,
        backend: Backend
    ) -> Backend.Widget {
        let inner = body.asWidget(children, backend: backend)

        func wrap<B: BaseAppBackend & BackendFeatures.VisualEffects>(backend: B) -> B.Widget {
            backend.createVisualEffectContainer(wrapping: inner as! B.Widget)
        }
        guard let capable = backend as? any BaseAppBackend & BackendFeatures.VisualEffects
        else {
            logger.warnOnce(
                "\(type(of: backend)) doesn't support visual effects; showing the view unmodified"
            )
            return inner
        }
        return wrap(backend: capable) as! Backend.Widget
    }

    func layoutableChildren<Backend: BaseAppBackend>(
        backend: Backend,
        children: Children
    ) -> [LayoutSystem.LayoutableChild] {
        body.layoutableChildren(backend: backend, children: children)
    }

    // Unchanged from the child. A compositing effect changes what the pixels
    // look like, never how much room the view takes, which is why blurring
    // something does not reflow the page around it.
    // 與子元件相同。合成效果改變的是像素的外觀，絕不改變 view 佔用的空間——這正是「把某個東西
    // 模糊化不會讓周圍版面重排」的原因。
    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: Children,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        body.computeLayout(
            widget,
            children: children,
            proposedSize: proposedSize,
            environment: environment,
            backend: backend
        )
    }

    // No warning here. `asWidget` has already reported it, and this runs on
    // every update -- warnOnce dedupes by source location, so a second call site
    // would add a second line saying the same thing rather than a repeat of the
    // first. In the degraded case `widget` is the child's own widget, since that
    // is what `asWidget` returned, and setting it to the size the child just
    // committed is the same value it already has.
    // 此處不發出警告。`asWidget` 已經回報過了，而本方法在每次更新時都會執行——warnOnce 是依原始碼
    // 位置去重的，因此第二個呼叫點只會多出一行說著同樣的事，而非重複第一行。在降級的情況下，
    // `widget` 就是子元件自己的 widget（因為那正是 `asWidget` 所回傳的），而把它設為子元件剛剛
    // commit 的尺寸，就是它已經具有的那個值。
    func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: Children,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        let size = children.child0.commit().size
        backend.setSize(of: widget, to: size.vector)

        // Drawn through the modifier's tween, as GeometricEffectModifier does
        // (EffectAnimation.swift). / 經由本 modifier 的補間畫出，與 GeometricEffectModifier 相同。
        guard let setter = VisualEffectWidgets.setter(for: widget, backend: backend) else {
            return
        }
        let tween = children.tween ?? EffectTween<VisualEffect>()
        children.tween = tween
        tween.draw = setter
        tween.diagnosticsLabel = environment.effectDiagnosticsLabel
        var resolved = effect
        if let shadowColor, resolved.shadow != nil {
            resolved.shadow?.color = shadowColor.resolve(in: environment)
        }
        tween.commit(resolved, transaction: EffectTransaction.current(in: environment))
    }
}
