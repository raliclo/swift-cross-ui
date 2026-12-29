/// One collection of reorderable items on screen: a ``ForEach``'s container or a ``List``.
/// 螢幕上的一個可重新排序的集合：一個 ``ForEach`` 的容器，或一個 ``List``。
@MainActor
protocol ReorderCollection: AnyObject {
    var reorderCollectionID: AnyHashable { get }
    /// Every item's identifier, in the data's order. / 每個項目的識別碼，依資料的順序。
    var reorderItemIDs: [AnyHashable] { get }
    /// Whether the items scroll up and down inside the collection itself, where a sideways
    /// drag is a row's own (its swipe actions).
    /// 項目是否在集合本身之內上下捲動；在那裡，橫向的拖動歸該列自己所有(滑動動作)。
    var reorderIsList: Bool { get }
    /// Where the items are, in the window; `nil` when that is not known yet.
    /// 項目在視窗中的位置；尚不知道時為 `nil`。
    func reorderRegion() -> ReorderRegion?
    func reorderSnapshot(of id: AnyHashable) -> WidgetSnapshot?
}

/// Places the picture of the lifted item, and knows where the pointer's coordinates start.
/// 放置被拿起項目的圖像，並知道指標座標的起點。
@MainActor
protocol AnyReorderHost: AnyObject {
    /// The gesture target's origin in the window. / 手勢目標在視窗中的原點。
    var originInWindow: SIMD2<Double>? { get }
    func showPicture(_ snapshot: WidgetSnapshot?, size: SIMD2<Int>, at position: SIMD2<Double>)
    func movePicture(to position: SIMD2<Double>)
    func hidePicture()
    func scroll(at location: SIMD2<Double>) -> SIMD2<Double>?
}

/// A reordering drag in one container, from lifting an item to dropping it.
///
/// While an item is lifted the data is not touched: each collection shows itself in
/// the ``ReorderArrangement`` this gives it, and the move is reported once, on the drop.
///
/// 一個容器中的一次重新排序拖動，從拿起項目到放下。項目被拿起時資料不會被更動：每個集合以這裡給它的 ``ReorderArrangement`` 顯示
/// 自己，而移動只在放下時回報一次。
@MainActor
final class ReorderController {
    /// What the collections show during the drag. / 拖動期間各集合顯示的內容。
    struct Preview: Equatable {
        var lifted: AnyHashable
        var source: AnyHashable
        var destination: AnyHashable
        var gapIndex: Int
        /// The lifted item's size, which the gap has too. / 被拿起項目的尺寸，空位也是這個尺寸。
        var size: SIMD2<Int>
        /// Dropped, and shown as dropped until the data has caught up.
        /// 已放下，並以放下後的樣子顯示，直到資料跟上。
        var isSettling = false
    }

    struct Move: Equatable {
        var item: AnyHashable
        var source: AnyHashable
        var destination: AnyHashable
        /// The item to go in front of; `nil` for the end. / 要排在哪個項目之前;`nil` 表示最後。
        var before: AnyHashable?
        /// The item's index in its collection's data. / 項目在其集合資料中的索引。
        var sourceIndex: Int
        /// How many of the destination's other items come before it. / 目的地中有幾個其他項目在它之前。
        var gapIndex: Int
    }

    private struct Drag {
        var id: AnyHashable
        var source: AnyHashable
        var sourceIndex: Int
        var size: SIMD2<Int>
        /// Where in the item the pointer took it. / 指標抓住項目的哪個位置。
        var grab: SIMD2<Double>
        var pointer: SIMD2<Double>
    }

    private final class WeakCollection {
        weak var value: (any ReorderCollection)?
        init(_ value: any ReorderCollection) { self.value = value }
    }

    private(set) var preview: Preview?
    weak var host: (any AnyReorderHost)?
    var isEnabled = true
    /// Whether an identifier is one of the items this container moves. / 某識別碼是否屬於此容器所移動的項目。
    var accepts: (_ item: AnyHashable, _ collection: AnyHashable) -> Bool = { _, _ in true }
    var onMove: (Move) -> Void = { _ in }
    /// Lays the container out again, without evaluating a body. / 重新排版容器，不求值 body。
    var relayout: () -> Void = {}

    private var collections: [WeakCollection] = []
    private var drag: Drag?
    private var isLifting = false
    private var endAfterLifting: Bool?
    private var loop: Task<Void, Never>?
    /// How many more ticks the pointer is looked at although it did not move: positions
    /// in a native list are the last layout's for a frame after a change.
    /// 指標雖未移動，仍要再看幾次：原生清單在改變之後的一幀內，位置仍是上一次排版的。
    private var ticksToEvaluate = 0
    private var settlingTicks = 0
    private var lastScroll: ContinuousClock.Instant?
    /// How many times in a row a native list was not laid out yet. / 原生清單連續幾次尚未排好。
    private var staleTicks = 0
    /// How long a drop has waited for a native list to be laid out; `nil` before a drop.
    /// 放下之後等待原生清單排版多久了；放下之前為 `nil`。
    private var dropTicks: Int?

