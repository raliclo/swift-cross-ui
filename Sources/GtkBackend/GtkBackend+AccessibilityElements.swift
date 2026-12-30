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
/// `startsMediaSession`, `allowsDirectInteraction`, `causesPageTurn` and `isSummaryElement`; a text
/// with `updatesFrequently` is announced when it changes.
///
/// AT-SPI has no rotors either, so each is two actions, which move the keyboard focus. That is what Orca goes by, and
/// nothing else is left: GTK answers `GrabFocus` and `ScrollTo` of `org.a11y.atspi.Component` with "not supported" (4.22
/// source, `gtkatspicomponent.c`), and has no call for a focus that is only the reader's. A text takes the focus for as
/// long as it has it, as `tabindex="-1"` lets one on the web.
///
/// 帶有無障礙 modifier 的 view 所產生的一個元素，由其 widget 持有。GTK(4.22 原始碼 `gtkatspicontext.c`)會把角色、名稱、說明、值文字、層級、`selected`
/// 與 `modal` 傳給 AT-SPI,並以 widget 自己的 action group 作為動作。AT-SPI 對 `playsSound`、`startsMediaSession`、`allowsDirectInteraction`、
/// `causesPageTurn` 與 `isSummaryElement` 沒有欄位；帶有 `updatesFrequently` 的文字在改變時會被宣讀。
/// AT-SPI 也沒有 rotor,因此每個 rotor 是兩個動作，移動鍵盤焦點。Orca 依此移動，而且沒有別的途徑:GTK 對 `org.a11y.atspi.Component` 的 `GrabFocus` 與 `ScrollTo` 都回答「不支援」
/// (4.22 原始碼 `gtkatspicomponent.c`),也沒有「只屬於閱讀器的焦點」的呼叫。文字只在持有焦點期間可以取得焦點，如同網頁上的 `tabindex="-1"`。
@MainActor
final class GtkAccessibilityElement {
    private static let key = "scui-accessibility-element"
    /// Elements alive, so an app without any pays nothing when a text changes. 存活的元素數，讓沒有任何元素的 app 在文字改變時不付出代價。
    nonisolated(unsafe) private static var count = 0

