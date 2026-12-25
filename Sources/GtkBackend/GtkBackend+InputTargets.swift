import CGtk
import Foundation
import Gtk
import GtkCHelpers
@_spi(Backends) import SwiftCrossUI

// Five optional features -- `Cursors`, `ContextMenus`, `KeyEvents`,
// `ScrollGestures`, `WidgetSnapshots`. Each target is a `Fixed` with the
// child at the origin, the shape `TooltipContainer` already uses, so the
// feature's controller or cursor belongs to the target and two modifiers on
// one view do not overwrite each other on a shared child.
//
// 五項選用功能——`Cursors`、`ContextMenus`、`KeyEvents`、`ScrollGestures`、`WidgetSnapshots`。每個
// target 都是一個把子 widget 放在原點的 `Fixed`,與 `TooltipContainer` 的形狀相同；如此功能的 controller
// 或游標屬於 target,同一個 view 上的兩個 modifier 不會在共用的子 widget 上互相覆寫。

// MARK: Cursors

extension GtkBackend: BackendFeatures.Cursors {
    public func createCursorTarget(wrapping child: Widget) -> Widget {
        GtkFeatureTarget(child)
    }

    public func updateCursorTarget(
        _ target: Widget,
        cursor: Cursor,
        environment: EnvironmentValues
    ) {
        // CSS cursor names, which GDK resolves on every platform it runs on.
        // CSS 游標名稱,GDK 在它支援的每個平台上都能解析。
        let name =
            switch cursor {
                case .arrow: "default"
                case .pointingHand: "pointer"
                case .crosshair: "crosshair"
                case .text: "text"
                case .resizeHorizontal: "ew-resize"
                case .resizeVertical: "ns-resize"
                case .notAllowed: "not-allowed"
            }
        gtk_widget_set_cursor_from_name(target.widgetPointer, name)
    }
}

// MARK: Context menus

extension GtkBackend: BackendFeatures.ContextMenus {
    public func createContextMenuTarget(wrapping child: Widget) -> Widget {
        let target = GtkFeatureTarget(child)
        let click = GestureClick()
        gtk_gesture_single_set_button(click.opaquePointer, guint(GDK_BUTTON_SECONDARY))
        target.addEventController(click)
        // A long press too, the touch-screen way of asking for a context menu.
        // 也接受長按，那是觸控螢幕要求內容選單的方式。
        target.addEventController(GestureLongPress())
        return target
    }

    public func updateContextMenuTarget(
        _ target: Widget,
        menu: ResolvedMenu,
        environment: EnvironmentValues
    ) {
        let target = target as! GtkFeatureTarget
        // A fresh popover for each showing, as `Menu` does on this backend:
        // one popover kept and shown again opened once and never again
        // (measured on GtkBackend on macOS, 2026-10-06; `popUpAtWidget` parents
        // it to the target each time). The finished one is unparented on the next turn of the
        // main loop, after its item's action has run.
        // 每次顯示都用新的 popover,與本 backend 上的 `Menu` 相同：保留同一個 popover 再次顯示時，只開了一次就再也
        // 不開(2026-10-06 在 macOS 的 GtkBackend 上實測;`popUpAtWidget` 每次都把它掛到 target 底下)。用完的那個在主迴圈下一輪、其項目的
        // 動作執行之後才 unparent。
        let show: (Double, Double) -> Void = { [weak self, weak target] x, y in
            guard let self, let target, environment.isEnabled else { return }
            let popover = self.createPopoverMenu()
            self.updatePopoverMenu(popover, content: menu, environment: environment)
            target.contextMenu = popover
            self.showPopoverMenu(popover, at: SIMD2(Int(x), Int(y)), relativeTo: target) {
                [weak self] in
                self?.runInMainThread {
                    gtk_widget_unparent(popover.widgetPointer)
                    if target.contextMenu === popover { target.contextMenu = nil }
                }
            }
        }
        // Only inside the content shape, and not for a press GTK sent here
        // though the pointer is over another widget; such a press, sent
        // elsewhere, arrives through GtkPressForwarding instead.
        // 只在 content shape 之內，且不接受「指標其實在另一個 widget 上、卻被 GTK 送到此處」的按壓；這樣的
        // 按壓若被送往別處，則改經由 GtkPressForwarding 抵達。
        for controller in target.eventControllers {
            if let click = controller as? GestureClick {
                click.pressed = { gesture, _, x, y in
                    guard Self.admitPress(gesture, x, y) else { return }
                    show(x, y)
                }
            } else if let press = controller as? GestureLongPress {
                press.pressed = { gesture, x, y in
                    guard Self.pressIsInsideShape(gesture, x, y) else { return }
                    show(x, y)
                }
            }
        }
        GtkPressForwarding.set("context-menu", on: target) { [weak target] phase, button, x, y in
            guard let target, phase == .pressed, button == UInt32(GDK_BUTTON_SECONDARY),
                Self.pointIsInsideShape(of: target.widgetPointer, x, y)
            else { return }
            show(x, y)
        }
    }
}

