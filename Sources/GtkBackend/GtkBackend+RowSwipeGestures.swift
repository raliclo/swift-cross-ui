import CGtk
import Gtk
@_spi(Backends) import SwiftCrossUI

/// Dragging a list row sideways, for
/// ``SwiftCrossUI/View/swipeActions(edge:allowsFullSwipe:content:)``.
///
/// GTK has no row actions: `GtkListView` and `GtkListBoxRow` offer none, and
/// `AdwSwipeTracker` is libadwaita's, which this backend does not link. A
/// `GtkGestureDrag` follows the pointer without claiming its sequence, so the
/// list's own click still selects the row; the sequence is claimed once the
/// pointer has moved further sideways than up or down, which cancels that click.
/// A touchpad swipes with a horizontal two-finger scroll.
///
/// 將清單列往旁邊拖動。GTK 沒有列動作:`GtkListView` 與 `GtkListBoxRow` 都沒有提供，而 `AdwSwipeTracker` 屬於本 backend
/// 沒有連結的 libadwaita。`GtkGestureDrag` 跟隨指標但不 claim 它的序列，所以清單自己的點擊仍會選取該列；當指標橫向移動得
/// 比縱向多時才 claim,那會取消該次點擊。觸控板以水平的雙指捲動來滑動。
extension GtkBackend: BackendFeatures.RowSwipeGestures {
    public func createRowSwipeTarget(wrapping child: Widget) -> Widget {
        let box = RowSwipeBox(child)

        let drag = GestureDrag()
        drag.dragBegin = { [weak box] gesture, x, y in
            guard GtkBackend.admitPress(gesture, x, y) else { return }
            box?.press()
        }
        drag.dragUpdate = { [weak box] gesture, dx, dy in
            guard let box else { return }
            switch box.move(dx: dx, dy: dy) {
                case .claimed:
                    gtk_gesture_set_state(gesture.opaquePointer, GTK_EVENT_SEQUENCE_CLAIMED)
                case .refused:
                    gtk_gesture_set_state(gesture.opaquePointer, GTK_EVENT_SEQUENCE_DENIED)
                case .following, .undecided:
                    break
            }
        }
        drag.dragEnd = { [weak box] _, dx, _ in
            box?.release(dx: dx)
        }
        box.addEventController(drag)

        // A press GTK sent elsewhere because no motion came before it.
        // 因為之前沒有移動而被 GTK 送往別處的按壓。
        GtkPressForwarding.set("row-swipe", on: box) { [weak box] phase, button, x, y in
            guard let box, button == UInt32(GDK_BUTTON_PRIMARY) else { return }
            switch phase {
                case .pressed:
                    box.forwardedStart = SIMD2(x, y)
                    box.press()
                case .moved:
                    guard let start = box.forwardedStart else { return }
                    _ = box.move(dx: x - start.x, dy: y - start.y)
                case .released:
                    guard let start = box.forwardedStart else { return }
                    box.forwardedStart = nil
                    box.release(dx: x - start.x)
            }
        }

        let scroll = EventControllerScroll(flags: GTK_EVENT_CONTROLLER_SCROLL_BOTH_AXES)
        scroll.scrollBegin = { [weak box] _ in
            box?.scrolled = .zero
            box?.press()
        }
        scroll.scroll = { [weak box] controller, dx, dy in
            // A wheel has no begin and no end, so nothing could settle the row.
            // 滾輪沒有開始也沒有結束，所以沒有東西能讓該列歸位。
            guard let box, controller.unitIsSurface else { return false }
            // Content follows the fingers: a positive delta moves it left.
            // 內容跟隨手指：正的 delta 使它向左移。
            box.scrolled -= SIMD2(dx, dy)
            switch box.move(dx: box.scrolled.x, dy: box.scrolled.y) {
                case .claimed, .following: return true
                case .refused, .undecided: return false
            }
        }
        scroll.scrollEnd = { [weak box] _ in
            guard let box else { return }
            box.release(dx: box.scrolled.x)
        }
        box.addEventController(scroll)
        return box
    }

    public func updateRowSwipeTarget(
        _ target: Widget,
        environment: EnvironmentValues,
        shouldBegin: @escaping @MainActor (Double) -> Bool,
        onChange: @escaping @MainActor (Double) -> Void,
        onEnd: @escaping @MainActor (Double, Bool) -> Void
    ) {
        let box = target as! RowSwipeBox
        box.shouldBegin = shouldBegin
        box.onChange = onChange
        box.onEnd = onEnd
    }
}

/// The wrapper around a row's content, and the state of the drag on it.
/// 列內容外圍的包裝，以及其上拖動的狀態。
@MainActor
final class RowSwipeBox: Box {
    enum Decision {
        /// Not far enough to tell. / 還不夠遠，無法判斷。
        case undecided
        /// This movement made the drag the row's. / 這次移動讓拖動歸該列所有。
        case claimed
        case following
        case refused
    }

    /// How far the pointer moves before the drag is anyone's; GTK's own
    /// `gtk-dnd-drag-threshold` default. / 指標移動多遠後才決定拖動歸誰；同 GTK 的 `gtk-dnd-drag-threshold` 預設值。
    private static let threshold = 8.0

    var shouldBegin: ((Double) -> Bool)?
    var onChange: ((Double) -> Void)?
    var onEnd: ((Double, Bool) -> Void)?

    var forwardedStart: SIMD2<Double>?
    var scrolled: SIMD2<Double> = .zero
    private var decision = Decision.refused

    init(_ child: Widget) {
        super.init(gtk_box_new(GTK_ORIENTATION_VERTICAL, 0))
        add(child)
    }

    func press() {
        decision = .undecided
    }

    func move(dx: Double, dy: Double) -> Decision {
        switch decision {
            case .refused:
                return .refused
            case .claimed, .following:
                decision = .following
                onChange?(dx)
                return .following
            case .undecided:
                guard max(abs(dx), abs(dy)) > Self.threshold else { return .undecided }
                decision = abs(dx) > abs(dy) && shouldBegin?(dx) == true ? .claimed : .refused
                if decision == .claimed { onChange?(dx) }
                return decision
        }
    }

    func release(dx: Double) {
        let wasRow = decision == .claimed || decision == .following
        decision = .refused
        if wasRow { onEnd?(dx, false) }
    }
}
