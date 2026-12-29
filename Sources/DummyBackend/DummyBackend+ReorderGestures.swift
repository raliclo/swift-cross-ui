@_spi(Backends) import SwiftCrossUI

/// DummyBackend has no pointer; a test plays the drag through
/// ``DummyBackend/ReorderTarget/tracker``.
/// DummyBackend 沒有指標；測試經 ``DummyBackend/ReorderTarget/tracker`` 扮演拖動。
extension DummyBackend: BackendFeatures.ReorderGestures {
    public class ReorderTarget: Widget {
        public let child: Widget
        @_spi(Backends) public let tracker = ReorderTracker()

        init(child: Widget) {
            self.child = child
        }

        public override func getChildren() -> [Widget] {
            [child]
        }
    }

    public func createReorderTarget(wrapping child: Widget) -> Widget {
        ReorderTarget(child: child)
    }

    public func updateReorderTarget(
        _ target: Widget,
        environment: EnvironmentValues,
        shouldBegin: @escaping (SIMD2<Double>, SIMD2<Double>) -> Bool,
        onMove: @escaping (SIMD2<Double>) -> Void,
        onEnd: @escaping (Bool) -> Void
    ) {
        let tracker = (target as! ReorderTarget).tracker
        tracker.shouldBegin = shouldBegin
        tracker.onMove = onMove
        tracker.onEnd = onEnd
    }

    public func scrollForReordering(
        in target: Widget,
        at location: SIMD2<Double>
    ) -> SIMD2<Double>? {
        nil
    }
}