// MARK: Focusable targets

extension GtkBackend: BackendFeatures.FocusableTargets {
    /// `.focusable()` on GTK: a focusable wrapper. A press that goes by grabs
    /// the focus without being claimed, and Tab is moved on here, because a key
    /// controller further up -- `.onKeyPress` -- reports Tab as handled and GTK
    /// would never get to move the focus.
    /// GTK 上的 `.focusable()`:一個可聚焦的包裝。經過的按壓會取得焦點但不被認領;Tab 在這裡往下移，
    /// 因為更上層的按鍵 controller(`.onKeyPress`)會把 Tab 回報為已處理，GTK 就沒有機會移動焦點。
    public func createFocusableTarget(wrapping child: Widget) -> Widget {
        let target = GtkFeatureTarget(child)
        target.isFocusableTarget = true
        Self.focusableTargets.insert(UnsafeMutableRawPointer(target.widgetPointer))
        gtk_widget_set_focusable(target.widgetPointer, 1)
        gtk_widget_set_focus_on_click(target.widgetPointer, 1)

        // The focus ring, which GTK's themes draw for their own controls only.
        // Outside the bounds, as AppKit's ring and SwiftUI's on macOS are (P91).
        // A CSS outline drawn past a widget's bounds did not show at all (inside
        // them, at -3px, it did), so the ring is a passthrough drawing area over
        // the content, the target's size, drawing 3.5 points past it through the
        // overflowing draw function that lets a stroke leave a shape's frame. It
        // takes no clicks and adds no size.
        // 焦點環;GTK 的主題只替自己的控制項畫。畫在 bounds 之外，與 AppKit 及 macOS 上 SwiftUI 的焦點環相同(P91)。
        // 畫到 widget 範圍外的 CSS outline 完全不顯示(在範圍內、-3px 時會顯示),所以焦點環是內容上方一個與目標同大小的
        // passthrough drawing area,經由讓線條能離開形狀框的可溢出繪製函式畫到框外 3.5 點。它不接點擊，也不增加尺寸。
        let ringArea = Gtk.DrawingArea(gtk_passthrough_drawing_area_new())
        gtk_widget_set_visible(ringArea.widgetPointer, 0)
        target.put(ringArea, x: 0, y: 0)
        let ring = EventControllerFocus()
        ring.enter = { [weak target, weak ringArea] _ in
            guard let target, let ringArea else { return }
            // Not under `.focusEffectDisabled` (GtkBackend+FocusEffects.swift).
            // 不在 `.focusEffectDisabled` 之下時才顯示(GtkBackend+FocusEffects.swift)。
            guard !GtkBackend.isFocusEffectDisabled(target.widgetPointer) else { return }
            // The target's size, once it has one: focus given at launch arrives
            // before the window is laid out, when the target is still 0 x 0.
            // 目標有尺寸之後才取用：啟動時給的焦點會在視窗排版前到達，那時目標仍是 0 x 0。
            func sizeRing(attempt: Int) {
                let width = gtk_widget_get_width(target.widgetPointer)
                let height = gtk_widget_get_height(target.widgetPointer)
                if (width == 0 || height == 0) && attempt < 100 {
                    // Run on the main thread, where this handler already is.
                    // 在主執行緒上執行，這個 handler 本來就在那裡。
                    nonisolated(unsafe) let retry = { sizeRing(attempt: attempt + 1) }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        retry()
                    }
                    return
                }
                gtk_widget_set_size_request(ringArea.widgetPointer, width, height)
            }
            sizeRing(attempt: 0)
            gtk_passthrough_drawing_area_set_overflowing_draw_func(
                ringArea.widgetPointer,
                6,
                { _, cairo, width, height, _ in
                    guard let cairo else { return }
                    let inset = -2.0, radius = 5.0
                    let x0 = inset, y0 = inset
                    let x1 = Double(width) - inset, y1 = Double(height) - inset
                    cairo_new_sub_path(cairo)
                    cairo_arc(cairo, x1 - radius, y0 + radius, radius, -.pi / 2, 0)
                    cairo_arc(cairo, x1 - radius, y1 - radius, radius, 0, .pi / 2)
                    cairo_arc(cairo, x0 + radius, y1 - radius, radius, .pi / 2, .pi)
                    cairo_arc(cairo, x0 + radius, y0 + radius, radius, .pi, 3 * .pi / 2)
                    cairo_close_path(cairo)
                    cairo_set_source_rgba(cairo, 53 / 255, 132 / 255, 228 / 255, 0.6)
                    cairo_set_line_width(cairo, 3)
                    cairo_stroke(cairo)
                },
                nil,
                nil
            )
            gtk_widget_set_visible(ringArea.widgetPointer, 1)
        }
        ring.leave = { [weak ringArea] _ in
            if let ringArea { gtk_widget_set_visible(ringArea.widgetPointer, 0) }
        }
        target.addEventController(ring)

