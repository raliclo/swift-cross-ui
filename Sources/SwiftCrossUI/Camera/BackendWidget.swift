/// A view that is one widget of the backend, made and updated by closures; for a
/// module that has a widget and no backend of its own (SwiftCrossUICamera).
/// 由 closure 建立與更新、就是 backend 一個 widget 的 view;供有 widget 卻沒有自己的 backend 的模組使用(SwiftCrossUICamera)。
@_spi(Backends) public struct BackendWidget: ElementaryView {
    private let idealSize: SIMD2<Int>
    private let make: @MainActor (any BaseAppBackend) -> Any?
    private let update: @MainActor (Any, any BaseAppBackend) -> Void

    /// - Parameters:
    ///   - make: The backend's `Widget`; `nil` shows an empty box.
    ///   - update: On every commit, after the size was set.
    ///
    /// `make` 回傳 backend 的 `Widget`;`nil` 會顯示空的方框。`update` 在每次 commit、設定尺寸之後呼叫。
    public init(
        idealSize: SIMD2<Int>,
        make: @escaping @MainActor (any BaseAppBackend) -> Any?,
        update: @escaping @MainActor (Any, any BaseAppBackend) -> Void
    ) {
        self.idealSize = idealSize
        self.make = make
        self.update = update
    }

    public func asWidget<Backend: BaseAppBackend>(backend: Backend) -> Backend.Widget {
        make(backend) as? Backend.Widget ?? backend.createContainer()
    }

    public func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        ViewLayoutResult.leafView(
            size: proposedSize.replacingUnspecifiedDimensions(
                by: ViewSize(Double(idealSize.x), Double(idealSize.y))))
    }

    public func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        backend.setSize(of: widget, to: layout.size.vector)
        update(widget, backend)
    }
}
