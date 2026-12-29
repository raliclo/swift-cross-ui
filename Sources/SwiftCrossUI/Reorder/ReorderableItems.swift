/// What a ``ForEach`` marked ``DynamicViewContent/reorderable()`` keeps for a drag:
/// where it put its items, and which of them are out of its container.
///
/// The lifted item's widget is taken out of the container and an empty one stands in
/// the gap, wherever that is, so the layout around them is the one the parent asked
/// for: a stack, or a grid.
///
/// 標記為 ``DynamicViewContent/reorderable()`` 的 ``ForEach`` 為拖動保存的東西：它把項目放在哪裡，以及哪些項目不在它的容器中。被拿起項目的
/// widget 會從容器中取出，空位處(不論在哪裡)則放一個空的 widget,因此周圍的排版仍是父層所要求的那一種:stack 或格線。
@MainActor
final class ReorderableItems: ReorderCollection {
    private struct Placement {
        /// `nil` for the gap. / 空位為 `nil`。
        var id: AnyHashable?
        var position = SIMD2<Int>.zero
        var size = SIMD2<Int>.zero
    }

    private(set) weak var controller: ReorderController?
    private(set) var reorderCollectionID: AnyHashable = ReorderableSingleCollectionIdentifier()
    private(set) var reorderItemIDs: [AnyHashable] = []
    var reorderIsList: Bool { false }

    /// For the layout being computed. / 供正在計算的排版使用。
    private(set) var arrangement = ReorderArrangement(count: 0)
    /// What the container holds. / 容器目前所裝的。
    private var committed = ReorderArrangement(count: 0)
    private var liftedWidget: AnyWidget?
    private var gapWidget: AnyWidget?
    private var gapSize = SIMD2<Int>.zero
    private var resizeGap: ((SIMD2<Int>) -> Void)?

    private var placements: [Placement] = []
    private var containerSize = SIMD2<Int>.zero
    private var origin: () -> SIMD2<Double>? = { nil }
    private var snapshot: (AnyHashable) -> WidgetSnapshot? = { _ in nil }
    private let slide = ReorderSlide()

    /// Before a layout. / 排版之前。
    func update(controller: ReorderController?, collectionID: AnyHashable, ids: [AnyHashable]) {
        self.controller = controller
        reorderCollectionID = collectionID
        if ids != reorderItemIDs {
            reorderItemIDs = ids
            controller?.dataChanged()
        }
        arrangement =
            controller?.arrangement(of: collectionID, ids: ids) ?? ReorderArrangement(count: ids.count)
        gapSize = controller?.preview?.size ?? .zero
    }

    /// The children to lay out, in the order they are shown, noting where they go.
    /// 要排版的子元件，依顯示順序，並記下它們的去處。
    func arranged(_ children: [LayoutSystem.LayoutableChild]) -> [LayoutSystem.LayoutableChild] {
        guard children.count == arrangement.count else { return children }
        return (0..<arrangement.displayedCount).map { displayed in
            let child: LayoutSystem.LayoutableChild
            switch arrangement.entry(at: displayed) {
                case .item(let index):
                    child = children[index]
                case .gap:
                    let size = gapSize
                    let layout = ViewLayoutResult.leafView(
                        size: ViewSize(Double(size.x), Double(size.y))
                    )
                    child = LayoutSystem.LayoutableChild(
                        computeLayout: { _, _ in layout },
                        commit: { [weak self] in
                            self?.resizeGap?(size)
                            return layout
                        }
                    )
            }
            var recording = LayoutSystem.LayoutableChild(
                computeLayout: { child.computeLayout(proposedSize: $0, environment: $1) },
                commit: { [weak self] in
                    let result = child.commit()
                    self?.note(displayed) { $0.size = result.size.vector }
                    return result
                },
                tag: child.tag
            )
            recording.onPosition = { [weak self] position in
                child.onPosition?(position)
                self?.note(displayed) { $0.position = position }
            }
            return recording
        }
    }

    private func note(_ displayed: Int, _ change: (inout Placement) -> Void) {
        guard placements.indices.contains(displayed) else { return }
        change(&placements[displayed])
    }

    // MARK: The container / 容器

    /// Whether the container has to change before the children are committed.
    /// 子元件 commit 之前，容器是否需要改變。
    func needsRearranging(hasChanges: Bool) -> Bool {
        hasChanges ? !(committed.isPlain && arrangement.isPlain) : committed != arrangement
    }

    /// Puts the container back in the data's order, which queued changes are written for.
    /// 把容器恢復成資料的順序，佇列中的變更就是依它寫成的。
    func restore<Backend: BaseAppBackend>(_ container: Backend.Widget, backend: Backend) {
        if let gapIndex = committed.gapIndex {
            backend.remove(childAt: gapIndex, from: container)
        }
        if let liftedIndex = committed.liftedIndex, let liftedWidget {
            backend.insert(liftedWidget.into(), into: container, at: liftedIndex)
        }
        liftedWidget = nil
        committed = ReorderArrangement(count: committed.count)
    }

