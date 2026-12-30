import CGtk
import Gtk
import GtkCHelpers
@_spi(Backends) import SwiftCrossUI

extension GtkBackend: BackendFeatures.AccessibilityElements {
    public func createAccessibilityElement(wrapping child: Widget) -> Widget {
        child is AccessibilityElementFixed ? child : AccessibilityElementFixed(around: child)
    }

    public func updateAccessibilityElement(_ element: Widget, to properties: AccessibilityElementProperties) {
        let element = (element as! AccessibilityElementFixed).element
        element.properties = properties
        element.refresh()
    }

    /// The widget whose accessible properties `widget`'s are. 其無障礙屬性即為 `widget` 之屬性的那個 widget。
    func accessibilityTarget(of widget: Widget) -> Widget {
        (widget as? AccessibilityElementFixed)?.inner ?? widget
    }
}

/// Holds the element, which is a widget inside it. GTK fixes a widget's role while it is in a window, so a new role means
/// taking the element out and putting it back; that is safe only in a container of our own.
/// 容納元素，元素是其中的一個 widget。widget 位於視窗內時 GTK 會固定其角色，因此更換角色就得把元素取出再放回；只有在自己的容器裡這麼做才安全。
final class AccessibilityElementFixed: PassthroughFixed {
    let inner = PassthroughFixed()
    let element: GtkAccessibilityElement

    @MainActor
    init(around child: Widget) {
        element = GtkAccessibilityElement(inner.widgetPointer)
        super.init()
        put(inner, x: 0, y: 0)
        inner.put(child, x: 0, y: 0)
    }
}

/// One element a view with accessibility modifiers makes, held by its widget.
///
/// GTK (4.22 source, `gtkatspicontext.c`) passes a role, a name, a description, a value text, a level, `selected` and
/// `modal` on to AT-SPI, and a widget's own action group as its actions. AT-SPI has no field for `playsSound`,
/// `startsMediaSession`, `allowsDirectInteraction`, `causesPageTurn` and `isSummaryElement`, and none for rotors; a text
/// with `updatesFrequently` is announced when it changes.
///
/// 帶有無障礙 modifier 的 view 所產生的一個元素，由其 widget 持有。GTK(4.22 原始碼 `gtkatspicontext.c`)會把角色、名稱、說明、值文字、層級、`selected`
/// 與 `modal` 傳給 AT-SPI,並以 widget 自己的 action group 作為動作。AT-SPI 對 `playsSound`、`startsMediaSession`、`allowsDirectInteraction`、
/// `causesPageTurn` 與 `isSummaryElement` 沒有欄位，對 rotor 也沒有；帶有 `updatesFrequently` 的文字在改變時會被宣讀。
@MainActor
final class GtkAccessibilityElement {
    private static let key = "scui-accessibility-element"
    /// Elements alive, so an app without any pays nothing when a text changes. 存活的元素數，讓沒有任何元素的 app 在文字改變時不付出代價。
    nonisolated(unsafe) private static var count = 0

    /// The widget holds this object, so it outlives it. widget 持有這個物件，因此比它活得久。
    let widget: GtkWidgetPointer
    var properties = AccessibilityElementProperties() {
        didSet { updateRotors() }
    }
    private(set) var rotorSearches: [AccessibilityRotorSearch] = []

    private var shownRole = GTK_ACCESSIBLE_ROLE_GENERIC
    private var shownLabel: String?
    private var shownValue: String?
    private var shownHint: String?
    private var shownStates: [String: Bool] = [:]
    private var shownLevel: Int32?
    private var shownActions: [String] = []
    private var isRefreshing = false

    init(_ widget: GtkWidgetPointer) {
        self.widget = widget
        Self.count += 1
        g_object_set_data_full(widget.object, Self.key, Unmanaged.passRetained(self).toOpaque()) { pointer in
            guard let pointer else { return }
            GtkAccessibilityElement.count -= 1
            Unmanaged<GtkAccessibilityElement>.fromOpaque(pointer).release()
        }
    }

