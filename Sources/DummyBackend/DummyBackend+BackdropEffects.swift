@_spi(Backends) import SwiftCrossUI

// Records what the core asks for, as DummyBackend+VisualEffects.swift does.
// 記錄核心所要求的內容，與 DummyBackend+VisualEffects.swift 相同。
extension DummyBackend: BackendFeatures.BackdropEffects {
    public class BackdropContainer: Widget {
        public var child: Widget?
        public var effect: BackdropEffect?
        public var shape: BackdropShape?

        public init(child: Widget?) {
            self.child = child
        }

        public override func getChildren() -> [Widget] {
            child.map { [$0] } ?? []
        }
    }

    public class GlassGroupContainer: Widget {
        public var child: Widget
        public var spacing: Double?

        public init(child: Widget) {
            self.child = child
        }

        public override func getChildren() -> [Widget] {
            [child]
        }
    }

    public func createBackdropContainer(wrapping child: Widget?) -> Widget {
        BackdropContainer(child: child)
    }

    public func setBackdropEffect(
        _ effect: BackdropEffect,
        shape: BackdropShape,
        ofContainer container: Widget,
        environment: EnvironmentValues
    ) {
        let container = container as! BackdropContainer
        container.effect = effect
        container.shape = shape
    }

    public func createGlassGroup(wrapping child: Widget) -> Widget {
        GlassGroupContainer(child: child)
    }

    public func setGlassGroupSpacing(_ spacing: Double, ofGroup group: Widget) {
        (group as! GlassGroupContainer).spacing = spacing
    }
}
