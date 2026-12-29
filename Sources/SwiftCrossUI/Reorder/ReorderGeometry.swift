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
    /// The item nearest to the pointer decides. Along a line the gap changes sides
    /// once the pointer is past the item's middle, so an item taller than the lifted
    /// one does not swap back and forth under a pointer that holds still. In a grid
    /// the gap takes the item's cell.
    ///
    /// 指標位於 `point` 時空位該去哪裡;`nil` 表示留在原處。由離指標最近的項目決定。沿著一條線排列時，指標越過該項目的中點之後空位
    /// 才換邊，所以比被拿起的項目更高的項目，不會在靜止的指標下來回交換。在格線中，空位取用該項目的儲存格。
    static func target(for point: SIMD2<Double>, in regions: [ReorderRegion]) -> Target? {
        var best: (distance: Double, target: Target?)?
        func consider(_ distance: Double, _ target: Target?) {
            if best == nil || distance < best!.distance { best = (distance, target) }
        }

        // The gaps first: at the same distance, nothing changes. / 先看空位：距離相同時什麼都不變。
        for region in regions {
            if let gap = region.gap { consider(gap.distance(to: point), nil) }
        }
        for (regionIndex, region) in regions.enumerated() {
            if region.items.isEmpty, region.gap == nil {
                consider(region.bounds.distance(to: point), Target(region: regionIndex, gapIndex: 0))
            }
            let flow = region.flow
            for item in region.items {
                let distance = item.frame.distance(to: point)
                if let best, distance >= best.distance { continue }
                let isAfter: Bool
                switch flow {
                    case .vertical:
                        isAfter = point.y > item.frame.middle.y
                    case .horizontal:
                        isAfter = point.x > item.frame.middle.x
                    case .grid:
                        if let gapIndex = region.gapIndex {
                            guard distance == 0 else {
                                consider(distance, nil)
                                continue
                            }
                            isAfter = gapIndex <= item.index
                        } else {
                            isAfter = point.x > item.frame.middle.x
                        }
                }
                consider(
                    distance,
                    Target(region: regionIndex, gapIndex: item.index + (isAfter ? 1 : 0))
                )
            }
        }
        guard let target = best?.target else { return nil }
        return regions[target.region].gapIndex == target.gapIndex ? nil : target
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