        let click = GestureClick()
        click.pressed = { [weak target] _, _, _, _ in
            guard let target, gtk_widget_get_focusable(target.widgetPointer) != 0 else { return }
            gtk_widget_grab_focus(target.widgetPointer)
        }
        target.addEventController(click)

        let keys = EventControllerKey()
        keys.keyPressed = { [weak target] _, keyval, _, _ in
            guard let target, gtk_widget_has_focus(target.widgetPointer) != 0,
                  let root = gtk_widget_get_root(target.widgetPointer)
            else { return false }
            let direction: GtkDirectionType
            switch Int32(keyval) {
                case GDK_KEY_Tab: direction = GTK_DIR_TAB_FORWARD
                case GDK_KEY_ISO_Left_Tab: direction = GTK_DIR_TAB_BACKWARD
                default: return false
            }
            let widget = UnsafeMutableRawPointer(root).assumingMemoryBound(to: GtkWidget.self)
            return gtk_widget_child_focus(widget, direction) != 0
        }
        target.addEventController(keys)
        claimInitialFocusWhenMapped(target, attemptsLeft: 20)
        return target
    }

    public func updateFocusableTarget(
        _ target: Widget,
        environment: EnvironmentValues,
        isFocusable: Bool
    ) {
        let pointer = target.widgetPointer
        let wanted = isFocusable && environment.isEnabled
        if !wanted, gtk_widget_has_focus(pointer) != 0, let root = gtk_widget_get_root(pointer) {
            gtk_window_set_focus(
                UnsafeMutableRawPointer(root).assumingMemoryBound(to: GtkWindow.self),
                nil
            )
        }
        gtk_widget_set_focusable(pointer, wanted ? 1 : 0)
        // `focus(_:)` turns can-focus on before it asks; off here, the request is refused.
        // `focus(_:)` 在要求之前會打開 can-focus;這裡關掉，要求就會被拒絕。
        gtk_widget_set_can_focus(pointer, wanted ? 1 : 0)
    }

    /// The window's first key view, as AppKit picks one: when a window first shows,
    /// the first `.focusable()` view takes the focus unless a text field or another
    /// focusable view already has it. GTK leaves a new window with nothing focused,
    /// so P91 read "focused: none" where AppKit reads "focused: a" (2026-10-16).
    /// Once per window, so a view created later does not take the focus away.
    /// 與 AppKit 選擇視窗第一個 key view 的方式相同：視窗第一次顯示時，第一個 `.focusable()` view 取得焦點，
    /// 除非文字欄位或另一個 focusable view 已經有焦點。GTK 讓新視窗沒有任何焦點，因此 P91 顯示 focused: none,
    /// AppKit 顯示 focused: a(2026-10-16)。每個視窗只做一次，之後建立的 view 不會把焦點搶走。
    private func claimInitialFocusWhenMapped(_ target: GtkFeatureTarget, attemptsLeft: Int) {
        runInMainThread { [weak self, weak target] in
            guard let self, let target, attemptsLeft > 0 else { return }
            guard gtk_widget_get_mapped(target.widgetPointer) != 0,
                let root = gtk_widget_get_root(target.widgetPointer)
            else {
                self.claimInitialFocusWhenMapped(target, attemptsLeft: attemptsLeft - 1)
                return
            }
            let window = UnsafeMutableRawPointer(root)
            guard !Self.windowsWithInitialFocus.contains(window) else { return }
            Self.windowsWithInitialFocus.insert(window)
            if let current = gtk_root_get_focus(root) {
                let isEditable = g_type_check_instance_is_a(
                    UnsafeMutablePointer(OpaquePointer(current)), gtk_editable_get_type()) != 0
                if isEditable || Self.focusableTargets.contains(UnsafeMutableRawPointer(current)) {
                    return
                }
            }
            if gtk_widget_get_focusable(target.widgetPointer) != 0 {
                gtk_widget_grab_focus(target.widgetPointer)
            }
        }
    }

    /// Windows whose first key view has been chosen. 已選定第一個 key view 的視窗。
    nonisolated(unsafe) static var windowsWithInitialFocus: Set<UnsafeMutableRawPointer> = []

    /// The wrappers `.focusable()` has made, by widget pointer.
    /// `.focusable()` 建過的包裝，以 widget 指標為鍵。
    nonisolated(unsafe) static var focusableTargets: Set<UnsafeMutableRawPointer> = []

    /// Whether `widget` holds a focusable target somewhere below it.
    /// `widget` 底下是否有可聚焦的 target。
    static func holdsFocusableTarget(_ widget: UnsafeMutablePointer<GtkWidget>) -> Bool {
        var child = gtk_widget_get_first_child(widget)
        while let current = child {
            if focusableTargets.contains(UnsafeMutableRawPointer(current))
                || holdsFocusableTarget(current)
            {
                return true
            }
            child = gtk_widget_get_next_sibling(current)
        }
        return false
    }
}

