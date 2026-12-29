import Foundation

/// What a ``List`` keeps for a reordering drag. The list's native control shows the rows
/// of the ``ReorderArrangement``, one of which is an empty row where the lifted one would
/// land.
///
/// ``List`` 為重新排序的拖動保存的東西。清單的原生控制項顯示 ``ReorderArrangement`` 的各列，其中一列是空的，位於被拿起的列會落下之處。
@MainActor
final class ListReordering: ReorderCollection {
    /// A row that is on screen now. / 目前在螢幕上的一列。
    struct Row {
        var displayedIndex: Int
        var id: AnyHashable?
        var frame: ReorderRect
    }

    /// For ``DynamicViewContent/onMove(perform:)``, where the list is its own container.
    /// 供 ``DynamicViewContent/onMove(perform:)`` 使用，此時清單就是自己的容器。
    let ownController = ReorderController()
    var host: (any AnyReorderHost)?

    private(set) weak var controller: ReorderController?
    private(set) var reorderCollectionID: AnyHashable = ReorderableSingleCollectionIdentifier()
    private(set) var reorderItemIDs: [AnyHashable] = []
    private(set) var arrangement = ReorderArrangement(count: 0)
    private(set) var gapHeight = 0
    /// The gap's row. / 空位的那一列。
    var gapWidget: AnyWidget?
    /// Set when the list is committed. / 清單 commit 時設定。
    var visibleRows: () -> (bounds: ReorderRect, rows: [Row])? = { nil }
    var snapshot: (AnyHashable) -> WidgetSnapshot? = { _ in nil }

    var reorderIsList: Bool { true }
    var liftedID: AnyHashable? {
        arrangement.liftedIndex.map { reorderItemIDs[$0] }
    }

    func update(controller: ReorderController?, collectionID: AnyHashable, ids: [AnyHashable]) {
        self.controller = controller
        reorderCollectionID = collectionID
        if ids != reorderItemIDs {
            reorderItemIDs = ids
            controller?.dataChanged()
        }
        arrangement =
            controller?.arrangement(of: collectionID, ids: ids) ?? ReorderArrangement(count: ids.count)
        gapHeight = controller?.preview?.size.y ?? 0
    }

    func reorderRegion() -> ReorderRegion? {
        guard let (bounds, rows) = visibleRows() else { return nil }
        var items: [ReorderRegion.Item] = []
        var gap: ReorderRect?
        for row in rows where row.frame.overlaps(bounds, horizontally: false) {
            guard let id = row.id else {
                gap = row.frame
                continue
            }
            var index = row.displayedIndex
            if let gapIndex = arrangement.gapIndex, index > gapIndex { index -= 1 }
            items.append(.init(index: index, id: id, frame: row.frame))
        }
        // Rows the control has not made yet are not an empty list.
        // 控制項尚未建立的列，不等於清單是空的。
        if items.isEmpty, gap == nil, arrangement.displayedCount > 0 { return nil }
        // Only the visible ones: a control keeps rows it made ahead wherever it likes.
        // 只看可見的列：控制項預先建立的列放在哪裡由它自己決定。
        let tops = rows.filter { $0.frame.overlaps(bounds, horizontally: false) }
            .sorted { $0.displayedIndex < $1.displayedIndex }.map(\.frame.origin.y)
        return ReorderRegion(
            bounds: bounds,
            items: items.sorted { $0.index < $1.index },
            gap: gap,
            gapIndex: arrangement.gapIndex,
            isStale: zip(tops, tops.dropFirst()).contains { $0 >= $1 }
        )
    }

    func reorderSnapshot(of id: AnyHashable) -> WidgetSnapshot? {
        snapshot(id)
    }
}

/// The surface under the picture of a lifted list row. A row's own background belongs to
/// the list, so without it the picture would be text over the rows below.
///
/// 被拿起的清單列之圖像底下的底面。列的背景屬於清單，所以若沒有它，圖像就會是疊在下方各列之上的文字。
enum ReorderPlatter {
    /// - Parameters:
    ///   - row: The row's content, premultiplied. / 列的內容，已預乘。
    ///   - rowSize: The content's size in points. / 內容的尺寸，單位為點。
    ///   - inset: Where the content is in the row. / 內容在列中的位置。
    ///   - size: The whole row's size in points. / 整列的尺寸，單位為點。
    ///   - windowScale: The window's pixels per point, where the backend tells it. / 視窗每點的像素數，由 backend 提供時。
    static func picture(
        of row: WidgetSnapshot,
        rowSize: SIMD2<Int>,
        inset: SIMD2<Int>,
        size: SIMD2<Int>,
        windowScale: Double,
        isDark: Bool
    ) -> WidgetSnapshot {
        guard rowSize.x > 0, rowSize.y > 0, row.width > 0, row.height > 0 else { return row }
        // The row can be narrower than the list proposed, by a scroller; the window's scale is exact.
        // 列可能因捲軸而比清單所提議的窄；視窗的縮放才是準確的。
        let measured = Double(row.width) / Double(rowSize.x)
        let scale = abs(measured / windowScale - 1) < 0.2 ? windowScale : measured
        let width = max(1, Int((Double(size.x) * scale).rounded()))
        let height = max(1, Int((Double(size.y) * scale).rounded()))
        let left = Int((Double(inset.x) * scale).rounded())
        let top = Int((Double(inset.y) * scale).rounded())
        let background: UInt8 = isDark ? 58 : 250
        let border: UInt8 = isDark ? 110 : 190
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                let isEdge = x == 0 || y == 0 || x == width - 1 || y == height - 1
                let base = UInt32(isEdge ? border : background)
                let sourceX = x - left
                let sourceY = y - top
                var source = SIMD4<UInt32>.zero
                if sourceX >= 0, sourceY >= 0, sourceX < row.width, sourceY < row.height {
                    let sourceOffset = (sourceY * row.width + sourceX) * 4
                    for channel in 0..<4 {
                        source[channel] = UInt32(row.rgbaData[sourceOffset + channel])
                    }
                }
                for channel in 0..<3 {
                    pixels[offset + channel] = UInt8(
                        min(255, source[channel] + base * (255 - source[3]) / 255)
                    )
                }
            }
        }
        return WidgetSnapshot(width: width, height: height, rgbaData: pixels)
    }
}