    static func of(_ widget: GtkWidgetPointer) -> GtkAccessibilityElement? {
        g_object_get_data(widget.object, key).map { Unmanaged.fromOpaque($0).takeUnretainedValue() }
    }

    /// Something inside may be read differently now. 內部的某些東西現在讀起來可能不同了。
    static func contentChanged(in widget: GtkWidgetPointer) {
        guard count > 0 else { return }
        var current: GtkWidgetPointer? = widget
        while let widget = current {
            of(widget)?.refresh()
            current = gtk_widget_get_parent(widget)
        }
    }

    // MARK: What it is / 它是什麼

    private var content: [GtkAccessibleItem] {
        guard properties.readsContent else { return [] }
        return GtkAccessibleItem.children(of: widget).flatMap(GtkAccessibleItem.leaves(at:))
    }

    var keepsChildren: Bool { properties.keepsChildren(count: content.count) }

    var sole: GtkAccessibleItem? {
        let content = content
        return content.count == 1 ? content[0] : nil
    }

    private var buttons: [GtkAccessibleItem] {
        let content = content
        guard content.count > 1, !properties.keepsChildren(count: content.count) else { return [] }
        return content.filter { $0.traits.contains(.isButton) }
    }

    var traits: AccessibilityTraits {
        properties.traits(base: buttons.isEmpty ? sole?.traits ?? [] : .isButton)
    }

    var role: GtkAccessibleItem.Role {
        let traits = traits
        if traits.contains(.isHeader) { return .heading }
        if traits.contains(.isLink) { return .link }
        if traits.contains(.isSearchField) { return .searchField }
        if traits.contains(.isToggle) { return .toggle }
        if traits.contains(.isTabBar) { return .tabBar }
        if !traits.isDisjoint(with: [.isButton, .isKeyboardKey]) { return .button }
        if traits.contains(.isImage) { return .image }
        if keepsChildren { return .group }
        if let sole, sole.role != .button, sole.role != .image { return sole.role }
        return properties.adjust == nil ? .staticText : .slider
    }

    var item: GtkAccessibleItem {
        let keeps = keepsChildren
        let traits = traits
        return GtkAccessibleItem(
            widget: widget, role: role, traits: traits, label: label,
            value: GtkAccessibleItem.text(.value, of: widget) ?? sole?.value,
            isOn: traits.contains(.isToggle) ? traits.contains(.isSelected) : sole?.isOn ?? false,
            element: self,
            children: keeps ? GtkAccessibleItem.children(of: widget).flatMap(GtkAccessibleItem.tree(at:)) : []
        )
    }

    var label: String? {
        if let label = GtkAccessibleItem.text(.label, of: widget) { return label }
        guard properties.readsContent, !keepsChildren else { return nil }
        let others = Set(buttons.dropFirst().map(\.widget))
        let labels = content.filter { !others.contains($0.widget) }.compactMap(\.label).filter { !$0.isEmpty }
        return labels.isEmpty ? nil : labels.joined(separator: ", ")
    }

    // MARK: What it does / 它能做什麼

    var canPress: Bool { properties.action(.default) != nil || !buttons.isEmpty || sole?.canPress == true }

    func press() -> Bool {
        if let action = properties.action(.default) {
            action()
            return true
        }
        return (sole ?? buttons.first)?.press() ?? false
    }

    var adjust: (@MainActor (AccessibilityAdjustmentDirection) -> Void)? {
        if let adjust = properties.adjust { return adjust }
        return sole?.adjust
    }

    var namedActions: [(name: String, perform: @MainActor () -> Void)] {
        properties.listedActions(except: [.default]).map { action in (action.kind.name, action.perform) }
            + buttons.map { button in (button.label ?? "", { _ = button.press() }) }
    }

    private func updateRotors() {
        if rotorSearches.map(\.rotor.label) == properties.rotors.map(\.label),
            rotorSearches.map(\.rotor.system) == properties.rotors.map(\.system)
        {
            for (search, rotor) in zip(rotorSearches, properties.rotors) { search.rotor = rotor }
        } else {
            rotorSearches = properties.rotors.map { AccessibilityRotorSearch($0) }
        }
    }