// MARK: Key events

extension GtkBackend: BackendFeatures.KeyEvents {
    public func createKeyEventTarget(wrapping child: Widget) -> Widget {
        let target = GtkFeatureTarget(child)
        gtk_widget_set_focusable(target.widgetPointer, 1)
        target.addEventController(EventControllerKey())
        #if os(Windows)
            GtkWindowsPacketKeys.install()
        #endif
        // Focus when shown, as AppKitBackend claims first responder: a key
        // handler that waits for a click before it hears anything looks
        // like one that never works.
        // 顯示時取得焦點，與 AppKitBackend 取得 first responder 相同：要先點一下才聽得到按鍵的處理器，
        // 看起來就像從來不會動。
        claimFocusWhenMapped(target, attemptsLeft: 20)
        return target
    }

    /// Grabs focus once the target is on screen, retrying on the main loop
    /// until it is mapped (a target is created before its window shows).
    /// 目標上了螢幕就取得焦點；在主迴圈上重試，直到它被 map(target 在視窗顯示前就已建立)。
    private func claimFocusWhenMapped(_ target: GtkFeatureTarget, attemptsLeft: Int) {
        runInMainThread { [weak self, weak target] in
            guard let self, let target, attemptsLeft > 0 else { return }
            if gtk_widget_get_mapped(target.widgetPointer) != 0 {
                // Around a `.focusable()` view the keys are that view's: wait for it to be focused.
                // 包著 `.focusable()` 的 view 時，按鍵屬於那個 view:等它取得焦點。
                // Nor is this target a focus stop then: Tab would land on it between the two.
                // 那時這個 target 也不是焦點停駐點:否則 Tab 會在兩者之間落到它身上。
                if Self.holdsFocusableTarget(target.widgetPointer) {
                    gtk_widget_set_focusable(target.widgetPointer, 0)
                } else if target.keyEventsEnabled {
                    gtk_widget_grab_focus(target.widgetPointer)
                }
            } else {
                self.claimFocusWhenMapped(target, attemptsLeft: attemptsLeft - 1)
            }
        }
    }

