import CGtk
import Foundation
import Gtk
@_spi(Backends) import SwiftCrossUI

// GNOME's text scaling factor (Settings > Accessibility > Seeing > Large Text, or Tweaks) reaches GTK as `gtk-xft-dpi`,
// and GTK scales with it every size given in `pt`, which are those of its theme. SwiftCrossUI's fonts are in CSS `px`,
// which GTK does not scale, so they take the factor from the core and nothing is scaled twice.
//
// On Windows and macOS GTK reads no text size: the setting comes from the system, and `gtk-xft-dpi` is set from it, so
// that a menu or a dialog GTK draws itself grows as well.
//
// GNOME 的文字縮放倍率(「設定 > 無障礙 > 視覺 > 大型文字」或 Tweaks)以 `gtk-xft-dpi` 到達 GTK,GTK 以它縮放所有以 `pt` 表示的尺寸，也就是它主題中的尺寸。SwiftCrossUI 的字型以 CSS `px` 表示,
// GTK 不會縮放，所以倍率由 core 套用，不會縮放兩次。在 Windows 與 macOS 上 GTK 不讀取任何文字大小：設定取自系統，並據以設定 `gtk-xft-dpi`,讓 GTK 自己畫的選單與對話框也跟著變大。
extension GtkBackend: BackendFeatures.TextSizeSettings {
    @MainActor
    final class TextSizeState {
        /// The setting last given to the root environment. / 最後交給根 environment 的設定。
        var last = TextSizeSetting.standard
        #if os(macOS)
            let system = MacTextSize()
        #endif
        #if !os(Linux)
            /// `gtk-xft-dpi` as GTK had it. / GTK 原本的 `gtk-xft-dpi`。
            var originalDPI: Int?
        #endif
    }

    public var textSizeSetting: TextSizeSetting {
        #if os(macOS)
            return textSize.system.setting
        #elseif os(Windows)
            return WindowsTextSize.setting
        #else
            guard let dpi = Gtk.Settings.default?.xftDPI, dpi > 0 else { return .standard }
            let factor = Double(dpi) / (96 * 1024)
            return TextSizeSetting(for: deviceClass) { $0 * factor }
        #endif
    }

    /// Follows the setting from now on. Called once, when GTK is up. / 從現在起跟隨設定。GTK 就緒後呼叫一次。
    func followTextSize() {
        textSize.last = .inEffect(for: self)
        #if os(macOS)
            applyTextSizeToGTK()
            textSize.system.observe { [weak self] in self?.recheckTextSize() }
        #elseif os(Windows)
            applyTextSizeToGTK()
            // The backend lives as long as the process. / backend 與行程同壽。
            WindowsTextSize.observe(context: Unmanaged.passRetained(self).toOpaque()) { context in
                // On the watcher's thread; back to GTK's. / 在監看的執行緒上；回到 GTK 的執行緒。
                g_idle_add_full(
                    0,
                    { context in
                        guard let context else { return 0 }
                        let backend = Unmanaged<GtkBackend>.fromOpaque(context).takeUnretainedValue()
                        MainActor.assumeIsolated { backend.recheckTextSize() }
                        return 0
                    },
                    context,
                    nil
                )
            }
        #else
            Gtk.Settings.default?.registerNotification(named: "notify::gtk-xft-dpi") { [weak self] in
                self?.recheckTextSize()
            }
        #endif
    }

    private func recheckTextSize() {
        let setting = TextSizeSetting.inEffect(for: self)
        guard setting != textSize.last else { return }
        textSize.last = setting
        #if !os(Linux)
            applyTextSizeToGTK()
        #endif
        rootEnvironmentChangeHandler?()
    }

    #if !os(Linux)
        private func applyTextSizeToGTK() {
            guard let settings = Gtk.Settings.default else { return }
            let scale = textSize.last.scale(of: .body)
            // Untouched until the user has a size of their own. / 使用者有自己的大小之前不更動。
            guard scale != 1 || textSize.originalDPI != nil else { return }
            let original = textSize.originalDPI ?? (settings.xftDPI > 0 ? settings.xftDPI : 96 * 1024)
            textSize.originalDPI = original
            settings.xftDPI = Int((Double(original) * scale).rounded())
        }
    #endif
}
