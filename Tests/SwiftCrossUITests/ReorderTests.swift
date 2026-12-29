@_spi(Backends) import DummyBackend
import Foundation
import Testing

@testable @_spi(Backends) import SwiftCrossUI

/// reorderable(), reorderContainer(for:isEnabled:move:) and onMove(perform:): what a drag
/// shows while it lasts, and what it reports when it ends.
/// reorderable()、reorderContainer(for:isEnabled:move:) 與 onMove(perform:):拖動期間顯示什麼，結束時回報什麼。
@MainActor
struct ReorderTests {
    struct Item: Identifiable, Equatable {
        var id: String
    }

    // MARK: Arrangement / 排列

    @Test("The gap stands in for the lifted item, wherever it is")
    func arrangement() {
        var arrangement = ReorderArrangement(count: 4, liftedIndex: 1, gapIndex: 1)
        func entries() -> [ReorderArrangement.Entry] {
            (0..<arrangement.displayedCount).map(arrangement.entry(at:))
        }
        #expect(entries() == [.item(0), .gap, .item(2), .item(3)])
        arrangement.gapIndex = 3
        #expect(entries() == [.item(0), .item(2), .item(3), .gap])
        #expect((0..<4).map(arrangement.displayedIndex(ofItem:)) == [0, nil, 1, 2])
        arrangement.gapIndex = nil
        #expect(entries() == [.item(0), .item(2), .item(3)])
        arrangement = ReorderArrangement(count: 2, liftedIndex: nil, gapIndex: 0)
        #expect(entries() == [.gap, .item(0), .item(1)])
        #expect((0..<2).map(arrangement.displayedIndex(ofItem:)) == [1, 2])
    }

    @Test("Offsets are counted before anything is moved")
    func moveOffsets() {
        func moved(_ source: IndexSet, _ destination: Int) -> [Int] {
            var values = [0, 1, 2, 3, 4]
            values.move(fromOffsets: source, toOffset: destination)
            return values
        }
        #expect(moved([0], 3) == [1, 2, 0, 3, 4])
        #expect(moved([3], 1) == [0, 3, 1, 2, 4])
        #expect(moved([0], 5) == [1, 2, 3, 4, 0])
        #expect(moved([1, 3], 0) == [1, 3, 0, 2, 4])
        #expect(moved([2], 2) == [0, 1, 2, 3, 4])
        #expect(moved([2], 3) == [0, 1, 2, 3, 4])
    }

    // MARK: Placement / 位置

    func region(_ frames: [(Double, Double, Double, Double)], gapIndex: Int? = nil) -> ReorderRegion {
        var items: [ReorderRegion.Item] = []
        var gap: ReorderRect?
        for (index, frame) in frames.enumerated() {
            let rect = ReorderRect(origin: SIMD2(frame.0, frame.1), size: SIMD2(frame.2, frame.3))
            if index == gapIndex { gap = rect } else {
                items.append(.init(index: items.count, id: AnyHashable(index), frame: rect))
            }
        }
        return ReorderRegion(
            bounds: ReorderRect(origin: .zero, size: SIMD2(100, 100)),
            items: items, gap: gap, gapIndex: gapIndex
        )
    }