    public func updateKeyEventTarget(
        _ target: Widget,
        environment: EnvironmentValues,
        onKey: @escaping (KeyPress) -> Void
    ) {
        let target = target as! GtkFeatureTarget
        target.keyEventsEnabled = environment.isEnabled
        let controller =
            target.eventControllers.first { $0 is EventControllerKey } as! EventControllerKey
        controller.keyPressed = { [weak target] controller, keyval, keycode, state in
            guard let target, target.keyEventsEnabled else { return false }
            let isRepeat = !target.pressedKeycodes.insert(keycode).inserted
            return Self.report(
                Self.packetKeyval(keyval, keycode, down: true, of: controller), state,
                phase: isRepeat ? .repeat : .down, onKey)
        }
        controller.keyReleased = { [weak target] controller, keyval, keycode, state in
            guard let target, target.keyEventsEnabled else { return }
            target.pressedKeycodes.remove(keycode)
            _ = Self.report(
                Self.packetKeyval(keyval, keycode, down: false, of: controller), state,
                phase: .up, onKey)
        }
    }

    /// One key event as a `KeyPress`. A modifier key alone reports `key: nil`
    /// with the modifiers as they are after the event, as AppKit's
    /// `flagsChanged` does; GDK hands over the state from before it.
    /// 把一個按鍵事件轉成 `KeyPress`。單獨的修飾鍵回報 `key: nil`,修飾鍵狀態為事件之後的狀態，與 AppKit
    /// 的 `flagsChanged` 相同;GDK 交來的是事件之前的狀態。
    /// The keyval of a `VK_PACKET` key on Windows, which GDK leaves as
    /// `GDK_KEY_VoidSymbol` (see GtkWindowsPacketKeys); any other key as it is.
    /// Windows 上 `VK_PACKET` 按鍵的 keyval——GDK 把它留成 `GDK_KEY_VoidSymbol`(見 GtkWindowsPacketKeys);
    /// 其他按鍵原樣回傳。
    static func packetKeyval(
        _ keyval: UInt, _ keycode: UInt, down: Bool, of controller: EventControllerKey
    ) -> UInt {
        #if os(Windows)
            guard Int32(keyval) == GDK_KEY_VoidSymbol, keycode == UInt(GtkWindowsPacketKeys.keycode) else {
                return keyval
            }
            return down
                ? GtkWindowsPacketKeys.takeKeyval(
                    time: gtk_event_controller_get_current_event_time(controller.opaquePointer))
                    ?? keyval
                : GtkWindowsPacketKeys.lastKeyval
        #else
            return keyval
        #endif
    }

