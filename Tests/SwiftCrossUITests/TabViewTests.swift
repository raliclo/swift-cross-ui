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

    @Test("Content too wide for a phone leaves the bar on the screen; a desktop window grows for it")
    func wideContent() {
        let view = TabView {
            Tab("A") { Color.red.frame(width: 900, height: 500) }
            Tab("B") { Color.blue }
        }
        func size(windowSizeIsFixed: Bool) -> ViewSize {
            ViewGraphNode(for: view, backend: ViewGraphHelpers.backend, environment: ViewGraphHelpers.environment)
                .computeLayout(
                    proposedSize: ProposedViewSize(300, 200),
                    environment: ViewGraphHelpers.environment.with(\.windowSizeIsFixed, windowSizeIsFixed)
                ).size
        }
        #expect(size(windowSizeIsFixed: true) == ViewSize(300, 200))
        #expect(size(windowSizeIsFixed: false) == ViewSize(900, 530))
    }

    // MARK: A tab the user leaves / 使用者離開的分頁

    final class Events {
        var log: [String] = []
        var counters: [String: Binding<Int>] = [:]
    }

    /// A page with state of its own; the state is reached through `events`.
    /// 有自己狀態的頁面；狀態經由 `events` 取得。
    struct Page: View {
        var name: String
        var events: Events
        @State var count = 0

        var body: some View {
            let _ = events.counters[name] = $count
            Text("\(name) \(count)")
                .task {
                    events.log.append("start \(name)")
                    while !Task.isCancelled { try? await Task.sleep(nanoseconds: 1_000_000) }
                    events.log.append("stop \(name)")
                }
                .onAppear { events.log.append("appear \(name)") }
                .onDisappear { events.log.append("leave \(name)") }
        }
    }

    private struct Host<V: View> {
        var node: ViewGraphNode<V, DummyBackend>
        @MainActor func show(_ view: V) {
            _ = node.computeLayout(
                with: view, proposedSize: ProposedViewSize(300, 200), environment: ViewGraphHelpers.environment
            )
            _ = node.commit()
        }
        @MainActor var texts: [String] {
            func all(_ widget: DummyBackend.Widget) -> [String] {
                ((widget as? DummyBackend.TextView).map { [$0.content] } ?? [])
                    + widget.getChildren().flatMap(all)
            }
            return all(node.widget)
        }
    }

    private func settle() async throws { try await Task.sleep(nanoseconds: 60_000_000) }

    @Test("A tab keeps its state while another is shown, and hears that it left and returned")
    func keepsState() async throws {
        let events = Events()
        func tabs(_ selected: String) -> TabView {
            TabView(selection: Selection(selected).binding) {
                Tab("A", value: "a") { Page(name: "a", events: events) }
                Tab("B", value: "b") { Page(name: "b", events: events) }
            }
        }
        let host = Host(node: ViewGraphHelpers.committedNode(
            for: tabs("a"), proposedSize: ProposedViewSize(300, 200)
        ))
        try await settle()
        #expect(events.log == ["appear a", "start a"])
        events.counters["a"]?.wrappedValue = 7
        try await settle()

        host.show(tabs("b"))
        try await settle()
        #expect(host.texts == ["b 0"])
        #expect(Set(events.log.dropFirst(2)) == ["appear b", "start b", "leave a", "stop a"])
        // Changed while nobody sees it. / 在沒有人看見時改變。
        events.counters["a"]?.wrappedValue = 1_000_008
        try await settle()
        #expect(host.texts == ["b 0"])

        events.log = []
        host.show(tabs("a"))
        try await settle()
        #expect(host.texts == ["a 1000008"])
        #expect(Set(events.log) == ["appear a", "start a", "leave b", "stop b"])
        #expect(events.log.count == 4)
    }

    @Test("Taking the tab view down says goodbye once to each tab")
    func leavesOnce() async throws {
        let events = Events()
        func tabs(_ selected: Int) -> TabView {
            TabView(selection: Selection(selected).binding) {
                Tab("A") { Page(name: "a", events: events) }
                Tab("B") { Page(name: "b", events: events) }
            }
        }
        var host: Host<TabView>? = Host(node: ViewGraphHelpers.committedNode(
            for: tabs(0), proposedSize: ProposedViewSize(300, 200)
        ))
        host?.show(tabs(1))
        try await settle()
        events.counters = [:]
        host = nil
        try await settle()
        #expect(events.log.filter { $0 == "leave a" }.count == 1)
        #expect(events.log.filter { $0 == "leave b" }.count == 1)
    }

    @Test("A tab view inside a tab: its page leaves and returns with the outer tab")
    func nested() async throws {
        let events = Events()
        func tabs(_ selected: Int) -> TabView {
            TabView(selection: Selection(selected).binding) {
                Tab("Outer A") {
                    TabView { Tab("Inner") { Page(name: "inner", events: events) } }
                }
                Tab("Outer B") { Text("B") }
            }
        }
        let host = Host(node: ViewGraphHelpers.committedNode(
            for: tabs(0), proposedSize: ProposedViewSize(300, 200)
        ))
        events.counters["inner"]?.wrappedValue = 3
        try await settle()
        host.show(tabs(1))
        try await settle()
        host.show(tabs(0))
        try await settle()
        #expect(host.texts == ["inner 3"])
        #expect(events.log.filter { !$0.hasPrefix("st") } == ["appear inner", "leave inner", "appear inner"])
    }

    @Test("A removed tab is forgotten; a tab with a value keeps its state when others go")
    func removedTabs() async throws {
        let events = Events()
        func tabs(_ names: [String], _ selected: String) -> TabView {
            TabView(selection: Selection(selected).binding) {
                for name in names { Tab(name, value: name) { Page(name: name, events: events) } }
            }
        }
        let host = Host(node: ViewGraphHelpers.committedNode(
            for: tabs(["a", "b", "c"], "a"), proposedSize: ProposedViewSize(300, 200)
        ))
        events.counters["a"]?.wrappedValue = 1
        host.show(tabs(["a", "b", "c"], "c"))
        events.counters["c"]?.wrappedValue = 2
        try await settle()
        host.show(tabs(["b", "c"], "c"))
        #expect(host.texts == ["c 2"])
        host.show(tabs(["a", "b", "c"], "a"))
        #expect(host.texts == ["a 0"])
        host.show(tabs(["a", "b", "c"], "c"))
        #expect(host.texts == ["c 2"])
    }
}
