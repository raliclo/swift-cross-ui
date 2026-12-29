extension View {
    /// Puts this view on a piece of Liquid Glass, as SwiftUI's `glassEffect(_:in:)`.
    ///
    /// The glass is behind the view, in the view's frame, and shows what the window has drawn
    /// behind it. The layout is unchanged. UIKit's and AppKit's own glass on Apple platforms;
    /// GTK, WinUI and Android draw blur, colour and a bright edge, without Apple's refraction.
    ///
    /// - Parameters:
    ///   - glass: The kind of glass, its tint, and whether it answers presses.
    ///   - shape: The outline of the glass; a capsule if none is given.
    ///
    /// 把此 view 放在一片 Liquid Glass 上，即 SwiftUI 的 `glassEffect(_:in:)`。玻璃在 view 後方、與 view 同範圍，顯示視窗在其
    /// 後方畫好的內容；版面不變。Apple 平台使用 UIKit 與 AppKit 自己的玻璃;GTK、WinUI 與 Android 畫出模糊、顏色與亮邊，沒有
    /// Apple 的折射。
    public func glassEffect(
        _ glass: Glass = .regular,
        in shape: some Shape = DefaultGlassEffectShape()
    ) -> some View {
        GlassEffectModifier(body: TupleView1(self), glass: glass, shape: shape)
    }
}

/// The shape ``View/glassEffect(_:in:)`` uses when none is given: a capsule.
/// ``View/glassEffect(_:in:)`` 未指定形狀時所用的形狀：膠囊。
public struct DefaultGlassEffectShape: Shape {
    public nonisolated init() {}

    public nonisolated func path(in bounds: Path.Rect) -> Path {
        Capsule().path(in: bounds)
    }
}

struct GlassEffectModifier<Child: View, S: Shape>: TypeSafeView {
    var body: TupleView1<Child>
    var glass: Glass
    var shape: S

    func children<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> TupleViewChildren1<Child> {
        body.children(backend: backend, snapshots: snapshots, environment: environment)
    }

    @CastBackend<BackendFeatures.BackdropEffects>(returnsWidget: true)
    func asWidget<Backend: BaseAppBackend>(
        _ children: TupleViewChildren1<Child>,
        backend: Backend
    ) -> Backend.Widget {
        backend.createBackdropContainer(wrapping: children.child0.widget.into())
    }

    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: TupleViewChildren1<Child>,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        let child = children.child0.computeLayout(
            with: body.view0,
            proposedSize: proposedSize,
            environment: environment
        )
        return ViewLayoutResult(size: child.size, childResults: [child])
    }

    @CastBackend<BackendFeatures.BackdropEffects>
    func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: TupleViewChildren1<Child>,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        let size = children.child0.commit().size
        backend.setSize(of: widget, to: size.vector)
        backend.setBackdropEffect(
            BackdropEffect(glass, in: environment),
            shape: BackdropShape(shape, size: size),
            ofContainer: widget,
            environment: environment
        )
    }
}

/// Groups pieces of glass, as SwiftUI's `GlassEffectContainer`: they are drawn together, and
/// each shows what is behind the group rather than the glass beside it.
///
/// On Apple platforms pieces closer than `spacing` merge into one shape. GTK, WinUI and
/// Android keep them apart.
///
/// 把多片玻璃放在一組，即 SwiftUI 的 `GlassEffectContainer`:它們一起繪製，每一片顯示的是群組後方的內容，而不是旁邊的玻璃。
/// 在 Apple 平台上，距離小於 `spacing` 的玻璃會融合成一個形狀;GTK、WinUI 與 Android 則讓它們保持分開。
public struct GlassEffectContainer<Content: View>: View {
    var spacing: Double?
    var content: Content

    public init(spacing: Double? = nil, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        GlassGroup(body: TupleView1(content), spacing: spacing ?? 0)
    }
}

struct GlassGroup<Child: View>: TypeSafeView {
    var body: TupleView1<Child>
    var spacing: Double

    func children<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> TupleViewChildren1<Child> {
        body.children(backend: backend, snapshots: snapshots, environment: environment)
    }

    @CastBackend<BackendFeatures.BackdropEffects>(returnsWidget: true)
    func asWidget<Backend: BaseAppBackend>(
        _ children: TupleViewChildren1<Child>,
        backend: Backend
    ) -> Backend.Widget {
        backend.createGlassGroup(wrapping: children.child0.widget.into())
    }

    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: TupleViewChildren1<Child>,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        let child = children.child0.computeLayout(
            with: body.view0,
            proposedSize: proposedSize,
            environment: environment
        )
        return ViewLayoutResult(size: child.size, childResults: [child])
    }

    @CastBackend<BackendFeatures.BackdropEffects>
    func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: TupleViewChildren1<Child>,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        backend.setSize(of: widget, to: children.child0.commit().size.vector)
        backend.setGlassGroupSpacing(spacing, ofGroup: widget)
    }
}
