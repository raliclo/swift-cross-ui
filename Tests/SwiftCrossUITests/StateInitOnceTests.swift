import DummyBackend
import Foundation
import Testing

@testable import SwiftCrossUI

/// `@State`'s initial value is evaluated once per view identity (A6, 2026-12-19).
/// `@State` 的初始值對每個 view 身分只求值一次(A6,2026-12-19)。
@Suite(.serialized) struct StateInitOnceTests {
    final class Counted: SwiftCrossUI.ObservableObject {
        nonisolated(unsafe) static var made = 0
        let serial: Int
        init() {
            Self.made += 1
            serial = Self.made
        }
    }

    struct Probe: View {
        nonisolated(unsafe) static var seen: [Int] = []
        @State var model = Counted()
        @State var count = { () -> Int in StateInitOnceTests.valueMade += 1; return 7 }()
        var label: String
        var body: some View {
            Self.seen.append(model.serial)
            return Text("\(label) \(model.serial) \(count)")
        }
    }

    nonisolated(unsafe) static var valueMade = 0

    @MainActor
    @Test("Rebuilding a view three times evaluates each @State initial value once")
    func initialValueEvaluatedOnce() {
        Counted.made = 0
        Self.valueMade = 0
        Probe.seen = []
        let environment = ViewGraphHelpers.environment
        let size = ProposedViewSize(100, 100)
        let node = ViewGraphNode(
            for: Probe(label: "a"), backend: ViewGraphHelpers.backend, environment: environment
        )
        _ = node.computeLayout(proposedSize: size, environment: environment)
        _ = node.commit()
        for label in ["b", "c"] {
            _ = node.computeLayout(with: Probe(label: label), proposedSize: size, environment: environment)
            _ = node.commit()
        }
        #expect(Counted.made == 1)
        #expect(Self.valueMade == 1)
        #expect(!Probe.seen.isEmpty && Probe.seen.allSatisfy { $0 == 1 })
    }

    @MainActor
    @Test("A State that is never read never evaluates its initial value")
    func unreadStateIsNotEvaluated() {
        Counted.made = 0
        _ = State(wrappedValue: Counted())
        #expect(Counted.made == 0)
    }

    @MainActor
    @Test("An ObservableObject in a deferred @State still publishes through the state")
    func deferredObjectStillLinks() {
        final class Model: SwiftCrossUI.ObservableObject {
            @SwiftCrossUI.Published var value = 0
        }
        let state = State(wrappedValue: Model())
        var fired = 0
        let cancellable = state.didChange.observe(with: { fired += 1 })
        state.wrappedValue.value = 1
        #expect(fired >= 1)
        cancellable.cancel()
    }
}