    static func report(
        _ keyval: UInt,
        _ state: GdkModifierType,
        phase: KeyPress.Phase,
        _ onKey: (KeyPress) -> Void
    ) -> Bool {
        var modifiers = eventModifiers(from: state)
        if let modifier = modifierKey(keyval) {
            if phase == .up { modifiers.remove(modifier) } else { modifiers.insert(modifier) }
            onKey(KeyPress(key: nil, characters: "", modifiers: modifiers, phase: phase))
            return true
        }
        let scalar = gdk_keyval_to_unicode(guint(keyval))
        let characters = scalar > 0 ? Unicode.Scalar(scalar).map { String($0) } ?? "" : ""
        let key: KeyEquivalent? =
            namedKey(keyval) ?? characters.first.map { KeyEquivalent($0) }
        guard let key else { return false }
        onKey(KeyPress(key: key, characters: characters, modifiers: modifiers, phase: phase))
        return true
    }

    /// Control is `.control`, Super and Meta are `.command`, Alt is `.option`.
    /// Reported as pressed, not translated the way shortcuts are (where
    /// `.command` becomes Control): an app reading key events asked what was
    /// held down.
    /// Control 是 `.control`,Super 與 Meta 是 `.command`,Alt 是 `.option`。照實回報按下的鍵，不像快捷鍵那樣
    /// 轉換(那裡 `.command` 會變成 Control):讀取按鍵事件的 app 問的是「按住了什麼」。
    static func eventModifiers(from state: GdkModifierType) -> EventModifiers {
        var modifiers: EventModifiers = []
        if state.rawValue & GDK_CONTROL_MASK.rawValue != 0 { modifiers.insert(.control) }
        if state.rawValue & GDK_SHIFT_MASK.rawValue != 0 { modifiers.insert(.shift) }
        if state.rawValue & GDK_ALT_MASK.rawValue != 0 { modifiers.insert(.option) }
        // Or held by the key events, where GDK loses Super; see GtkHeldSuperKey.
        // 或由按鍵事件得知按住——GDK 遺失 Super 的地方；見 GtkHeldSuperKey。
        if state.rawValue & (GDK_SUPER_MASK.rawValue | GDK_META_MASK.rawValue) != 0
            || GtkHeldSuperKey.isHeld
        {
            modifiers.insert(.command)
        }
        return modifiers
    }

    static func modifierKey(_ keyval: UInt) -> EventModifiers? {
        switch Int32(keyval) {
            case GDK_KEY_Shift_L, GDK_KEY_Shift_R: .shift
            case GDK_KEY_Control_L, GDK_KEY_Control_R: .control
            case GDK_KEY_Alt_L, GDK_KEY_Alt_R: .option
            case GDK_KEY_Super_L, GDK_KEY_Super_R, GDK_KEY_Meta_L, GDK_KEY_Meta_R: .command
            default: nil
        }
    }

    static func namedKey(_ keyval: UInt) -> KeyEquivalent? {
        switch Int32(keyval) {
            case GDK_KEY_Up: .upArrow
            case GDK_KEY_Down: .downArrow
            case GDK_KEY_Left: .leftArrow
            case GDK_KEY_Right: .rightArrow
            case GDK_KEY_Escape: .escape
            case GDK_KEY_BackSpace: .delete
            case GDK_KEY_Delete: .deleteForward
            case GDK_KEY_Home: .home
            case GDK_KEY_End: .end
            case GDK_KEY_Page_Up: .pageUp
            case GDK_KEY_Page_Down: .pageDown
            case GDK_KEY_Clear: .clear
            case GDK_KEY_Tab, GDK_KEY_ISO_Left_Tab: .tab
            case GDK_KEY_Return, GDK_KEY_KP_Enter: .return
            case GDK_KEY_space: .space
            default: nil
        }
    }
}

