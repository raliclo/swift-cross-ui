@_spi(Backends) import SwiftCrossUI
import UIKit

extension UIKitBackend: BackendFeatures.AccessibilityElements {
    public func createAccessibilityElement(wrapping child: Widget) -> Widget {
        if child is AccessibilityElementWidget { return child }
        let element = AccessibilityElementWidget()
        insert(child, into: element, at: 0)
        setPosition(ofChildAt: 0, in: element, to: .zero)
        return element
    }

    public func updateAccessibilityElement(_ element: Widget, to properties: AccessibilityElementProperties) {
        (element as! AccessibilityElementWidget).properties = properties
    }
}

/// The view VoiceOver lands on for a view with accessibility modifiers. What the app did not say is read from the views
/// inside when VoiceOver asks, so a text that changed later is read as it is now.
/// 帶有無障礙 modifier 的 view 中 VoiceOver 會停留的那個 view。app 沒有說明的部分，在 VoiceOver 詢問時才從其中的 view 讀出，因此之後改變的文字會照現況唸出。
final class AccessibilityElementWidget: BaseViewWidget {
    var properties = AccessibilityElementProperties() {
        didSet {
            accessibilityViewIsModal = properties.addedTraits.contains(.isModal)
            updateRotors()
            passTraitsOn()
        }
    }
    private var rotorSearches: [AccessibilityRotorSearch] = []
    /// What the elements inside were given by this one. 這個元素交給內部元素的內容。
    private var passedOn = NSMapTable<UIView, PassedOn>.weakToStrongObjects()

    /// What one element inside had before, and what it was given. 某個內部元素原有的，以及它被交付的內容。
    @MainActor private final class PassedOn {
        var own: UIAccessibilityTraits
        var written: UIAccessibilityTraits
        /// Traits set from outside stay as they were set, so the state of a control is written with them.
        /// 從外部設定的特徵會維持設定時的樣子，因此控制項的狀態要一併寫入。
        var enabling: NSKeyValueObservation?

        init(own: UIAccessibilityTraits) {
            self.own = own
            written = own
        }

        /// Again whenever the control is enabled or disabled. 控制項啟用或停用時會再次呼叫。
        func write(to view: UIView) {
            var traits = written
            if let control = view as? UIControl, !control.isEnabled { traits.insert(.notEnabled) }
            view.accessibilityTraits = traits
        }
    }

    // MARK: What is inside / 內容

    /// The elements inside, as VoiceOver would find them without this one. 少了這個元素時,VoiceOver 會找到的內部元素。
    static func elements(in view: UIView) -> [UIView] {
        guard !view.isHidden, view.alpha > 0.01, !view.accessibilityElementsHidden else { return [] }
        if view.isAccessibilityElement { return [view] }
        return view.subviews.flatMap(elements(in:))
    }

    private var content: [UIView] { subviews.flatMap(Self.elements(in:)) }
    private var keepsChildren: Bool { properties.keepsChildren(count: content.count) }

    /// The one element this one stands for. 這個元素所代表的唯一元素。
    private var sole: UIView? {
        guard properties.readsContent else { return nil }
        let content = content
        return content.count == 1 ? content[0] : nil
    }

    /// The buttons inside a combined element, which become its actions. 合併元素中的按鈕，成為它的動作。
    private var buttons: [UIView] {
        guard properties.readsContent, !keepsChildren else { return [] }
        let content = content
        return content.count > 1 ? content.filter { $0.accessibilityTraits.contains(.button) } : []
    }

    // MARK: What VoiceOver asks / VoiceOver 的詢問

    override var isAccessibilityElement: Bool {
        get { !keepsChildren && !accessibilityElementsHidden }
        set { _ = newValue }
    }

    override var accessibilityContainerType: UIAccessibilityContainerType {
        get { keepsChildren ? .semanticGroup : .none }
        set { _ = newValue }
    }

    override var accessibilityLabel: String? {
        get {
            if let label = super.accessibilityLabel { return label }
            guard properties.readsContent, !keepsChildren else { return nil }
            let others = buttons.dropFirst()
            let labels = content.filter { !others.contains($0) }.compactMap(\.accessibilityLabel)
            return labels.isEmpty ? nil : labels.joined(separator: ", ")
        }
        set { super.accessibilityLabel = newValue }
    }

