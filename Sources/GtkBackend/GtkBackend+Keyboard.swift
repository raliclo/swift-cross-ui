import CGtk
import Foundation
import Gtk
import GtkCHelpers
@_spi(Backends) import SwiftCrossUI

#if os(Windows)
    import CWindowsInputPane
#endif

// What tells GtkBackend about an on-screen keyboard, per platform:
//
// - Windows: `InputPane`, as in WinUIBackend. GTK itself does not ask Windows for
//   the touch keyboard, so a finger on a text input asks for it here.
// - Linux: nothing tells the client where the keyboard is. Wayland's
//   text-input-v3 has no geometry, and squeekboard's `sm.puri.OSK0` on D-Bus has
//   only `Visible`. The compositor makes the room instead: Phosh and Plasma
//   Mobile shrink the window, GNOME Shell moves it up. GTK does not follow a
//   shrinking window with its scroll views, so that is what is done here.
// - macOS: no on-screen keyboard takes space from a window; see
//   AppKitBackend+Keyboard.swift.
//
// GTK 4 has no property for the key that submits (text-input-v3 has none either),
// so `submitLabel` describes the entry to assistive technology.
//
// 各平台如何讓 GtkBackend 得知螢幕鍵盤：
// - Windows:`InputPane`,與 WinUIBackend 相同。GTK 本身不會要求 Windows 顯示觸控鍵盤，所以手指觸碰文字輸入時由此處要求。
// - Linux:沒有任何東西告訴 client 鍵盤在哪裡。Wayland 的 text-input-v3 沒有幾何資訊,squeekboard 在 D-Bus 上的 `sm.puri.OSK0` 只有
//   `Visible`。改由 compositor 騰出空間:Phosh 與 Plasma Mobile 縮小視窗,GNOME Shell 把視窗上移。視窗縮小時 GTK 的 scroll view 不會跟隨，
//   所以由此處處理。
// - macOS:沒有會佔用視窗空間的螢幕鍵盤；見 AppKitBackend+Keyboard.swift。
// GTK 4 沒有「送出」鍵的屬性(text-input-v3 也沒有),因此 `submitLabel` 用來向輔助科技描述該輸入框。
extension GtkBackend: BackendFeatures.KeyboardAvoidance {
    public func keyboardSafeArea(ofWindow window: Window) -> KeyboardSafeArea {
        let height = size(ofWindow: window).y
        if let simulated = KeyboardSafeArea.simulatedHeight {
            guard focusedTextInput(in: window) != nil else { return .none }
            return KeyboardSafeArea(isVisible: true, overlap: min(simulated, height))
        }
        #if os(Windows)
            guard let handle = scui_window_hwnd(window.widgetPointer) else { return .none }
            let pixels = Double(scui_input_pane_overlap(handle))
            let scale = max(scui_window_display_scale(window.widgetPointer), 1)
            let overlap = min(Int((pixels / scale).rounded(.up)), height)
            return overlap > 0 ? KeyboardSafeArea(isVisible: true, overlap: overlap) : .none
        #else
            return .none
        #endif
    }

    public func setKeyboardChangeHandler(
        ofWindow window: Window,
        to action: @escaping @MainActor () -> Void
    ) {
        // Twice: GTK gives widgets their new sizes on its next frame, and what
        // has to scroll is known only then.
        // 呼叫兩次:GTK 在下一個 frame 才給 widget 新的大小，到那時才知道需要捲動多少。
        let changed: @MainActor () -> Void = {
            action()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                MainActor.assumeIsolated { action() }
            }
        }
        #if os(Windows)
            let watchesInputPane = KeyboardSafeArea.simulatedHeight == nil
        #else
            let watchesInputPane = false
        #endif
        guard watchesInputPane || KeyboardSafeArea.simulatedHeight != nil else { return }
        let watch = GtkKeyboardWatch { [weak self, weak window] in
            guard let self, let window else { return false }
            return KeyboardSafeArea.simulatedHeight != nil
                || self.keyboardSafeArea(ofWindow: window).isVisible
        } changed: {
            changed()
        }
        let pointer = UnsafeMutableRawPointer(window.widgetPointer)

