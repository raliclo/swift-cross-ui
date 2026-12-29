/// A rectangle in the window, in points. / 視窗中的矩形，單位為點。
struct ReorderRect: Equatable {
    var origin: SIMD2<Double>
    var size: SIMD2<Double>

    var end: SIMD2<Double> { origin + size }
    var middle: SIMD2<Double> { origin + size / 2 }

    func contains(_ point: SIMD2<Double>) -> Bool {
        point.x >= origin.x && point.y >= origin.y && point.x < end.x && point.y < end.y
    }

    /// The squared distance from `point` to the nearest point inside. / 從 `point` 到矩形內最近一點的距離平方。
    func distance(to point: SIMD2<Double>) -> Double {
        let x = max(origin.x - point.x, 0, point.x - end.x)
        let y = max(origin.y - point.y, 0, point.y - end.y)
        return x * x + y * y
    }

    func overlaps(_ other: ReorderRect, horizontally: Bool) -> Bool {
        horizontally
            ? origin.x < other.end.x && other.origin.x < end.x
            : origin.y < other.end.y && other.origin.y < end.y
    }
}

/// Which items a collection shows during a drag, and in which order: every item
/// but the lifted one, with a gap where the lifted one would land.
///
/// 拖動期間一個集合顯示哪些項目、以何種順序：除了被拿起的那個以外的每個項目，並在它會落下之處留一個空位。
struct ReorderArrangement: Equatable {
    enum Entry: Equatable {
        /// The item at this index in the data. / 資料中此索引的項目。
        case item(Int)
        case gap
    }

    /// How many items the data has. / 資料有多少項目。
    var count: Int
    /// The lifted item's index in the data, when it is in this collection.
    /// 被拿起的項目在資料中的索引(當它在這個集合中時)。
    var liftedIndex: Int?
    /// How many of the other items are before the gap, when it is in this collection.
    /// 空位之前有幾個其他項目(當空位在這個集合中時)。
    var gapIndex: Int?

    /// The items other than the lifted one. / 被拿起的那個以外的項目數。
    var othersCount: Int { count - (liftedIndex == nil ? 0 : 1) }
    var displayedCount: Int { othersCount + (gapIndex == nil ? 0 : 1) }
    /// Whether the data is shown as it is. / 資料是否照原樣顯示。
    var isPlain: Bool { liftedIndex == nil && gapIndex == nil }

    func entry(at displayed: Int) -> Entry {
        var other = displayed
        if let gapIndex {
            if displayed == gapIndex { return .gap }
            if displayed > gapIndex { other -= 1 }
        }
        return .item(dataIndex(ofOther: other))
    }

    /// The data index of the `other`-th item that is not lifted. / 第 `other` 個未被拿起的項目在資料中的索引。
    func dataIndex(ofOther other: Int) -> Int {
        if let liftedIndex, other >= liftedIndex { return other + 1 }
        return other
    }

    /// Where the item at `dataIndex` is shown; `nil` for the lifted one.
    /// `dataIndex` 的項目顯示在哪裡；被拿起的那個為 `nil`。
    func displayedIndex(ofItem dataIndex: Int) -> Int? {
        guard dataIndex != liftedIndex else { return nil }
        var other = dataIndex
        if let liftedIndex, dataIndex > liftedIndex { other -= 1 }
        if let gapIndex, other >= gapIndex { return other + 1 }
        return other
    }
}

/// Where a collection's items are now. / 一個集合的項目現在的位置。
struct ReorderRegion {
    struct Item {
        /// Its index among the items that are not lifted. / 在未被拿起的項目之中的索引。
        var index: Int
        var id: AnyHashable
        var frame: ReorderRect
    }

    var bounds: ReorderRect
    var items: [Item]
    var gap: ReorderRect?
    var gapIndex: Int?
    /// The native list has not laid its rows out in the order it was last given.
    /// 原生清單尚未依最後給它的順序排好各列。
    var isStale = false

    enum Flow {
        case vertical
        case horizontal
        case grid
    }

    /// Which way the items follow each other. / 項目沿哪個方向排列。
    var flow: Flow {
        let frames = items.map(\.frame) + (gap.map { [$0] } ?? [])
        guard let first = frames.first, frames.count > 1 else { return .vertical }
        if frames.allSatisfy({ $0.overlaps(first, horizontally: true) }) { return .vertical }
        if frames.allSatisfy({ $0.overlaps(first, horizontally: false) }) { return .horizontal }
        return .grid
    }
}

enum ReorderPlacement {
    struct Target: Equatable {
        /// Index into the regions. / 區域的索引。
        var region: Int
        /// How many of its items that are not lifted come before the gap. / 空位之前有幾個未被拿起的項目。
        var gapIndex: Int
    }

