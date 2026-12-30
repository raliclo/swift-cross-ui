#if os(Windows)
    import CGtk
    import CWindowsAccessibility
    import DebugFeatures
    import Gtk
    import GtkCHelpers
    import ucrt
    @_spi(Backends) import SwiftCrossUI

    /// The UI Automation tree of a GTK window. GTK's own way there is AccessKit, a build option the gvsbuild GTK leaves off;
    /// without it Narrator finds an empty window.
    ///
    /// UI Automation has no list of named actions, so each is a button inside the element, as are the two steps of an
    /// adjustable one -- the way a spinner has its two. It has no rotor either: Narrator's views are a fixed list. So a rotor
    /// is two buttons more, which move the keyboard focus; a focus event is what Narrator follows.
    ///
    /// GTK 視窗的 UI Automation 樹。GTK 在此的做法是 AccessKit,而 gvsbuild 的 GTK 沒有開啟這個建置選項；少了它，朗讀程式只找得到一個空視窗。UI Automation 沒有
    /// 具名動作的清單，因此每個動作是元素內的一顆按鈕，可調整元素的兩個步驟亦然——如同 spinner 的兩顆按鈕。它也沒有 rotor:朗讀程式的檢視是固定清單。因此 rotor 是另外兩顆按鈕，會移動
    /// 鍵盤焦點；朗讀程式跟隨的就是焦點事件。
    @MainActor
    enum GtkUIAutomation {
        private static var identifiers: [GtkWidgetPointer: UInt64] = [:]
        private static var references: [UInt64: GtkWidgetReference] = [:]
        private static var nextIdentifier: UInt64 = 1

        /// Follows every window GTK opens from now on. 跟隨 GTK 從此開啟的每個視窗。
        static func start() {
            guard let windows = gtk_window_get_toplevels() else { return }
            for index in 0..<g_list_model_get_n_items(windows) { follow(g_list_model_get_item(windows, index)) }
            let added: @convention(c) (OpaquePointer?, guint, guint, guint, gpointer?) -> Void = { model, position, _, added, _ in
                nonisolated(unsafe) let model = model
                MainActor.assumeIsolated {
                    for index in position..<(position + added) {
                        GtkUIAutomation.follow(g_list_model_get_item(model, index))
                    }
                }
            }
            g_signal_connect_data(
                UnsafeMutableRawPointer(windows), "items-changed", unsafeBitCast(added, to: GCallback.self), nil, nil,
                GConnectFlags(rawValue: 0)
            )
        }

        private static func follow(_ window: gpointer?) {
            guard let window else { return }
            defer { g_object_unref(window) }
            let mapped: @convention(c) (GtkWidgetPointer?, gpointer?) -> Void = { window, _ in
                nonisolated(unsafe) let window = window
                MainActor.assumeIsolated {
                    if let window { GtkUIAutomation.install(on: window) }
                }
            }
            g_signal_connect_data(
                window, "map", unsafeBitCast(mapped, to: GCallback.self), nil, nil, GConnectFlags(rawValue: 0)
            )
            let widget = window.assumingMemoryBound(to: GtkWidget.self)
            followFocus(of: widget)
            if gtk_widget_get_mapped(widget) != 0 { install(on: widget) }
        }

        private static func install(on window: GtkWidgetPointer) {
            guard let handle = scui_window_native_windows(window), !GtkAccessibilityBridge.gtkHasItsOwn(window) else { return }
            let source = scui_uia_source(
                children: { window, node, count in
                    nonisolated(unsafe) let window = window
                    nonisolated(unsafe) let count = count
                    nonisolated(unsafe) var result: UnsafeMutablePointer<UInt64>?
                    MainActor.assumeIsolated {
                        let nodes = GtkUIAutomation.children(of: node, in: window!.assumingMemoryBound(to: GtkWidget.self))
                        result = GtkUIAutomation.copy(nodes, count: count)
                    }
                    return result
                },
                describe: { window, node, into in
                    nonisolated(unsafe) let window = window
                    nonisolated(unsafe) let into = into
                    return MainActor.assumeIsolated {
                        GtkUIAutomation.describe(node, in: window!.assumingMemoryBound(to: GtkWidget.self), into: into!) ? 1 : 0
                    }
                },
                perform: { _, node, what in
                    MainActor.assumeIsolated { GtkUIAutomation.perform(node, what) ? 1 : 0 }
                },
                focus: { window, count in
                    nonisolated(unsafe) let window = window
                    nonisolated(unsafe) let count = count
                    nonisolated(unsafe) var result: UnsafeMutablePointer<UInt64>?
                    MainActor.assumeIsolated {
                        let path = GtkUIAutomation.focusPath(in: window!.assumingMemoryBound(to: GtkWidget.self))
                        result = GtkUIAutomation.copy(path, count: count)
                    }
                    return result
                }
            )
            let result = scui_uia_provide(handle, window, source)
            if result < 0 {
                DebugFeatures.log("GtkBackend.Accessibility: UI Automation provider failed, HRESULT \(result)")
            }
        }

        /// For the caller to free. 由呼叫者釋放。
        private static func copy(_ nodes: [UInt64], count: UnsafeMutablePointer<Int32>?) -> UnsafeMutablePointer<UInt64>? {
            count?.pointee = Int32(nodes.count)
            let bytes = max(nodes.count, 1) * MemoryLayout<UInt64>.stride
            guard let memory = malloc(bytes)?.assumingMemoryBound(to: UInt64.self) else { return nil }
            for (index, node) in nodes.enumerated() { memory[index] = node }
            return memory
        }

        // MARK: Nodes / 節點

        /// A widget's number times 256; the rest numbers the buttons that stand for its actions. widget 的編號乘以 256;其餘為代表其動作的按鈕編號。
        private static func identifier(of widget: GtkWidgetPointer) -> UInt64 {
            if let known = identifiers[widget], references[known]?.pointer == widget { return known }
            if identifiers.count > 4096 {
                references = references.filter { $0.value.pointer != nil }
                identifiers = identifiers.filter { references[$0.value]?.pointer == $0.key }
            }
            let new = nextIdentifier << 8
            nextIdentifier += 1
            identifiers[widget] = new
            references[new] = GtkWidgetReference(widget)
            return new
        }

        private static func item(_ node: UInt64) -> GtkAccessibleItem? {
            references[node & ~0xFF]?.pointer.flatMap { GtkAccessibleItem.item(at: $0) }
        }

        private static func actions(of item: GtkAccessibleItem) -> [(name: String, perform: @MainActor () -> Void)] {
            var actions = item.namedActions
            if item.element?.properties.adjust != nil, let adjust = item.adjust {
                actions.append(("Increment", { adjust(.increment) }))
                actions.append(("Decrement", { adjust(.decrement) }))
            }
            return actions + item.rotorActions
        }

        private static func children(of node: UInt64, in window: GtkWidgetPointer) -> [UInt64] {
            if node == 0 {
                return GtkAccessibleItem.children(of: window).flatMap { GtkAccessibleItem.tree(at: $0) }.map { identifier(of: $0.widget) }
            }
            guard node & 0xFF == 0, let item = item(node) else { return [] }
            return item.children.map { identifier(of: $0.widget) }
                + actions(of: item).prefix(255).indices.map { node | UInt64($0 + 1) }
        }

        private static func describe(
            _ node: UInt64, in window: GtkWidgetPointer, into result: UnsafeMutablePointer<scui_uia_node>
        ) -> Bool {
            guard let item = item(node) else { return false }
            var described = scui_uia_node()
            described.toggle = -1
            described.selected = -1
            described.is_enabled = item.isEnabled ? 1 : 0
            var bounds = graphene_rect_t()
            if gtk_widget_compute_bounds(item.widget, window, &bounds) != 0, let native = gtk_widget_get_native(window) {
                var x = 0.0
                var y = 0.0
                gtk_native_get_surface_transform(native, &x, &y)
                let scale = Double(gtk_widget_get_scale_factor(window))
                described.x = (Double(bounds.origin.x) + x) * scale
                described.y = (Double(bounds.origin.y) + y) * scale
                described.width = Double(bounds.size.width) * scale
                described.height = Double(bounds.size.height) * scale
            }
            if node & 0xFF != 0 {
                let actions = actions(of: item)
                let index = Int(node & 0xFF) - 1
                guard actions.indices.contains(index) else { return false }
                described.control_type = 50000
                described.name = strdup(actions[index].name)
                described.can_press = 1
                result.pointee = described
                return true
            }
            described.control_type = controlType(of: item)
            described.name = item.label.map { strdup($0) } ?? nil
            described.value = item.value.map { strdup($0) } ?? nil
            described.help = item.hint.map { strdup($0) } ?? nil
            described.automation_id = item.identifier.map { strdup($0) } ?? nil
            if item.role == .heading { described.heading_level = Int32(item.element?.properties.headingLevel?.rawValue ?? 0) }
            if item.role == .toggle || item.role == .checkBox { described.toggle = item.isOn ? 1 : 0 }
            if item.traits.contains(.isSelected) { described.selected = 1 }
            described.is_dialog = item.traits.contains(.isModal) ? 1 : 0
            described.is_live = item.traits.contains(.updatesFrequently) ? 1 : 0
            described.can_press = item.canPress ? 1 : 0
            described.has_focus = hasFocus(item, in: window) ? 1 : 0
            described.can_focus = gtk_widget_get_focusable(item.widget)
            result.pointee = described
            return true
        }

        /// UIA_*ControlTypeId. A heading is text with a level. 標題是帶有層級的文字。
        private static func controlType(of item: GtkAccessibleItem) -> Int32 {
            switch item.role {
                case .button, .toggle: 50000
                case .checkBox: 50002
                case .comboBox: 50003
                case .textField, .searchField: 50004
                case .link: 50005
                case .image: 50006
                case .progress: 50012
                case .slider: item.element?.properties.adjust == nil ? 50015 : 50016
                case .tabBar: 50018
                case .staticText, .heading: 50020
                case .group: 50026
            }
        }

        private static func perform(_ node: UInt64, _ what: Int32) -> Bool {
            guard let item = item(node) else { return false }
            if node & 0xFF != 0 {
                // UI Automation moves the focus to an element before it invokes it, and these buttons have none to take.
                // UI Automation 在叫用元素之前會先把焦點移過去，而這些按鈕沒有焦點可拿。
                guard what != Int32(SCUI_AX_FOCUS) else { return true }
                let actions = actions(of: item)
                let index = Int(node & 0xFF) - 1
                guard actions.indices.contains(index) else { return false }
                actions[index].perform()
                return true
            }
            if what == Int32(SCUI_AX_FOCUS) {
                GtkAccessibleFocus.move(to: item.widget)
                return true
            }
            return item.press()
        }

        // MARK: Focus / 焦點

        /// Whether `item` is what has the focus: its widget, or one inside it that it stands for. `item` 是否持有焦點：它的 widget,或它所代表的內部 widget。
        private static func hasFocus(_ item: GtkAccessibleItem, in window: GtkWidgetPointer) -> Bool {
            guard let focus = gtk_root_get_focus(OpaquePointer(window)) else { return false }
            return focus == item.widget || item.role != .group && gtk_widget_is_ancestor(focus, item.widget) != 0
        }

        /// The nodes from the window down to the one with the focus. 從視窗往下到持有焦點的節點。
        private static func focusPath(in window: GtkWidgetPointer) -> [UInt64] {
            func find(_ items: [GtkAccessibleItem]) -> [UInt64] {
                for item in items {
                    let inside = find(item.children)
                    if !inside.isEmpty || hasFocus(item, in: window) { return [identifier(of: item.widget)] + inside }
                }
                return []
            }
            return find(GtkAccessibleItem.children(of: window).flatMap { GtkAccessibleItem.tree(at: $0) })
        }

        private static func followFocus(of window: GtkWidgetPointer) {
            let moved: @convention(c) (GtkWidgetPointer?, OpaquePointer?, gpointer?) -> Void = { window, _, _ in
                nonisolated(unsafe) let window = window
                MainActor.assumeIsolated {
                    guard let window, gtk_window_is_active(UnsafeMutableRawPointer(window).assumingMemoryBound(to: GtkWindow.self)) != 0,
                        let handle = scui_window_native_windows(window)
                    else { return }
                    scui_uia_focus_changed(handle)
                }
            }
            for signal in ["notify::focus-widget", "notify::is-active"] {
                g_signal_connect_data(
                    UnsafeMutableRawPointer(window), signal, unsafeBitCast(moved, to: GCallback.self), nil, nil,
                    GConnectFlags(rawValue: 0)
                )
            }
        }

        static func liveTextChanged(_ widget: GtkWidgetPointer) {
            guard let root = gtk_widget_get_root(widget) else { return }
            let window = UnsafeMutableRawPointer(root).assumingMemoryBound(to: GtkWidget.self)
            if let handle = scui_window_native_windows(window) { scui_uia_live_changed(handle, identifier(of: widget)) }
        }
    }
#endif