    // MARK: Telling GTK / 告訴 GTK

    /// Brings what GTK was told up to date. GTK pulls nothing: it has to be told each time. 更新 GTK 所知的內容。GTK 不會主動讀取，每次都必須告訴它。
    func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let traits = traits
        let keeps = keepsChildren
        for child in GtkAccessibleItem.children(of: widget) { GtkBackend.setElementHides(child, !keeps) }
        setRole(gtkRole(role))

        let label = label
        if label != shownLabel {
            let isChange = shownLabel != nil
            shownLabel = label
            GtkBackend.setAccessible(widget, GTK_ACCESSIBLE_PROPERTY_LABEL, to: label)
            if isChange, let label, traits.contains(.updatesFrequently) {
                gtk_accessible_announce(OpaquePointer(widget), label, GTK_ACCESSIBLE_ANNOUNCEMENT_PRIORITY_LOW)
                #if os(Windows)
                    GtkUIAutomation.liveTextChanged(widget)
                #endif
            }
        }
        let value = GtkAccessibleItem.text(.value, of: widget) ?? sole?.value
        if value != shownValue {
            shownValue = value
            GtkBackend.setAccessible(widget, GTK_ACCESSIBLE_PROPERTY_VALUE_TEXT, to: value)
        }
        let hint = GtkAccessibleItem.text(.hint, of: widget) ?? sole?.hint
        if hint != shownHint {
            shownHint = hint
            GtkBackend.setAccessible(widget, GTK_ACCESSIBLE_PROPERTY_DESCRIPTION, to: hint)
        }

