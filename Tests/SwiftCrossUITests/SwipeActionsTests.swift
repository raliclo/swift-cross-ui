@_spi(Backends) import DummyBackend
import Testing

@testable @_spi(Backends) import SwiftCrossUI

/// swipeActions(edge:allowsFullSwipe:content:): how its content is read, and how
/// a row moves on a backend whose list has no row actions.
/// swipeActions(edge:allowsFullSwipe:content:):內容如何被讀取，以及在清單沒有列動作的 backend 上列如何移動。
@MainActor
struct SwipeActionsTests {
    final class Log {
        var events: [String] = []
    }

    static var environment: EnvironmentValues { ViewGraphHelpers.environment }

    func groups<V: View>(of view: V) -> [SwipeActionGroup] {
        ViewGraphHelpers.computeLayout(of: view, proposedSize: ProposedViewSize(300, nil))
            .preferences.swipeActions
    }

    // MARK: Reading the content / 讀取內容

    @Test("Buttons keep their order, role, tint and enabled state")
    func resolvesButtons() throws {
        let groups = groups(
            of: Text("Row").swipeActions {
                Button("Delete", role: .destructive) {}
                Button("Flag") {}.tint(.orange)
                Button("Off") {}.tint(.orange).disabled(true)
                Button("Plain") {}
            }
        )
        let group = try #require(groups.first)
        #expect(groups.count == 1)
        #expect(group.edge == .trailing)
        #expect(group.allowsFullSwipe)
        #expect(group.actions.map(\.title) == ["Delete", "Flag", "Off", "Plain"])
        func resolved(_ color: Color) -> Color.Resolved { color.resolve(in: Self.environment) }
        #expect(
            group.actions.map(\.fill)
                == [resolved(.red), resolved(.orange), resolved(.gray), resolved(.gray)]
        )
        #expect(group.actions.map(\.isEnabled) == [true, true, false, true])
    }

    @Test("Labels, conditions and ForEach inside the content are found")
    func resolvesContainers() throws {
        let showsMore = true
        let group = try #require(
            groups(
                of: Text("Row").swipeActions(edge: .leading, allowsFullSwipe: false) {
                    Button(role: .destructive) {} label: {
                        Label("Trash", systemImage: "trash")
                    }
                    if showsMore {
                        Button("More") {}
                    }
                    ForEach(["A", "B"], id: \.self) { name in
                        Button(name) {}
                    }
                    Text("Not a button")
                }
            ).first
        )
        #expect(group.edge == .leading)
        #expect(!group.allowsFullSwipe)
        #expect(group.actions.map(\.title) == ["Trash", "More", "A", "B"])
        #expect(group.actions.first?.symbol == SystemSymbol.named("trash"))
        #expect(group.actions.first?.role == .destructive)
    }

    @Test("Two modifiers and two views in one row add up")
    func modifiersAddUp() throws {
        let groups = groups(
            of: HStack {
                Text("Left").swipeActions { Button("One") {} }
                Text("Right").swipeActions(allowsFullSwipe: false) { Button("Two") {} }
            }
            .padding(4)
            .swipeActions(edge: .leading) { Button("Three") {} }
        )
        let trailing = try #require(SwipeActionsConfiguration(groups, edge: .trailing))
        #expect(trailing.actions.map(\.title) == ["One", "Two"])
        #expect(trailing.allowsFullSwipe)
        #expect(SwipeActionsConfiguration(groups, edge: .leading)?.actions.map(\.title) == ["Three"])
        #expect(SwipeActionsConfiguration([], edge: .leading) == nil)
    }

    @Test("A disabled action does nothing")
    func disabledAction() {
        let log = Log()
        let group = groups(
            of: Text("Row").swipeActions {
                Button("Off") { log.events.append("off") }.disabled(true)
                Button("On") { log.events.append("on") }
            }
        ).first
        group?.actions.forEach { $0.perform() }
        #expect(log.events == ["on"])
    }

    // MARK: Moving the row / 移動列

    /// A 300x44 row with Delete and Flag on the trailing side and Pin, which may
    /// not be run by a full swipe, on the leading side.
    /// 300x44 的列，尾端有 Delete 與 Flag,leading 側有不可由滑到底執行的 Pin。
    struct Row {
        let log = Log()
        let host: RowSwipeHost<DummyBackend>
        let tracker: RowSwipeTracker
        let clip: DummyBackend.Container

        @MainActor
        init() {
            let log = log
            let groups = ViewGraphHelpers.computeLayout(
                of: Text("Row")
                    .swipeActions {
                        Button("Delete", role: .destructive) { log.events.append("delete") }
                        Button("Flag") { log.events.append("flag") }
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: false) {
                        Button("Pin") { log.events.append("pin") }
                    }
            ).preferences.swipeActions
            let backend = ViewGraphHelpers.backend
            host = RowSwipeHost(
                row: backend.createContainer(),
                backend: backend,
                environment: SwipeActionsTests.environment
            )
            host.update(
                groups: groups,
                size: SIMD2(300, 44),
                rowSize: SIMD2(280, 40),
                environment: SwipeActionsTests.environment
            )
            let target: DummyBackend.Widget = host.widget.into()
            tracker = (target as! DummyBackend.RowSwipeTarget).tracker
            clip = (target as! DummyBackend.RowSwipeTarget).child as! DummyBackend.Container
        }

        @MainActor var rowPosition: Int { clip.children[0].position.x }

        /// The strip's position and width, while it is shown. / 按鈕條顯示時的位置與寬度。
        @MainActor var strip: (x: Int, width: Int)? {
            guard clip.children.count == 2 else { return nil }
            return (clip.children[1].position.x, clip.children[1].widget.size.x)
        }

        @MainActor func drag(_ distances: Double...) {
            tracker.press()
            for distance in distances { tracker.move(dx: distance, dy: 0) }
        }

        @MainActor func settle() async {
            await host.animation?.value
        }
    }

    @Test("Letting go past half the buttons keeps them shown; a tap puts the row back")
    func partialSwipe() async throws {
        let row = Row()
        row.drag(-20, -100)
        #expect(row.rowPosition == -100)
        let strip = try #require(row.strip)
        #expect(strip.x == 200)
        #expect(strip.width >= 128)
        row.tracker.release()
        await row.settle()
        #expect(row.rowPosition == -strip.width)
        #expect(row.strip?.x == 300 - strip.width)
        #expect(row.host.isOpen)
        #expect(row.log.events.isEmpty)

        row.host.close()
        await row.settle()
        #expect(row.rowPosition == 0)
        #expect(row.strip == nil)
        #expect(!row.host.isOpen)
    }

    @Test("The row keeps its own size inside the host")
    func rowSize() {
        let row = Row()
        #expect(row.clip.children[0].widget.size == SIMD2(280, 40))
        #expect(row.clip.size == SIMD2(300, 44))
    }

    @Test("Letting go early puts the row back")
    func shortSwipe() async throws {
        let row = Row()
        row.drag(-20, -40)
        #expect(row.rowPosition == -40)
        row.tracker.release()
        await row.settle()
        #expect(row.rowPosition == 0)
        #expect(row.strip == nil)
        #expect(row.log.events.isEmpty)
    }

    @Test("A full swipe runs the first action once, and the buttons fill the space")
    func fullSwipe() {
        let row = Row()
        row.drag(-20, -150, -280)
        #expect(row.strip?.x == 20)
        #expect(row.strip?.width == 280)
        row.tracker.release()
        #expect(row.log.events == ["delete"])
        #expect(row.rowPosition == 0)
        #expect(row.strip == nil)
    }

    @Test("Without allowsFullSwipe the row stops at its buttons and runs nothing")
    func fullSwipeNotAllowed() async throws {
        let row = Row()
        row.drag(20, 150, 290)
        let strip = try #require(row.strip)
        #expect(row.rowPosition == strip.width)
        #expect(strip.width < 150)
        #expect(strip.x == 0)
        row.tracker.release()
        await row.settle()
        #expect(row.log.events.isEmpty)
        #expect(row.host.isOpen)
        #expect(row.rowPosition == strip.width)
    }

    @Test("A cancelled drag puts the row back and runs nothing")
    func cancelledSwipe() async throws {
        let row = Row()
        row.drag(-20, -290)
        row.tracker.cancel()
        await row.settle()
        #expect(row.rowPosition == 0)
        #expect(row.log.events.isEmpty)
    }

    @Test("A press belongs to the list until it moves further sideways than up or down")
    func whoseDrag() {
        let row = Row()
        row.tracker.press()
        #expect(row.tracker.move(dx: -5, dy: 0) == .undecided)
        #expect(row.tracker.move(dx: -10, dy: 20) == .refused)
        #expect(row.tracker.move(dx: -200, dy: 20) == .refused)
        #expect(!row.tracker.release())
        #expect(row.rowPosition == 0)

        row.tracker.press()
        #expect(row.tracker.move(dx: -10, dy: 2) == .claimed)
        #expect(row.tracker.move(dx: -10, dy: 200) == .following)
        #expect(row.tracker.release())
    }

    @Test("A row does not move towards an edge without actions")
    func noActionsOnThatEdge() {
        let backend = ViewGraphHelpers.backend
        let host = RowSwipeHost(
            row: backend.createContainer(), backend: backend, environment: Self.environment
        )
        host.update(
            groups: groups(of: Text("Row").swipeActions { Button("Delete") {} }),
            size: SIMD2(300, 44),
            rowSize: SIMD2(280, 40),
            environment: Self.environment
        )
        let target: DummyBackend.Widget = host.widget.into()
        let tracker = (target as! DummyBackend.RowSwipeTarget).tracker
        tracker.press()
        #expect(tracker.move(dx: 20, dy: 0) == .refused)
        #expect(!host.isOpen)
    }
}