// MARK: Scroll gestures

extension GtkBackend: BackendFeatures.ScrollGestures {
    public func createScrollGestureTarget(wrapping child: Widget) -> Widget {
        let target = GtkFeatureTarget(child)
        target.addEventController(
            EventControllerScroll(flags: GTK_EVENT_CONTROLLER_SCROLL_BOTH_AXES)
        )
        return target
    }

    public func updateScrollGestureTarget(
        _ target: Widget,
        environment: EnvironmentValues,
        onChange: @escaping (ScrollGestureValue) -> Void,
        onEnd: @escaping (ScrollGestureValue) -> Void
    ) {
        let target = target as! GtkFeatureTarget
        let controller =
            target.eventControllers.first { $0 is EventControllerScroll } as! EventControllerScroll
        // A touchpad reports begin and end; a wheel reports neither, so each
        // notch is a gesture of its own -- AppKitBackend's rule for an event
        // with no phase. GTK's dx/dy are already in the content's direction,
        // which is what AppKit reaches by negating NSEvent's deltas.
        // 觸控板會回報開始與結束；滾輪兩者都不回報，因此每一格都是一個獨立的手勢——AppKitBackend 對沒有階段的
        // 事件的規則。GTK 的 dx/dy 已經是內容的方向，AppKit 是把 NSEvent 的 delta 取負號才得到的。
        controller.scrollBegin = { [weak target] _ in
            target?.scrollTranslation = .zero
            target?.isScrolling = true
        }
        controller.scroll = { [weak target] controller, dx, dy in
            guard let target, environment.isEnabled else { return false }
            let isPrecise = controller.unitIsSurface
            let delta = SIMD2(dx, dy) * (isPrecise ? 1 : Self.pointsPerScrollLine)
            if !target.isScrolling { target.scrollTranslation = .zero }
            target.scrollTranslation += delta
            let value = ScrollGestureValue(
                delta: delta,
                translation: target.scrollTranslation,
                isPrecise: isPrecise
            )
            onChange(value)
            if !target.isScrolling {
                onEnd(ScrollGestureValue(
                    delta: .zero,
                    translation: value.translation,
                    isPrecise: isPrecise
                ))
            }
            return true
        }
        controller.scrollEnd = { [weak target] controller in
            guard let target, target.isScrolling else { return }
            target.isScrolling = false
            onEnd(
                ScrollGestureValue(
                    delta: .zero,
                    translation: target.scrollTranslation,
                    isPrecise: controller.unitIsSurface
                )
            )
        }
    }

    /// Points per wheel notch, AppKitBackend's figure.
    /// 每一格滾輪的點數，與 AppKitBackend 相同。
    static let pointsPerScrollLine: Double = 16
}

// MARK: Widget snapshots

extension GtkBackend: BackendFeatures.WidgetSnapshots {
    /// The widget rendered NOW through its window's own renderer, read back
    /// as premultiplied RGBA -- the layout AppKitBackend produces. A widget
    /// that is not in a realised window has no renderer and no pixels: `nil`.
    /// 以 widget 所在視窗自己的 renderer **現在**繪製，讀回成 premultiplied RGBA——與 AppKitBackend 產出的
    /// 排列相同。不在已 realize 之視窗中的 widget 沒有 renderer、也沒有像素：回傳 `nil`。
    public func snapshotWidget(_ widget: Widget) -> WidgetSnapshot? {
        Self.snapshot(of: widget)
    }

