import DefaultBackend
import Foundation
@_spi(Backends) import SwiftCrossUI

#if canImport(CGtk)
    import CGtk
    import Gtk
    import GtkBackend
    import GtkCHelpers
#endif
#if os(Android)
    import AndroidBackend
    import AndroidKit
    import SwiftJava
#endif
#if os(macOS)
    import AppKit
#endif
#if os(Windows)
    import CWindowsAccessibility
#endif
#if !canImport(CGtk) && canImport(UIKitBackend)
    import UIKit
    import UIKitBackend
#elseif !canImport(CGtk) && canImport(AppKitBackend)
    import AppKitBackend
#elseif !canImport(CGtk) && canImport(WinUIBackend)
    import WinUI
    import WinSDK
    import WinUIBackend
#endif

// P161: accessibility elements -- traits, heading levels, children, actions, adjusting and rotors.
//
// The app reads the platform's OWN accessibility tree of its window, as a screen reader does, and acts through it:
//   macOS   AXUIElement (in-process NSAccessibility when the process is not trusted; the log says which)
//   iOS     UIAccessibility of the window's views
//   Android AccessibilityNodeInfo of the window's views
//   Linux   AT-SPI over D-Bus, from a second thread
//   Windows UI Automation as a client, from a second thread
// "Check" then expects:
//   heading   "Inbox" is a heading of level 2, and "Plain" is no longer a button
//   combine   a row of two texts and a button is one element, and "Ann" is in the tree no more
//   actions   its "Mark as read" and "Reply" both run
//   adjust    "Rating" hides its stars, and one step makes "3 of 5" into "4 of 5"
//   contain   "Filters" is a group with its two buttons inside it, and "Sort" one with a single button
//   selected  pressing "Favorite" selects it
//   roles     a link, an image and a toggle
//   hidden    a text with accessibilityHidden is not in the tree
//   disabled  a button that disables itself, in a group with modifiers, reads as disabled; so does a plain-styled one, and a press does not run it; an action the group dropped is gone
//   modal     a modal panel takes the rest out or says it is modal, and its escape action closes it
//   rotor     "Flagged" goes to Message 1, Message 3 and no further: the rotor itself on macOS and iOS, elsewhere the actions
//             "Flagged: next" and "Flagged: previous", after each of which the platform says where the reader is
// `-p161 plain`: the same views without the modifiers, where every one of them must FAIL.
//
// Logs "P161 PASS (...)" or "P161 FAIL (...)".
//
// P161:無障礙元素——特徵、標題層級、子元件、動作、調整與 rotor。app 讀取平台**自己的**無障礙樹，如同螢幕閱讀器，並透過它操作:macOS 使用
// AXUIElement(行程未受信任時改用行程內的 NSAccessibility,log 會寫明是哪一種);iOS 為視窗中各 view 的 UIAccessibility;Android 為
// AccessibilityNodeInfo;Linux 從另一個執行緒經由 D-Bus 使用 AT-SPI;Windows 從另一個執行緒作為 UI Automation 的用戶端。按下「Check」後預期：
// 「Inbox」是第 2 級標題且「Plain」不再是按鈕；兩段文字加一顆按鈕的一列合為一個元素,「Ann」不再單獨存在；其「Mark as read」與「Reply」都會執行;
// 「Rating」藏起星號，調整一步使「3 of 5」變為「4 of 5」;「Filters」是群組且兩顆按鈕在其中,「Sort」是只有一顆按鈕的群組；按下「Favorite」使它被選取；連結、圖片與切換各一；「Decoration」不在樹中；modal 面板讓其餘
// 內容離開或表明自己是 modal,其 escape 動作會關閉它；帶有 modifier 的群組中的按鈕停用後讀作停用，而群組不再提供的動作也消失；「Flagged」依序通往 Message 1、Message 3 後結束:macOS 與 iOS 上是 rotor 本身，
// 其他平台是「Flagged: next」與「Flagged: previous」兩個動作，每次之後由平台說出閱讀器的位置。
// `-p161 plain`:相同的 view 但沒有這些 modifier,每一項都必須 FAIL。
//
// Build this file as a standalone app target.

enum P161 {
    static let title = "P161 Accessibility"
    static let isPlain = CommandLine.arguments.contains("plain")

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p161-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    /// Off the main thread, which has to answer meanwhile. 在主執行緒以外執行，因為主執行緒在此期間要回答。
    static func inBackground<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            Thread.detachNewThread { continuation.resume(returning: body()) }
        }
    }
}

/// One element as the platform's tree has it. 平台的樹中的一個元素。
struct P161Element: Sendable {
    var depth = 0
    /// heading, button, link, image, toggle, text, group, adjustable, or the platform's own word. 或平台自己的用詞。
    var role = ""
    var label = ""
    var value = ""
    var level = 0
    var isSelected = false
    var isModal = false
    var isEnabled = true
    /// The screen reader's place: the keyboard focus, or on Android the accessibility focus. 螢幕閱讀器的位置：鍵盤焦點；在 Android 上為無障礙焦點。
    var isFocused = false
    /// "press", "increment", "decrement", and the names of named actions. 以及具名動作的名稱。
    var actions: [String] = []

    var line: String {
        String(repeating: "  ", count: depth) + "\(role)\(level > 0 ? " \(level)" : "") \"\(label)\""
            + (value.isEmpty ? "" : " = \(value)") + (isSelected ? " selected" : "") + (isModal ? " modal" : "")
            + (isEnabled ? "" : " disabled") + (isFocused ? " focused" : "")
            + (actions.isEmpty ? "" : " [\(actions.joined(separator: ", "))]")
    }
}