    /// How long a dropped item waits for the data before the collections show it again.
    /// 被放下的項目等待資料多久，之後各集合才重新照資料顯示。
    private static let settlingTickLimit = 8
    /// For a native list that lays its rows out some frames after a change.
    /// 供在改變之後數幀才排好各列的原生清單使用。
    private static let layoutTickLimit = 10

    deinit {
        loop?.cancel()
    }

    func register(_ collection: any ReorderCollection) {
        collections.removeAll { $0.value == nil }
        guard !collections.contains(where: { $0.value === collection }) else { return }
        collections.append(WeakCollection(collection))
    }

    /// How the collection with this identifier shows its items now.
    /// 具有此識別碼的集合現在如何顯示它的項目。
    func arrangement(of collectionID: AnyHashable, ids: [AnyHashable]) -> ReorderArrangement {
        var arrangement = ReorderArrangement(count: ids.count)
        guard let preview else { return arrangement }
        // Once dropped, the item can be in the destination's data already.
        // 放下之後，項目可能已經在目的地的資料中。
        if collectionID == preview.source || (preview.isSettling && collectionID == preview.destination) {
            arrangement.liftedIndex = ids.firstIndex(of: preview.lifted)
        }
        if collectionID == preview.destination {
            arrangement.gapIndex = min(preview.gapIndex, arrangement.othersCount)
        }
        return arrangement
    }

    /// A collection has new data; after a drop, that is what the preview waited for.
    /// 某個集合有了新資料；放下之後，預覽等的就是它。
    func dataChanged() {
        if preview?.isSettling == true { settlingTicks = Self.settlingTickLimit }
    }

    // MARK: The pointer / 指標

    /// Whether there is an item at `location` to lift, `translation` after the press.
    /// `location` 是否有可拿起的項目；指標在按下之後移動了 `translation`。
    func begin(at location: SIMD2<Double>, translation: SIMD2<Double>) -> Bool {
        guard isEnabled, let origin = host?.originInWindow else { return false }
        if preview != nil || drag != nil { finish() }
        let point = origin + location
        for collection in collections.compactMap(\.value) {
            if collection.reorderIsList, abs(translation.x) > abs(translation.y) { continue }
            guard let region = collection.reorderRegion(), region.bounds.contains(point),
                let item = region.items.first(where: { $0.frame.contains(point) }),
                accepts(item.id, collection.reorderCollectionID),
                let index = collection.reorderItemIDs.firstIndex(of: item.id)
            else { continue }
            drag = Drag(
                id: item.id,
                source: collection.reorderCollectionID,
                sourceIndex: index,
                size: SIMD2(Int(item.frame.size.x), Int(item.frame.size.y)),
                grab: point - item.frame.origin,
                pointer: location + translation
            )
            start()
            return true
        }
        return false
    }

    func move(to location: SIMD2<Double>) {
        guard drag != nil, preview?.isSettling != true, dropTicks == nil else { return }
        drag?.pointer = location
        guard preview != nil else { return }
        placePicture()
        evaluate()
    }

    func end(cancelled: Bool) {
        guard let drag, preview?.isSettling != true, dropTicks == nil || cancelled else { return }
        guard !isLifting else {
            endAfterLifting = cancelled
            return
        }
        if cancelled {
            finish()
            return
        }
        // Released before the first tick: nothing was shown yet, and it still moves.
        // 在第一次 tick 之前就放開：什麼都還沒顯示，但仍要移動。
        if preview == nil { showPreview(of: drag) }
        if evaluate() { drop(drag) } else { dropTicks = 0 }
    }

    // MARK: The drag / 拖動

