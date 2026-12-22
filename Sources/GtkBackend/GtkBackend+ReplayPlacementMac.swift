#if os(macOS)
    import AppKit
    import CGtk
    import DebugFeatures
    import Gtk
    import GtkCHelpers

    extension GtkBackend {
        /// Puts an action-file run's window at `DebugFeatures.replayWindowOffset`
        /// from the visible frame's top-left corner, where AppKitBackend opens its own.
        ///
        /// `scui_window_place_in_work_area` covers Windows and X11 and does nothing on
        /// macOS, so GTK centred every window there: of 38 replays in CI run 50963334470
        /// none was at (32, 32) (the user noticed, 2026-12-22). After `present()`, when
        /// the NSWindow exists. In its own file so that AppKit is imported here only.
        ///
        /// 把動作檔執行的視窗放在距可見區域左上角 `DebugFeatures.replayWindowOffset` 的位置，與 AppKitBackend 相同。
        /// `scui_window_place_in_work_area` 只涵蓋 Windows 與 X11,在 macOS 上不做事，所以 GTK 在那裡把每個視窗置中：
        /// CI run 50963334470 的重放沒有一次在 (32, 32)(使用者發現,2026-12-22)。在 `present()` 之後執行，此時 NSWindow
        /// 已存在。放在獨立檔案，讓只有這裡 import AppKit。
        func placeForReplay(_ window: Gtk.Window) {
            guard let native = scui_window_native_macos(window.widgetPointer) else { return }
            let nsWindow = Unmanaged<NSWindow>.fromOpaque(native).takeUnretainedValue()
            guard let visible = (nsWindow.screen ?? NSScreen.main)?.visibleFrame else { return }
            nsWindow.setFrameTopLeftPoint(
                NSPoint(
                    x: visible.minX + CGFloat(DebugFeatures.replayWindowOffset.x),
                    y: visible.maxY - CGFloat(DebugFeatures.replayWindowOffset.y)
                )
            )
        }
    }
#endif
