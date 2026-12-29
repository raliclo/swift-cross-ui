extension View {
    /// Sets the shape that a ``ConcentricRectangle`` inside this view takes its corners from: `shape` at this view's size.
    /// It draws nothing. / 設定此 view 內的 ``ConcentricRectangle`` 所依循的形狀：此 view 尺寸下的 `shape`。它不會畫出任何東西。
    public func containerShape(_ shape: some RoundedRectangularShape) -> some View {
        ContainerShapeView(shape: shape, content: self)
    }
}

extension EnvironmentValues {
    @Entry var containerShape: ContainerShape?
}

/// The nearest ``View/containerShape(_:)``: its corners, its size, and where its view is.
/// 最近的 ``View/containerShape(_:)``:它的四個角、尺寸，以及該 view 的位置。
@MainActor
final class ContainerShape: Sendable {
    let shape: any RoundedRectangularShape
    let origin: @MainActor () -> SIMD2<Int>?
    var size = ViewSize.zero

    init(shape: any RoundedRectangularShape, origin: @escaping @MainActor () -> SIMD2<Int>?) {
        self.shape = shape
        self.origin = origin
    }

    /// The container's rectangle and corners in the coordinates of a view at `viewOrigin` in the window.
    /// 以視窗中位於 `viewOrigin` 的 view 的座標表示的容器矩形與四個角。
    func resolved(from viewOrigin: SIMD2<Int>) -> (bounds: Path.Rect, corners: RoundedRectangularShapeCorners)? {
        guard let origin = origin(), let corners = shape.corners(in: size) else { return nil }
        let offset = origin &- viewOrigin
        var bounds = Path.Rect(x: Double(offset.x), y: Double(offset.y), width: size.width, height: size.height)
        if shape is Circle {
            // A circle sits in the middle of its view. 圓形位於其 view 的中央。
            let side = min(size.width, size.height)
            bounds = Path.Rect(x: bounds.center.x - side / 2, y: bounds.center.y - side / 2, width: side, height: side)
        }
        return (bounds, corners)
    }
}

/// Delegates its layout to `TupleView1`, as `CoordinateSpaceContainer` does and for its reason.
/// 把排版交給 `TupleView1`,做法與理由同 `CoordinateSpaceContainer`。
struct ContainerShapeView<Content: View>: View {
    var body: TupleView1<Content>
    var shape: any RoundedRectangularShape

    init(shape: any RoundedRectangularShape, content: Content) {
        body = TupleView1(content)
        self.shape = shape
    }

    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: any ViewGraphNodeChildren,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        let container = ContainerShape(shape: shape) {
            CoordinateSpaceContainer<Content>.origin(of: widget, backend: backend)
        }
        let result = body.computeLayout(
            widget,
            children: children,
            proposedSize: proposedSize,
            environment: environment.with(\.containerShape, container),
            backend: backend
        )
        container.size = result.size
        return result
    }

    func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: any ViewGraphNodeChildren,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        body.commit(widget, children: children, layout: layout, environment: environment, backend: backend)
    }
}

/// A shape whose path depends on the container around it, or that wraps one.
/// 路徑取決於外圍容器的形狀，或包著這種形狀的形狀。
protocol ContainerRelativeShape: Shape {
    var followsContainer: Bool { get }
    nonisolated func path(
        in bounds: Path.Rect,
        container: (bounds: Path.Rect, corners: RoundedRectangularShapeCorners)?
    ) -> Path
}

extension ConcentricRectangle: ContainerRelativeShape {
    var followsContainer: Bool { true }

    nonisolated func path(
        in bounds: Path.Rect,
        container: (bounds: Path.Rect, corners: RoundedRectangularShapeCorners)?
    ) -> Path {
        Self.path(in: bounds, radii: radii(in: bounds, container: container))
    }
}

extension StyledShapeImpl: ContainerRelativeShape {
    var followsContainer: Bool {
        (base as? any ContainerRelativeShape)?.followsContainer ?? false
    }

    nonisolated func path(
        in bounds: Path.Rect,
        container: (bounds: Path.Rect, corners: RoundedRectangularShapeCorners)?
    ) -> Path {
        (base as? any ContainerRelativeShape)?.path(in: bounds, container: container) ?? base.path(in: bounds)
    }
}

extension Shape {
    /// The path to draw now, following the container where this shape does.
    /// 現在要畫的路徑；會跟隨容器的形狀則依容器決定。
    @MainActor
    func path<Backend: BaseAppBackend>(
        in bounds: Path.Rect,
        widget: Backend.Widget,
        environment: EnvironmentValues,
        backend: Backend
    ) -> Path {
        guard let shape = self as? any ContainerRelativeShape, shape.followsContainer else {
            return path(in: bounds)
        }
        let origin = GeometryReader<EmptyView>.originInWindow(of: widget, backend: backend)
        return shape.path(in: bounds, container: origin.flatMap { environment.containerShape?.resolved(from: $0) })
    }

    /// Asks again once the update is over, and calls `redraw` if the path changed: a shape is committed before the views
    /// around it are placed. / 更新結束後再問一次，路徑有變就呼叫 `redraw`:形狀的 commit 早於周圍 view 的定位。
    @MainActor
    func followContainer<Backend: BaseAppBackend>(
        in bounds: Path.Rect,
        widget: Backend.Widget,
        storage: ShapeStorage,
        environment: EnvironmentValues,
        backend: Backend,
        redraw: @escaping @MainActor (Path) -> Void
    ) {
        guard environment.containerShape != nil,
            (self as? any ContainerRelativeShape)?.followsContainer == true
        else { return }
        storage.commits += 1
        let commit = storage.commits
        backend.runInMainThread { [weak storage] in
            guard let storage, storage.commits == commit else { return }
            let path = path(in: bounds, widget: widget, environment: environment, backend: backend)
            guard path.actions != storage.oldPath?.actions else { return }
            storage.oldPath = path
            redraw(path)
        }
    }
}
