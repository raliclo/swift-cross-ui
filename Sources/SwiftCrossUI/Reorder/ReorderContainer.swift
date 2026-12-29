extension EnvironmentValues {
    /// The drag of the surrounding ``View/reorderContainer(for:isEnabled:move:)``.
    /// 外圍 ``View/reorderContainer(for:isEnabled:move:)`` 的拖動。
    @Entry var reorderController: ReorderController? = nil
    /// Set by ``DynamicViewContent/reorderable()`` for the ``ForEach`` it modifies, which
    /// clears it for its own children.
    /// 由 ``DynamicViewContent/reorderable()`` 為它所修飾的 ``ForEach`` 設定，後者會為自己的子元件清掉它。
    @Entry var reorderableCollection: ReorderableCollection? = nil
}

/// `Sendable` because ``DynamicViewContent/reorderable(collectionID:)`` takes only `Sendable` identifiers.
/// 標記為 `Sendable`,因為 ``DynamicViewContent/reorderable(collectionID:)`` 只接受 `Sendable` 的識別碼。
struct ReorderableCollection: @unchecked Sendable {
    var id: AnyHashable
}

extension View {
    /// Lets the items of the ``DynamicViewContent/reorderable()`` collection inside be
    /// dragged into a new order.
    ///
    /// ```swift
    /// VStack {
    ///     ForEach(songs) { SongRow($0) }.reorderable()
    /// }
    /// .reorderContainer(for: Song.self) { difference in
    ///     // Move difference.sources to difference.destination.
    /// }
    /// ```
    ///
    /// Nothing changes while an item is dragged; `move` is called once, on the drop, and only
    /// if the item was dropped in another place. Escape, or a cancelled touch, drops it back.
    ///
    /// 讓其中 ``DynamicViewContent/reorderable()`` 集合的項目可被拖成新的順序。拖動項目時什麼都不會改變;`move` 只在放下時呼叫一次，而且只在項目
    /// 被放到別的位置時才呼叫。按下 Escape 或觸控被取消時，項目會回到原處。
    ///
    /// - Parameters:
    ///   - item: The type of the items. / 項目的型別。
    ///   - isEnabled: Whether items can be dragged. / 項目是否可被拖動。
    ///   - move: Applies the move to the data. / 把移動套用到資料。
    public func reorderContainer<Item>(
        for item: Item.Type,
        isEnabled: Bool = true,
        move: @escaping (
            _ difference: ReorderDifference<Item.ID, ReorderableSingleCollectionIdentifier>
        ) -> Void
    ) -> some View where Item: Identifiable, Item.ID: Sendable {
        ReorderContainer(self, isEnabled: isEnabled, move: move)
    }

    /// Lets the items of several ``DynamicViewContent/reorderable(collectionID:)`` collections
    /// inside be dragged into a new order, and from one collection to another.
    ///
    /// 讓其中多個 ``DynamicViewContent/reorderable(collectionID:)`` 集合的項目可被拖成新的順序，並可從一個集合拖到另一個。
    public func reorderContainer<Item, CollectionID>(
        for item: Item.Type,
        in collectionID: CollectionID.Type,
        isEnabled: Bool = true,
        move: @escaping (_ difference: ReorderDifference<Item.ID, CollectionID>) -> Void
    ) -> some View
        where Item: Identifiable, CollectionID: Hashable & Sendable, Item.ID: Sendable
    {
        ReorderContainer(self, isEnabled: isEnabled, move: move)
    }

    /// As ``reorderContainer(for:isEnabled:move:)``, for items identified by a key path.
    /// 與 ``reorderContainer(for:isEnabled:move:)`` 相同，用於以 key path 識別的項目。
    public func reorderContainer<Item, ItemID>(
        for item: Item.Type,
        itemID: KeyPath<Item, ItemID>,
        isEnabled: Bool = true,
        move: @escaping (
            _ difference: ReorderDifference<ItemID, ReorderableSingleCollectionIdentifier>
        ) -> Void
    ) -> some View where ItemID: Hashable & Sendable {
        ReorderContainer(self, isEnabled: isEnabled, move: move)
    }

