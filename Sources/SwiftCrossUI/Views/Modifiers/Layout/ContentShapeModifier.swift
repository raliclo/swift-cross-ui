extension View {
    /// Sets the area of this view that receives pointer input, in this view's bounds.
    ///
    /// A point outside the shape passes through to the view below. Pointer modifiers
    /// outside this view adopt the same region. Padding and frames translate that region;
    /// they do not enlarge it. Geometric effects move it with the drawn content.
    ///
    /// 設定此 view 在自身 bounds 內接收指標輸入的區域。形狀外的點會穿透到下方 view。
    /// 外層指標 modifier 沿用同一區域；padding 與 frame 只轉換其座標，不擴大形狀。
    /// 幾何效果則讓區域隨繪製內容移動。形狀每次排版都會依此 view 的尺寸重新解析。
    ///
    /// - Parameters:
    ///   - shape: The area receiving hits, resolved in this view's bounds.
    ///   - eoFill: Whether containment uses the even-odd fill rule.
    public func contentShape(_ shape: some Shape, eoFill: Bool = false) -> some View {
        ContentShapeModifier(
            content: self,
            shape: ContentShape(shape: shape, eoFill: eoFill)
        )
    }
}

/// A shape's original size and its mapping into the current widget's coordinates.
/// 形狀原始尺寸，以及轉換到目前 widget 座標系的變換。
struct ContentShape: Sendable {
    var shape: any Shape
    var eoFill: Bool
    var resolvedSize: ViewSize? = nil
    var transform: AffineTransform = .identity
    var transformInsideOutermostEffect: AffineTransform = .identity
    /// Only this widget's own coordinate system omits its outermost effect.
    /// 只有此 widget 自己的座標系會省略其最外層效果。
    var outermostEffectWidget: ObjectIdentifier? = nil

    mutating func apply(_ effect: AffineTransform, on widget: AnyObject) {
        transformInsideOutermostEffect = transform
        transform = transform.followedBy(effect)
        outermostEffectWidget = ObjectIdentifier(widget)
    }

    /// Enters a new layout container, using the same rounded position as its child.
    /// 進入新的排版容器，位移與其子元件使用同一個取整後的位置。
    func positioned(at position: SIMD2<Int>) -> ContentShape {
        var result = self
        result.transform = transform.followedBy(
            .translation(x: Double(position.x), y: Double(position.y))
        )
        result.transformInsideOutermostEffect = result.transform
        result.outermostEffectWidget = nil
        return result
    }

    func region(in size: ViewSize, outermostEffectApplied: Bool = true) -> HitRegion {
        let original = resolvedSize ?? size
        let bounds = Path.Rect(x: 0, y: 0, width: original.width, height: original.height)
        return HitRegion(path: shape.path(in: bounds), evenOdd: eoFill)
            .applying(outermostEffectApplied ? transform : transformInsideOutermostEffect)
    }
}

struct ContentShapeModifier<Content: View>: View, TypeSafeView {
    var content: Content
    var shape: ContentShape

    var body: TupleView1<Content> { content }

    typealias Children = TupleView1<Content>.Children

    func children<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> Children {
        body.children(backend: backend, snapshots: snapshots, environment: environment)
    }

    func asWidget<Backend: BaseAppBackend>(
        _ children: Children,
        backend: Backend
    ) -> Backend.Widget {
        body.asWidget(children, backend: backend)
    }

    func layoutableChildren<Backend: BaseAppBackend>(
        backend: Backend,
        children: Children
    ) -> [LayoutSystem.LayoutableChild] {
        body.layoutableChildren(backend: backend, children: children)
    }

    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: Children,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        var result = body.computeLayout(
            widget,
            children: children,
            proposedSize: proposedSize,
            environment: environment,
            backend: backend
        )
        var resolved = shape
        resolved.resolvedSize = result.size
        result.preferences.contentShape = resolved
        return result
    }

    func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: Children,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        body.commit(
            widget,
            children: children,
            layout: layout,
            environment: environment,
            backend: backend
        )
        let region = shape.region(in: layout.size)
        if !backend.setContentShapeIfSupported(of: widget, to: region) {
            logger.warnOnce(
                "\(type(of: backend)) doesn't support contentShape; the whole frame stays hittable"
            )
        }
    }
}
