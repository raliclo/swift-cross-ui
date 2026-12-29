import Foundation

/// A view made from a collection, one row for each element: ``ForEach``, and
/// ``ForEach`` with ``reorderable()`` or ``onMove(perform:)`` applied.
///
/// SwiftUI asks a conforming type only for `data`. Here ``List`` builds its rows one at a
/// time, so it needs to reach them too; the underscored requirement is for that, and
/// ``ForEach`` is the only type meant to provide it.
///
/// 由一個集合做成的 view,每個元素一列:``ForEach``,以及套用了 ``reorderable()`` 或 ``onMove(perform:)`` 的 ``ForEach``。SwiftUI
/// 只要求符合的型別提供 `data`。這裡的 ``List`` 逐列建立，所以還需要取得各列；帶底線的要求即為此而設，且只打算由 ``ForEach`` 提供。
@MainActor
public protocol DynamicViewContent<Data>: View {
    associatedtype Data: Collection
    associatedtype _RowID: Hashable
    associatedtype _RowContent: View

    /// The collection the rows are made from. / 各列所依據的集合。
    var data: Data { get }

    var _dynamicRows: _DynamicRows<_RowID, _RowContent> { get }
}

/// The rows of a ``DynamicViewContent``, for ``List``. / ``DynamicViewContent`` 的各列，供 ``List`` 使用。
public struct _DynamicRows<ID: Hashable, Content: View> {
    var ids: [ID]
    var content: (Int) -> Content
    /// Set by ``DynamicViewContent/reorderable()``. / 由 ``DynamicViewContent/reorderable()`` 設定。
    var reorderCollectionID: AnyHashable?
    /// Whether ``DynamicViewContent/onMove(perform:)`` was applied, even with `nil`.
    /// 是否套用了 ``DynamicViewContent/onMove(perform:)``,即使給的是 `nil`。
    var hasMoveModifier = false
    var move: ((IndexSet, Int) -> Void)?
}

extension ForEach: DynamicViewContent where Child: View {
    public var data: Items { elements }

    public var _dynamicRows: _DynamicRows<ID, Child> {
        let elements = Array(elements)
        let ids: [ID] =
            if let idKeyPath {
                elements.map { $0[keyPath: idKeyPath] }
            } else {
                // Only the initializers with `ID == Int` leave the key path out.
                // 只有 `ID == Int` 的初始化器會省略 key path。
                elements.indices.compactMap { $0 as? ID }
            }
        return _DynamicRows(ids: ids, content: { child(elements[$0]) })
    }
}

extension DynamicViewContent {
    /// Lets the items be dragged to a new place in the surrounding
    /// ``View/reorderContainer(for:isEnabled:move:)``.
    ///
    /// The container can be a stack, a grid or a ``List``. A lifted item leaves a gap that
    /// follows the pointer, and the data changes only when the item is dropped, in the
    /// container's `move` closure. A mouse drags an item right away; a finger holds it first,
    /// so that a list still scrolls. Without a reorder container this does nothing.
    ///
    /// 讓各項目可被拖到外圍 ``View/reorderContainer(for:isEnabled:move:)`` 中的新位置。容器可以是 stack、格線或 ``List``。被拿起的項目會
    /// 留下一個跟著指標走的空位，而資料只在放下時於容器的 `move` closure 中改變。滑鼠可立刻拖動項目；手指則要先按住，讓清單仍可捲動。沒有
    /// 重新排序容器時，這不做任何事。
    public func reorderable() -> _ModifiedDynamicContent<Self> {
        reorderable(collectionID: ReorderableSingleCollectionIdentifier())
    }

    /// Lets the items be dragged to a new place in the surrounding
    /// ``View/reorderContainer(for:in:isEnabled:move:)``, also into its other collections.
    ///
    /// 讓各項目可被拖到外圍 ``View/reorderContainer(for:in:isEnabled:move:)`` 中的新位置，也可拖進它的其他集合。
    ///
    /// - Parameter collectionID: Which of the container's collections this is.
    ///   這是容器中的哪一個集合。
    public func reorderable(
        collectionID: some Hashable & Sendable
    ) -> _ModifiedDynamicContent<Self> {
        _ModifiedDynamicContent(content: self) { rows in
            rows.reorderCollectionID = AnyHashable(collectionID)
        } environment: { environment in
            environment.with(\.reorderableCollection, ReorderableCollection(id: collectionID))
        }
    }

