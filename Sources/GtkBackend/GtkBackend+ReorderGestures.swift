import CGtk
import Gtk
@_spi(Backends) import SwiftCrossUI

extension GtkBackend: BackendFeatures.ReorderGestures {
    public func createReorderTarget(wrapping child: Widget) -> Widget {
        ReorderBox(child)
    }

    public func updateReorderTarget(
        _ target: Widget,
        environment: EnvironmentValues,
        shouldBegin: @escaping (SIMD2<Double>, SIMD2<Double>) -> Bool,
        onMove: @escaping (SIMD2<Double>) -> Void,
        onEnd: @escaping (Bool) -> Void
    ) {
        let tracker = (target as! ReorderBox).tracker
        tracker.shouldBegin = shouldBegin
        tracker.onMove = onMove
        tracker.onEnd = onEnd
    }

    public func scrollForReordering(
        in target: Widget,
        at location: SIMD2<Double>
    ) -> SIMD2<Double>? {
        (target as! ReorderBox).scroll(at: location)
    }
}

/// A GtkGestureDrag around the items, in the capture phase: a list row's click and a scroll
/// view's touch pan sit further in, and lose the press once this claims it.
///
/// 圍繞各項目、位於 capture 階段的 GtkGestureDrag:清單列的點擊與捲動視圖的觸控平移都在更內層，一旦這裡取得按壓，它們就失去它。
@MainActor
final class ReorderBox: Box {
    let tracker = ReorderTracker()
    private let drag = GestureDrag()
    private var start = SIMD2<Double>.zero
    private var isForwarded = false
    private var hold: Task<Void, Never>?
    /// The window's event controller during a drag. / 拖動期間視窗的 controller。
    private var watch: (window: UnsafeMutablePointer<GtkWidget>, controller: OpaquePointer)?

    init(_ child: Widget) {
        super.init(gtk_box_new(GTK_ORIENTATION_VERTICAL, 0))
        add(child)

        drag.propagationPhase = .capture
        drag.dragBegin = { [weak self] gesture, x, y in
            guard let self, GtkBackend.admitPress(gesture, x, y) else { return }
            let event = gtk_event_controller_get_current_event(gesture.opaquePointer)
            let isTouch = event.map { gdk_event_get_event_type($0) == GDK_TOUCH_BEGIN } ?? false
            self.press(at: SIMD2(x, y), needsHold: isTouch)
        }
        drag.dragUpdate = { [weak self] gesture, dx, dy in
            guard let self else { return }
            switch self.move(by: SIMD2(dx, dy)) {
                case .claimed:
                    gtk_gesture_set_state(gesture.opaquePointer, GTK_EVENT_SEQUENCE_CLAIMED)
                case .refused:
                    gtk_gesture_set_state(gesture.opaquePointer, GTK_EVENT_SEQUENCE_DENIED)
                case .following, .undecided:
                    break
            }
        }
        drag.dragEnd = { [weak self] _, _, _ in self?.release() }
        // Also when the row that was pressed has gone, as a list that scrolls takes it away; the
        // window's events go on then, and say so when a touch is cancelled.
        // 被按下的列消失時(清單捲動時會收走它)也會呼叫；此時視窗的事件仍會繼續，觸控被取消時由它們告知。
        drag.cancel = { [weak self] _, _ in
            guard let self, self.watch == nil || gtk_widget_get_mapped(self.widgetPointer) == 0 else { return }
            self.cancel()
        }
        addEventController(drag)

        // A press GTK sent elsewhere because no motion came before it.
        // 因為之前沒有移動而被 GTK 送往別處的按壓。
        GtkPressForwarding.set("reorder", on: self) { [weak self] phase, button, x, y in
            guard let self, button == UInt32(GDK_BUTTON_PRIMARY) else { return }
            switch phase {
                case .pressed:
                    self.isForwarded = true
                    self.press(at: SIMD2(x, y), needsHold: false)
                case .moved:
                    guard self.isForwarded else { return }
                    _ = self.move(by: SIMD2(x, y) - self.start)
                case .released:
                    guard self.isForwarded else { return }
                    self.isForwarded = false
                    self.release()
            }
        }
    }