    @Test("Along a line the gap goes where the pointer would be among the items without it")
    func placementInLine() {
        // A short lifted item above a tall one. / 較矮的被拿起項目，下方是較高的項目。
        let column = region([(0, 0, 50, 20), (0, 20, 50, 60)], gapIndex: 0)
        #expect(ReorderPlacement.target(for: SIMD2(10, 10), in: [column]) == nil)
        #expect(ReorderPlacement.target(for: SIMD2(10, 39), in: [column]) == nil)
        #expect(
            ReorderPlacement.target(for: SIMD2(10, 55), in: [column])
                == .init(region: 0, gapIndex: 1)
        )
        let row = region([(0, 0, 20, 20), (20, 0, 20, 20), (40, 0, 20, 20)], gapIndex: 2)
        #expect(
            ReorderPlacement.target(for: SIMD2(12, 10), in: [row]) == .init(region: 0, gapIndex: 0)
        )
        #expect(
            ReorderPlacement.target(for: SIMD2(25, 10), in: [row]) == .init(region: 0, gapIndex: 1)
        )
    }

    @Test("Along a line the gap's place does not depend on where the gap is", arguments: 0...3)
    func placementForgetsTheGap(gapIndex: Int) {
        // Rows of 52, as in P159's list on Android, where a gap that went one too far stayed there.
        // 高 52 的列，與 Android 上 P159 的清單相同；在那裡多走一格的空位曾留在原處。
        let list = region((0..<4).map { (0, Double($0) * 52, 320, 52) }, gapIndex: gapIndex)
        for (y, expected) in [(26.0, 0), (96, 1), (110, 2), (200, 3)] {
            let target = ReorderPlacement.target(for: SIMD2(100, y), in: [list])
            #expect((target?.gapIndex ?? gapIndex) == expected)
        }
    }

    @Test("In a grid the gap takes the item's cell")
    func placementInGrid() {
        let grid = region(
            [(0, 0, 20, 20), (20, 0, 20, 20), (0, 20, 20, 20), (20, 20, 20, 20)], gapIndex: 0
        )
        #expect(
            ReorderPlacement.target(for: SIMD2(5, 25), in: [grid]) == .init(region: 0, gapIndex: 2)
        )
        let back = region(
            [(0, 0, 20, 20), (20, 0, 20, 20), (0, 20, 20, 20), (20, 20, 20, 20)], gapIndex: 3
        )
        #expect(
            ReorderPlacement.target(for: SIMD2(25, 5), in: [back]) == .init(region: 0, gapIndex: 1)
        )
    }

    @Test("An empty collection can be dropped on")
    func placementInEmpty() {
        var empty = region([])
        empty.bounds = ReorderRect(origin: SIMD2(200, 0), size: SIMD2(100, 100))
        let column = region([(0, 0, 50, 20), (0, 20, 50, 20)], gapIndex: 0)
        #expect(
            ReorderPlacement.target(for: SIMD2(250, 50), in: [column, empty])
                == .init(region: 1, gapIndex: 0)
        )
    }

    // MARK: The press / 按壓

    @Test("A mouse lifts by moving, a finger by holding")
    func tracker() {
        let tracker = ReorderTracker()
        var began: [SIMD2<Double>] = []
        var ends: [Bool] = []
        tracker.shouldBegin = { location, _ in
            began.append(location)
            return true
        }
        tracker.onEnd = { ends.append($0) }
        tracker.press(at: SIMD2(10, 10), needsHold: false)
        #expect(tracker.move(to: SIMD2(12, 12)) == .undecided)
        #expect(tracker.move(to: SIMD2(12, 20)) == .claimed)
        #expect(tracker.move(to: SIMD2(12, 30)) == .following)
        #expect(tracker.release())
        #expect(began == [SIMD2(10, 10)])

        tracker.press(at: SIMD2(10, 10), needsHold: true)
        #expect(tracker.move(to: SIMD2(10, 30)) == .refused)
        #expect(!tracker.hold())
        #expect(!tracker.release())

        tracker.press(at: SIMD2(10, 10), needsHold: true)
        #expect(tracker.hold())
        tracker.cancel()
        #expect(!tracker.release())
        #expect(ends == [false, true])
    }

    // MARK: A whole drag / 整次拖動

    /// Items 100 by 40 in a view, with a way to press on them. / view 中 100×40 的項目，以及按壓它們的方法。
    @MainActor final class Stage<Root: View> {
        let backend = DummyBackend()
        let build: (Stage) -> Root
        var items: [String: [Item]]
        var reported: [String] = []
        var isEnabled = true
        var node: ViewGraphNode<Root, DummyBackend>!
        var environment: EnvironmentValues

        init(_ items: [String: [Item]], build: @escaping (Stage) -> Root) {
            self.items = items
            self.build = build
            let window = backend.createWindow(withDefaultSize: nil, id: "window")
            environment = EnvironmentValues(backend: backend).with(\.window, window)
            // A window lays its content out again when its size changes. / 視窗會在內容尺寸改變時重新排版。
            environment.onResize = { [unowned self] _ in update() }
            node = ViewGraphNode(for: build(self), backend: backend, environment: environment)
            backend.geometryRoot = node.widget
            update()
        }

        func update() {
            _ = node.computeLayout(
                with: build(self), proposedSize: .unspecified, environment: environment
            )
            _ = node.commit()
        }

        var tracker: ReorderTracker {
            func find(_ widget: DummyBackend.Widget) -> DummyBackend.ReorderTarget? {
                (widget as? DummyBackend.ReorderTarget)
                    ?? widget.getChildren().lazy.compactMap(find).first
            }
            return find(node.widget)!.tracker
        }

        /// Where the item with this name is drawn, or `nil` when it is not in the tree.
        /// 此名稱的項目畫在哪裡;不在樹中時為 `nil`。
        func top(of name: String) -> Int? {
            func find(_ widget: DummyBackend.Widget) -> DummyBackend.Widget? {
                if let text = widget as? DummyBackend.TextView, text.content == name { return text }
                return widget.getChildren().lazy.compactMap(find).first
            }
            return find(node.widget).flatMap { backend.originInWindow(ofWidget: $0) }?.y
        }

        func wait(until condition: () -> Bool) async {
            for _ in 0..<200 where !condition() {
                try? await Task.sleep(nanoseconds: 5_000_000)
            }
        }
    }

    static func column(_ stage: Stage<some View>, _ name: String) -> some DynamicViewContent<[Item]> {
        ForEach(stage.items[name]!) { item in
            Text(item.id).frame(width: 100, height: 40, alignment: .topLeading)
        }
        .reorderable(collectionID: name)
    }

    func makeStage(_ items: [String: [Item]]) -> Stage<AnyView> {
        Stage(items) { stage in
            AnyView(
                HStack(alignment: .top, spacing: 0) {
                    ForEach(stage.items.keys.sorted(), id: \.self) { name in
                        VStack(spacing: 0) { Self.column(stage, name) }.frame(width: 100)
                    }
                }
                .reorderContainer(
                    for: Item.self, in: String.self, isEnabled: stage.isEnabled
                ) { [unowned stage] difference in
                    let id = difference.sources[0]
                    let destination = difference.destination
                    stage.reported.append(
                        "\(id) \(destination.collectionID) \(destination.position)"
                    )
                    for key in stage.items.keys { stage.items[key]!.removeAll { $0.id == id } }
                    var target = stage.items[destination.collectionID]!
                    let index: Int
                    if case .before(let other) = destination.position {
                        index = target.firstIndex { $0.id == other }!
                    } else {
                        index = target.count
                    }
                    target.insert(Item(id: id), at: index)
                    stage.items[destination.collectionID] = target
                    stage.update()
                }
            )
        }
    }

    @Test("The others make room during the drag, and the data changes on the drop")
    func dragDown() async {
        let stage = makeStage(["a": ["A", "B", "C", "D"].map(Item.init)])
        #expect(["A", "B", "C", "D"].map(stage.top) == [0, 40, 80, 120])
        let tracker = stage.tracker
        tracker.press(at: SIMD2(20, 10), needsHold: false)
        #expect(tracker.move(to: SIMD2(20, 20)) == .claimed)
        tracker.move(to: SIMD2(20, 105))
        await stage.wait { stage.top(of: "B") == 0 && stage.top(of: "C") == 40 }
        // A is out of the column, B and C moved up, and the gap is where C was.
        // A 不在這一欄中,B 與 C 上移，空位在 C 原本的位置。
        #expect(["A", "B", "C", "D"].map(stage.top) == [nil, 0, 40, 120])
        #expect(stage.reported.isEmpty)
        #expect(stage.items["a"]!.map(\.id) == ["A", "B", "C", "D"])

        tracker.release()
        #expect(stage.reported == ["A a before(\"D\")"])
        #expect(stage.items["a"]!.map(\.id) == ["B", "C", "A", "D"])
        await stage.wait { stage.top(of: "A") == 80 }
        #expect(["B", "C", "A", "D"].map(stage.top) == [0, 40, 80, 120])
    }

    @Test("Cancelling and dropping in place report nothing")
    func cancelled() async {
        let stage = makeStage(["a": ["A", "B", "C"].map(Item.init)])
        let tracker = stage.tracker
        tracker.press(at: SIMD2(20, 50), needsHold: false)
        tracker.move(to: SIMD2(20, 110))
        await stage.wait { stage.top(of: "C") == 40 }
        #expect(stage.top(of: "C") == 40)
        tracker.cancel()
        await stage.wait { stage.top(of: "C") == 80 }
        #expect(["A", "B", "C"].map(stage.top) == [0, 40, 80])

        tracker.press(at: SIMD2(20, 50), needsHold: false)
        tracker.move(to: SIMD2(20, 62))
        await stage.wait { stage.top(of: "B") == nil }
        #expect(stage.top(of: "B") == nil)
        tracker.release()
        #expect(["A", "B", "C"].map(stage.top) == [0, 40, 80])
        #expect(stage.reported.isEmpty)
    }

    @Test("An item goes to another collection, also an empty one")
    func acrossCollections() async {
        let stage = makeStage(["a": ["A", "B"].map(Item.init), "b": [Item(id: "X")]])
        let tracker = stage.tracker
        tracker.press(at: SIMD2(20, 10), needsHold: false)
        tracker.move(to: SIMD2(120, 5))
        await stage.wait { stage.top(of: "X") == 40 }
        #expect(stage.top(of: "X") == 40)
        tracker.release()
        #expect(stage.reported == ["A b before(\"X\")"])
        await stage.wait { stage.top(of: "A") == 0 }
        #expect(["B", "A", "X"].map(stage.top) == [0, 0, 40])
    }

    @Test("A drop before the first frame still moves the item")
    func quickDrop() {
        let stage = makeStage(["a": ["A", "B", "C"].map(Item.init)])
        let tracker = stage.tracker
        tracker.press(at: SIMD2(20, 10), needsHold: false)
        tracker.move(to: SIMD2(20, 118))
        tracker.release()
        #expect(stage.reported == ["A a end"])
    }

    @Test("A disabled container lifts nothing")
    func disabled() {
        let stage = makeStage(["a": ["A", "B"].map(Item.init)])
        stage.isEnabled = false
        stage.update()
        let tracker = stage.tracker
        tracker.press(at: SIMD2(20, 10), needsHold: false)
        #expect(tracker.move(to: SIMD2(20, 60)) == .refused)
    }

    @Test("Items added and removed during a drag keep the container right")
    func changedDuringDrag() async {
        let stage = makeStage(["a": ["A", "B", "C"].map(Item.init)])
        let tracker = stage.tracker
        tracker.press(at: SIMD2(20, 10), needsHold: false)
        tracker.move(to: SIMD2(20, 75))
        await stage.wait { stage.top(of: "B") == 0 }
        stage.items["a"] = ["A", "C", "B", "D"].map(Item.init)
        stage.update()
        await stage.wait { stage.top(of: "C") == 0 && stage.top(of: "B") == 80 }
        #expect(["C", "B", "D"].map(stage.top) == [0, 80, 120])
        tracker.cancel()
        await stage.wait { stage.top(of: "D") == 120 && stage.top(of: "C") == 40 }
        #expect(["A", "C", "B", "D"].map(stage.top) == [0, 40, 80, 120])

        // The lifted item itself goes away: the drag ends. / 被拿起的項目本身消失：拖動結束。
        tracker.press(at: SIMD2(20, 10), needsHold: false)
        tracker.move(to: SIMD2(20, 75))
        await stage.wait { stage.top(of: "A") == nil }
        stage.items["a"] = ["C", "B"].map(Item.init)
        stage.update()
        await stage.wait { stage.top(of: "B") == 40 && stage.top(of: "C") == 0 }
        tracker.release()
        #expect(["C", "B"].map(stage.top) == [0, 40])
        #expect(stage.reported.isEmpty)
    }

    @Test("onMove hands its offsets to move(fromOffsets:toOffset:)")
    func listRows() {
        var moves: [(IndexSet, Int)] = []
        let content = ForEach(["a", "b", "c"], id: \.self) { Text($0) }
            .onMove { moves.append(($0, $1)) }
        let rows = content._dynamicRows
        #expect(rows.ids == ["a", "b", "c"])
        #expect(rows.hasMoveModifier)
        rows.move?([0], 2)
        #expect(moves.count == 1)
        let list = List { content }
        #expect(list.rowCount == 3)
        #expect(list.rowID(1) == AnyHashable("b"))
        #expect(list.associatedSelectionValue(1) == nil)
    }
}
