import AndroidKit
@_spi(Backends) import SwiftCrossUI
import SwiftJava

/// The app's closures for one element; the callback Kotlin holds reads them from here, so a commit makes no new Java object.
/// 一個元素的 closure;Kotlin 持有的 callback 由此讀取，因此 commit 不會產生新的 Java 物件。
private final class AccessibilityActions {
    var properties = AccessibilityElementProperties()

    let rotors = AccessibilityRotorActions()
    /// Where the indices of the rotor actions start: ROTOR in AccessibilityElements.kt. rotor 動作的索引起點：即 AccessibilityElements.kt 的 ROTOR。
    static let rotor: Int32 = 1 << 16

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
        let callback = SwiftCallback(environment: Self.env) { [weak element] event, args in
            guard event == .accessibilityAction, let index = args.first??.as(JavaInteger.self)?.intValue() else { return nil }
            let entry = args.dropFirst().first??.as(JavaInteger.self)?.intValue() ?? -1
            nonisolated(unsafe) let element = element
            let done = MainActor.assumeIsolated {
                guard index >= AccessibilityActions.rotor else {
                    actions.perform(Int(index))
                    return true
                }
                guard let element else { return false }
                return AndroidBackend.runRotorAction(
                    Int(index - AccessibilityActions.rotor), from: entry < 0 ? nil : Int(entry), of: actions, on: element
                )
            }
            return SwiftCallback.boolean(done, environment: AndroidBackend.env)
        }
        Self.accessibilityActions.set((actions, callback), for: element)
        return element
    }

    /// False when the rotor has no further entry. rotor 沒有下一站時回傳 false。
    private static func runRotorAction(
        _ action: Int, from entry: Int?, of actions: AccessibilityActions, on element: Widget
    ) -> Bool {
        guard let found = actions.rotors.step(action, from: entry, element: { $0.into() as Widget }) else { return false }
        let delegate = element.getAccessibilityDelegate()?.as(SwiftAccessibilityDelegate.self)
        return delegate?.moveToRotorEntry(found.element, Int32(found.entry)) ?? false
    }

    public func updateAccessibilityElement(_ element: Widget, to properties: AccessibilityElementProperties) {
        guard let (actions, callback) = Self.accessibilityActions.value(for: element) else { return }
        actions.properties = properties
        actions.rotors.rotors = properties.rotors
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
            actions.rotors.names,
            callback
        )
    }
}