        let focusChanged:
            @convention(c) (
                UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?
            ) -> Void = { _, _, data in
                guard let data else { return }
                let watch = Unmanaged<GtkKeyboardWatch>.fromOpaque(data).takeUnretainedValue()
                DispatchQueue.main.async { watch.focusChanged() }
            }
        // Kept until the window is finalised. 保留到視窗被釋放為止。
        g_signal_connect_data(
            pointer, "notify::focus-widget", unsafeBitCast(focusChanged, to: GCallback.self),
            Unmanaged.passRetained(watch).toOpaque(), nil, GConnectFlags(rawValue: 0)
        )
        #if os(Windows)
            guard watchesInputPane else { return }
            watch.requestKeyboard = { [weak self, weak window] in
                guard let self, let window, GtkWindowsTouch.active,
                    self.focusedTextInput(in: window) != nil,
                    let handle = scui_window_hwnd(window.widgetPointer)
                else { return }
                _ = scui_input_pane_try_show(handle)
            }
            // The HWND exists once the window is realised. 視窗 realize 之後才有 HWND。
            let realized: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void = {
                window, data in
                guard let window, let data,
                    let handle = scui_window_hwnd(window.assumingMemoryBound(to: GtkWidget.self))
                else { return }
                let result = scui_input_pane_watch(
                    handle,
                    { context in
                        guard let context else { return }
                        let watch = Unmanaged<GtkKeyboardWatch>.fromOpaque(context)
                            .takeUnretainedValue()
                        DispatchQueue.main.async { watch.changed() }
                    },
                    data
                )
                if result != 0 {
                    logger.warning(
                        "InputPane is not available; the touch keyboard will not be avoided",
                        metadata: ["hresult": "\(String(UInt32(bitPattern: result), radix: 16))"]
                    )
                }
            }
            g_signal_connect_data(
                pointer, "realize", unsafeBitCast(realized, to: GCallback.self),
                // G_CONNECT_AFTER, which the Windows import does not name.
                // 即 G_CONNECT_AFTER,Windows 的匯入沒有這個名稱。
                Unmanaged.passUnretained(watch).toOpaque(), nil, GConnectFlags(rawValue: 1)
            )
        #endif
    }

    /// A Linux compositor that opens a keyboard shrinks the window; follow it with
    /// the scroll views around the focused text input.
    /// Linux 的 compositor 開啟鍵盤時會縮小視窗；以取得焦點之文字輸入周圍的 scroll view 跟隨它。
    func windowDidResize(_ window: Window, to size: SIMD2<Int>) {
        #if os(Linux)
            let key = ObjectIdentifier(window)
            let previous = GtkTextInputTraits.windowHeights[key]
            GtkTextInputTraits.windowHeights[key] = size.y
            guard let previous, size.y < previous, focusedTextInput(in: window) != nil else {
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self, weak window] in
                MainActor.assumeIsolated {
                    guard let self, let window else { return }
                    _ = self.revealFocusedTextInput(inWindow: window)
                }
            }
        #endif
    }

    public func revealFocusedTextInput(inWindow window: Window) -> Int? {
        guard let traits = focusedTextInput(in: window), !traits.ignoresKeyboard,
            let input = traits.widget
        else { return nil }
        let margin = 8

        var ancestor = gtk_widget_get_parent(input.widgetPointer)
        while let current = ancestor {
            if g_type_check_instance_is_a(
                UnsafeMutablePointer(OpaquePointer(current)), gtk_scrolled_window_get_type()
            ) != 0 {
                Self.scroll(current, toShow: input.widgetPointer, margin: Double(margin))
            }
            ancestor = gtk_widget_get_parent(current)
        }

        return focusedTextInputState(inWindow: window).map { state in
            state.bottom + margin - state.visibleHeight
        }
    }

    private static func scroll(
        _ scrolled: UnsafeMutablePointer<GtkWidget>,
        toShow widget: UnsafeMutablePointer<GtkWidget>,
        margin: Double
    ) {
        var source = graphene_point_t(x: 0, y: 0)
        var point = graphene_point_t(x: 0, y: 0)
        guard gtk_widget_compute_point(widget, scrolled, &source, &point) != 0,
            let adjustment = gtk_scrolled_window_get_vadjustment(OpaquePointer(scrolled))
        else { return }
        let page = gtk_adjustment_get_page_size(adjustment)
        let top = Double(point.y) - margin
        let bottom = Double(point.y) + Double(gtk_widget_get_height(widget)) + margin
        let move = bottom > page ? min(bottom - page, top) : min(top, 0)
        guard move != 0 else { return }
        gtk_adjustment_set_value(adjustment, gtk_adjustment_get_value(adjustment) + move)
    }

    public func focusedTextInputState(inWindow window: Window) -> NativeTextInputState? {
        guard let traits = focusedTextInput(in: window), let input = traits.widget,
            let child = window.getChild(),
            let origin = originInWindow(ofWidget: input),
            let contentOrigin = originInWindow(ofWidget: child)
        else { return nil }
        let top = origin.y - contentOrigin.y
        return NativeTextInputState(
            top: top,
            bottom: top + input.allocatedSize.height,
            visibleHeight: size(ofWindow: window).y - keyboardSafeArea(ofWindow: window).overlap,
            keyboardType: (input as? Entry).map { "\($0.inputPurpose)" }
                ?? (input as? Gtk.TextView).map { "\($0.inputPurpose)" } ?? "",
            submitLabel: traits.submitTitle ?? ""
        )
    }

    /// What was set on the text input the user is typing in.
    /// 使用者正在輸入的文字輸入上的設定。
    private func focusedTextInput(in window: Window) -> GtkTextInputTraits? {
        let root = UnsafeMutableRawPointer(window.widgetPointer).assumingMemoryBound(to: GtkWindow.self)
        // The focus is in the entry's GtkText, a child of the entry.
        // 焦點位於 entry 的 GtkText,即 entry 的子元件。
        var current = gtk_window_get_focus(root)
        while let widget = current {
            if let traits = GtkTextInputTraits.byPointer[UnsafeMutableRawPointer(widget)],
                traits.widget != nil
            {
                return traits
            }
            current = gtk_widget_get_parent(widget)
        }
        return nil
    }

    /// Applies `keyboardType`, `submitLabel` and `ignoresSafeArea` to a text input.
    /// 將 `keyboardType`、`submitLabel` 與 `ignoresSafeArea` 套用到文字輸入。
    func updateKeyboardTraits(of input: Widget, environment: EnvironmentValues) {
        let key = UnsafeMutableRawPointer(input.widgetPointer)
        let traits: GtkTextInputTraits
        if let existing = GtkTextInputTraits.byPointer[key], existing.widget === input {
            traits = existing
        } else {
            GtkTextInputTraits.byPointer = GtkTextInputTraits.byPointer.filter {
                $0.value.widget != nil
            }
            traits = GtkTextInputTraits(widget: input)
            GtkTextInputTraits.byPointer[key] = traits
        }
        traits.ignoresKeyboard = environment.ignoresKeyboardSafeArea

        let type = environment.keyboardType ?? environment.textContentType.keyboardType
        if traits.keyboardType != type {
            traits.keyboardType = type
            if let entry = input as? Entry {
                entry.inputPurpose =
                    entry.visibility || type != .default ? type.inputPurpose : .password
            } else if let textView = input as? Gtk.TextView {
                textView.inputPurpose = type.inputPurpose
            }
        }

        let title = environment.submitLabel?.title
        if traits.submitTitle != title {
            traits.submitTitle = title
            setAccessibilityHint(ofWidget: input, to: title.map { "Return: \($0)" })
        }
    }
}