    /// The label with the level of the heading, which has no property of its own. 帶有標題層級的標籤；層級沒有自己的屬性。
    override var accessibilityAttributedLabel: NSAttributedString? {
        get {
            guard let label = accessibilityLabel else { return nil }
            guard let level = properties.headingLevel, level != .unspecified else {
                return NSAttributedString(string: label)
            }
            return NSAttributedString(
                string: label, attributes: [.accessibilityTextHeadingLevel: NSNumber(value: level.rawValue)]
            )
        }
        set { super.accessibilityLabel = newValue?.string }
    }

    override var accessibilityValue: String? {
        get { super.accessibilityValue ?? sole?.accessibilityValue }
        set { super.accessibilityValue = newValue }
    }

    override var accessibilityHint: String? {
        get { super.accessibilityHint ?? sole?.accessibilityHint }
        set { super.accessibilityHint = newValue }
    }

    override var accessibilityTraits: UIAccessibilityTraits {
        get {
            var traits = sole?.accessibilityTraits ?? UIAccessibilityTraits()
            traits.formUnion(Self.traits(properties.traits(base: [])))
            traits.subtract(Self.traits(properties.removedTraits))
            if !buttons.isEmpty, !properties.removedTraits.contains(.isButton) { traits.insert(.button) }
            if properties.adjust != nil { traits.insert(.adjustable) }
            return traits
        }
        set { _ = newValue }
    }

    static func traits(_ traits: AccessibilityTraits) -> UIAccessibilityTraits {
        let pairs: [(AccessibilityTraits, UIAccessibilityTraits)] = [
            (.isButton, .button), (.isHeader, .header), (.isSelected, .selected), (.isLink, .link),
            (.isSearchField, .searchField), (.isImage, .image), (.playsSound, .playsSound),
            (.isKeyboardKey, .keyboardKey), (.isStaticText, .staticText), (.isSummaryElement, .summaryElement),
            (.updatesFrequently, .updatesFrequently), (.startsMediaSession, .startsMediaSession),
            (.allowsDirectInteraction, .allowsDirectInteraction), (.causesPageTurn, .causesPageTurn),
            (.isToggle, .toggleButton), (.isTabBar, .tabBar),
        ]
        return pairs.reduce(into: UIAccessibilityTraits()) { result, pair in
            if traits.contains(pair.0) { result.insert(pair.1) }
        }
    }

    /// A container has no traits in UIKit, so without `accessibilityElement(children:)` they go to each element inside, as
    /// SwiftUI's do; what is no longer passed on is taken back.
    /// UIKit 的容器沒有特徵，因此沒有 `accessibilityElement(children:)` 時，特徵交給其中的每個元素，與 SwiftUI 相同;不再交付的會收回。
    private func passTraitsOn() {
        let added = Self.traits(properties.traits(base: [])), removed = Self.traits(properties.removedTraits)
        let actions = ownActions
        let passes = properties.childBehavior == nil && !(added.isEmpty && removed.isEmpty && actions.isEmpty) && keepsChildren
        let targets = passes ? content.filter { !($0 is AccessibilityElementWidget) } : []

        for case let view as UIView in passedOn.keyEnumerator().allObjects where !targets.contains(view) {
            guard let passed = passedOn.object(forKey: view) else { continue }
            passed.written = passed.own
            passed.write(to: view)
            view.accessibilityCustomActions = nil
            passedOn.removeObject(forKey: view)
        }

        for view in targets {
            var current = view.accessibilityTraits
            if view is UIControl { current.remove(.notEnabled) }
            let passed = passedOn.object(forKey: view) ?? PassedOn(own: current)
            // The widget set its own again, as a picker's button does. widget 重新設定了自己的特徵，如 picker 的按鈕。
            if current != passed.written { passed.own = current.subtracting(passed.written.subtracting(passed.own)) }
            passed.written = passed.own.union(added).subtracting(removed)
            passed.write(to: view)
            view.accessibilityCustomActions = actions.isEmpty ? nil : actions
            if passed.enabling == nil, let control = view as? UIControl {
                passed.enabling = control.observe(\.isEnabled) { [weak passed] control, _ in
                    MainActor.assumeIsolated { passed?.write(to: control) }
                }
            }
            passedOn.setObject(passed, forKey: view)
        }
    }

