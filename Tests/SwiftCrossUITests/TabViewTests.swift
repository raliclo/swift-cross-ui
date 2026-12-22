import DummyBackend
import Testing

@testable @_spi(Backends) import SwiftCrossUI

/// TabView on a backend with a native tab bar: what reaches the bar, what comes
/// back from it, and how much room the content gets.
/// 在具有原生分頁列的 backend 上的 TabView:送到分頁列的內容、由分頁列傳回的選擇，以及內容得到多少空間。
@MainActor
struct TabViewTests {
    final class Selection<Value> {
        var value: Value
        init(_ value: Value) { self.value = value }
        var binding: Binding<Value> {
            Binding(get: { self.value }, set: { self.value = $0 })
        }
    }

    private func tabBar<V: View>(of view: V) throws -> DummyBackend.TabView {
        let node = ViewGraphHelpers.committedNode(for: view, proposedSize: ProposedViewSize(300, 200))
        return try #require(node.widget.firstWidget(ofType: DummyBackend.TabView.self))
    }

    @Test("Titles, icons, badges and disabled tabs reach the native bar")
    func items() throws {
        let bar = try tabBar(
            of: TabView {
                Tab("Home", systemImage: "map") { Text("Home") }
                Tab("Inbox") { Text("Inbox") }.badge(3)
                Tab("Locked") { Text("Locked") }.disabled()
            }
        )
        #expect(bar.items.map(\.title) == ["Home", "Inbox", "Locked"])
        #expect(bar.items.map { $0.symbol?.sfSymbol } == ["map", nil, nil])
        #expect(bar.items.map(\.badge) == [nil, "3", nil])
        #expect(bar.items.map(\.isEnabled) == [true, true, false])
        #expect(bar.selectedIndex == 0)
    }

    @Test("A press on the bar writes the index, or the tab's value")
    func selection() throws {
        let index = Selection(1)
        var bar = try tabBar(
            of: TabView(selection: index.binding) {
                Tab("A") { Text("A") }
                Tab("B") { Text("B") }
            }
        )
        #expect(bar.selectedIndex == 1)
        bar.onSelect?(0)
        #expect(index.value == 0)

        let name = Selection("b")
        bar = try tabBar(
            of: TabView(selection: name.binding) {
                Tab("A", value: "a") { Text("A") }
                Tab("B", value: "b") { Text("B") }
            }
        )
        #expect(bar.selectedIndex == 1)
        bar.onSelect?(0)
        #expect(name.value == "a")
    }

    @Test("A selection no tab has shows a tab that exists")
    func outOfRange() throws {
        let bar = try tabBar(
            of: TabView(selection: Selection(9).binding) {
                Tab("A") { Text("A") }
                Tab("B") { Text("B") }
            }
        )
        #expect(bar.selectedIndex == 1)
        let named = try tabBar(
            of: TabView(selection: Selection("z").binding) {
                Tab("A", value: "a") { Text("A") }
                Tab("B", value: "b") { Text("B") }
            }
        )
        #expect(named.selectedIndex == 0)
    }

    @Test("tabItem, tag and badge make the same tab, in any order")
    func tabItem() throws {
        let selection = Selection("two")
        let bar = try tabBar(
            of: TabView(selection: selection.binding) {
                Text("1").tabItem { Label("One", systemImage: "gear") }.tag("one")
                Text("2").badge(2).tag("two").tabItem {
                    Image(systemName: "bell")
                    Text("Two")
                }
            }
        )
        #expect(bar.items.map(\.title) == ["One", "Two"])
        #expect(bar.items.map { $0.symbol?.sfSymbol } == ["gear", "bell"])
        #expect(bar.items.map(\.badge) == [nil, "2"])
        #expect(bar.selectedIndex == 1)
        bar.onSelect?(0)
        #expect(selection.value == "one")
    }

    @Test("The bar takes its room from the content, and the view fills its space")
    func layout() {
        let view = TabView {
            Tab("A") { Color.red }
            Tab("B") { Color.blue }
        }
        let node = ViewGraphHelpers.committedNode(for: view, proposedSize: ProposedViewSize(300, 200))
        #expect(node.widget.size == SIMD2(300, 200))
        #expect(node.widget.firstWidget(ofType: DummyBackend.TabView.self)?.content.size == SIMD2(300, 170))
        // With no space offered: the bar's own width, two tabs of 40.
        // 沒有給定空間時：分頁列自己的寬度，兩個 40 的分頁。
        let ideal = ViewGraphHelpers.computeLayout(of: TabView {
            Tab("A") { Color.red.frame(width: 10, height: 10) }
            Tab("B") { Color.blue.frame(width: 10, height: 10) }
        })
        #expect(ideal.size == ViewSize(80, 40))
    }
}