final class GtkTextInputTraits {
    @MainActor static var byPointer: [UnsafeMutableRawPointer: GtkTextInputTraits] = [:]
    @MainActor static var windowHeights: [ObjectIdentifier: Int] = [:]

    weak var widget: Widget?
    var ignoresKeyboard = false
    var keyboardType = KeyboardType.default
    var submitTitle: String?

    init(widget: Widget) {
        self.widget = widget
    }
}

/// Watches one window for its keyboard and its focus. 監看某個視窗的鍵盤與焦點。
final class GtkKeyboardWatch: @unchecked Sendable {
    let changed: @MainActor () -> Void
    var requestKeyboard: (@MainActor () -> Void)?
    /// Whether a move of the focus matters: only while a keyboard is open.
    /// 焦點移動是否需要處理：只在鍵盤開啟時。
    let followsFocus: @MainActor () -> Bool

    init(
        followsFocus: @escaping @MainActor () -> Bool,
        changed: @escaping @MainActor () -> Void
    ) {
        self.followsFocus = followsFocus
        self.changed = changed
    }

    @MainActor
    func focusChanged() {
        requestKeyboard?()
        if followsFocus() {
            changed()
        }
    }
}

extension KeyboardType {
    /// GTK has no separate purpose for these: ASCII-only and Twitter text are
    /// free-form, as is a web search.
    /// GTK 沒有這些的專屬用途：只限 ASCII 與 Twitter 文字、網頁搜尋都是自由格式。
    fileprivate var inputPurpose: InputPurpose {
        switch self {
            case .default, .asciiCapable, .twitter, .webSearch: .freeForm
            case .numbersAndPunctuation, .decimalPad: .number
            case .numberPad, .asciiCapableNumberPad: .digits
            case .phonePad: .phone
            case .namePhonePad: .name
            case .URL: .url
            case .emailAddress: .email
        }
    }
}
