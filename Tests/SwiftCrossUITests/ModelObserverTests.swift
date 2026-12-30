#if canImport(Observation)
    import DummyBackend
    import Foundation
    import Observation
    import Testing

    @testable @_spi(Backends) import SwiftCrossUI

    /// The dependencies an observer tracks follow its latest computation, and the
    /// trackings stay bounded. See ``ModelObserver``.
    /// 觀察者追蹤的相依性跟著它最新的計算，且追蹤數維持有界。見 ``ModelObserver``。
    @MainActor
    @Suite(.serialized)
    struct ModelObserverTests {
        @Observable final class Model {
            var a = 0
            var b = 0
        }

        final class Observer: ModelObserver {
            let modelObservation = ModelObservation()
            var changes = 0

            func viewModelDidChange<Backend: BaseAppBackend>(backend: Backend) {
                changes += 1
            }
        }

        /// Lets the backend's hop to the main thread run.
        /// 讓 backend 跳回主執行緒的工作得以執行。
        func settle() async throws {
            try await Task.sleep(nanoseconds: 50_000_000)
        }

        @Test("A property read after an @State-like branch switch is tracked")
        func branchSwitch() async throws {
            let backend = DummyBackend()
            let model = Model()
            let observer = Observer()
            var useB = false
            _ = observer.observe(with: backend) { useB ? model.b : model.a }
            useB = true
            _ = observer.observe(with: backend) { useB ? model.b : model.a }
            model.b += 1
            try await settle()
            #expect(observer.changes == 1)
            // a is no longer read: changing it reports nothing.
            // 不再讀 a:改變它不會回報任何事。
            _ = observer.observe(with: backend) { useB ? model.b : model.a }
            model.a += 1
            try await settle()
            #expect(observer.changes == 1)
        }

        @Test("A first computation that reads nothing does not stop later tracking")
        func firstReadsNothing() async throws {
            let backend = DummyBackend()
            let model = Model()
            let observer = Observer()
            _ = observer.observe(with: backend) { 0 }
            _ = observer.observe(with: backend) { model.a }
            model.a += 1
            try await settle()
            #expect(observer.changes == 1)
        }

        @Test("Recomputing with unchanged models keeps one live tracking")
        func bounded() async throws {
            let backend = DummyBackend()
            let model = Model()
            let observer = Observer()
            let before = ModelObservation.liveCount
            for _ in 0..<10_000 {
                _ = observer.observe(with: backend) { model.a }
            }
            #expect(ModelObservation.liveCount - before == 1)
            model.a += 1
            try await settle()
            // Only the latest tracking reports; the superseded ones ended silently.
            // 只有最新的追蹤會回報；被取代的都已安靜結束。
            #expect(observer.changes == 1)
        }

        @Test("retrack: false keeps the tracking of the body it reuses")
        func retrackFalseKeeps() async throws {
            let backend = DummyBackend()
            let model = Model()
            let observer = Observer()
            _ = observer.observe(with: backend) { model.a }
            _ = observer.observe(with: backend, retrack: false) { 0 }
            model.a += 1
            try await settle()
            #expect(observer.changes == 1)
        }

        @Test("A re-layout between a change and its report does not lose the change")
        func retrackFalseAfterAChange() async throws {
            let backend = DummyBackend()
            let model = Model()
            let observer = Observer()
            _ = observer.observe(with: backend) { model.a }
            model.a += 1
            // The report waits for the main thread; a window that becomes key lays its kept bodies out first (P162).
            // 回報還在等主執行緒；成為 key 的視窗先排版了保存的 body(P162)。
            _ = observer.observe(with: backend, retrack: false) { 0 }
            try await settle()
            #expect(observer.changes == 1)
        }

        @Test("A child recomputing alone does not end its ancestor's tracking")
        func nested() async throws {
            let backend = DummyBackend()
            let model = Model()
            let parent = Observer()
            let child = Observer()
            let before = ModelObservation.liveCount
            _ = parent.observe(with: backend) {
                model.a + child.observe(with: backend) { model.b }
            }
            for _ in 0..<1_000 {
                _ = child.observe(with: backend) { model.b }
            }
            // The parent's tracking, the child's current one, and at most the one
            // the parent still holds.
            // 父節點的追蹤、子節點目前的追蹤，以及至多一個仍被父節點持有的。
            #expect(ModelObservation.liveCount - before <= 3)
            try await settle()
            #expect(parent.changes == 0)
            model.a += 1
            try await settle()
            #expect(parent.changes == 1)
            #expect(child.changes == 0)
        }

        @Test("A parent recomputing with its children nested ends the old group")
        func nestedRecomputeBounded() async throws {
            let backend = DummyBackend()
            let model = Model()
            let parent = Observer()
            let children = (0..<8).map { _ in Observer() }
            let before = ModelObservation.liveCount
            for _ in 0..<1_000 {
                _ = parent.observe(with: backend) {
                    children.reduce(model.a) { sum, child in sum + child.observe(with: backend) { model.b } }
                }
            }
            // Each pass supersedes every member of the previous group, so its epoch
            // advanced: only the latest pass is installed.
            // 每一趟都取代了上一個群組的每個成員，所以其 epoch 已推進：只有最新一趟仍安裝著。
            #expect(ModelObservation.liveCount - before == 1 + children.count)
            model.b += 1
            try await settle()
            #expect(parent.changes == 1)
            #expect(children.allSatisfy { $0.changes == 1 })
        }

        @Test("A child the parent no longer recomputes keeps its tracking")
        func childLeftOut() async throws {
            let backend = DummyBackend()
            let model = Model()
            let parent = Observer()
            let child = Observer()
            let before = ModelObservation.liveCount
            _ = parent.observe(with: backend) { model.a + child.observe(with: backend) { model.b } }
            for _ in 0..<1_000 {
                _ = parent.observe(with: backend) { model.a }
            }
            // The child is still current in the first group, which keeps that group
            // and its superseded first parent tracking; later groups ended.
            // 子節點在第一個群組中仍是目前的，因此該群組與其中被取代的第一個父追蹤留著；之後的群組都已結束。
            #expect(ModelObservation.liveCount - before <= 3)
            // Ending the first group would have reported a change to the child here.
            // 若結束了第一個群組，這裡就會向子節點回報一次改變。
            try await settle()
            #expect(child.changes == 0)
            model.b += 1
            try await settle()
            #expect(child.changes == 1)
            // The parent's current computation does not read b. / 父節點目前的計算不讀 b。
            #expect(parent.changes == 0)
        }

        @Test("Releasing an observer ends its tracking")
        func releaseEnds() {
            let backend = DummyBackend()
            let model = Model()
            let before = ModelObservation.liveCount
            do {
                let observer = Observer()
                _ = observer.observe(with: backend) { model.a }
                #expect(ModelObservation.liveCount - before == 1)
            }
            #expect(ModelObservation.liveCount == before)
        }
    }
#endif
