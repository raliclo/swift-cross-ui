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
        let tracker = box.tracker

        let drag = GestureDrag()
        drag.dragBegin = { [weak tracker] gesture, x, y in
            guard GtkBackend.admitPress(gesture, x, y) else { return }
            tracker?.press()
        }
        drag.dragUpdate = { [weak tracker] gesture, dx, dy in
            switch tracker?.move(dx: dx, dy: dy) {
                case .claimed:
                    gtk_gesture_set_state(gesture.opaquePointer, GTK_EVENT_SEQUENCE_CLAIMED)
                case .refused:
                    gtk_gesture_set_state(gesture.opaquePointer, GTK_EVENT_SEQUENCE_DENIED)
                case .following, .undecided, nil:
                    break
            }
        }
        // The list's own click selects the row, so a tap is not passed on here.
        // 選取該列的是清單自己的點擊，所以這裡不必轉交點擊。
        drag.dragEnd = { [weak tracker] _, _, _ in
            tracker?.release()
        }
        box.addEventController(drag)

        // A press GTK sent elsewhere because no motion came before it.
        // 因為之前沒有移動而被 GTK 送往別處的按壓。
        GtkPressForwarding.set("row-swipe", on: box) { [weak box] phase, button, x, y in
            guard let box, button == UInt32(GDK_BUTTON_PRIMARY) else { return }
            switch phase {
                case .pressed:
                    box.forwardedStart = SIMD2(x, y)
                    box.tracker.press()
                case .moved:
                    guard let start = box.forwardedStart else { return }
                    box.tracker.move(dx: x - start.x, dy: y - start.y)
                case .released:
                    guard box.forwardedStart != nil else { return }
                    box.forwardedStart = nil
                    box.tracker.release()
            }
        }

        let scroll = EventControllerScroll(flags: GTK_EVENT_CONTROLLER_SCROLL_BOTH_AXES)
        scroll.scrollBegin = { [weak box] _ in
            box?.scrolled = .zero
            box?.tracker.press()
        }
        scroll.scroll = { [weak box] controller, dx, dy in
            // A wheel has no begin and no end, so nothing could settle the row.
            // 滾輪沒有開始也沒有結束，所以沒有東西能讓該列歸位。
            guard let box, controller.unitIsSurface else { return false }
            // Content follows the fingers: a positive delta moves it left.
            // 內容跟隨手指：正的 delta 使它向左移。
            box.scrolled -= SIMD2(dx, dy)
            box.tracker.move(dx: box.scrolled.x, dy: box.scrolled.y)
            return box.tracker.isFollowing
        }
        scroll.scrollEnd = { [weak box] _ in
            guard let tracker = box?.tracker else { return }
            // Fingers that did not move far are not a tap. / 沒有移動多遠的手指並不是點擊。
            if tracker.isFollowing { tracker.release() } else { tracker.cancel() }
        }
        box.addEventController(scroll)
        return box
    }

    public func updateRowSwipeTarget(
        _ target: Widget,
        environment: EnvironmentValues,
        shouldBegin: @escaping @MainActor (Double) -> Bool,
        onChange: @escaping @MainActor (Double) -> Void,
        onEnd: @escaping @MainActor (Double, Bool) -> Void,
        onTap: @escaping @MainActor () -> Bool
    ) {
        let tracker = (target as! RowSwipeBox).tracker
        tracker.shouldBegin = shouldBegin
        tracker.onChange = onChange
        tracker.onEnd = onEnd
        tracker.onTap = onTap
    }
}

/// The wrapper around a row's content, and the state of the press on it.
/// 列內容外圍的包裝，以及其上按壓的狀態。
@MainActor
final class RowSwipeBox: Box {
    let tracker = RowSwipeTracker()
    var forwardedStart: SIMD2<Double>?
    var scrolled: SIMD2<Double> = .zero

    init(_ child: Widget) {
        super.init(gtk_box_new(GTK_ORIENTATION_VERTICAL, 0))
        add(child)
    }
}
