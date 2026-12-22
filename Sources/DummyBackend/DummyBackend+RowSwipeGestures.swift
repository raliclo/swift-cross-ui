@_spi(Backends) import SwiftCrossUI

/// DummyBackend has no pointer; a test plays the drag through
/// ``DummyBackend/RowSwipeTarget/tracker``.
/// DummyBackend 沒有指標；測試經 ``DummyBackend/RowSwipeTarget/tracker`` 扮演拖動。
extension DummyBackend: BackendFeatures.RowSwipeGestures {
    public class RowSwipeTarget: Widget {
        public let child: Widget
        @_spi(Backends) public let tracker = RowSwipeTracker()

        init(child: Widget) {
            self.child = child
        }

        public override func getChildren() -> [Widget] {
            [child]
        }
    }

    public func createRowSwipeTarget(wrapping child: Widget) -> Widget {
        RowSwipeTarget(child: child)
    }

    public func updateRowSwipeTarget(
        _ target: Widget,
        environment: EnvironmentValues,
        shouldBegin: @escaping (Double) -> Bool,
        onChange: @escaping (Double) -> Void,
        onEnd: @escaping (Double, Bool) -> Void,
        onTap: @escaping () -> Bool
    ) {
        let tracker = (target as! RowSwipeTarget).tracker
        tracker.shouldBegin = shouldBegin
        tracker.onChange = onChange
        tracker.onEnd = onEnd
        tracker.onTap = onTap
    }
}