    // MARK: Actions / 動作

    private var ownActions: [UIAccessibilityCustomAction] {
        properties.listedActions(except: [.default, .escape, .magicTap]).map { action in
            UIAccessibilityCustomAction(name: action.kind.name) { _ in
                action.perform()
                return true
            }
        }
    }

    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get {
            let combined = buttons.map { button in
                UIAccessibilityCustomAction(name: button.accessibilityLabel ?? "") { _ in Self.press(button) }
            }
            return ownActions + combined + (sole?.accessibilityCustomActions ?? [])
        }
        set { _ = newValue }
    }

    private static func press(_ view: UIView) -> Bool {
        if view.accessibilityActivate() { return true }
        guard let control = view as? UIControl, control.isEnabled else { return false }
        control.sendActions(for: control.allControlEvents.contains(.primaryActionTriggered) ? .primaryActionTriggered : .touchUpInside)
        return true
    }

    override func accessibilityActivate() -> Bool {
        if let action = properties.action(.default) {
            action()
            return true
        }
        guard let first = sole ?? buttons.first else { return false }
        return Self.press(first)
    }

    override var accessibilityActivationPoint: CGPoint {
        get { sole?.accessibilityActivationPoint ?? super.accessibilityActivationPoint }
        set { super.accessibilityActivationPoint = newValue }
    }

    override func accessibilityIncrement() {
        if let adjust = properties.adjust { adjust(.increment) } else { sole?.accessibilityIncrement() }
    }

    override func accessibilityDecrement() {
        if let adjust = properties.adjust { adjust(.decrement) } else { sole?.accessibilityDecrement() }
    }

    override func accessibilityPerformEscape() -> Bool {
        guard let action = properties.action(.escape) else { return super.accessibilityPerformEscape() }
        action()
        return true
    }

    override func accessibilityPerformMagicTap() -> Bool {
        guard let action = properties.action(.magicTap) else { return super.accessibilityPerformMagicTap() }
        action()
        return true
    }

    // MARK: Rotors

    private func updateRotors() {
        // The same rotors with new closures: keep the places they reached. 相同的 rotor、新的 closure:保留它們抵達過的位置。
        if rotorSearches.map(\.rotor.label) == properties.rotors.map(\.label),
            rotorSearches.map(\.rotor.system) == properties.rotors.map(\.system)
        {
            for (search, rotor) in zip(rotorSearches, properties.rotors) { search.rotor = rotor }
            return
        }
        rotorSearches = properties.rotors.map { AccessibilityRotorSearch($0) }
        accessibilityCustomRotors = rotorSearches.map { search in
            let find: UIAccessibilityCustomRotor.Search = { predicate in
                let found = search.next(
                    after: predicate.currentItem.targetElement,
                    forward: predicate.searchDirection == .next
                ) { (widget: AnyWidget) -> UIView? in
                    let view = (widget.into() as any WidgetProtocol).view!
                    return Self.elements(in: view).first
                }
                return found.map { UIAccessibilityCustomRotorItemResult(targetElement: $0.element, targetRange: nil) }
            }
            if let system = search.rotor.system {
                return UIAccessibilityCustomRotor(systemType: Self.systemType(system), itemSearch: find)
            }
            return UIAccessibilityCustomRotor(name: search.rotor.label, itemSearch: find)
        }
    }

    private static func systemType(_ rotor: AccessibilitySystemRotor) -> UIAccessibilityCustomRotor.SystemRotorType {
        switch rotor.kind {
            case .links(nil): .link
            case .links(true): .visitedLink
            case .links(false): .link
            case .headings(.h1): .headingLevel1
            case .headings(.h2): .headingLevel2
            case .headings(.h3): .headingLevel3
            case .headings(.h4): .headingLevel4
            case .headings(.h5): .headingLevel5
            case .headings(.h6): .headingLevel6
            case .headings: .heading
            case .boldText: .boldText
            case .italicText: .italicText
            case .underlineText: .underlineText
            case .misspelledWords: .misspelledWord
            case .images: .image
            case .textFields: .textField
            case .tables: .table
            case .lists: .list
            case .landmarks: .landmark
        }
    }
}
