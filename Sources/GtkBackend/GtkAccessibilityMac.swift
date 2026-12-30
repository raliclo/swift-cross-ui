#if os(macOS)
    import AppKit
    import CGtk
    import Gtk
    import GtkCHelpers
    @_spi(Backends) import SwiftCrossUI

    /// The NSAccessibility tree of a GTK window on a Mac. GTK's own way there is AccessKit, a build option Homebrew's GTK
    /// leaves off (`accesskit - Disabled during GTK build`, 4.24.2), and without it VoiceOver finds an empty window. This
    /// view lies over GTK's, draws nothing, takes no events, and answers with the widgets as they are when asked.
    ///
    /// Mac 上 GTK 視窗的 NSAccessibility 樹。GTK 在此的做法是 AccessKit,而 Homebrew 的 GTK 沒有開啟這個建置選項(`accesskit - Disabled during GTK
    /// build`,4.24.2),少了它 VoiceOver 只找得到一個空視窗。這個 view 蓋在 GTK 的 view 上，不繪製、不接收事件，被詢問時以 widget 當下的狀態回答。
    final class GtkAccessibilityOverlay: NSView {
        private let root: GtkWidgetReference
        fileprivate var nodes: [GtkWidgetPointer: GtkAccessibilityNode] = [:]

        private init(_ window: GtkWidgetPointer, frame: NSRect) {
            root = GtkWidgetReference(window)
            super.init(frame: frame)
            autoresizingMask = [.width, .height]
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        /// Follows every window GTK opens from now on. 跟隨 GTK 從此開啟的每個視窗。
        static func start() {
            guard let windows = gtk_window_get_toplevels() else { return }
            for index in 0..<g_list_model_get_n_items(windows) { follow(g_list_model_get_item(windows, index)) }
            let added: @convention(c) (OpaquePointer?, guint, guint, guint, gpointer?) -> Void = { model, position, _, added, _ in
                MainActor.assumeIsolated {
                    for index in position..<(position + added) {
                        GtkAccessibilityOverlay.follow(g_list_model_get_item(model, index))
                    }
                }
            }
            g_signal_connect_data(
                UnsafeMutableRawPointer(windows), "items-changed", unsafeBitCast(added, to: GCallback.self), nil, nil, GConnectFlags(rawValue: 0)
            )
        }

        private static func follow(_ window: gpointer?) {
            guard let window else { return }
            defer { g_object_unref(window) }
            let mapped: @convention(c) (GtkWidgetPointer?, gpointer?) -> Void = { window, _ in
                MainActor.assumeIsolated {
                    if let window { GtkAccessibilityOverlay.install(on: window) }
                }
            }
            g_signal_connect_data(window, "map", unsafeBitCast(mapped, to: GCallback.self), nil, nil, GConnectFlags(rawValue: 0))
            let widget = window.assumingMemoryBound(to: GtkWidget.self)
            if gtk_widget_get_mapped(widget) != 0 { install(on: widget) }
        }

        private static func install(on window: GtkWidgetPointer) {
            guard let native = scui_window_native_macos(window),
                let content = Unmanaged<NSWindow>.fromOpaque(native).takeUnretainedValue().contentView,
                !content.subviews.contains(where: { ($0 as? GtkAccessibilityOverlay)?.root.pointer == window }),
                !GtkAccessibilityBridge.gtkHasItsOwn(window)
            else { return }
            content.addSubview(GtkAccessibilityOverlay(window, frame: content.bounds))
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override var isOpaque: Bool { false }

        override func isAccessibilityElement() -> Bool { false }

        override func accessibilityChildren() -> [Any]? {
            guard let window = root.pointer else { return [] }
            let items = GtkAccessibleItem.children(of: window).flatMap(GtkAccessibleItem.tree(at:))
            nodes = nodes.filter { $0.value.reference.pointer != nil }
            return items.map { node(for: $0.widget, in: self) }
        }

        override nonisolated func accessibilityHitTest(_ point: NSPoint) -> Any? {
            nonisolated(unsafe) let overlay = self
            nonisolated(unsafe) var result: GtkAccessibilityNode?
            MainActor.assumeIsolated { result = overlay.deepest(at: point, in: overlay.accessibilityChildren() ?? []) }
            return result
        }

        private func deepest(at point: NSPoint, in nodes: [Any]) -> GtkAccessibilityNode? {
            for case let node as GtkAccessibilityNode in nodes.reversed() where node.accessibilityFrame().contains(point) {
                return deepest(at: point, in: node.accessibilityChildren() ?? []) ?? node
            }
            return nil
        }

        fileprivate func node(for widget: GtkWidgetPointer, in parent: Any) -> GtkAccessibilityNode {
            let node = nodes[widget].flatMap { $0.reference.pointer == nil ? nil : $0 } ?? GtkAccessibilityNode(widget, self)
            nodes[widget] = node
            node.setAccessibilityParent(parent)
            return node
        }

        /// GTK measures from the top left of the window's surface; AppKit's screen from the bottom left.
        /// GTK 從視窗 surface 的左上角量起;AppKit 的螢幕座標則從左下角。
        fileprivate func screenFrame(of widget: GtkWidgetPointer) -> NSRect {
            var bounds = graphene_rect_t()
            guard let window = root.pointer, let native = gtk_widget_get_native(window),
                gtk_widget_compute_bounds(widget, window, &bounds) != 0
            else { return .zero }
            var x = 0.0
            var y = 0.0
            gtk_native_get_surface_transform(native, &x, &y)
            let width = Double(bounds.size.width)
            let height = Double(bounds.size.height)
            let top = Double(bounds.origin.y) + y
            let rect = NSRect(
                x: Double(bounds.origin.x) + x, y: isFlipped ? top : self.bounds.height - top - height, width: width, height: height
            )
            return self.window?.convertToScreen(convert(rect, to: nil)) ?? .zero
        }
    }

    /// One element of that tree. 該樹中的一個元素。
    final class GtkAccessibilityNode: NSAccessibilityElement {
        nonisolated(unsafe) fileprivate let reference: GtkWidgetReference
        private weak var overlay: GtkAccessibilityOverlay?

        fileprivate init(_ widget: GtkWidgetPointer, _ overlay: GtkAccessibilityOverlay) {
            reference = GtkWidgetReference(widget)
            self.overlay = overlay
            super.init()
        }

        /// Read again for each question: the widgets change in between. 每次詢問都重新讀取：widget 在其間會改變。
        @MainActor private var item: GtkAccessibleItem? { reference.pointer.flatMap { GtkAccessibleItem.item(at: $0) } }

        /// NSAccessibility asks on the main thread, but this class is not declared so. NSAccessibility 在主執行緒上詢問，但這個類別並未如此宣告。
        private func main<T>(_ body: @MainActor (GtkAccessibilityNode) -> T) -> T {
            nonisolated(unsafe) let node = self
            nonisolated(unsafe) var result: T?
            MainActor.assumeIsolated { result = body(node) }
            return result!
        }

        override func isAccessibilityElement() -> Bool { true }

        override func accessibilityRole() -> NSAccessibility.Role? {
            main { node in
                switch node.item?.role {
                    case .none: .unknown
                    case .group: .group
                    case .staticText: .staticText
                    case .button: .button
                    case .heading: NSAccessibility.Role(rawValue: "AXHeading")
                    case .link: .link
                    case .searchField, .textField: .textField
                    case .image: .image
                    case .toggle, .checkBox: .checkBox
                    case .tabBar: .tabGroup
                    case .slider: node.item?.element?.properties.adjust == nil ? .slider : .incrementor
                    case .comboBox: .popUpButton
                    case .progress: .progressIndicator
                }
            }
        }

        override func accessibilitySubrole() -> NSAccessibility.Subrole? {
            main { node in
                switch node.item?.role {
                    case .searchField: .searchField
                    case .toggle: .toggle
                    default: nil
                }
            }
        }

        override func accessibilityRoleDescription() -> String? {
            accessibilityRole()?.description(with: accessibilitySubrole())
        }

        override func accessibilityLabel() -> String? { main { $0.item?.label } }
        override func accessibilityHelp() -> String? { main { $0.item?.hint } }
        override func accessibilityIdentifier() -> String { main { $0.item?.identifier ?? "" } }
        override func isAccessibilityEnabled() -> Bool { main { $0.item?.isEnabled ?? false } }
        override func isAccessibilitySelected() -> Bool { main { $0.item?.traits.contains(.isSelected) ?? false } }
        override func isAccessibilityModal() -> Bool { main { $0.item?.traits.contains(.isModal) ?? false } }
        override func accessibilityFrame() -> NSRect { main { node in node.reference.pointer.flatMap { node.overlay?.screenFrame(of: $0) } ?? .zero } }
        override func accessibilityWindow() -> Any? { main { $0.overlay?.window } }
        override func accessibilityTopLevelUIElement() -> Any? { main { $0.overlay?.window } }

        override func accessibilityValue() -> Any? {
            main { node in
                guard let item = node.item else { return nil }
                switch item.role {
                    case .heading:
                        return item.element?.properties.headingLevel.flatMap { $0 == .unspecified ? nil : NSNumber(value: $0.rawValue) }
                    case .toggle, .checkBox: return NSNumber(value: item.isOn)
                    case .staticText: return item.value ?? item.label
                    default: return item.value
                }
            }
        }

        override func accessibilityChildren() -> [Any]? {
            main { node in
                guard let overlay = node.overlay, let item = node.item else { return [] }
                return item.children.map { overlay.node(for: $0.widget, in: node) }
            }
        }

        // MARK: Actions / 動作

        override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
            main { node in
                guard let element = node.item?.element else { return nil }
                let gestures: Set<AccessibilityActionKind> = [.default, .escape, .delete, .showMenu]
                let own = Set(element.properties.actions.filter { gestures.contains($0.kind) }.map(\.kind.name))
                return element.namedActions.filter { !own.contains($0.name) }.map { action in
                    NSAccessibilityCustomAction(name: action.name) {
                        action.perform()
                        return true
                    }
                }
            }
        }

        @MainActor private func perform(_ kind: AccessibilityActionKind) -> Bool {
            guard let action = item?.element?.properties.action(kind) else { return false }
            action()
            return true
        }

        @MainActor private func adjust(_ direction: AccessibilityAdjustmentDirection) -> Bool {
            guard let adjust = item?.adjust else { return false }
            adjust(direction)
            return true
        }

        override func accessibilityPerformPress() -> Bool { main { $0.item?.press() ?? false } }
        override func accessibilityPerformCancel() -> Bool { main { $0.perform(.escape) } }
        override func accessibilityPerformDelete() -> Bool { main { $0.perform(.delete) } }
        override func accessibilityPerformShowMenu() -> Bool { main { $0.perform(.showMenu) } }
        override func accessibilityPerformIncrement() -> Bool { main { $0.adjust(.increment) } }
        override func accessibilityPerformDecrement() -> Bool { main { $0.adjust(.decrement) } }

        override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
            let answer: Bool? = main { node in
                let actions = node.item?.element?.properties
                switch selector {
                    case #selector(accessibilityPerformPress): return node.item?.canPress ?? false
                    case #selector(accessibilityPerformCancel): return actions?.action(.escape) != nil
                    case #selector(accessibilityPerformDelete): return actions?.action(.delete) != nil
                    case #selector(accessibilityPerformShowMenu): return actions?.action(.showMenu) != nil
                    case #selector(accessibilityPerformIncrement), #selector(accessibilityPerformDecrement): return node.item?.adjust != nil
                    case #selector(accessibilityPerformPick), #selector(accessibilityPerformConfirm), #selector(accessibilityPerformRaise),
                        #selector(accessibilityPerformShowAlternateUI), #selector(accessibilityPerformShowDefaultUI):
                        return false
                    default: return nil
                }
            }
            return answer ?? super.isAccessibilitySelectorAllowed(selector)
        }

        override func accessibilityCustomRotors() -> [NSAccessibilityCustomRotor] {
            main { node in
                (node.item?.element?.rotorSearches ?? []).map { search in
                    if let system = search.rotor.system {
                        return NSAccessibilityCustomRotor(rotorType: system.appKitType, itemSearchDelegate: node)
                    }
                    return NSAccessibilityCustomRotor(label: search.rotor.label, itemSearchDelegate: node)
                }
            }
        }
    }

    extension GtkAccessibilityNode: NSAccessibilityElementProtocol, @preconcurrency NSAccessibilityCustomRotorItemSearchDelegate {
        @MainActor func rotor(
            _ rotor: NSAccessibilityCustomRotor,
            resultFor parameters: NSAccessibilityCustomRotor.SearchParameters
        ) -> NSAccessibilityCustomRotor.ItemResult? {
            guard let overlay else { return nil }
            let search = item?.element?.rotorSearches.first { search in
                search.rotor.system.map { $0.appKitType == rotor.type } ?? (search.rotor.label == rotor.label)
            }
            let found = search?.next(
                after: parameters.currentItem?.targetElement, forward: parameters.searchDirection == .next
            ) { (widget: AnyWidget) -> GtkAccessibilityNode? in
                let widget: Gtk.Widget = widget.into()
                return GtkAccessibleItem.leaves(at: widget.widgetPointer).first.map { overlay.node(for: $0.widget, in: overlay) }
            }
            guard let found else { return nil }
            let result = NSAccessibilityCustomRotor.ItemResult(targetElement: found.element)
            result.customLabel = found.label
            return result
        }
    }
#endif
