import Foundation

extension List {
    /// Creates a list whose rows are the ones of a ``ForEach``, one of which can be selected.
    ///
    /// ``DynamicViewContent/onMove(perform:)`` and ``DynamicViewContent/reorderable()`` on the
    /// ``ForEach`` let the rows be dragged.
    ///
    /// 建立一個清單，各列來自一個 ``ForEach``,且可選取其中一列。``ForEach`` 上的 ``DynamicViewContent/onMove(perform:)`` 與
    /// ``DynamicViewContent/reorderable()`` 讓各列可被拖動。
    ///
    /// - Parameters:
    ///   - selection: The identifier of the selected row. / 被選取的列的識別碼。
    ///   - content: The ``ForEach``. / 該 ``ForEach``。
    public init<Content: DynamicViewContent>(
        selection: Binding<SelectionValue?>,
        content: () -> Content
    ) where Content._RowID == SelectionValue, Content._RowContent == RowView {
        let rows = content()._dynamicRows
        self.init(rows: rows, selection: selection) { rows.ids[$0] }
    }

    /// Creates a list whose rows are the ones of a ``ForEach`` and cannot be selected.
    /// 建立一個清單，各列來自一個 ``ForEach``,且不可選取。
    ///
    /// - Parameter content: The ``ForEach``. / 該 ``ForEach``。
    public init<Content: DynamicViewContent>(
        content: () -> Content
    ) where SelectionValue == Never, Content._RowContent == RowView {
        self.init(
            rows: content()._dynamicRows,
            selection: Binding(get: { nil }, set: { _ in })
        ) { _ in nil }
    }

    private init<ID: Hashable>(
        rows: _DynamicRows<ID, RowView>,
        selection: Binding<SelectionValue?>,
        selectionValue: @escaping (Int) -> SelectionValue?
    ) {
        self.selection = selection
        rowContent = rows.content
        associatedSelectionValue = selectionValue
        rowID = { AnyHashable(rows.ids[$0]) }
        find = { value in rows.ids.indices.first { selectionValue($0) == value } }
        rowCount = rows.ids.count
        reordering = Reordering(
            collectionID: rows.reorderCollectionID,
            hasMoveModifier: rows.hasMoveModifier,
            move: rows.move
        )
    }

    /// Which rows to show, and in which order. / 要顯示哪些列、以何種順序。
    func prepareReordering<Backend: BaseAppBackend>(
        _ children: Children,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ReorderArrangement {
        guard let reordering, backend is any BackendFeatures.LazyListRows else {
            return ReorderArrangement(count: rowCount)
        }
        let controller: ReorderController?
        let collectionID: AnyHashable
        if reordering.hasMoveModifier, let own = children.reordering?.ownController {
            controller = own
            collectionID = ReorderableSingleCollectionIdentifier()
            own.isEnabled = reordering.move != nil && environment.isEnabled
            own.onMove = { move in
                reordering.move?(
                    IndexSet(integer: move.sourceIndex),
                    move.gapIndex + (move.gapIndex > move.sourceIndex ? 1 : 0)
                )
            }
            let relayout = environment.onResize
            own.relayout = { relayout(.zero) }
        } else if let id = reordering.collectionID, let surrounding = environment.reorderController {
            controller = surrounding
            collectionID = id
        } else {
            controller = nil
            collectionID = ReorderableSingleCollectionIdentifier()
        }
        if controller == nil, children.reordering == nil {
            return ReorderArrangement(count: rowCount)
        }
        let kept = children.reordering ?? ListReordering()
        children.reordering = kept
        kept.update(
            controller: controller,
            collectionID: collectionID,
            ids: (0..<rowCount).map(rowID)
        )
        return kept.arrangement
    }

    func commitReordering<Backend: BaseAppBackend>(
        _ target: Backend.Widget,
        list: Backend.Widget,
        children: Children,
        size: SIMD2<Int>,
        rowPadding: EdgeInsets,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        guard let reordering = children.reordering else { return }
        if let host = reordering.host {
            ReorderHosting.update(
                host, size: size, environment: environment, controller: reordering.ownController,
                backend: backend
            )
        }
        reordering.controller?.register(reordering)

        let inset = SIMD2(Double(rowPadding.leading), Double(rowPadding.top))
        reordering.visibleRows = { [weak children, weak reordering] in
            guard let children, let reordering,
                let listOrigin = ReorderBackend.origin(of: list, backend: backend)
            else { return nil }
            let bounds = ReorderRect(
                origin: listOrigin, size: SIMD2(Double(size.x), Double(size.y))
            )
            @MainActor func frame(of widget: AnyWidget, height: Int) -> ReorderRect? {
                guard let origin = ReorderBackend.origin(of: widget.into(), backend: backend)
                else { return nil }
                return ReorderRect(
                    origin: SIMD2(listOrigin.x, origin.y - inset.y),
                    size: SIMD2(Double(size.x), Double(height))
                )
            }
            var rows: [ListReordering.Row] = []
            for (index, key) in children.lazyKeyAtIndex {
                guard key != reordering.liftedID, let node = children.lazyNodes[key],
                    let height = children.lazyHeights[index],
                    let frame = frame(of: node.widget, height: height)
                else { continue }
                rows.append(.init(displayedIndex: index, id: key, frame: frame))
            }
            if let index = reordering.arrangement.gapIndex, let gap = reordering.gapWidget,
                let frame = frame(of: gap, height: reordering.gapHeight)
            {
                rows.append(.init(displayedIndex: index, id: nil, frame: frame))
            }
            return (bounds, rows)
        }
        reordering.snapshot = { [weak children] id in
            guard let children, let node = children.lazyNodes[id],
                let index = children.lazyIndexOfKey[id], let height = children.lazyHeights[index],
                let snapshot = ReorderBackend.snapshot(of: node.widget.into(), backend: backend)
            else { return nil }
            let listOrigin = ReorderBackend.origin(of: list, backend: backend) ?? .zero
            let origin =
                ReorderBackend.origin(of: node.widget.into(), backend: backend) ?? listOrigin + inset
            return ReorderPlatter.picture(
                of: snapshot,
                rowSize: SIMD2(
                    LayoutSystem.roundSize(children.committedRowWidth ?? Double(size.x)),
                    LayoutSystem.roundSize(Double(height) - rowPadding.axisTotals.y)
                ),
                inset: SIMD2(Int(origin.x - listOrigin.x), Int(inset.y)),
                size: SIMD2(size.x, height), windowScale: environment.windowScaleFactor,
                isDark: environment.colorScheme == .dark
            )
        }
    }
}