/// The platform's tree of this app's window. 此 app 視窗在平台上的樹。
@MainActor
enum P161Tree {
    static var source = ""
    static var read: (@MainActor () async -> [P161Element])?
    /// Does `action` on the element called `label`. 對名稱為 `label` 的元素執行 `action`。
    static var perform: (@MainActor (_ label: String, _ action: String) async -> Bool)?
    /// Where a rotor leads, in order; nil where it is two actions instead. rotor 依序通往之處；以兩個動作代替時為 nil。
    static var rotor: (@MainActor (_ name: String) -> [String])?
}

#if os(macOS)
    /// NSAccessibility, for AppKitBackend and GtkBackend alike. NSAccessibility,AppKitBackend 與 GtkBackend 共用。
    enum P161Mac {
        static func text(_ value: Any?) -> String {
            guard let value else { return "" }
            return (value as? String) ?? (value as? NSNumber)?.stringValue ?? ""
        }

        static func describe(role: String, subrole: String, label: String, value: String, actions: [String]) -> P161Element {
            var element = P161Element(label: label.isEmpty && role == "AXStaticText" ? value : label, value: value)
            element.role =
                switch (role, subrole) {
                    case ("AXHeading", _): "heading"
                    case ("AXButton", _): "button"
                    case ("AXLink", _): "link"
                    case ("AXImage", _): "image"
                    case ("AXCheckBox", _): "toggle"
                    case ("AXStaticText", _): "text"
                    case ("AXGroup", _): "group"
                    case ("AXIncrementor", _), ("AXSlider", _): "adjustable"
                    default: role
                }
            if role == "AXHeading" { element.level = Int(value) ?? 0 }
            element.actions = actions
            return element
        }

        // MARK: From outside, as VoiceOver reads it / 從外部讀取，如同 VoiceOver

        static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
        }

        static func actionNames(_ element: AXUIElement) -> [String] {
            var names: CFArray?
            AXUIElementCopyActionNames(element, &names)
            return names as? [String] ?? []
        }

        /// A custom action's name comes as "Name:Reply\nTarget:0x0\nSelector:(null)". 自訂動作的名稱以這種形式傳回。
        static func plainName(_ name: String) -> String {
            switch name {
                case "AXPress": "press"
                case "AXIncrement": "increment"
                case "AXDecrement": "decrement"
                case "AXCancel": "Dismiss"
                default:
                    name.hasPrefix("Name:") ? String(name.dropFirst(5).prefix { $0 != "\n" }) : name
            }
        }

        static func walk(_ element: AXUIElement, _ depth: Int, _ visit: (AXUIElement, P161Element) -> Bool) -> Bool {
            var read = describe(
                role: text(attribute(element, "AXRole")), subrole: text(attribute(element, "AXSubrole")),
                label: text(attribute(element, "AXDescription")), value: text(attribute(element, "AXValue")),
                actions: actionNames(element).map(plainName)
            )
            read.depth = depth
            read.isSelected = (attribute(element, "AXSelected") as? Bool) ?? false
            read.isModal = depth > 0 && (attribute(element, "AXModal") as? Bool) ?? false
            read.isEnabled = (attribute(element, "AXEnabled") as? Bool) ?? true
            if visit(element, read) { return true }
            for child in attribute(element, "AXChildren") as? [AXUIElement] ?? [] {
                if walk(child, depth + 1, visit) { return true }
            }
            return false
        }

        static func walkWindows(_ visit: (AXUIElement, P161Element) -> Bool) {
            let app = AXUIElementCreateApplication(getpid())
            for window in attribute(app, "AXWindows") as? [AXUIElement] ?? [] where walk(window, 0, visit) { return }
        }

        // MARK: From inside / 從內部

        @MainActor
        static func walkInside(_ visit: (any NSAccessibilityProtocol, P161Element) -> Bool) {
            func walk(_ element: Any, _ depth: Int) -> Bool {
                guard let node = element as? any NSAccessibilityProtocol else { return false }
                var read = P161Element()
                if node.isAccessibilityElement() {
                    // NSView has these; NSAccessibilityElement, which GtkBackend uses, does not. NSView 有這些；GtkBackend 所用的 NSAccessibilityElement 沒有。
                    let object = (node as? NSObject).flatMap { $0.responds(to: #selector(NSObject.accessibilityActionNames)) ? $0 : nil }
                    let actions = object?.accessibilityActionNames().map(\.rawValue).map(plainName) ?? []
                    read = describe(
                        role: node.accessibilityRole()?.rawValue ?? "", subrole: node.accessibilitySubrole()?.rawValue ?? "",
                        label: node.accessibilityLabel() ?? "", value: text(node.accessibilityValue()),
                        actions: actions.filter { !$0.hasPrefix("Name:") } + (node.accessibilityCustomActions() ?? []).map(\.name)
                    )
                    read.isSelected = node.isAccessibilitySelected()
                    read.isModal = node.isAccessibilityModal()
                    read.isEnabled = node.isAccessibilityEnabled()
                }
                read.depth = depth
                if !read.role.isEmpty, visit(node, read) { return true }
                return (node.accessibilityChildren() ?? []).contains { walk($0, depth + 1) }
            }
            for window in NSApplication.shared.windows where window.isVisible {
                if let content = window.contentView, walk(content, 0) { return }
            }
        }

        @MainActor
        static func rotor(_ name: String) -> [String] {
            var found: NSAccessibilityCustomRotor?
            walkInside { node, _ in
                found = node.accessibilityCustomRotors().first { $0.label == name }
                return found != nil
            }
            guard let found, let delegate = found.itemSearchDelegate else { return [] }
            var labels: [String] = []
            let parameters = NSAccessibilityCustomRotor.SearchParameters()
            parameters.searchDirection = .next
            while labels.count < 10, let result = delegate.rotor(found, resultFor: parameters) {
                let target = result.targetElement as? any NSAccessibilityProtocol
                let label = target?.accessibilityLabel() ?? ""
                labels.append(label.isEmpty ? text(target?.accessibilityValue()) : label)
                parameters.currentItem = result
            }
            return labels
        }

        @MainActor
        static func install() {
            P161Tree.rotor = rotor
            guard AXIsProcessTrusted() else {
                P161Tree.source = "NSAccessibility in process, not trusted for AXUIElement"
                P161Tree.read = {
                    var elements: [P161Element] = []
                    walkInside { _, element in
                        elements.append(element)
                        return false
                    }
                    return elements
                }
                P161Tree.perform = { label, action in
                    var done = false
                    walkInside { node, element in
                        guard element.label == label else { return false }
                        switch action {
                            case "press": done = node.accessibilityPerformPress()
                            case "increment": done = node.accessibilityPerformIncrement()
                            case "Dismiss": done = node.accessibilityPerformCancel()
                            default:
                                let custom = (node.accessibilityCustomActions() ?? []).first { $0.name == action }
                                done = custom?.handler?() ?? false
                        }
                        return done
                    }
                    return done
                }
                return
            }
            // On the main thread: a process that asks itself is answered on the asking thread, not on the main one (measured
            // 2026-12-30), and AppKit answers there with main-actor code. A screen reader is answered on the main thread.
            // 在主執行緒上：行程詢問自己時，是在發問的執行緒上得到回答，而不是主執行緒(2026-12-30 量測),而 AppKit 會在那裡執行 main actor 的程式碼。螢幕閱讀器則在主執行緒上得到回答。
            P161Tree.source = "AXUIElement"
            P161Tree.read = {
                var elements: [P161Element] = []
                walkWindows { _, element in
                    elements.append(element)
                    return false
                }
                return elements
            }
            P161Tree.perform = { label, action in
                var done = false
                walkWindows { native, element in
                    guard element.label == label, let name = actionNames(native).first(where: { plainName($0) == action })
                    else { return false }
                    done = AXUIElementPerformAction(native, name as CFString) == .success
                    return true
                }
                return done
            }
        }
    }
#endif

#if os(Linux)
    /// AT-SPI, spoken over the accessibility bus as a screen reader does. AT-SPI,如同螢幕閱讀器般經由無障礙匯流排交談。
    enum P161ATSPI {
        struct Reference {
            var name: String
            var path: String
        }

        static func call(
            _ bus: OpaquePointer, _ name: String, _ path: String, _ interface: String, _ method: String, _ arguments: OpaquePointer? = nil
        ) -> OpaquePointer? {
            var error: UnsafeMutablePointer<GError>?
            let reply = g_dbus_connection_call_sync(
                bus, name, path, interface, method, arguments, nil, GDBusCallFlags(rawValue: 0), 5000, nil, &error
            )
            if let error {
                P161.log("P161 AT-SPI \(method): \(String(cString: error.pointee.message))")
                g_error_free(error)
            }
            return reply
        }

        static func string(_ value: OpaquePointer?) -> String {
            guard let value else { return "" }
            defer { g_variant_unref(value) }
            return g_variant_get_string(value, nil).map { String(cString: $0) } ?? ""
        }

        /// The items of the array a reply holds. 回覆中陣列的各項目。
        static func items(_ reply: OpaquePointer?) -> [OpaquePointer] {
            guard let reply, let array = g_variant_get_child_value(reply, 0) else { return [] }
            defer {
                g_variant_unref(array)
                g_variant_unref(reply)
            }
            return (0..<g_variant_n_children(array)).compactMap { g_variant_get_child_value(array, $0) }
        }

        static func connect() -> (bus: OpaquePointer, app: Reference)? {
            guard let session = g_bus_get_sync(G_BUS_TYPE_SESSION, nil, nil),
                let reply = call(session, "org.a11y.Bus", "/org/a11y/bus", "org.a11y.Bus", "GetAddress")
            else { return nil }
            let address = string(g_variant_get_child_value(reply, 0))
            // AUTHENTICATION_CLIENT and MESSAGE_BUS_CONNECTION, whose names are imported differently by GLib version.
            // AUTHENTICATION_CLIENT 與 MESSAGE_BUS_CONNECTION,其名稱的匯入方式隨 GLib 版本而異。
            let flags = GDBusConnectionFlags(rawValue: 1 << 0 | 1 << 3)
            guard let bus = g_dbus_connection_new_for_address_sync(address, flags, nil, nil, nil) else { return nil }
            let apps = references(
                call(
                    bus, "org.a11y.atspi.Registry", "/org/a11y/atspi/accessible/root", "org.a11y.atspi.Accessible", "GetChildren"
                )
            )
            for app in apps {
                var name: [OpaquePointer?] = [g_variant_new_string(app.name)]
                guard
                    let reply = call(
                        bus, "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                        "GetConnectionUnixProcessID", g_variant_new_tuple(&name, 1)
                    ), let pid = g_variant_get_child_value(reply, 0)
                else { continue }
                if g_variant_get_uint32(pid) == UInt32(getpid()) { return (bus, app) }
            }
            P161.log("P161 AT-SPI: this process is not among \(apps.count) apps")
            return nil
        }

        static func references(_ reply: OpaquePointer?) -> [Reference] {
            items(reply).map { item in
                defer { g_variant_unref(item) }
                return Reference(
                    name: string(g_variant_get_child_value(item, 0)), path: string(g_variant_get_child_value(item, 1))
                )
            }
        }

        static func property(_ bus: OpaquePointer, _ of: Reference, _ name: String) -> String {
            var arguments: [OpaquePointer?] = [g_variant_new_string("org.a11y.atspi.Accessible"), g_variant_new_string(name)]
            guard
                let reply = call(
                    bus, of.name, of.path, "org.freedesktop.DBus.Properties", "Get", g_variant_new_tuple(&arguments, 2)
                ), let boxed = g_variant_get_child_value(reply, 0)
            else { return "" }
            return string(g_variant_get_variant(boxed))
        }

        static func actions(_ bus: OpaquePointer, _ of: Reference) -> [String] {
            items(call(bus, of.name, of.path, "org.a11y.atspi.Action", "GetActions")).map { item in
                defer { g_variant_unref(item) }
                let name = string(g_variant_get_child_value(item, 0))
                let plain = name.hasPrefix("action.") ? String(name.dropFirst(7)) : name
                return switch plain {
                    case "Activate", "Click", "click", "activate": "press"
                    case "Increment": "increment"
                    case "Decrement": "decrement"
                    default: plain
                }
            }
        }

        static func walk(
            _ bus: OpaquePointer, _ of: Reference, _ depth: Int, _ visit: (Reference, P161Element) -> Bool
        ) -> Bool {
            var element = P161Element(depth: depth, label: property(bus, of, "Name"))
            if let reply = call(bus, of.name, of.path, "org.a11y.atspi.Accessible", "GetRoleName") {
                let role = string(g_variant_get_child_value(reply, 0))
                element.role =
                    switch role {
                        case "push button", "button": "button"
                        case "label": "text"
                        case "grouping", "panel": "group"
                        case "toggle button", "switch", "check box": "toggle"
                        case "slider": "adjustable"
                        default: role
                    }
            }
            for item in items(call(bus, of.name, of.path, "org.a11y.atspi.Accessible", "GetAttributes")) {
                defer { g_variant_unref(item) }
                let value = string(g_variant_get_child_value(item, 1))
                switch string(g_variant_get_child_value(item, 0)) {
                    case "level": element.level = Int(value) ?? 0
                    case "valuetext": element.value = value
                    default: break
                }
            }
            let states = items(call(bus, of.name, of.path, "org.a11y.atspi.Accessible", "GetState")).map { item in
                defer { g_variant_unref(item) }
                return g_variant_get_uint32(item)
            }
            if let low = states.first {
                element.isModal = low & (1 << 16) != 0
                element.isSelected = low & (1 << 23) != 0
                element.isEnabled = low & (1 << 8 | 1 << 24) != 0
                element.isFocused = low & (1 << 12) != 0
            }
            element.actions = actions(bus, of)
            if visit(of, element) { return true }
            let children = references(call(bus, of.name, of.path, "org.a11y.atspi.Accessible", "GetChildren"))
            return children.contains { walk(bus, $0, depth + 1, visit) }
        }

        @MainActor
        static func install() {
            P161Tree.source = "AT-SPI"
            P161Tree.read = {
                await P161.inBackground {
                    guard let (bus, app) = connect() else { return [] }
                    var elements: [P161Element] = []
                    _ = walk(bus, app, 0) { _, element in
                        elements.append(element)
                        return false
                    }
                    return elements
                }
            }
            P161Tree.perform = { label, action in
                await P161.inBackground {
                    guard let (bus, app) = connect() else { return false }
                    var done = false
                    _ = walk(bus, app, 0) { reference, element in
                        guard element.label == label, let index = element.actions.firstIndex(of: action) else { return false }
                        var arguments: [OpaquePointer?] = [g_variant_new_int32(gint(index))]
                        let reply = call(
                            bus, reference.name, reference.path, "org.a11y.atspi.Action", "DoAction",
                            g_variant_new_tuple(&arguments, 1)
                        )
                        done = reply != nil
                        return true
                    }
                    return done
                }
            }
        }
    }
#endif

#if os(Windows)
    /// UI Automation. A button inside an element that is not a group stands for a named action; see WinUIBackend and GtkBackend.
    /// UI Automation。位於非群組元素內的按鈕代表具名動作；見 WinUIBackend 與 GtkBackend。
    enum P161UIA {
        final class Lines {
            var all: [String] = []
        }

        static func read(_ window: UInt) -> [P161Element] {
            let lines = Lines()
            let result = scui_uia_read(
                UnsafeMutableRawPointer(bitPattern: window),
                { context, line in
                    guard let context, let line else { return }
                    Unmanaged<Lines>.fromOpaque(context).takeUnretainedValue().all.append(String(cString: line))
                },
                Unmanaged.passUnretained(lines).toOpaque()
            )
            if result < 0 { P161.log("P161 UI Automation: HRESULT \(String(UInt32(bitPattern: result), radix: 16))") }
            var elements: [P161Element] = []
            for line in lines.all {
                let fields = line.split(separator: "\u{1F}", omittingEmptySubsequences: false).map(String.init)
                guard fields.count == 15 else { continue }
                var element = P161Element(depth: Int(fields[0]) ?? 0, label: fields[2])
                element.value = fields[3].isEmpty ? fields[4] : fields[3]
                element.level = Int(fields[6]) ?? 0
                element.isModal = fields[7] == "1"
                element.isSelected = fields[8] == "1"
                element.isEnabled = fields[13] == "1"
                element.isFocused = fields[14] == "1"
                element.role =
                    switch Int(fields[1]) ?? 0 {
                        case _ where element.level > 0: "heading"
                        case _ where fields[9] != "-1": "toggle"
                        case 50000: "button"
                        case 50005: "link"
                        case 50006: "image"
                        case 50015, 50016: "adjustable"
                        case 50020: "text"
                        case 50026: "group"
                        default: "type \(fields[1])"
                    }
                if fields[11] == "1" { element.actions = ["press"] }
                let folds = ["text", "button", "adjustable", "heading", "image", "link"]
                if element.role == "button", let parent = elements.last(where: { $0.depth <= element.depth - 1 }),
                    parent.depth == element.depth - 1, folds.contains(parent.role),
                    let index = elements.lastIndex(where: { $0.depth == parent.depth })
                {
                    let name = element.label
                    elements[index].actions.append(name == "Increment" ? "increment" : name == "Decrement" ? "decrement" : name)
                } else {
                    elements.append(element)
                }
            }
            return elements
        }

        @MainActor
        static func install(_ window: @escaping @MainActor () -> UInt?) {
            P161Tree.source = "UI Automation"
            P161Tree.read = {
                guard let window = window() else { return [] }
                return await P161.inBackground { read(window) }
            }
            P161Tree.perform = { label, action in
                guard let window = window() else { return false }
                let name = action == "press" ? label : action == "increment" ? "Increment" : action
                return await P161.inBackground {
                    let result = scui_uia_invoke(UnsafeMutableRawPointer(bitPattern: window), name, action == "press" ? "" : label)
                    if result < 0 { P161.log("P161 invoke \(name): HRESULT \(String(UInt32(bitPattern: result), radix: 16))") }
                    return result >= 0
                }
            }
        }
    }
#endif

#if os(Windows) && !canImport(CGtk)
    /// The window of this app, found by its title among those of this thread. 此 app 的視窗，依標題在此執行緒的視窗中尋找。
    @MainActor
    enum P161Window {
        static var found: HWND?

        static func handle() -> UInt? {
            found = nil
            _ = EnumThreadWindows(
                GetCurrentThreadId(),
                { window, _ in
                    var text = [WCHAR](repeating: 0, count: 128)
                    _ = GetWindowTextW(window, &text, 128)
                    guard String(decodingCString: text, as: UTF16.self) == P161.title else { return true }
                    let address = window.map { UInt(bitPattern: $0) }
                    MainActor.assumeIsolated { P161Window.found = address.flatMap { HWND(bitPattern: $0) } }
                    return false
                },
                0
            )
            return found.map { UInt(bitPattern: $0) }
        }
    }
#endif

#if os(Android)
    @JavaClass("java.lang.CharSequence")
    class P161Text: JavaObject {}

    @JavaClass("android.view.accessibility.AccessibilityNodeInfo$AccessibilityAction")
    class P161Action: JavaObject {
        @JavaMethod
        func getId() -> Int32

        @JavaMethod
        func getLabel() -> P161Text?
    }

    @JavaClass("java.util.List")
    class P161List: JavaObject {
        @JavaMethod
        func size() -> Int32

        @JavaMethod
        func get(_ index: Int32) -> JavaObject?
    }

    @JavaClass("android.os.Bundle")
    class P161Bundle: JavaObject {
        @JavaMethod
        func getCharSequence(_ key: String) -> P161Text?
    }

    @JavaClass("android.view.accessibility.AccessibilityNodeInfo")
    class P161Node: JavaObject {
        @JavaMethod
        func getClassName() -> P161Text?

        @JavaMethod
        func getContentDescription() -> P161Text?

        @JavaMethod
        func getText() -> P161Text?

        @JavaMethod
        func getStateDescription() -> P161Text?

        @JavaMethod
        func getPaneTitle() -> P161Text?

        @JavaMethod
        func getExtras() -> P161Bundle?

        @JavaMethod
        func getActionList() -> P161List?

        @JavaMethod
        func isHeading() -> Bool

        @JavaMethod
        func isSelected() -> Bool

        @JavaMethod
        func isEnabled() -> Bool

        @JavaMethod
        func isAccessibilityFocused() -> Bool
    }

    @JavaClass("android.view.View")
    class P161NativeView: JavaObject {
        @JavaMethod
        func createAccessibilityNodeInfo() -> P161Node?

        @JavaMethod
        func performAccessibilityAction(_ action: Int32, _ arguments: P161Bundle?) -> Bool

        @JavaMethod
        func getImportantForAccessibility() -> Int32

        @JavaMethod
        func isImportantForAccessibility() -> Bool
    }

    /// AccessibilityNodeInfo, as TalkBack is given it. TalkBack 所得到的 AccessibilityNodeInfo。
    @MainActor
    enum P161Android {
        static func text(_ text: P161Text?) -> String { text?.toString() ?? "" }

        static func actions(_ node: P161Node) -> [(id: Int32, name: String)] {
            guard let list = node.getActionList() else { return [] }
            return (0..<list.size()).compactMap { index in
                guard let action = list.get(index)?.as(P161Action.self) else { return nil }
                switch action.getId() {
                    case 0x10: return (0x10, "press")
                    case 0x1000: return (0x1000, "increment")
                    case 0x2000: return (0x2000, "decrement")
                    case 0x100000: return (0x100000, "Dismiss")
                    default:
                        let name = text(action.getLabel())
                        return name.isEmpty ? nil : (action.getId(), name)
                }
            }
        }

        static func walk(_ view: AndroidKit.View, _ depth: Int, _ visit: (P161NativeView, P161Element) -> Bool) -> Bool {
            guard view.getVisibility() == 0, let native = view.as(P161NativeView.self), native.getImportantForAccessibility() != 4
            else { return false }
            if native.isImportantForAccessibility(), let node = native.createAccessibilityNodeInfo() {
                var element = P161Element(depth: depth, label: text(node.getContentDescription()))
                if element.label.isEmpty { element.label = text(node.getText()) }
                element.value = text(node.getStateDescription())
                element.isSelected = node.isSelected()
                element.isModal = node.getPaneTitle() != nil
                element.isEnabled = node.isEnabled()
                element.isFocused = node.isAccessibilityFocused()
                element.actions = actions(node).map(\.name)
                let role = text(node.getExtras()?.getCharSequence("AccessibilityNodeInfo.roleDescription"))
                let className = text(node.getClassName())
                element.role =
                    switch className.split(separator: ".").last ?? "" {
                        case _ where node.isHeading(): "heading"
                        case _ where role == "link": "link"
                        case "Button": "button"
                        case "ImageView": "image"
                        case "Switch": "toggle"
                        case "SeekBar": "adjustable"
                        case "TextView", "View": "text"
                        case "ViewGroup", "FrameLayout": "group"
                        default: className
                    }
                if node.isHeading() { element.level = Int(role.split(separator: " ").last ?? "") ?? 0 }
                if visit(native, element) { return true }
            }
            guard let group = view.as(AndroidKit.ViewGroup.self) else { return false }
            for index in 0..<group.getChildCount() {
                if let child = group.getChildAt(index), walk(child, depth + 1, visit) { return true }
            }
            return false
        }

        static func install(_ root: @escaping @MainActor () -> AndroidKit.View?) {
            P161Tree.source = "AccessibilityNodeInfo"
            P161Tree.read = {
                var elements: [P161Element] = []
                if let root = root() {
                    _ = walk(root, 0) { _, element in
                        elements.append(element)
                        return false
                    }
                }
                return elements
            }
            P161Tree.perform = { label, action in
                var done = false
                if let root = root() {
                    _ = walk(root, 0) { view, element in
                        guard element.label == label, let node = view.createAccessibilityNodeInfo(),
                            let id = actions(node).first(where: { $0.name == action })?.id
                        else { return false }
                        done = view.performAccessibilityAction(id, nil)
                        return true
                    }
                }
                return done
            }
        }
    }
#endif

#if !canImport(CGtk) && canImport(UIKitBackend)
    /// UIAccessibility, walked as VoiceOver does: an element ends the branch, and a modal view silences its siblings.
    /// UIAccessibility,如同 VoiceOver 般走訪：遇到元素就停止該分支，而 modal view 會讓同層的 view 靜音。
    @MainActor
    enum P161UIKit {
        static func walk(_ view: UIView, _ depth: Int, _ visit: (UIView, P161Element) -> Bool) -> Bool {
            guard !view.isHidden, view.alpha > 0, !view.accessibilityElementsHidden else { return false }
            let isControl = view is UIControl || view is UILabel || view is UIImageView && view.accessibilityLabel != nil
            let isGroup = !view.isAccessibilityElement && view.accessibilityContainerType == .semanticGroup
            if view.isAccessibilityElement || isControl || isGroup {
                var element = P161Element(depth: depth, label: view.accessibilityLabel ?? "", value: view.accessibilityValue ?? "")
                let traits = view.accessibilityTraits
                element.isSelected = traits.contains(.selected)
                element.isModal = view.accessibilityViewIsModal
                element.isEnabled = !traits.contains(.notEnabled)
                element.role =
                    if isGroup { "group" }
                    else if traits.contains(.header) { "heading" }
                    else if traits.contains(.link) { "link" }
                    else if traits.contains(.toggleButton) { "toggle" }
                    else if traits.contains(.button) { "button" }
                    else if traits.contains(.image) { "image" }
                    else if traits.contains(.adjustable) { "adjustable" }
                    else { "text" }
                if let label = view.accessibilityAttributedLabel, label.length > 0,
                    let level = label.attribute(.accessibilityTextHeadingLevel, at: 0, effectiveRange: nil) as? NSNumber
                {
                    element.level = level.intValue
                }
                if traits.contains(.button) || traits.contains(.link) { element.actions.append("press") }
                if traits.contains(.adjustable) { element.actions += ["increment", "decrement"] }
                element.actions += (view.accessibilityCustomActions ?? []).map(\.name)
                if visit(view, element) { return true }
                if !isGroup { return false }
            }
            let modal = view.subviews.last { $0.accessibilityViewIsModal && !$0.isHidden }
            for child in modal.map({ [$0] }) ?? view.subviews where walk(child, depth + 1, visit) { return true }
            return false
        }

        static func install(_ window: @escaping @MainActor () -> UIWindow?) {
            P161Tree.source = "UIAccessibility"
            P161Tree.read = {
                var elements: [P161Element] = []
                if let window = window() {
                    _ = walk(window, 0) { _, element in
                        elements.append(element)
                        return false
                    }
                }
                return elements
            }
            P161Tree.perform = { label, action in
                var done = false
                if let window = window() {
                    _ = walk(window, 0) { view, element in
                        guard element.label == label else { return false }
                        switch action {
                            case "press":
                                done = view.accessibilityActivate()
                                // A plain button answers false, and VoiceOver taps it. 一般按鈕回答 false,由 VoiceOver 點按它。
                                if !done, let control = view as? UIControl, control.isEnabled {
                                    control.sendActions(for: .primaryActionTriggered)
                                    control.sendActions(for: .touchUpInside)
                                    done = true
                                }
                            case "Dismiss": done = view.accessibilityPerformEscape()
                            case "increment":
                                view.accessibilityIncrement()
                                done = true
                            default:
                                let custom = (view.accessibilityCustomActions ?? []).first { $0.name == action }
                                done = custom.flatMap { $0.actionHandler?($0) } ?? false
                        }
                        return true
                    }
                }
                return done
            }
            P161Tree.rotor = { name in
                func find(_ view: UIView) -> UIAccessibilityCustomRotor? {
                    view.accessibilityCustomRotors?.first { $0.name == name } ?? view.subviews.lazy.compactMap(find).first
                }
                guard let window = window(), let rotor = find(window) else { return [] }
                var labels: [String] = []
                let predicate = UIAccessibilityCustomRotorSearchPredicate()
                predicate.searchDirection = .next
                while labels.count < 10, let result = rotor.itemSearchBlock(predicate) {
                    labels.append((result.targetElement as? UIView)?.accessibilityLabel ?? "")
                    predicate.currentItem = result
                }
                return labels
            }
        }
    }
#endif

extension SwiftCrossUI.View {
    /// Gives `P161Tree` the window. 將視窗交給 `P161Tree`。
    func p161Probe() -> some SwiftCrossUI.View {
        #if canImport(CGtk)
            return inspect(.afterUpdate) { (native: Gtk.Widget) in
                #if os(macOS)
                    P161Mac.install()
                #elseif os(Linux)
                    P161ATSPI.install()
                #elseif os(Windows)
                    let pointer = native.widgetPointer
                    P161UIA.install {
                        var top = pointer
                        while let parent = gtk_widget_get_parent(top) { top = parent }
                        return scui_window_native_windows(top).map { UInt(bitPattern: $0) }
                    }
                #endif
            }
        #elseif os(Android)
            return inspect(.afterUpdate) { (native: AndroidKit.View) in
                P161Android.install { native.getRootView() }
            }
        #elseif canImport(UIKitBackend)
            return inspect(.afterUpdate) { (native: UIView) in
                P161UIKit.install { [weak native] in native?.window }
            }
        #elseif canImport(AppKitBackend)
            return inspect(.afterUpdate) { (_: NSView) in P161Mac.install() }
        #elseif canImport(WinUIBackend)
            return inspect(.afterUpdate) { (_: WinUI.FrameworkElement) in
                P161UIA.install { P161Window.handle() }
            }
        #else
            return self
        #endif
    }

    /// The modifiers under test, or nothing with `-p161 plain`. 受測的 modifier;帶 `-p161 plain` 時什麼都不加。
    @ViewBuilder
    func unlessPlain<Changed: SwiftCrossUI.View>(_ change: (Self) -> Changed) -> some SwiftCrossUI.View {
        if P161.isPlain { self } else { change(self) }
    }
}

@main
struct P161App: App {
    var body: some Scene {
        WindowGroup(P161.title) {
            P161View()
        }
        .defaultSize(width: 420, height: 600)
    }
}

/// Disables itself, so that nothing round it is updated. 自己停用自己，因此外層不會更新。
struct P161Archive: SwiftCrossUI.View {
    @State var isArchived = false

    var body: some SwiftCrossUI.View {
        Button("Archive") { isArchived = true }.disabled(isArchived)
    }
}

struct P161View: SwiftCrossUI.View {
    @State var status = "Not read yet"
    @State var rating = 3
    @State var isFavorite = false
    @State var isQuiet = false
    @State var isBusy = false
    @State var hasErased = false
    @State var showsPanel = false
    @State var events: [String] = []

    var body: some SwiftCrossUI.View {
        VStack(alignment: .leading, spacing: 8) {
            Text(P161.title)
            Text(status)
            Button("Check") { Task { @MainActor in await check() } }
            Text("Inbox").font(.title2)
                .unlessPlain { $0.accessibilityAddTraits(.isHeader).accessibilityHeading(.h2) }
            HStack {
                Text("Ann")
                Text("Lunch at noon?")
                Button("Reply") { events.append("reply") }
            }
            .unlessPlain {
                $0.accessibilityElement(children: .combine)
                    .accessibilityAction(named: "Mark as read") { events.append("read") }
            }
            HStack {
                ForEach(Array(0..<5), id: \.self) { index in Text(index < rating ? "★" : "☆") }
            }
            .unlessPlain {
                $0.accessibilityElement()
                    .accessibilityLabel("Rating")
                    .accessibilityValue("\(rating) of 5")
                    .accessibilityAdjustableAction { rating += $0 == .increment ? 1 : -1 }
            }
            HStack {
                HStack {
                    Button("Unread only") {}
                    Button("Flagged only") {}
                }
                .unlessPlain { $0.accessibilityElement(children: .contain).accessibilityLabel("Filters") }
                HStack { Button("Newest") {} }
                    .unlessPlain { $0.accessibilityElement(children: .contain).accessibilityLabel("Sort") }
            }
            HStack {
                Text("Favorite")
                    .unlessPlain {
                        $0.accessibilityAddTraits(isFavorite ? [.isButton, .isSelected] : .isButton)
                            .accessibilityAction { isFavorite.toggle() }
                    }
                Text("Help page").unlessPlain { $0.accessibilityAddTraits(.isLink) }
                Text("Portrait").unlessPlain { $0.accessibilityAddTraits(.isImage) }
                Text("Quiet mode").unlessPlain { $0.accessibilityAddTraits(.isToggle) }
                Button("Plain") {}.unlessPlain { $0.accessibilityRemoveTraits(.isButton) }
            }
            VStack(alignment: .leading, spacing: 2) {
                ForEach([1, 2, 3], id: \.self) { index in Text("Message \(index)").id(index) }
            }
            .unlessPlain { $0.accessibilityRotor("Flagged", entries: [1, 3], entryID: \.self, entryLabel: \.description) }
            HStack {
                P161Archive()
                Button("Delete") {}
                Button("Erase") { hasErased = true }.buttonStyle(.plain).disabled(true)
            }
            .unlessPlain {
                $0.accessibilityAddTraits(.startsMediaSession)
                    .accessibilityActions { if !isBusy { Button("Star") {} } }
            }
            Text("Decoration").unlessPlain { $0.accessibilityHidden(true) }
            if showsPanel {
                VStack(alignment: .leading) {
                    Text("Delete everything?")
                    Text("This cannot be undone.")
                }
                .padding(8)
                .background(SwiftCrossUI.Color.yellow)
                .unlessPlain {
                    $0.accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isModal)
                        .accessibilityAction(.escape) { showsPanel = false }
                }
            }
        }
        .padding(12)
        .p161Probe()
    }

    func read(_ stage: String) async -> [P161Element] {
        try? await Task.sleep(nanoseconds: 700_000_000)
        let elements = await P161Tree.read?() ?? []
        P161.log("P161 tree, \(stage) (\(P161Tree.source)):\n" + elements.map { "    " + $0.line }.joined(separator: "\n"))
        return elements
    }

    func act(_ label: String, _ action: String) async -> Bool {
        let done = await P161Tree.perform?(label, action) ?? false
        try? await Task.sleep(nanoseconds: 500_000_000)
        P161.log("P161 \(action) on \"\(label)\": \(done ? "done" : "refused")")
        return done
    }

    /// Next, three times, and previous: where the platform says the reader is after each. An action is run where the reader is,
    /// if that element has it, as a screen reader lists only those. 「下一站」三次與「上一站」一次：每次之後平台所說的閱讀器位置。若閱讀器所在的元素有該動作，就在那裡執行，因為螢幕閱讀器只列出那裡的動作。
    func runRotorActions() async -> [String] {
        var stops: [String] = []
        var place = ""
        for action in ["Flagged: next", "Flagged: next", "Flagged: next", "Flagged: previous"] {
            _ = await act(place, action)
            let tree = await P161Tree.read?() ?? []
            let focused = tree.last { $0.isFocused }
            P161.log("P161 the reader is on: \(focused?.line.drop { $0 == " " } ?? "nothing")")
            stops.append(focused?.label ?? "")
            place = focused?.actions.contains("Flagged: next") == true ? focused?.label ?? "" : ""
        }
        return stops
    }

    func check() async {
        var passed: [String] = []
        var failed: [String] = []
        func expect(_ name: String, _ condition: Bool) {
            if condition { passed.append(name) } else { failed.append(name) }
        }
        status = "Reading the tree"
        let first = await read("at the start")
        func named(_ label: String, in tree: [P161Element]) -> P161Element? { tree.first { $0.label == label } }

        let heading = named("Inbox", in: first)
        let plain = named("Plain", in: first)
        expect("heading 2", heading?.role == "heading" && heading?.level == 2 && plain != nil && plain?.role != "button")

        let row = "Ann, Lunch at noon?, Reply"
        expect("combine", named(row, in: first) != nil && named("Ann", in: first) == nil && named("Reply", in: first) == nil)
        _ = await act(row, "Mark as read")
        _ = await act(row, "Reply")
        // Asked later: GTK waits 250 ms in each button a press goes through. 稍後才檢查：按下每經過一顆按鈕,GTK 都會等 250 ms。

        let ratingBefore = named("Rating", in: first)?.value
        _ = await act("Rating", "increment")
        _ = await act("Favorite", "press")
        isBusy = true
        _ = await act("Archive", "press")
        _ = await act("Erase", "press")
        let second = await read("after the actions")
        expect("actions", events == ["read", "reply"])
        let ratingAfter = named("Rating", in: second)?.value
        expect("adjust", ratingBefore == "3 of 5" && ratingAfter == "4 of 5" && named("★", in: first) == nil)

        func buttons(in name: String) -> [String] {
            guard let index = first.firstIndex(where: { $0.label == name && $0.role == "group" }) else { return [] }
            return first[(index + 1)...].prefix { $0.depth > first[index].depth }.filter { $0.role == "button" }.map(\.label)
        }
        expect("contain", buttons(in: "Filters") == ["Unread only", "Flagged only"] && buttons(in: "Sort") == ["Newest"])
        expect(
            "selected",
            named("Favorite", in: first)?.isSelected == false && named("Favorite", in: second)?.isSelected == true
                && named("Favorite", in: second)?.role == "button"
        )
        expect(
            "roles",
            named("Help page", in: first)?.role == "link" && named("Portrait", in: first)?.role == "image"
                && named("Quiet mode", in: first)?.role == "toggle"
        )

        expect("hidden", !first.isEmpty && named("Decoration", in: first) == nil)
        func offersStar(_ tree: [P161Element]) -> Bool { tree.contains { $0.label == "Star" || $0.actions.contains("Star") } }
        P161.log(
            "P161 Archive reads as disabled: \(named("Archive", in: second)?.isEnabled == false); "
                + "Erase: \(named("Erase", in: second)?.isEnabled == false), run: \(hasErased); "
                + "Star before: \(offersStar(first)), after: \(offersStar(second))"
        )
        expect(
            "disabled",
            named("Archive", in: first)?.isEnabled == true && named("Archive", in: second)?.isEnabled == false
                && named("Erase", in: second)?.isEnabled == false && !hasErased
                && offersStar(first) && !offersStar(second)
        )

        showsPanel = true
        let third = await read("with the panel")
        let panel = named("Delete everything?, This cannot be undone.", in: third)
        expect("modal", panel != nil && (panel?.isModal == true || named("Inbox", in: third) == nil))
        _ = await act("Delete everything?, This cannot be undone.", "Dismiss")
        expect("escape", !showsPanel)

        let stops: [String]
        if let rotor = P161Tree.rotor {
            stops = rotor("Flagged")
            expect("rotor", stops == ["Message 1", "Message 3"])
        } else {
            stops = await runRotorActions()
            expect("rotor", stops == ["Message 1", "Message 3", "Message 3", "Message 1"])
        }
        P161.log("P161 rotor \"Flagged\": \(stops)")
        let verdict = failed.isEmpty
            ? "P161 PASS (\(passed.joined(separator: ", ")))" : "P161 FAIL (\(failed.joined(separator: ", ")))"
        P161.log(verdict)
        status = verdict
    }
}
