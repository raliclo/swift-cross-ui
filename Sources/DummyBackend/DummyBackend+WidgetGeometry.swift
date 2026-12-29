import SwiftCrossUI

/// DummyBackend's widgets don't know their parents, so a test names the one to search from
/// with ``DummyBackend/geometryRoot``. Without it no origin is known.
/// DummyBackend 的 widget 不知道自己的父層，因此測試以 ``DummyBackend/geometryRoot`` 指定從哪一個開始尋找。沒有它時，不知道任何原點。
extension DummyBackend: BackendFeatures.WidgetGeometry {
    public func originInWindow(ofWidget widget: Widget) -> SIMD2<Int>? {
        func find(in parent: Widget, at origin: SIMD2<Int>) -> SIMD2<Int>? {
            if parent === widget { return origin }
            if let container = parent as? Container {
                for child in container.children {
                    if let found = find(in: child.widget, at: origin &+ child.position) { return found }
                }
                return nil
            }
            for child in parent.getChildren() {
                if let found = find(in: child, at: origin) { return found }
            }
            return nil
        }
        return geometryRoot.flatMap { find(in: $0, at: .zero) }
    }
}
