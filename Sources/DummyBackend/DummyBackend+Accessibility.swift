@_spi(Backends) import SwiftCrossUI

/// `BackendFeatures.AccessibilityElements` for tests: a widget that keeps what it was told.
/// 給測試用的 `BackendFeatures.AccessibilityElements`:記下收到的內容的 widget。
extension DummyBackend: BackendFeatures.AccessibilityElements {
    public final class AccessibilityElement: Container {
        public var properties = AccessibilityElementProperties()
        /// How often it was described. 被描述的次數。
        public var updateCount = 0
    }

    public func createAccessibilityElement(wrapping child: Widget) -> Widget {
        if child is AccessibilityElement { return child }
        let element = AccessibilityElement()
        element.children = [(child, .zero)]
        return element
    }

    public func updateAccessibilityElement(_ element: Widget, to properties: AccessibilityElementProperties) {
        let element = element as! AccessibilityElement
        element.properties = properties
        element.updateCount += 1
    }

    public func setAccessibilityLabel(ofWidget widget: Widget, to label: String?) {
        widget.accessibilityStrings["label"] = label
    }

    public func setAccessibilityHint(ofWidget widget: Widget, to hint: String?) {
        widget.accessibilityStrings["hint"] = hint
    }

    public func setAccessibilityValue(ofWidget widget: Widget, to value: String?) {
        widget.accessibilityStrings["value"] = value
    }

    public func setAccessibilityHidden(ofWidget widget: Widget, to hidden: Bool) {
        widget.accessibilityStrings["hidden"] = hidden ? "true" : nil
    }

    public func setAccessibilityIdentifier(ofWidget widget: Widget, to identifier: String?) {
        widget.accessibilityStrings["identifier"] = identifier
    }
}