    /// As ``reorderContainer(for:in:isEnabled:move:)``, for items identified by a key path.
    /// 與 ``reorderContainer(for:in:isEnabled:move:)`` 相同，用於以 key path 識別的項目。
    public func reorderContainer<Item, ItemID, CollectionID>(
        for item: Item.Type,
        itemID: KeyPath<Item, ItemID>,
        in collectionID: CollectionID.Type,
        isEnabled: Bool = true,
        move: @escaping (_ difference: ReorderDifference<ItemID, CollectionID>) -> Void
    ) -> some View where ItemID: Hashable & Sendable, CollectionID: Hashable & Sendable {
        ReorderContainer(self, isEnabled: isEnabled, move: move)
    }
}

final class ReorderContainerChildren<Content: View>: TupleViewChildren1<Content> {
    let controller = ReorderController()
    var host: (any AnyReorderHost)?
}

struct ReorderContainer<Content: View>: TypeSafeView {
    typealias Children = ReorderContainerChildren<Content>

    var body: TupleView1<Content>
    var isEnabled: Bool
    var accepts: (_ item: AnyHashable, _ collection: AnyHashable) -> Bool
    var move: (ReorderController.Move) -> Void

    init<ItemID: Hashable, CollectionID: Hashable>(
        _ content: Content,
        isEnabled: Bool,
        move: @escaping (ReorderDifference<ItemID, CollectionID>) -> Void
    ) {
        body = TupleView1(content)
        self.isEnabled = isEnabled
        accepts = { item, collection in
            item.base is ItemID && collection.base is CollectionID
        }
        self.move = { reported in
            guard let item = reported.item.base as? ItemID,
                let collection = reported.destination.base as? CollectionID
            else { return }
            let position: ReorderDifference<ItemID, CollectionID>.Destination.Position =
                if let before = reported.before?.base as? ItemID { .before(before) } else { .end }
            move(
                ReorderDifference(
                    sources: [item],
                    destination: .init(position: position, collectionID: collection)
                )
            )
        }
    }

    func children<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> Children {
        Children(body.view0, backend: backend, snapshots: snapshots, environment: environment)
    }

    func asWidget<Backend: BaseAppBackend>(
        _ children: Children,
        backend: Backend
    ) -> Backend.Widget {
        let content: Backend.Widget = children.child0.widget.into()
        guard let made = ReorderHosting.make(around: content, backend: backend) else {
            return content
        }
        children.host = made.host
        return made.widget
    }

    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: Children,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        let controller = children.controller
        controller.isEnabled = isEnabled && environment.isEnabled
        controller.accepts = accepts
        controller.onMove = move
        let relayout = environment.onResize
        controller.relayout = { relayout(.zero) }
        return children.child0.computeLayout(
            with: body.view0,
            proposedSize: proposedSize,
            environment: environment.with(\.reorderController, controller)
        )
    }

    func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: Children,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        let size = children.child0.commit().size.vector
        guard let host = children.host else { return }
        ReorderHosting.update(
            host, size: size, environment: environment, controller: children.controller,
            backend: backend
        )
    }
}

/// Makes a ``ReorderHost`` on a backend that has ``BackendFeatures/ReorderGestures``.
/// 在具有 ``BackendFeatures/ReorderGestures`` 的 backend 上建立 ``ReorderHost``。
@MainActor
enum ReorderHosting {
    static func make<Backend: BaseAppBackend>(
        around content: Backend.Widget, backend: Backend
    ) -> (host: any AnyReorderHost, widget: Backend.Widget)? {
        func make<B: BaseAppBackend & BackendFeatures.ReorderGestures>(
            _ backend: B
        ) -> (any AnyReorderHost, Any) {
            let host = ReorderHost(content: content as! B.Widget, backend: backend)
            return (host, host.target)
        }
        guard let backend = backend as? any BaseAppBackend & BackendFeatures.ReorderGestures else {
            logger.warnOnce("\(type(of: backend)) doesn't support reordering; items can't be dragged")
            return nil
        }
        let (host, widget) = make(backend)
        return (host, widget as! Backend.Widget)
    }

    static func update<Backend: BaseAppBackend>(
        _ host: any AnyReorderHost,
        size: SIMD2<Int>,
        environment: EnvironmentValues,
        controller: ReorderController,
        backend: Backend
    ) {
        func update<B: BaseAppBackend & BackendFeatures.ReorderGestures>(_ backend: B) {
            (host as! ReorderHost<B>).update(
                size: size, environment: environment, controller: controller
            )
        }
        if let backend = backend as? any BaseAppBackend & BackendFeatures.ReorderGestures {
            update(backend)
        }
    }
}