    private func press(at location: SIMD2<Double>, needsHold: Bool) {
        start = location
        tracker.press(at: location, needsHold: needsHold)
        hold?.cancel()
        hold = nil
        guard needsHold else { return }
        hold = Task { [weak self] in
            // GTK's own long press waits 500 ms. / GTK 自己的長按等待 500 毫秒。
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled, let self, self.tracker.hold() else { return }
            gtk_gesture_set_state(self.drag.opaquePointer, GTK_EVENT_SEQUENCE_CLAIMED)
            self.watchWindow()
        }
    }

    private func move(by distance: SIMD2<Double>) -> ReorderTracker.Decision {
        let decision = tracker.move(to: start + distance)
        if decision == .claimed { watchWindow() }
        if decision == .refused { hold?.cancel() }
        return decision
    }

    private func release() {
        hold?.cancel()
        stopWatchingWindow()
        tracker.release()
    }

    private func cancel() {
        hold?.cancel()
        stopWatchingWindow()
        tracker.cancel()
    }

    // MARK: The window / 視窗

    /// Escape, and the pointer for as long as the drag lasts.
    /// Escape,以及拖動期間的指標。
    private func watchWindow() {
        guard watch == nil, let root = gtk_widget_get_root(widgetPointer) else { return }
        let window = UnsafeMutableRawPointer(root).assumingMemoryBound(to: GtkWidget.self)
        let controller = gtk_event_controller_legacy_new()!
        gtk_event_controller_set_propagation_phase(controller, GTK_PHASE_CAPTURE)
        let handler:
            @convention(c) (UnsafeMutableRawPointer, OpaquePointer, UnsafeMutableRawPointer) -> gboolean = {
                _, event, data in
                MainActor.assumeIsolated {
                    Unmanaged<ReorderBox>.fromOpaque(data).takeUnretainedValue().follow(event) ? 1 : 0
                }
            }
        // The controller keeps the box until it is removed, so the pointer stays good.
        // 此 controller 在被移除之前會保留 box,因此指標一直有效。
        g_signal_connect_data(
            UnsafeMutableRawPointer(controller),
            "event",
            unsafeBitCast(handler, to: GCallback.self),
            Unmanaged.passRetained(self).toOpaque(),
            { data, _ in
                guard let data else { return }
                Unmanaged<ReorderBox>.fromOpaque(data).release()
            },
            GConnectFlags(rawValue: 0)
        )
        gtk_widget_add_controller(window, controller)
        watch = (window, controller)
    }

    private func stopWatchingWindow() {
        guard let watch else { return }
        self.watch = nil
        gtk_widget_remove_controller(watch.window, watch.controller)
    }

    /// Whether the event ends here: only Escape does, the gesture still has to see the rest.
    /// 事件是否到此為止：只有 Escape 如此，其餘的手勢仍須看到。
    private func follow(_ event: OpaquePointer) -> Bool {
        guard tracker.isFollowing else { return false }
        switch gdk_event_get_event_type(event) {
            case GDK_KEY_PRESS:
                guard Int32(gdk_key_event_get_keyval(event)) == GDK_KEY_Escape else { return false }
                tracker.cancel()
                Task { [weak self] in self?.cancel() }
                return true
            case GDK_MOTION_NOTIFY, GDK_TOUCH_UPDATE:
                if let location = location(of: event) { tracker.move(to: location) }
            case GDK_BUTTON_RELEASE, GDK_TOUCH_END:
                if let location = location(of: event) { tracker.move(to: location) }
                // After this event, whose controllers are being walked. / 在這個事件之後，它的 controller 正被走訪。
                Task { [weak self] in self?.release() }
            case GDK_TOUCH_CANCEL, GDK_GRAB_BROKEN:
                Task { [weak self] in self?.cancel() }
            default:
                break
        }
        return false
    }