        setState("selected", traits.contains(.isSelected)) { on in
            var state = GTK_ACCESSIBLE_STATE_SELECTED
            var value = GValue()
            gtk_accessible_state_init_value(state, &value)
            g_value_set_int(&value, on ? 1 : 0)
            gtk_accessible_update_state_value(OpaquePointer(widget), 1, &state, &value)
            g_value_unset(&value)
        }
        if role == .toggle || role == .checkBox {
            let isOn = traits.contains(.isToggle) ? traits.contains(.isSelected) : sole?.isOn ?? false
            var state = GTK_ACCESSIBLE_STATE_CHECKED
            var value = GValue()
            // An int: `gtk_accessible_state_init_value` makes an enum, which GTK then reads with `g_value_get_int`.
            // 用 int:`gtk_accessible_state_init_value` 產生的是 enum,而 GTK 接著以 `g_value_get_int` 讀取它。
            g_value_init(&value, GType(6 << G_TYPE_FUNDAMENTAL_SHIFT))
            g_value_set_int(&value, isOn ? 1 : 0)
            gtk_accessible_update_state_value(OpaquePointer(widget), 1, &state, &value)
            g_value_unset(&value)
        }
        setState("modal", traits.contains(.isModal)) { on in
            var property = GTK_ACCESSIBLE_PROPERTY_MODAL
            var value = GValue()
            gtk_accessible_property_init_value(property, &value)
            g_value_set_boolean(&value, on ? 1 : 0)
            gtk_accessible_update_property_value(OpaquePointer(widget), 1, &property, &value)
            g_value_unset(&value)
        }
        let level = role == .heading ? properties.headingLevel.map { Int32($0.rawValue) }.flatMap { $0 > 0 ? $0 : nil } : nil
        if level != shownLevel {
            shownLevel = level
            var property = GTK_ACCESSIBLE_PROPERTY_LEVEL
            if let level {
                var value = GValue()
                gtk_accessible_property_init_value(property, &value)
                g_value_set_int(&value, level)
                gtk_accessible_update_property_value(OpaquePointer(widget), 1, &property, &value)
                g_value_unset(&value)
            } else {
                gtk_accessible_reset_property(OpaquePointer(widget), property)
            }
        }
        refreshActions()
    }

    private func setState(_ name: String, _ on: Bool, apply: (Bool) -> Void) {
        guard shownStates[name] ?? false != on else { return }
        shownStates[name] = on
        apply(on)
    }

    /// Every action by name, the default one first. 依名稱列出的所有動作，預設動作在最前。
    private var listed: [(name: String, perform: @MainActor () -> Void)] {
        var actions: [(name: String, perform: @MainActor () -> Void)] = []
        if canPress { actions.append((AccessibilityActionKind.default.name, { [self] in _ = press() })) }
        actions += namedActions
        if let adjust {
            actions.append(("Increment", { adjust(.increment) }))
            actions.append(("Decrement", { adjust(.decrement) }))
        }
        return actions
    }

    /// AT-SPI lists a widget's own action group, as "action." and the name. AT-SPI 會列出 widget 自己的 action group,名稱為 "action." 加上動作名。
    private func refreshActions() {
        let names = listed.map(\.name)
        guard names != shownActions else { return }
        shownActions = names
        guard !names.isEmpty else {
            gtk_widget_insert_action_group(widget, "action", nil)
            return
        }
        let group = Gtk.GSimpleActionGroup()
        for name in names where !name.isEmpty {
            let action = Gtk.GSimpleAction(name: name) { [weak self] in
                // The closures are this commit's, not those of the commit that made the group. closure 是此次 commit 的，而非建立群組那次的。
                self?.listed.first { $0.name == name }?.perform()
            }
            group.addAction(action)
        }
        gtk_widget_insert_action_group(widget, "action", group.actionGroupPointer)
        g_object_unref(UnsafeMutableRawPointer(group.actionGroupPointer))
    }

    private func setRole(_ role: GtkAccessibleRole) {
        guard role != shownRole else { return }
        shownRole = role
        func set() {
            var value = GValue()
            g_value_init(&value, gtk_accessible_role_get_type())
            g_value_set_enum(&value, gint(role.rawValue))
            g_object_set_property(widget.object, "accessible-role", &value)
            g_value_unset(&value)
        }
        guard let root = gtk_widget_get_root(widget), let parent = gtk_widget_get_parent(widget) else {
            set()
            return
        }
        let fixed = UnsafeMutableRawPointer(parent).assumingMemoryBound(to: GtkFixed.self)
        let focus = gtk_root_get_focus(root).flatMap { gtk_widget_is_ancestor($0, widget) != 0 ? $0 : nil }
        g_object_ref(UnsafeMutableRawPointer(widget))
        gtk_fixed_remove(fixed, widget)
        set()
        gtk_fixed_put(fixed, widget, 0, 0)
        g_object_unref(UnsafeMutableRawPointer(widget))
        if let focus { gtk_widget_grab_focus(focus) }
    }

    private func gtkRole(_ role: GtkAccessibleItem.Role) -> GtkAccessibleRole {
        switch role {
            case .group: GTK_ACCESSIBLE_ROLE_GROUP
            case .staticText: GTK_ACCESSIBLE_ROLE_LABEL
            case .button: GTK_ACCESSIBLE_ROLE_BUTTON
            case .heading: GTK_ACCESSIBLE_ROLE_HEADING
            case .link: GTK_ACCESSIBLE_ROLE_LINK
            case .searchField: GTK_ACCESSIBLE_ROLE_SEARCH_BOX
            case .textField: GTK_ACCESSIBLE_ROLE_TEXT_BOX
            case .image: GTK_ACCESSIBLE_ROLE_IMG
            case .toggle: GTK_ACCESSIBLE_ROLE_SWITCH
            case .checkBox: GTK_ACCESSIBLE_ROLE_CHECKBOX
            case .tabBar: GTK_ACCESSIBLE_ROLE_TAB_LIST
            case .slider: GTK_ACCESSIBLE_ROLE_SLIDER
            case .comboBox: GTK_ACCESSIBLE_ROLE_COMBO_BOX
            case .progress: GTK_ACCESSIBLE_ROLE_PROGRESS_BAR
        }
    }
}
