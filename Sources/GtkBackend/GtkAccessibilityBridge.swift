import CGtk
import Gtk

/// A widget that may be gone: a screen reader keeps an element longer than the app does. 可能已不存在的 widget:螢幕閱讀器持有元素的時間會比 app 長。
final class GtkWidgetReference {
    private let place = UnsafeMutablePointer<gpointer?>.allocate(capacity: 1)

    var pointer: GtkWidgetPointer? { place.pointee?.assumingMemoryBound(to: GtkWidget.self) }

    init(_ widget: GtkWidgetPointer) {
        place.initialize(to: UnsafeMutableRawPointer(widget))
        g_object_add_weak_pointer(widget.object, place)
    }

    deinit {
        if let pointer { g_object_remove_weak_pointer(pointer.object, place) }
        place.deallocate()
    }
}

/// Shows GTK's windows to a platform whose screen readers GTK does not reach by itself. 把 GTK 的視窗呈現給 GTK 本身無法觸及其螢幕閱讀器的平台。
@MainActor
enum GtkAccessibilityBridge {
    private static var started = false

    static func start() {
        guard !started else { return }
        started = true
        #if os(macOS)
            GtkAccessibilityOverlay.start()
        #elseif os(Windows)
            GtkUIAutomation.start()
        #endif
    }

    /// ``gtkHasItsOwn(_:)`` for every window of this process. 對此行程的所有視窗而言的 ``gtkHasItsOwn(_:)``。
    static let usesAccessKit: Bool = {
        guard let widget = gtk_label_new(nil) else { return false }
        g_object_ref_sink(UnsafeMutableRawPointer(widget))
        defer { g_object_unref(UnsafeMutableRawPointer(widget)) }
        return gtkHasItsOwn(widget)
    }()

    /// Whether a rotor has to be actions: everywhere but in GtkBackend's own bridge to NSAccessibility. rotor 是否必須以動作呈現：除了 GtkBackend 自己通往 NSAccessibility 的橋接以外皆是。
    static var needsRotorActions: Bool {
        #if os(macOS)
            return usesAccessKit
        #else
            return true
        #endif
    }

    /// Whether this GTK was built with AccessKit, which then has the window already. 這個 GTK 建置時是否帶有 AccessKit,若有，視窗已由它負責。
    static func gtkHasItsOwn(_ window: GtkWidgetPointer) -> Bool {
        guard let context = gtk_accessible_get_at_context(OpaquePointer(window)) else { return false }
        defer { g_object_unref(UnsafeMutableRawPointer(context)) }
        let instance = UnsafeMutableRawPointer(context).assumingMemoryBound(to: GTypeInstance.self)
        return g_type_name_from_instance(instance).map { String(cString: $0).contains("AccessKit") } ?? false
    }
}
