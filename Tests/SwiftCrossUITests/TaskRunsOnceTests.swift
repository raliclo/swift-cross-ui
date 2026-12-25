@_spi(Backends) import DummyBackend
import Foundation
@testable @_spi(Backends) import SwiftCrossUI
import Testing

/// A `.task` runs once for one id, whatever its parent's state does. Under a `.frame` in a stack the reused
/// layout (`LayoutReuse`) once dropped the `@State` that remembers the id: 340 runs in 0.3 s.
/// 同一個 id 的 `.task` 只執行一次，不論上層的 state 如何變化。在 stack 裡的 `.frame` 底下，重用的排版(`LayoutReuse`)曾經丟掉記住 id 的 `@State`:
/// 0.3 秒內執行了 340 次。
@MainActor
@Suite("A task runs once")
struct TaskRunsOnceTests {
    @MainActor
    final class Counter {
        var runs = 0
    }

    struct Child: View {
        var counter: Counter
        var tell: () -> Void

        var body: some View {
            Text("child").task(id: 1) {
                counter.runs += 1
                tell()
                try? await Task.sleep(nanoseconds: 10_000_000_000)
            }
        }
    }

    struct Parent: View {
        var counter: Counter
        @State var updates = 0

        var body: some View {
            VStack {
                Text("\(updates)")
                Child(counter: counter) { updates += 1 }.frame(width: 100, height: 50)
            }
        }
    }

    @Test("under a frame, when the task updates its parent")
    func underFrame() async throws {
        let backend = DummyBackend()
        let environment = EnvironmentValues(backend: backend)
            .with(\.window, backend.createWindow(withDefaultSize: nil, id: "window"))
        let counter = Counter()
        let graph = ViewGraph(for: Parent(counter: counter), backend: backend, environment: environment)
        _ = graph.computeLayout(proposedSize: ProposedViewSize(400, 300), environment: environment)
        graph.commit()
        try await Task.sleep(nanoseconds: 300_000_000)
        withExtendedLifetime(graph) {}
        #expect(counter.runs == 1)
    }
}