    /// The widget holds this object, so it outlives it. widget 持有這個物件，因此比它活得久。
    let widget: GtkWidgetPointer
    var properties = AccessibilityElementProperties() {
        didSet {
            updateRotors()
            rotorActions.rotors = properties.rotors
        }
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

    let rotorActions = AccessibilityRotorActions()

    /// Goes to the entry a rotor action leads to; the reader is there when GTK has moved the focus. The entry gets the actions
    /// too, since a screen reader lists those of the element it is on.
    /// 前往 rotor 動作所通往的站；GTK 移動焦點後，閱讀器就在那裡。該站也會得到這些動作，因為螢幕閱讀器列出的是它所在元素的動作。
    fileprivate func runRotorAction(_ action: Int, from entry: Int?) {
        let found = rotorActions.step(action, from: entry) { widget -> GtkWidgetPointer? in
            let widget: Gtk.Widget = widget.into()
            return GtkAccessibleItem.leaves(at: widget.widgetPointer).first?.widget
        }
        guard let found else { return }
        GtkRotorStop.set(entry: found.entry, of: self, at: found.element)
        GtkAccessibleFocus.move(to: found.element)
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
        return actions + GtkRotorStop.actions(at: widget)
    }

    /// AT-SPI lists a widget's own action group, as "action." and the name. AT-SPI 會列出 widget 自己的 action group,名稱為 "action." 加上動作名。
    fileprivate func refreshActions() {
        let names = listed.map(\.name)
        refreshStandIns(names)
        guard names != shownActions else { return }
        shownActions = names
        Self.show(names, on: widget) { [weak self] in self?.listed ?? [] }
    }

    /// `actions` is asked when one runs, so the closures are the last commit's. `actions` 在執行時才詢問，因此 closure 是最後一次 commit 的。
    fileprivate static func show(
        _ names: [String], on widget: GtkWidgetPointer,
        actions: @escaping @MainActor () -> [(name: String, perform: @MainActor () -> Void)]
    ) {
        guard !names.isEmpty else {
            gtk_widget_insert_action_group(widget, "action", nil)
            return
        }
        let group = Gtk.GSimpleActionGroup()
        for name in names where !name.isEmpty {
            group.addAction(Gtk.GSimpleAction(name: name) { actions().first { $0.name == name }?.perform() })
        }
        gtk_widget_insert_action_group(widget, "action", group.actionGroupPointer)
        g_object_unref(UnsafeMutableRawPointer(group.actionGroupPointer))
    }

    // MARK: AccessKit

    private var standIns: [GtkWidgetPointer] = []
    private var shownStandIns: [String] = []

    /// GTK's AccessKit backend (4.22 source, `gtkaccesskitcontext.c`) offers a click on a GtkButton, a GtkModelButton, a
    /// GtkSwitch and a GtkExpander, has the other actions as still to do, and never reads an action group. So there each
    /// action is a GtkButton inside the element that cannot be seen, clicked or tabbed to, as the buttons for the
    /// actions are in WinUIBackend and in GtkBackend's own bridge.
    /// GTK 的 AccessKit backend(4.22 原始碼 `gtkaccesskitcontext.c`)只為 GtkButton、GtkModelButton、GtkSwitch 與 GtkExpander 提供 click,其他動作仍列為待辦，也從不讀取
    /// action group。因此在那裡，每個動作是元素內一顆看不見、點不到、也無法以 Tab 抵達的 GtkButton,如同 WinUIBackend 與 GtkBackend 自己的橋接以按鈕代表動作。
    private func refreshStandIns(_ names: [String]) {
        guard GtkAccessibilityBridge.usesAccessKit else { return }
        // Two elements with one name would be the same to a reader: the press is called what the element is. 按下的動作以元素的名稱命名。
        let labels = names.enumerated().map { $0.offset == 0 && canPress ? label ?? $0.element : $0.element }
        guard labels != shownStandIns else { return }
        shownStandIns = labels
        let fixed = UnsafeMutableRawPointer(widget).assumingMemoryBound(to: GtkFixed.self)
        for button in standIns { gtk_fixed_remove(fixed, button) }
        standIns = labels.enumerated().map { index, label in
            let button = GtkAccessibleItem.makeStandIn(label) { [weak self] in
                guard let self, listed.indices.contains(index) else { return }
                listed[index].perform()
            }
            gtk_fixed_put(fixed, button, 0, 0)
            return button
        }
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

/// An entry a rotor action led to. 某個 rotor 動作所通往的站。
@MainActor
private final class GtkRotorStop {
    private static let key = "scui-accessibility-rotor-stop"

    private weak var element: GtkAccessibilityElement?
    private var entry: Int

    private init(entry: Int, of element: GtkAccessibilityElement) {
        self.entry = entry
        self.element = element
    }

    private static func of(_ widget: GtkWidgetPointer) -> GtkRotorStop? {
        g_object_get_data(widget.object, key).map { Unmanaged.fromOpaque($0).takeUnretainedValue() }
    }

    static func set(entry: Int, of element: GtkAccessibilityElement, at widget: GtkWidgetPointer) {
        let stop = Unmanaged.passRetained(GtkRotorStop(entry: entry, of: element)).toOpaque()
        g_object_set_data_full(widget.object, key, stop) { pointer in
            if let pointer { Unmanaged<GtkRotorStop>.fromOpaque(pointer).release() }
        }
        if let own = GtkAccessibilityElement.of(widget) {
            own.refreshActions()
        } else {
            nonisolated(unsafe) let widget = widget
            GtkAccessibilityElement.show(actions(at: widget).map(\.name), on: widget) { actions(at: widget) }
        }
    }

    /// The rotor actions at `widget`: those of its own element, or of the rotor it is an entry of. `widget` 處的 rotor 動作：自己的元素的，或它所屬 rotor 的。
    static func actions(at widget: GtkWidgetPointer) -> [(name: String, perform: @MainActor () -> Void)] {
        var actions: [(name: String, perform: @MainActor () -> Void)] = []
        func add(_ element: GtkAccessibilityElement?, from entry: Int?) {
            guard let element, GtkAccessibilityBridge.needsRotorActions else { return }
            for (index, name) in element.rotorActions.names.enumerated() {
                actions.append((name, { [weak element] in element?.runRotorAction(index, from: entry) }))
            }
        }
        add(GtkAccessibilityElement.of(widget), from: nil)
        if let stop = of(widget) { add(stop.element, from: stop.entry) }
        return actions
    }
}

extension GtkAccessibleItem {
    /// The actions that stand for rotors, for the bridges that have none. 代表 rotor 的動作，供沒有 rotor 的橋接使用。
    var rotorActions: [(name: String, perform: @MainActor () -> Void)] { GtkRotorStop.actions(at: widget) }
}

/// Moves the keyboard focus to any widget, also one that does not take it, such as a text. 把鍵盤焦點移到任何 widget,包括平常不接受焦點的，例如文字。
@MainActor
enum GtkAccessibleFocus {
    private static let key = "scui-accessibility-focus-watched"
    /// Can be focused only while it is. 只在持有焦點期間可以取得焦點。
    private static var borrower: GtkWidgetReference?

    static func move(to widget: GtkWidgetPointer) {
        guard let root = gtk_widget_get_root(widget), gtk_widget_grab_focus(widget) == 0 else { return }
        let object = UnsafeMutableRawPointer(root).assumingMemoryBound(to: CGtk.GObject.self)
        if g_object_get_data(object, key) == nil {
            g_object_set_data(object, key, UnsafeMutableRawPointer(root))
            let moved: @convention(c) (OpaquePointer?, OpaquePointer?, gpointer?) -> Void = { root, _, _ in
                nonisolated(unsafe) let root = root
                MainActor.assumeIsolated {
                    guard let borrower = GtkAccessibleFocus.borrower?.pointer, gtk_root_get_focus(root) != borrower else { return }
                    GtkAccessibleFocus.borrower = nil
                    gtk_widget_set_focusable(borrower, 0)
                }
            }
            g_signal_connect_data(
                UnsafeMutableRawPointer(root), "notify::focus-widget", unsafeBitCast(moved, to: GCallback.self), nil, nil,
                GConnectFlags(rawValue: 0)
            )
        }
        gtk_widget_set_focusable(widget, 1)
        // Not `grab_focus`, which a GtkLabel refuses unless its text can be selected. 不用 `grab_focus`:除非文字可選取,GtkLabel 會拒絕它。
        gtk_root_set_focus(root, widget)
        borrower = GtkWidgetReference(widget)
    }
}

extension GtkAccessibleItem {
    static let standInKey = "scui-accessibility-stand-in"
    private static var hasStandInStyle = false

    /// A button only an assistive technology finds. 只有輔助技術找得到的按鈕。
    static func makeStandIn(_ label: String, perform: @escaping @MainActor () -> Void) -> GtkWidgetPointer {
        if !hasStandInStyle, let display = gdk_display_get_default() {
            hasStandInStyle = true
            let provider = gtk_css_provider_new()
            gtk_css_provider_load_from_string(
                provider, "button.scui-stand-in { min-width: 0; min-height: 0; padding: 0; margin: 0; border: none; }"
            )
            gtk_style_context_add_provider_for_display(
                display, OpaquePointer(provider), guint(GTK_STYLE_PROVIDER_PRIORITY_APPLICATION)
            )
        }
        let button = gtk_button_new()!
        g_object_set_data(button.object, standInKey, UnsafeMutableRawPointer(button))
        gtk_widget_add_css_class(button, "scui-stand-in")
        gtk_widget_set_size_request(button, 1, 1)
        gtk_widget_set_opacity(button, 0)
        gtk_widget_set_can_target(button, 0)
        gtk_widget_set_focusable(button, 0)
        GtkBackend.setAccessible(button, GTK_ACCESSIBLE_PROPERTY_LABEL, to: label)
        let clicked: @convention(c) (OpaquePointer?, gpointer?) -> Void = { _, data in
            nonisolated(unsafe) let action = Unmanaged<StandInAction>.fromOpaque(data!).takeUnretainedValue()
            MainActor.assumeIsolated { action.perform() }
        }
        g_signal_connect_data(
            UnsafeMutableRawPointer(button), "clicked", unsafeBitCast(clicked, to: GCallback.self),
            Unmanaged.passRetained(StandInAction(perform)).toOpaque(),
            { data, _ in if let data { Unmanaged<StandInAction>.fromOpaque(data).release() } }, GConnectFlags(rawValue: 0)
        )
        return button
    }
}

private final class StandInAction {
    let perform: @MainActor () -> Void
    init(_ perform: @escaping @MainActor () -> Void) { self.perform = perform }
}
