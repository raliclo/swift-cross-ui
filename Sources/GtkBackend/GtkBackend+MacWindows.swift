#if os(macOS)
    import AppKit
    import Gtk
    import GtkCHelpers
    import SwiftCrossUI

    // For the picker modules, which present Apple's pickers over GtkBackend's window.
    // 供選擇器模組使用，它們在 GtkBackend 的視窗之上呈現 Apple 的選擇器。
    extension GtkBackend: BackendFeatures.MacWindows {
        public func macWindow(of window: Window) -> AnyObject? {
            scui_window_native_macos(window.widgetPointer).map {
                Unmanaged<NSWindow>.fromOpaque($0).takeUnretainedValue()
            }
        }
    }
#endif
