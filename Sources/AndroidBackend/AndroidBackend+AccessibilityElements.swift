import AndroidKit
import SwiftCrossUI
import SwiftJava

/// The app's closures for one element; the callback Kotlin holds reads them from here, so a commit makes no new Java object.
/// 一個元素的 closure;Kotlin 持有的 callback 由此讀取，因此 commit 不會產生新的 Java 物件。
private final class AccessibilityActions {
    var properties = AccessibilityElementProperties()

    /// An index into the actions, or the direction of an adjustment below zero. 動作的索引；小於零時為調整的方向。
    @MainActor
    func perform(_ index: Int) {
        switch index {
            case -1: properties.adjust?(.increment)
            case -2: properties.adjust?(.decrement)
            default:
                guard properties.actions.indices.contains(index) else { return }
                properties.actions[index].perform()
        }
    }
}

extension AndroidBackend: BackendFeatures.AccessibilityElements {
    private static let accessibilityActions = LastSet<(AccessibilityActions, SwiftCallback)>()

    public func createAccessibilityElement(wrapping child: Widget) -> Widget {
        if Self.accessibilityActions.value(for: child) != nil { return child }
        let element = createContainer()
        insert(child, into: element, at: 0)
        setPosition(ofChildAt: 0, in: element, to: .zero)
        let actions = AccessibilityActions()
        let callback = SwiftCallback(environment: Self.env) { event, args in
            if event == .accessibilityAction, let index = args.first??.as(JavaInteger.self)?.intValue() {
                MainActor.assumeIsolated { actions.perform(Int(index)) }
            }
            return nil
        }
        Self.accessibilityActions.set((actions, callback), for: element)
        return element
    }

    public func updateAccessibilityElement(_ element: Widget, to properties: AccessibilityElementProperties) {
        guard let (actions, callback) = Self.accessibilityActions.value(for: element) else { return }
        actions.properties = properties
        let behavior: Int32 =
            switch properties.childBehavior {
                case .some(.ignore): 0
                case .some(.combine): 1
                case .some: 2
                case .none: -1
            }
        delegate(for: element).setElement(
            element,
            Int32(bitPattern: properties.addedTraits.rawValue),
            Int32(bitPattern: properties.removedTraits.rawValue),
            Int32(properties.headingLevel?.rawValue ?? 0),
            behavior,
            properties.adjust != nil,
            properties.actions.map { action in
                switch action.kind {
                    case .default: 1
                    case .escape: 2
                    case .showMenu: 3
                    default: 0
                }
            },
            properties.actions.map(\.kind.name),
            callback
        )
    }
}
