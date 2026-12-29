extension View {
    /// Places a material behind this view, as SwiftUI's `background(_:)` with a `Material`.
    /// 在此 view 後方放置一種材質，即 SwiftUI 帶 `Material` 的 `background(_:)`。
    public func background(_ material: Material) -> some View {
        background(material, in: Rectangle())
    }

    /// Places a material behind this view, cut to a shape.
    ///
    /// - Parameters:
    ///   - material: The material; see ``Material``.
    ///   - shape: The shape, laid out in this view's frame.
    ///
    /// 在此 view 後方放置一種裁成某個形狀的材質；形狀依此 view 的範圍排版。
    public func background<S: Shape>(_ material: Material, in shape: S) -> some View {
        background(MaterialShape(shape: shape, material: material))
    }

    /// Places a shape filled with a style behind this view.
    /// 在此 view 後方放置一個以某種樣式填滿的形狀。
    public func background<Style: ShapeStyle, S: Shape>(_ style: Style, in shape: S) -> some View {
        background(shape.fill(style))
    }
}

extension Shape {
    /// Fills the shape with a material: what is behind the shape, blurred. See ``Material``.
    /// 以材質填滿此形狀：即形狀後方內容的模糊。見 ``Material``。
    public func fill(_ material: Material) -> some View {
        MaterialShape(shape: self, material: material)
    }
}

/// A shape filled with a material. / 以材質填滿的形狀。
struct MaterialShape<S: Shape>: ElementaryView {
    var shape: S
    var material: Material

    @CastBackend<BackendFeatures.BackdropEffects>(returnsWidget: true)
    func asWidget<Backend: BaseAppBackend>(backend: Backend) -> Backend.Widget {
        backend.createBackdropContainer(wrapping: nil)
    }

    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        ViewLayoutResult.leafView(size: shape.size(fitting: proposedSize))
    }

    @CastBackend<BackendFeatures.BackdropEffects>
    func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        backend.setSize(of: widget, to: layout.size.vector)
        backend.setBackdropEffect(
            BackdropEffect(
                style: .material(material.kind),
                isDark: environment.colorScheme == .dark
            ),
            shape: BackdropShape(shape, size: layout.size),
            ofContainer: widget,
            environment: environment
        )
    }
}
