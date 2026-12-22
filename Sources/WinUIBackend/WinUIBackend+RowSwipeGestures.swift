@_spi(Backends) import SwiftCrossUI
import UWP
import WinAppSDK
import WinUI

/// Dragging a list row sideways, for
/// ``SwiftCrossUI/View/swipeActions(edge:allowsFullSwipe:content:)``.
///
/// WinUI has a `SwipeControl`, but it answers only to touch: a mouse cannot open
/// it, and neither can an app. So the row is moved here, by the pointer events of
/// a mouse and the manipulation events of a finger, with the manipulation mode
/// `SwipeControl` itself uses -- sideways is the row's, up and down stays the
/// list's.
///
/// 將清單列往旁邊拖動。WinUI 有 `SwipeControl`,但它只回應觸控：滑鼠打不開它，app 也不行。因此列在這裡移動：滑鼠用 pointer
/// 事件，手指用 manipulation 事件，並採用 `SwipeControl` 自己使用的 manipulation mode——橫向歸該列，縱向仍歸清單。
extension WinUIBackend: BackendFeatures.RowSwipeGestures {
    public func createRowSwipeTarget(wrapping child: Widget) -> Widget {
        RowSwipeTarget(child: child)
    }

    public func updateRowSwipeTarget(
        _ target: Widget,
        environment: EnvironmentValues,
        shouldBegin: @escaping (Double) -> Bool,
        onChange: @escaping (Double) -> Void,
        onEnd: @escaping (Double, Bool) -> Void,
        onTap: @escaping () -> Bool
    ) {
        let tracker = (target as! RowSwipeTarget).tracker
        tracker.shouldBegin = shouldBegin
        tracker.onChange = onChange
        tracker.onEnd = onEnd
        tracker.onTap = onTap
    }
}

/// A `Grid` around a row's content that owns its handlers, registered once.
/// 列內容外圍的 `Grid`,持有自己的 handler,且只註冊一次。
final class RowSwipeTarget: WinUI.Grid {
    let tracker = RowSwipeTracker()
    /// Where the mouse went down, against the window's content, which stays put.
    /// 滑鼠按下之處，以不會移動的視窗內容為參考。
    private var mouseStart: SIMD2<Double>?
    private var forwardedStart: SIMD2<Double>?

    init(child: WinUI.UIElement) {
        super.init()
        children.append(child)
        // Without a brush the space between a row's views is not hit, and a press
        // there would never reach this element. / 沒有筆刷時，列中各 view 之間的空白不會被命中，按在那裡就到不了本元素。
        background = SolidColorBrush(UWP.Color.transparent)
        manipulationMode = ManipulationModes(
            rawValue: ManipulationModes.translateX.rawValue | ManipulationModes.system.rawValue
        )

        // Pointer events for the mouse. Nothing is marked handled until the row
        // moves, so a click still reaches the list's own row container.
        // 滑鼠使用 pointer 事件。列移動之前不把任何事件標為已處理，所以點擊仍會抵達清單自己的列容器。
        _ = pointerPressed.addHandler { [weak self] _, args in
            guard let self, let args, WinUIContentShapes.admits(self, args),
                args.pointer.pointerDeviceType == .mouse,
                (try? args.getCurrentPoint(self))?.properties.isLeftButtonPressed == true,
                let position = self.windowPosition(args)
            else { return }
            self.mouseStart = position
            self.tracker.press()
        }
        _ = pointerMoved.addHandler { [weak self] _, args in
            guard let self, let args, let start = self.mouseStart,
                let position = self.windowPosition(args)
            else { return }
            switch self.tracker.move(dx: position.x - start.x, dy: position.y - start.y) {
                case .claimed:
                    _ = try? self.capturePointer(args.pointer)
                    args.handled = true
                case .following:
                    args.handled = true
                case .undecided, .refused:
                    break
            }
        }
        _ = pointerReleased.addHandler { [weak self] _, args in
            guard let self, let args, self.mouseStart != nil else { return }
            // Cleared first: giving the capture back raises `PointerCaptureLost`.
            // 先清除：交還 capture 會觸發 `PointerCaptureLost`。
            self.mouseStart = nil
            let moved = self.tracker.isFollowing
            self.tracker.release()
            if moved {
                try? self.releasePointerCapture(args.pointer)
                // The container must not select the row that was dragged.
                // 容器不可以選取剛被拖動的列。
                args.handled = true
            }
        }
        let lost: PointerEventHandler = { [weak self] _, _ in
            guard let self, self.mouseStart != nil, self.tracker.isFollowing else { return }
            self.mouseStart = nil
            self.tracker.cancel()
        }
        _ = pointerCaptureLost.addHandler(lost)
        _ = pointerCanceled.addHandler(lost)

        // Manipulations for a finger or a pen: raised only once it has moved, so a
        // tap goes to the container. A mouse raises them too; it is handled above.
        // 手指或觸控筆使用 manipulation:移動之後才會觸發，所以點擊會到容器。滑鼠也會觸發它們，但已在上方處理。
        _ = manipulationStarted.addHandler { [weak self] _, args in
            guard let self, let args, args.pointerDeviceType != .mouse else { return }
            self.tracker.press()
        }
        _ = manipulationDelta.addHandler { [weak self] _, args in
            guard let self, let args, args.pointerDeviceType != .mouse else { return }
            let distance = args.cumulative.translation
            self.tracker.move(dx: Double(distance.x), dy: Double(distance.y))
        }
        _ = manipulationCompleted.addHandler { [weak self] _, args in
            guard let self, let args, args.pointerDeviceType != .mouse else { return }
            if self.tracker.isFollowing { self.tracker.release() } else { self.tracker.cancel() }
        }

        // A press XAML hit-tested with stale flags, sent on by the root grid.
        // XAML 以過時旗標做命中測試的按壓，由根 grid 轉交。
        WinUIContentShapes.setForwarded("row-swipe", on: self) { [weak self] phase, point in
            guard let self else { return }
            switch phase {
                case .pressed:
                    self.forwardedStart = point
                    self.tracker.press()
                case .moved:
                    guard let start = self.forwardedStart else { return }
                    self.tracker.move(dx: point.x - start.x, dy: point.y - start.y)
                case .released:
                    guard self.forwardedStart != nil else { return }
                    self.forwardedStart = nil
                    self.tracker.release()
                case .cancelled:
                    self.forwardedStart = nil
                    self.tracker.cancel()
            }
        }
    }

    private func windowPosition(_ args: PointerRoutedEventArgs) -> SIMD2<Double>? {
        guard let point = try? args.getCurrentPoint(nil) else { return nil }
        return SIMD2(Double(point.position.x), Double(point.position.y))
    }
}
