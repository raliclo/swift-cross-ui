/// The collection identifier of a ``View/reorderContainer(for:isEnabled:move:)``
/// that has only one collection.
///
/// 只有一個集合的 ``View/reorderContainer(for:isEnabled:move:)`` 所用的集合識別碼。
public struct ReorderableSingleCollectionIdentifier: Hashable, Sendable {
    init() {}
}

/// The change a reordering drag asks for: which items to move, and where to.
///
/// SwiftCrossUI drags one item at a time, so ``sources`` always holds one identifier.
///
/// 一次重新排序的拖動所要求的變更：移動哪些項目、移到哪裡。SwiftCrossUI 一次拖動一個項目，所以 ``sources`` 永遠只有一個識別碼。
public struct ReorderDifference<ItemID, CollectionID> {
    /// Where the items go. / 項目要去的地方。
    public struct Destination {
        public enum Position {
            /// In front of the item with this identifier. / 在具有此識別碼的項目之前。
            case before(ItemID)
            /// After the collection's last item. / 在集合的最後一個項目之後。
            case end
        }

        /// The collection the items go to. / 項目要去的集合。
        public var collectionID: CollectionID
        /// Where in that collection. / 在該集合中的位置。
        public var position: Position

        public init(position: Position, collectionID: CollectionID) {
            self.position = position
            self.collectionID = collectionID
        }

        public init(position: Position)
            where CollectionID == ReorderableSingleCollectionIdentifier
        {
            self.init(position: position, collectionID: ReorderableSingleCollectionIdentifier())
        }
    }

    /// The identifiers of the items to move. / 要移動的項目的識別碼。
    public var sources: [ItemID]
    /// Where to put them. / 要放到哪裡。
    public var destination: Destination

    init(sources: [ItemID], destination: Destination) {
        self.sources = sources
        self.destination = destination
    }
}

extension ReorderDifference.Destination.Position: Equatable where ItemID: Equatable {}
extension ReorderDifference.Destination.Position: Hashable where ItemID: Hashable {}
extension ReorderDifference.Destination.Position: Sendable where ItemID: Sendable {}
extension ReorderDifference.Destination: Equatable where ItemID: Equatable, CollectionID: Equatable {}
extension ReorderDifference.Destination: Hashable where ItemID: Hashable, CollectionID: Hashable {}
extension ReorderDifference.Destination: Sendable where ItemID: Sendable, CollectionID: Sendable {}
extension ReorderDifference: Equatable where ItemID: Equatable, CollectionID: Equatable {}
extension ReorderDifference: Hashable where ItemID: Hashable, CollectionID: Hashable {}
extension ReorderDifference: Sendable where ItemID: Sendable, CollectionID: Sendable {}