    private func start() {
        ticksToEvaluate = 0
        settlingTicks = 0
        staleTicks = 0
        lastScroll = nil
        dropTicks = nil
        loop?.cancel()
        // The item is lifted here and not in the pointer's event: WinUI reads a widget's
        // pixels by running its message loop, which an event handler must not do.
        // 項目在這裡被拿起，而不是在指標事件中:WinUI 讀取 widget 的像素時會跑它的訊息迴圈，而事件 handler 不可以這麼做。
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.tick() else { return }
                try? await Task.sleep(nanoseconds: 16_000_000)
            }
        }
    }

    /// One frame of the drag. Returns whether there is another. / 拖動的一幀。回傳是否還有下一幀。
    func tick() -> Bool {
        guard let drag, !isLifting else { return drag != nil }
        guard let preview else {
            lift(drag)
            return self.drag != nil
        }
        if preview.isSettling {
            settlingTicks += 1
            if settlingTicks > Self.settlingTickLimit { finish() }
            return self.drag != nil
        }
        // The lifted item has left the data. / 被拿起的項目已離開資料。
        guard collection(drag.source)?.reorderItemIDs.contains(drag.id) == true else {
            finish()
            return false
        }
        if let waited = dropTicks {
            dropTicks = waited + 1
            if evaluate() || waited >= Self.layoutTickLimit { drop(drag) }
            return self.drag != nil
        }
        // As many steps as 60 a second would have been since the last tick, so a busy machine
        // scrolls as far, only less smoothly.
        // 補上自上次 tick 以來以每秒 60 次計算的步數，因此忙碌的機器也捲動得一樣遠，只是比較不順。
        let now = ContinuousClock.now
        let elapsed = (now - (lastScroll ?? now)) / .milliseconds(1)
        lastScroll = now
        var scrolled: SIMD2<Double>?
        for _ in 0..<min(8, max(1, Int((elapsed * 60 / 1000).rounded()))) {
            guard let pointer = host?.scroll(at: scrolled ?? drag.pointer) else { break }
            scrolled = pointer
        }
        if let scrolled {
            self.drag?.pointer = scrolled
            placePicture()
            ticksToEvaluate = Self.layoutTickLimit
        }
        if ticksToEvaluate > 0 {
            ticksToEvaluate -= 1
            evaluate()
        }
        return true
    }

    private func lift(_ drag: Drag) {
        isLifting = true
        let snapshot = collection(drag.source)?.reorderSnapshot(of: drag.id)
        isLifting = false
        guard let current = self.drag, current.id == drag.id else { return }
        host?.showPicture(snapshot, size: drag.size, at: current.pointer - drag.grab)
        showPreview(of: drag)
        evaluate()
        if let cancelled = endAfterLifting {
            endAfterLifting = nil
            end(cancelled: cancelled)
        }
    }

    private func showPreview(of drag: Drag) {
        preview = Preview(
            lifted: drag.id,
            source: drag.source,
            destination: drag.source,
            gapIndex: drag.sourceIndex,
            size: drag.size
        )
        relayout()
    }

    private func placePicture() {
        guard let drag else { return }
        host?.movePicture(to: drag.pointer - drag.grab)
    }

    /// Moves the gap to where the pointer is. Returns `false` when a native list has yet to
    /// lay its rows out, so where they are says nothing.
    /// 把空位移到指標所在之處。原生清單尚未排好各列時回傳 `false`,此時它們的位置沒有意義。
    @discardableResult
    private func evaluate() -> Bool {
        guard let drag, preview?.isSettling == false, let origin = host?.originInWindow else { return true }
        let placed = collections.compactMap(\.value).compactMap { collection in
            collection.reorderRegion().map { (id: collection.reorderCollectionID, region: $0) }
        }.filter { accepts(drag.id, $0.id) }
        if placed.contains(where: { $0.region.isStale }) {
            staleTicks += 1
            // Not for ever: a list that never looks in order is taken as it is.
            // 不會一直等：永遠看起來沒有排好的清單，就照它現在的樣子處理。
            if staleTicks <= Self.layoutTickLimit {
                ticksToEvaluate = Self.layoutTickLimit
                return false
            }
        } else {
            staleTicks = 0
        }
        guard
            let target = ReorderPlacement.target(
                for: origin + drag.pointer, in: placed.map(\.region)
            )
        else { return true }
        preview?.destination = placed[target.region].id
        preview?.gapIndex = target.gapIndex
        if placed.contains(where: { $0.region.flow != .grid }) { ticksToEvaluate = Self.layoutTickLimit }
        relayout()
        return true
    }

    private func drop(_ drag: Drag) {
        guard let preview, let destination = collection(preview.destination) else {
            finish()
            return
        }
        guard preview.destination != drag.source || preview.gapIndex != drag.sourceIndex else {
            finish()
            return
        }
        let others = destination.reorderItemIDs.filter {
            preview.destination != drag.source || $0 != drag.id
        }
        if let origin = host?.originInWindow, let gap = destination.reorderRegion()?.gap {
            host?.movePicture(to: gap.origin - origin)
        }
        // Shown as dropped until the data has caught up, so the old order is never drawn.
        // 以放下後的樣子顯示，直到資料跟上，所以舊的順序永遠不會被畫出來。
        self.preview?.isSettling = true
        settlingTicks = 0
        onMove(
            Move(
                item: drag.id,
                source: drag.source,
                destination: preview.destination,
                before: others.indices.contains(preview.gapIndex) ? others[preview.gapIndex] : nil,
                sourceIndex: drag.sourceIndex,
                gapIndex: preview.gapIndex
            )
        )
    }

    /// Shows the collections as their data is, and forgets the drag.
    /// 照資料顯示各集合，並忘掉這次拖動。
    func finish() {
        loop?.cancel()
        loop = nil
        drag = nil
        endAfterLifting = nil
        dropTicks = nil
        let hadPreview = preview != nil
        preview = nil
        host?.hidePicture()
        if hadPreview { relayout() }
    }

    private func collection(_ id: AnyHashable) -> (any ReorderCollection)? {
        collections.lazy.compactMap(\.value).first { $0.reorderCollectionID == id }
    }
}