    /// The event's place in this widget's points. / 事件在此 widget 中的位置，單位為點。
    private func location(of event: OpaquePointer) -> SIMD2<Double>? {
        var x = 0.0
        var y = 0.0
        guard let watch, gdk_event_get_position(event, &x, &y) != 0,
            let native = gtk_widget_get_native(watch.window)
        else { return nil }
        // The surface starts outside the window, by its shadow. / surface 因陰影而從視窗之外開始。
        var shadowX = 0.0
        var shadowY = 0.0
        gtk_native_get_surface_transform(native, &shadowX, &shadowY)
        var source = graphene_point_t(x: Float(x - shadowX), y: Float(y - shadowY))
        var point = graphene_point_t(x: 0, y: 0)
        guard gtk_widget_compute_point(watch.window, widgetPointer, &source, &point) != 0 else { return nil }
        return SIMD2(Double(point.x), Double(point.y))
    }

    // MARK: Scrolling / 捲動

    func scroll(at location: SIMD2<Double>) -> SIMD2<Double>? {
        let size = SIMD2(
            Double(gtk_widget_get_width(widgetPointer)), Double(gtk_widget_get_height(widgetPointer))
        )
        guard size.x > 0, size.y > 0 else { return nil }
        // Dragged out of the target, the pointer scrolls what is at its nearest point.
        // 指標被拖出目標時，捲動離它最近之點處的東西。
        let inside = SIMD2(min(max(location.x, 0), size.x - 1), min(max(location.y, 0), size.y - 1))
        var current = gtk_widget_pick(widgetPointer, inside.x, inside.y, GTK_PICK_DEFAULT) ?? widgetPointer
        while true {
            if g_type_check_instance_is_a(
                UnsafeMutableRawPointer(current).assumingMemoryBound(to: GTypeInstance.self),
                gtk_scrolled_window_get_type()
            ) != 0, let moved = scroll(current, at: location) {
                // The pointer stays; content scrolled by `moved` puts it that much further on.
                // 指標不動；內容捲動了 `moved`,就等於指標在內容中前進了那麼多。
                let isAround = gtk_widget_is_ancestor(widgetPointer, current) != 0
                return isAround ? location + moved : location
            }
            guard let parent = gtk_widget_get_parent(current) else { return nil }
            current = parent
        }
    }

    /// Scrolls one GtkScrolledWindow. Returns how far, or `nil` when it cannot move.
    /// 捲動一個 GtkScrolledWindow。回傳捲動多遠；無法移動時為 `nil`。
    private func scroll(
        _ scrolled: UnsafeMutablePointer<GtkWidget>, at location: SIMD2<Double>
    ) -> SIMD2<Double>? {
        var source = graphene_point_t(x: Float(location.x), y: Float(location.y))
        var point = graphene_point_t(x: 0, y: 0)
        guard gtk_widget_compute_point(widgetPointer, scrolled, &source, &point) != 0 else {
            return nil
        }
        func move(_ adjustment: UnsafeMutablePointer<GtkAdjustment>?, _ position: Float, _ length: Int32) -> Double {
            guard let adjustment else { return 0 }
            let step = ReorderAutoScroll.step(at: Double(position), in: Double(length))
            guard step != 0 else { return 0 }
            let before = gtk_adjustment_get_value(adjustment)
            // GTK keeps the value between the ends. / GTK 會把值限制在兩端之間。
            gtk_adjustment_set_value(adjustment, before + step)
            return gtk_adjustment_get_value(adjustment) - before
        }
        let window = OpaquePointer(scrolled)
        let moved = SIMD2(
            move(gtk_scrolled_window_get_hadjustment(window), point.x, gtk_widget_get_width(scrolled)),
            move(gtk_scrolled_window_get_vadjustment(window), point.y, gtk_widget_get_height(scrolled))
        )
        return moved == .zero ? nil : moved
    }
}
