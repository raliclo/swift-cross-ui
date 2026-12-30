import AppKit
@_spi(Backends) import SwiftCrossUI

extension AppKitBackend: BackendFeatures.AccessibilityElements {
    public func createAccessibilityElement(wrapping child: Widget) -> Widget {
        if child is AccessibilityElementView { return child }
        let element = AccessibilityElementView()
        element.translatesAutoresizingMaskIntoConstraints = false
        element.clipsToBounds = false
        insert(child, into: element, at: 0)
        setPosition(ofChildAt: 0, in: element, to: .zero)
        return element
    }

    public func updateAccessibilityElement(_ element: Widget, to properties: AccessibilityElementProperties) {
        (element as! AccessibilityElementView).properties = properties
    }
}

/// What `accessibilityLabel(_:)` and the others last said about a view. `accessibilityLabel(_:)` 等 modifier 對一個 view 最後所說的內容。
struct AccessibilitySaid {
    var label: String?
    var value: String?
    var hint: String?
    var isHidden = false
}

extension NSView {
    private static let saidKey = UnsafeRawPointer(UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1))

    /// Kept beside AppKit's own properties, because an `AccessibilityElementView` must not ask for those. **AppKit's own
    /// getter for an attribute without a value, called while AppKit is asking for another one, makes AppKit answer
    /// kAXErrorAttributeUnsupported to that one:** a role that was returned did not arrive, and with
    /// `isAccessibilityHidden()` in `isAccessibilityElement` the window lost all its children (AXUIElement, macOS 27.4 and
    /// the macOS CI image, 2026-12-30).
    /// 與 AppKit 自己的屬性並存，因為 `AccessibilityElementView` 不可以詢問那些屬性。**在 AppKit 詢問某個屬性的途中，呼叫 AppKit 自己對另一個「沒有值」的屬性的
    /// getter,會使 AppKit 對原本那一個回答 kAXErrorAttributeUnsupported**:已經回傳的角色沒有送達；而在 `isAccessibilityElement` 中使用
    /// `isAccessibilityHidden()` 時，視窗失去了所有子元素(以 AXUIElement 於 macOS 27.4 與 macOS CI 映像量測,2026-12-30)。
    var accessibilitySaid: AccessibilitySaid {
        get { objc_getAssociatedObject(self, Self.saidKey) as? AccessibilitySaid ?? AccessibilitySaid() }
        set { objc_setAssociatedObject(self, Self.saidKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}

/// The view VoiceOver lands on for a view with accessibility modifiers. What the app did not say is read from the views
/// inside when VoiceOver asks, so a text that changed later is read as it is now.
///
/// What a trait becomes was read off SwiftUI's own tree with AXUIElement (macOS 27.4, 2026-12-30): `isHeader` is an
/// AXHeading, `isKeyboardKey` a button, `isToggle` an AXCheckBox with the AXToggle subrole, `isSearchField` an
/// AXTextField with AXSearchField. `updatesFrequently`, `playsSound`, `startsMediaSession`, `allowsDirectInteraction`,
/// `causesPageTurn`, `isSummaryElement` and `isTabBar` changed nothing there: NSAccessibility has no attribute for the
/// first six. A tab bar has the role AXTabGroup, which is used here.
///
/// 帶有無障礙 modifier 的 view 中 VoiceOver 會停留的那個 view。app 沒有說明的部分，在 VoiceOver 詢問時才從其中的 view 讀出，因此之後改變的文字會照現況唸出。
/// 各特徵的對應是以 AXUIElement 從 SwiftUI 自己的樹讀出的(macOS 27.4,2026-12-30):`isHeader` 為 AXHeading,`isKeyboardKey` 為按鈕，
/// `isToggle` 為帶 AXToggle 子角色的 AXCheckBox,`isSearchField` 為帶 AXSearchField 的 AXTextField。其餘七個在那裡沒有任何改變：NSAccessibility 對
/// 前六個沒有屬性；分頁列有 AXTabGroup 角色，此處採用。
final class AccessibilityElementView: NSView {
    var properties = AccessibilityElementProperties() {
        didSet { updateRotors() }
    }
    private var rotorSearches: [AccessibilityRotorSearch] = []

    // MARK: What is inside / 內容

    struct Item {
        var view: NSView
        var traits: AccessibilityTraits = []
        var label: String?
        var value: Any?
        var hint: String?
        var press: (() -> Bool)?
    }

    /// The elements inside, as VoiceOver would find them without this one. 少了這個元素時,VoiceOver 會找到的內部元素。
    static func items(in view: NSView) -> [Item] {
        let said = view.accessibilitySaid
        guard !view.isHidden, !said.isHidden else { return [] }
        if let element = view as? AccessibilityElementView, !element.keepsChildren {
            return [
                Item(
                    view: element, traits: element.traits, label: element.accessibilityLabel(),
                    value: element.accessibilityValue(), hint: element.accessibilityHelp(), press: { element.accessibilityPerformPress() }
                )
            ]
        }
        if let button = view as? NSCustomButton {
            return [
                Item(
                    view: button.accessibilityButton, traits: .isButton, label: button.accessibilityButton.accessibilityLabel(),
                    value: said.value, hint: said.hint, press: { button.accessibilityPerformPress() }
                )
            ]
        }
        if let field = view as? NSTextField, !field.isEditable {
            let text = said.label.flatMap { $0.isEmpty ? nil : $0 } ?? field.stringValue
            return text.isEmpty ? [] : [Item(view: field, traits: .isStaticText, label: text, value: said.value, hint: said.hint)]
        }
        if let image = view as? NSImageView {
            return [Item(view: image, traits: .isImage, label: said.label, value: said.value, hint: said.hint)]
        }
        if let control = view as? NSControl {
            return [
                Item(
                    view: control, traits: control is NSButton ? .isButton : [], label: said.label,
                    value: said.value ?? control.accessibilityValue(), hint: said.hint, press: { control.accessibilityPerformPress() }
                )
            ]
        }
        return view.subviews.flatMap(items(in:))
    }

    private var content: [Item] { subviews.flatMap(Self.items(in:)) }
    var keepsChildren: Bool { properties.keepsChildren(count: content.count) }

    /// The one element this one stands for. 這個元素所代表的唯一元素。
    private var sole: Item? {
        guard properties.readsContent else { return nil }
        let content = content
        return content.count == 1 ? content[0] : nil
    }

    /// The buttons inside a combined element, which become its actions. 合併元素中的按鈕，成為它的動作。
    private var buttons: [Item] {
        guard properties.readsContent, !keepsChildren else { return [] }
        let content = content
        return content.count > 1 ? content.filter { $0.traits.contains(.isButton) } : []
    }

    fileprivate var traits: AccessibilityTraits {
        properties.traits(base: buttons.isEmpty ? sole?.traits ?? [] : .isButton)
    }

    // MARK: What VoiceOver asks / VoiceOver 的詢問

    override func isAccessibilityElement() -> Bool { !accessibilitySaid.isHidden }

    override func accessibilityChildren() -> [Any]? {
        guard !accessibilitySaid.isHidden else { return [] }
        return keepsChildren ? super.accessibilityChildren() : []
    }

    override func accessibilityRole() -> NSAccessibility.Role? {
        let traits = traits
        if traits.contains(.isHeader) { return NSAccessibility.Role(rawValue: "AXHeading") }
        if traits.contains(.isLink) { return .link }
        if traits.contains(.isSearchField) { return .textField }
        if traits.contains(.isToggle) { return .checkBox }
        if traits.contains(.isTabBar) { return .tabGroup }
        if !traits.isDisjoint(with: [.isButton, .isKeyboardKey]) { return .button }
        if traits.contains(.isImage) { return .image }
        if keepsChildren { return .group }
        // A button that is one no more is its text. 不再是按鈕的按鈕，就是它的文字。
        if let sole, let control = sole.view as? NSControl, sole.traits.isDisjoint(with: [.isStaticText, .isButton]) {
            return control.accessibilityRole()
        }
        return traits.contains(.isStaticText) || properties.adjust == nil ? .staticText : .incrementor
    }

    override func accessibilitySubrole() -> NSAccessibility.Subrole? {
        let traits = traits
        if traits.contains(.isSearchField) { return .searchField }
        return traits.contains(.isToggle) ? .toggle : nil
    }

    override func accessibilityRoleDescription() -> String? {
        guard let role = accessibilityRole() else { return nil }
        return role.description(with: accessibilitySubrole())
    }

    override func accessibilityLabel() -> String? {
        if let label = accessibilitySaid.label, !label.isEmpty { return label }
        guard properties.readsContent, !keepsChildren else { return nil }
        let others = buttons.dropFirst().map(\.view)
        let labels = content.filter { !others.contains($0.view) }.compactMap(\.label).filter { !$0.isEmpty }
        return labels.isEmpty ? nil : labels.joined(separator: ", ")
    }

    override func accessibilityValue() -> Any? {
        if let value = accessibilitySaid.value { return value }
        switch accessibilityRole()?.rawValue {
            case "AXHeading":
                return properties.headingLevel.flatMap { $0 == .unspecified ? nil : NSNumber(value: $0.rawValue) }
            case NSAccessibility.Role.checkBox.rawValue:
                return NSNumber(value: traits.contains(.isSelected))
            case NSAccessibility.Role.staticText.rawValue:
                // Static text is read from its value. 靜態文字由它的值唸出。
                return sole?.value ?? accessibilityLabel()
            default:
                return sole?.value
        }
    }

    override func accessibilityHelp() -> String? {
        accessibilitySaid.hint ?? sole?.hint
    }

    override func isAccessibilitySelected() -> Bool { traits.contains(.isSelected) }
    override func isAccessibilityModal() -> Bool { traits.contains(.isModal) }
    override func isAccessibilityEnabled() -> Bool { sole?.view.isAccessibilityEnabled() ?? true }

    // MARK: Actions / 動作

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        let gestures: Set<AccessibilityActionKind> = [.default, .escape, .delete, .showMenu]
        return properties.listedActions(except: gestures).map { action in
            NSAccessibilityCustomAction(name: action.kind.name) {
                action.perform()
                return true
            }
        } + buttons.map { button in
            NSAccessibilityCustomAction(name: button.label ?? "") { button.press?() ?? false }
        }
    }

    private func perform(_ kind: AccessibilityActionKind) -> Bool {
        guard let action = properties.action(kind) else { return false }
        action()
        return true
    }

    override func accessibilityPerformPress() -> Bool {
        perform(.default) || (sole ?? buttons.first)?.press?() ?? false
    }

    override func accessibilityPerformCancel() -> Bool { perform(.escape) }
    override func accessibilityPerformDelete() -> Bool { perform(.delete) }
    override func accessibilityPerformShowMenu() -> Bool { perform(.showMenu) }

    override func accessibilityPerformIncrement() -> Bool {
        guard let adjust = properties.adjust else { return sole?.view.accessibilityPerformIncrement() ?? false }
        adjust(.increment)
        return true
    }

    override func accessibilityPerformDecrement() -> Bool {
        guard let adjust = properties.adjust else { return sole?.view.accessibilityPerformDecrement() ?? false }
        adjust(.decrement)
        return true
    }

    /// Without this, AppKit lists every action the class implements. 少了它,AppKit 會列出這個類別實作的每個動作。
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        switch selector {
            case #selector(accessibilityPerformPress):
                return properties.action(.default) != nil || !buttons.isEmpty || sole?.press != nil
            case #selector(accessibilityPerformCancel): return properties.action(.escape) != nil
            case #selector(accessibilityPerformDelete): return properties.action(.delete) != nil
            case #selector(accessibilityPerformShowMenu): return properties.action(.showMenu) != nil
            case #selector(accessibilityPerformIncrement), #selector(accessibilityPerformDecrement):
                if properties.adjust != nil { return true }
                return sole?.view is NSSlider || sole?.view is NSStepper
            case #selector(isAccessibilitySelected): return traits.contains(.isSelected)
            default: return super.isAccessibilitySelectorAllowed(selector)
        }
    }

    // MARK: Rotors

    override func accessibilityCustomRotors() -> [NSAccessibilityCustomRotor] {
        rotorSearches.map { search in
            if let system = search.rotor.system {
                return NSAccessibilityCustomRotor(rotorType: system.appKitType, itemSearchDelegate: self)
            }
            return NSAccessibilityCustomRotor(label: search.rotor.label, itemSearchDelegate: self)
        }
    }

    private func updateRotors() {
        // The same rotors with new closures: keep the places they reached. 相同的 rotor、新的 closure:保留它們抵達過的位置。
        if rotorSearches.map(\.rotor.label) == properties.rotors.map(\.label),
            rotorSearches.map(\.rotor.system) == properties.rotors.map(\.system)
        {
            for (search, rotor) in zip(rotorSearches, properties.rotors) { search.rotor = rotor }
        } else {
            rotorSearches = properties.rotors.map { AccessibilityRotorSearch($0) }
        }
    }
}

extension AccessibilityElementView: @preconcurrency NSAccessibilityCustomRotorItemSearchDelegate {
    func rotor(
        _ rotor: NSAccessibilityCustomRotor,
        resultFor parameters: NSAccessibilityCustomRotor.SearchParameters
    ) -> NSAccessibilityCustomRotor.ItemResult? {
        let search = rotorSearches.first { search in
            search.rotor.system.map { $0.appKitType == rotor.type } ?? (search.rotor.label == rotor.label)
        }
        let found = search?.next(
            after: parameters.currentItem?.targetElement, forward: parameters.searchDirection == .next
        ) { (widget: AnyWidget) -> NSView? in
            Self.items(in: widget.into()).first?.view
        }
        guard let found else { return nil }
        let result = NSAccessibilityCustomRotor.ItemResult(targetElement: found.element)
        result.customLabel = found.label
        return result
    }
}