    /// Lets the rows of a ``List`` be dragged to a new place.
    ///
    /// As in SwiftUI this works in a list only; in a stack or a grid use ``reorderable()``.
    /// The closure can hand its arguments to `move(fromOffsets:toOffset:)`.
    ///
    /// 讓 ``List`` 的各列可被拖到新位置。與 SwiftUI 相同，只在清單中有效；在 stack 或格線中請使用 ``reorderable()``。closure 可把它的
    /// 參數直接交給 `move(fromOffsets:toOffset:)`。
    ///
    /// - Parameter action: Moves the elements at the given offsets in front of the element at
    ///   the second one, counted before anything is moved. `nil` turns dragging off.
    ///   把給定 offset 的元素移到第二個 offset 的元素之前，以移動前的位置計算。`nil` 會關閉拖動。
    public func onMove(
        perform action: ((IndexSet, Int) -> Void)?
    ) -> _ModifiedDynamicContent<Self> {
        _ModifiedDynamicContent(content: self) { rows in
            rows.hasMoveModifier = true
            rows.move = action
        } environment: { $0 }
    }
}

/// `content` with its rows or its environment changed. It takes the place of `content` in
/// the view graph instead of wrapping it, so a stack or a grid lays the items out as it
/// would without the modifier.
///
/// Named in the modifiers' results, where SwiftUI says `some`, so that ``List`` can match a
/// selection with the type of the row identifiers.
///
/// 列或環境經過改變的 `content`。它在 view graph 中取代 `content` 而不是包住它，因此 stack 或格線排版各項目的方式與沒有此 modifier 時相同。
public struct _ModifiedDynamicContent<Wrapped: DynamicViewContent>: DynamicViewContent {
    var content: Wrapped
    var changeRows: (inout _DynamicRows<Wrapped._RowID, Wrapped._RowContent>) -> Void
    var environment: (EnvironmentValues) -> EnvironmentValues

    init(
        content: Wrapped,
        rows changeRows: @escaping (inout _DynamicRows<Wrapped._RowID, Wrapped._RowContent>) -> Void,
        environment: @escaping (EnvironmentValues) -> EnvironmentValues
    ) {
        self.content = content
        self.changeRows = changeRows
        self.environment = environment
    }

    public var body: EmptyView { return EmptyView() }
    public var data: Wrapped.Data { content.data }

    public var _dynamicRows: _DynamicRows<Wrapped._RowID, Wrapped._RowContent> {
        var rows = content._dynamicRows
        changeRows(&rows)
        return rows
    }

    public var _asMenuItems: [MenuItem] { content._asMenuItems }
    public var _asPickerOptions: [PickerOption] { content._asPickerOptions }
    public var _asSwipeActions: [SwipeActionElement] { content._asSwipeActions }

    public func children<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> any ViewGraphNodeChildren {
        content.children(
            backend: backend, snapshots: snapshots, environment: self.environment(environment)
        )
    }

    public func layoutableChildren<Backend: BaseAppBackend>(
        backend: Backend,
        children: any ViewGraphNodeChildren
    ) -> [LayoutSystem.LayoutableChild] {
        content.layoutableChildren(backend: backend, children: children)
    }

    public func asWidget<Backend: BaseAppBackend>(
        _ children: any ViewGraphNodeChildren,
        backend: Backend
    ) -> Backend.Widget {
        content.asWidget(children, backend: backend)
    }

    public func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: any ViewGraphNodeChildren,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        content.computeLayout(
            widget,
            children: children,
            proposedSize: proposedSize,
            environment: self.environment(environment),
            backend: backend
        )
    }

    public func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: any ViewGraphNodeChildren,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        content.commit(
            widget,
            children: children,
            layout: layout,
            environment: self.environment(environment),
            backend: backend
        )
    }
}

extension MutableCollection {
    /// Moves the elements at the given offsets in front of the element at `destination`,
    /// counted before anything is moved; the shape ``DynamicViewContent/onMove(perform:)``
    /// reports.
    ///
    /// 把給定 offset 的元素移到 `destination` 的元素之前，以移動前的位置計算；即 ``DynamicViewContent/onMove(perform:)`` 所回報的形式。
    public mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let elements = Array(self)
        var moved: [Element] = []
        var before: [Element] = []
        var after: [Element] = []
        for (offset, element) in elements.enumerated() {
            if source.contains(offset) {
                moved.append(element)
            } else if offset < destination {
                before.append(element)
            } else {
                after.append(element)
            }
        }
        for (index, element) in zip(indices, before + moved + after) {
            self[index] = element
        }
    }
}