    /// Where the gap goes for a pointer at `point`; `nil` keeps it where it is.
    ///
    /// The region nearest to the pointer takes the gap. Along a line, where it goes there
    /// depends on the pointer and on the items as they are without the gap, never on where
    /// the gap is now: a gap put wrongly for a moment, by positions that were not up to date,
    /// goes right again by itself, and one beside a taller item does not swap back and forth
    /// under a pointer that holds still. In a grid the gap takes the nearest item's cell.
    ///
    /// 指標位於 `point` 時空位該去哪裡;`nil` 表示留在原處。空位歸離指標最近的區域。沿著一條線排列時，它在該區域中的位置取決於指標，
    /// 以及各項目在沒有空位時的位置，絕不取決於空位現在在哪裡：因位置尚未更新而一時放錯的空位會自行回正，而位於較高項目旁的空位，
    /// 也不會在靜止的指標下來回交換。在格線中，空位取用最近項目的儲存格。
    static func target(for point: SIMD2<Double>, in regions: [ReorderRegion]) -> Target? {
        var best: (distance: Double, region: Int)?
        for (index, region) in regions.enumerated() {
            let frames = region.items.map(\.frame) + (region.gap.map { [$0] } ?? [])
            let distance = (frames.isEmpty ? [region.bounds] : frames)
                .map { $0.distance(to: point) }.min()!
            // At the same distance nothing changes. / 距離相同時什麼都不變。
            if best == nil || distance < best!.distance
                || (distance == best!.distance && region.gap != nil && regions[best!.region].gap == nil)
            {
                best = (distance, index)
            }
        }
        guard let index = best?.region else { return nil }
        let region = regions[index]
        let gapIndex: Int
        switch region.flow {
            case .vertical: gapIndex = self.gapIndex(for: point, in: region, along: \.y)
            case .horizontal: gapIndex = self.gapIndex(for: point, in: region, along: \.x)
            case .grid:
                guard let cell = cell(for: point, in: region) else { return nil }
                gapIndex = cell
        }
        return region.gapIndex == gapIndex ? nil : Target(region: index, gapIndex: gapIndex)
    }

    private static func gapIndex(
        for point: SIMD2<Double>, in region: ReorderRegion, along axis: KeyPath<SIMD2<Double>, Double>
    ) -> Int {
        // The gap moves an item after it by its own length and one spacing. Half of that,
        // on either side, is the same place among the items without the gap.
        // 空位把它之後的項目移動自己的長度加一個間距。往兩側各取其一半，對應到沒有空位時各項目之間的同一個位置。
        var half = 0.0
        if let gap = region.gap, let gapIndex = region.gapIndex {
            let start = gap.origin[keyPath: axis]
            let end = start + gap.size[keyPath: axis]
            var spacing = 0.0
            if let next = region.items.first(where: { $0.index == gapIndex }) {
                spacing = next.frame.origin[keyPath: axis] - end
            } else if let last = region.items.first(where: { $0.index == gapIndex - 1 }) {
                spacing = start - last.frame.origin[keyPath: axis] - last.frame.size[keyPath: axis]
            }
            half = (end - start + max(0, spacing)) / 2
        }
        for item in region.items {
            let isPastGap = item.index >= region.gapIndex ?? 0
            let middle = item.frame.middle[keyPath: axis] + (isPastGap ? -half : half)
            if point[keyPath: axis] < middle { return item.index }
        }
        return region.items.last.map { $0.index + 1 } ?? 0
    }

    private static func cell(for point: SIMD2<Double>, in region: ReorderRegion) -> Int? {
        guard
            let item = region.items.min(by: {
                $0.frame.distance(to: point) < $1.frame.distance(to: point)
            })
        else { return nil }
        guard let gapIndex = region.gapIndex else {
            return item.index + (point.x > item.frame.middle.x ? 1 : 0)
        }
        guard item.frame.distance(to: point) == 0 else { return nil }
        return item.index + (gapIndex <= item.index ? 1 : 0)
    }
}

/// How fast a scroll view moves while an item is dragged near its edge. Shared by
/// the backends that implement ``BackendFeatures/ReorderGestures``.
///
/// 項目被拖到捲動視圖邊緣附近時，捲動視圖移動得多快。由實作 ``BackendFeatures/ReorderGestures`` 的 backend 共用。
@_spi(Backends)
public enum ReorderAutoScroll {
    /// The most a scroll view moves for one call, in points; calls come 60 times a second.
    /// 每次呼叫捲動視圖最多移動多少點；每秒呼叫 60 次。
    public static let maximumStep = 10.0

    /// How far to scroll along one axis: negative towards the start, `0` away from the edges.
    /// 沿一個軸要捲動多遠：負值朝向起點，遠離邊緣時為 `0`。
    ///
    /// - Parameters:
    ///   - position: The pointer, from the viewport's start. / 指標，自 viewport 起點算起。
    ///   - length: The viewport's length. / viewport 的長度。
    public static func step(at position: Double, in length: Double) -> Double {
        let zone = min(44, length / 4)
        guard zone > 0 else { return 0 }
        if position < zone {
            return -max(1, maximumStep * min(1, (zone - position) / zone)).rounded()
        }
        if position > length - zone {
            return max(1, maximumStep * min(1, (position - (length - zone)) / zone)).rounded()
        }
        return 0
    }
}