    /// The same, without a backend instance: it needs only the widget's
    /// window. Public so a test can read back any widget it reached through
    /// `.inspect`.
    /// 同上，但不需要 backend 實例：只需要 widget 所在的視窗。公開，讓測試能讀回任何經由 `.inspect` 取得的 widget。
    public static func snapshot(of widget: Widget) -> WidgetSnapshot? {
        // A mesh view draws its own frame and reads its framebuffer back, in
        // device pixels, as the Metal and GLES mesh views do.
        // mesh view 自己畫一幀並讀回 framebuffer(裝置像素),與 Metal、GLES 的 mesh view 相同。
        if let mesh = widget as? Mesh3DGLView {
            return mesh.snapshot().map {
                WidgetSnapshot(width: $0.width, height: $0.height, rgbaData: $0.rgba)
            }
        }
        let width = Int(gtk_widget_get_width(widget.widgetPointer))
        let height = Int(gtk_widget_get_height(widget.widgetPointer))
        guard width > 0, height > 0,
              let native = gtk_widget_get_native(widget.widgetPointer),
              let renderer = gtk_native_get_renderer(native)
        else { return nil }

        let paintable = gtk_widget_paintable_new(widget.widgetPointer)
        defer { g_object_unref(UnsafeMutableRawPointer(paintable)) }
        let snapshot = gtk_snapshot_new()
        gdk_paintable_snapshot(paintable, snapshot, Double(width), Double(height))
        guard let node = gtk_snapshot_free_to_node(snapshot) else { return nil }
        defer { gsk_render_node_unref(node) }
        // The whole widget: without a viewport the texture ends where the drawing does, and a picture with bars at its
        // sides was read back without them (P153, 2026-12-25).
        // 整個 widget:沒有 viewport 時,texture 只到有畫東西的地方為止，兩側留邊的畫面讀回時就沒有那些邊(P153,2026-12-25)。
        var viewport = graphene_rect_t(
            origin: graphene_point_t(x: 0, y: 0), size: graphene_size_t(width: Float(width), height: Float(height)))
        guard let texture = gsk_renderer_render_texture(renderer, node, &viewport) else { return nil }
        defer { g_object_unref(UnsafeMutableRawPointer(texture)) }

        let textureWidth = Int(gdk_texture_get_width(texture))
        let textureHeight = Int(gdk_texture_get_height(texture))
        var rgba = [UInt8](repeating: 0, count: textureWidth * textureHeight * 4)
        let downloader = gdk_texture_downloader_new(texture)
        defer { gdk_texture_downloader_free(downloader) }
        gdk_texture_downloader_set_format(downloader, GDK_MEMORY_R8G8B8A8_PREMULTIPLIED)
        rgba.withUnsafeMutableBufferPointer { buffer in
            gdk_texture_downloader_download_into(
                downloader,
                buffer.baseAddress,
                gsize(textureWidth * 4)
            )
        }
        return WidgetSnapshot(width: textureWidth, height: textureHeight, rgbaData: rgba)
    }
}

/// The wrapper every target above uses.
/// 上方每個 target 所用的包裝。
final class GtkFeatureTarget: Fixed {
    var contextMenu: Gtk.PopoverMenu?
    var keyEventsEnabled = true
    /// Set on the wrapper `.focusable()` makes. `.focusable()` 所建的包裝會設定它。
    var isFocusableTarget = false
    var pressedKeycodes: Set<UInt> = []
    var scrollTranslation = SIMD2<Double>(0, 0)
    var isScrolling = false

    init(_ child: Widget) {
        super.init()
        put(child, x: 0, y: 0)
        // A wrapper the size of its content does not clip it: GtkFixed's own
        // default overflow is hidden, and an .onKeyPress wrapper around a
        // .focusable() view cut its focus ring off at the view's edge (P91).
        // Clipping, where a view asks for it, is gtk_clip_fixed's job.
        // 與內容同大小的包裝不裁切它:GtkFixed 自己的預設 overflow 是 hidden,包在 .focusable() view 外面的 .onKeyPress
        // 包裝因此把焦點環在 view 的邊緣切掉(P91)。view 要求裁切時，那是 gtk_clip_fixed 的工作。
        gtk_widget_set_overflow(widgetPointer, GTK_OVERFLOW_VISIBLE)
    }
}