    /// Takes the lifted item out and puts the gap in. / 取出被拿起的項目並放入空位。
    func rearrange<Backend: BaseAppBackend>(
        _ container: Backend.Widget, widget: (Int) -> AnyWidget, backend: Backend
    ) {
        if let liftedIndex = arrangement.liftedIndex {
            liftedWidget = widget(liftedIndex)
            backend.remove(childAt: liftedIndex, from: container)
        }
        if let gapIndex = arrangement.gapIndex {
            let gap = gapWidget ?? AnyWidget(backend.createContainer())
            gapWidget = gap
            resizeGap = { backend.setSize(of: gap.into(), to: $0) }
            backend.insert(gap.into(), into: container, at: gapIndex)
            backend.show(widget: gap.into())
        }
        committed = arrangement
    }

    /// Before the children are committed and placed. / 子元件 commit 與放置之前。
    func beginPlacing() {
        placements = (0..<arrangement.displayedCount).map { displayed in
            switch arrangement.entry(at: displayed) {
                case .item(let index): Placement(id: reorderItemIDs[index])
                case .gap: Placement(id: nil)
            }
        }
    }

    /// After the children are placed. / 子元件放置之後。
    func endPlacing<Backend: BaseAppBackend>(
        _ container: Backend.Widget,
        size: SIMD2<Int>,
        widget: @escaping (AnyHashable) -> AnyWidget?,
        backend: Backend
    ) {
        containerSize = size
        origin = { ReorderBackend.origin(of: container, backend: backend) }
        snapshot = { id in
            widget(id).flatMap { ReorderBackend.snapshot(of: $0.into(), backend: backend) }
        }
        controller?.register(self)
        slide.commit(
            placements.map { ($0.id, $0.position) },
            animated: controller?.preview != nil || slide.isActive,
            isActive: controller?.preview != nil
        ) { index, position in
            backend.setPosition(ofChildAt: index, in: container, to: position)
        }
    }

    // MARK: ReorderCollection

    func reorderRegion() -> ReorderRegion? {
        guard let origin = origin() else { return nil }
        func frame(_ placement: Placement) -> ReorderRect {
            ReorderRect(
                origin: origin + SIMD2(Double(placement.position.x), Double(placement.position.y)),
                size: SIMD2(Double(placement.size.x), Double(placement.size.y))
            )
        }
        var items: [ReorderRegion.Item] = []
        var gap: ReorderRect?
        for placement in placements {
            if let id = placement.id {
                items.append(.init(index: items.count, id: id, frame: frame(placement)))
            } else {
                gap = frame(placement)
            }
        }
        return ReorderRegion(
            bounds: ReorderRect(
                origin: origin,
                size: SIMD2(Double(containerSize.x), Double(containerSize.y))
            ),
            items: items,
            gap: gap,
            gapIndex: committed.gapIndex
        )
    }

    func reorderSnapshot(of id: AnyHashable) -> WidgetSnapshot? {
        snapshot(id)
    }
}

/// Moves items to their new places over about an eighth of a second, when the gap moves.
/// 空位移動時，以約八分之一秒把項目移到新的位置。
@MainActor
final class ReorderSlide {
    /// Whether the last commit was part of a drag. / 上一次 commit 是否屬於拖動。
    private(set) var isActive = false
    /// Where each item was last drawn; the gap is not drawn. / 每個項目上次被畫在哪裡；空位不會被畫出。
    private var drawn: [AnyHashable: SIMD2<Int>] = [:]
    private var animation: Task<Void, Never>?

    deinit {
        animation?.cancel()
    }

    func commit(
        _ items: [(id: AnyHashable?, position: SIMD2<Int>)],
        animated: Bool,
        isActive: Bool,
        setPosition: @escaping (Int, SIMD2<Int>) -> Void
    ) {
        self.isActive = isActive
        animation?.cancel()
        animation = nil
        let previous = drawn
        drawn = [:]
        var moves: [(index: Int, id: AnyHashable, from: SIMD2<Int>, to: SIMD2<Int>)] = []
        for (index, item) in items.enumerated() {
            guard let id = item.id else { continue }
            drawn[id] = item.position
            guard animated, let from = previous[id], from != item.position else { continue }
            moves.append((index, id, from, item.position))
            drawn[id] = from
            setPosition(index, from)
        }
        guard !moves.isEmpty else { return }
        let steps = 8
        animation = Task { [weak self] in
            for step in 1...steps {
                try? await Task.sleep(nanoseconds: 16_000_000)
                guard !Task.isCancelled, let self else { return }
                let rest = 1 - Double(step) / Double(steps)
                let eased = 1 - rest * rest
                for move in moves {
                    let distance = SIMD2(
                        Double(move.to.x - move.from.x), Double(move.to.y - move.from.y)
                    ) * eased
                    let position = move.from
                        &+ SIMD2(Int(distance.x.rounded()), Int(distance.y.rounded()))
                    self.drawn[move.id] = position
                    setPosition(move.index, position)
                }
            }
        }
    }
}
