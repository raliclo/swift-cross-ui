@_spi(Backends) import SwiftCrossUI
import UWP
import WinAppSDK
import WinSDK
import WinUI
import WindowsFoundation

extension WinUIBackend: BackendFeatures.ReorderGestures {
    public func createReorderTarget(wrapping child: Widget) -> Widget {
        ReorderTarget(child: child)
    }

    public func updateReorderTarget(
        _ target: Widget,
        environment: EnvironmentValues,
        shouldBegin: @escaping (SIMD2<Double>, SIMD2<Double>) -> Bool,
        onMove: @escaping (SIMD2<Double>) -> Void,
        onEnd: @escaping (Bool) -> Void
    ) {
        let tracker = (target as! ReorderTarget).tracker
        tracker.shouldBegin = shouldBegin
        tracker.onMove = onMove
        tracker.onEnd = onEnd
    }

    public func scrollForReordering(
        in target: Widget,
        at location: SIMD2<Double>
    ) -> SIMD2<Double>? {
        (target as! ReorderTarget).scroll(at: location)
    }
}

/// Pointer events around the items.
///
/// A ListViewItem and a Button mark PointerPressed handled, so a press on one never gets
/// here. PointerMoved does, with the button down, and the place the pointer was last seen
/// with it up is where the press began. The pointer is captured once the drag starts, which
/// is also what keeps the row from being selected by the release.
///
/// 圍繞各項目的指標事件。ListViewItem 與 Button 會把 PointerPressed 標記為已處理，所以按在它們上面的按壓永遠不會到這裡。PointerMoved 會到，
/// 且帶著按下的按鍵；指標最後一次以未按下的狀態出現之處，就是按壓開始之處。拖動一開始就會捕捉指標，這也讓放開時不會選取該列。
final class ReorderTarget: WinUI.Grid {
    let tracker = ReorderTracker()
    /// Where a mouse was last seen with no button down. / 滑鼠最後一次以未按下任何鍵的狀態出現之處。
    private var hovered: SIMD2<Double>?
    private var isPressed = false
    private var pointer: WinUI.Pointer?
    private var pointerInWindow: SIMD2<Double>?
    /// The scroll views under and around the target, innermost first, found once for a drag.
    /// 目標之內與之外的捲動視圖，最內層在前，每次拖動只尋找一次。
    private var scrollViewers: [WinUI.ScrollViewer]?

    init(child: WinUI.UIElement) {
        super.init()
        children.append(child)
        background = SolidColorBrush(UWP.Color.transparent)

        _ = pointerPressed.addHandler { [weak self] _, args in
            guard let self, let args else { return }
            self.pointer = args.pointer
            guard args.pointer.pointerDeviceType == .mouse, WinUIContentShapes.admits(self, args),
                self.isLeftButtonDown(args), let position = self.position(args)
            else { return }
            self.press(at: position)
        }
        _ = pointerEntered.addHandler { [weak self] _, args in
            guard let self, let args else { return }
            self.pointer = args.pointer
        }
        _ = pointerMoved.addHandler { [weak self] _, args in
            guard let self, let args, let position = self.position(args) else { return }
            self.pointer = args.pointer
            guard args.pointer.pointerDeviceType == .mouse else {
                if self.tracker.move(to: position) == .following { args.handled = true }
                return
            }
            guard self.isLeftButtonDown(args) else {
                self.isPressed = false
                self.hovered = position
                return
            }
            if !self.isPressed { self.press(at: self.hovered ?? position) }
            switch self.tracker.move(to: position) {
                case .claimed:
                    self.capture()
                    args.handled = true
                case .following:
                    args.handled = true
                case .undecided, .refused:
                    break
            }
        }
        _ = pointerReleased.addHandler { [weak self] _, args in
            guard let self, let args else { return }
            self.isPressed = false
            if self.tracker.release() {
                try? self.releasePointerCapture(args.pointer)
                args.handled = true
            }
        }
        let lost: PointerEventHandler = { [weak self] _, _ in
            guard let self, self.tracker.isFollowing else { return }
            self.tracker.cancel()
        }
        _ = pointerCaptureLost.addHandler(lost)
        _ = pointerCanceled.addHandler(lost)

        // Raised for a finger or a pen held still, not for a mouse. The scroll view has the
        // finger by then and has to give it back.
        // 手指或觸控筆按住不動時觸發，滑鼠不會。此時手指已歸捲動視圖所有，必須由它交還。
        _ = holding.addHandler { [weak self] _, args in
            guard let self, let args, args.holdingState == .started,
                let point = try? args.getPosition(self)
            else { return }
            self.scrollViewers = nil
            self.tracker.press(at: SIMD2(Double(point.x), Double(point.y)), needsHold: true)
            guard self.tracker.hold() else { return }
            _ = try? self.cancelDirectManipulations()
            self.capture()
            args.handled = true
        }

        WinUIContentShapes.setForwarded("reorder", on: self) { [weak self] phase, _ in
            guard let self else { return }
            // A press sent elsewhere is seen by its moves; only its end is missing here.
            // 被送往別處的按壓可由它的移動得知；這裡只缺它的結束。
            switch phase {
                case .pressed, .moved: break
                case .released: self.tracker.release()
                case .cancelled: self.tracker.cancel()
            }
        }
    }

    private func press(at position: SIMD2<Double>) {
        isPressed = true
        scrollViewers = nil
        tracker.press(at: position, needsHold: false)
    }

    private func capture() {
        if let pointer { _ = try? capturePointer(pointer) }
        // Forgets an Escape from before the drag. / 忘掉拖動之前按過的 Escape。
        _ = GetAsyncKeyState(Int32(VK_ESCAPE))
    }

    private func position(_ args: PointerRoutedEventArgs) -> SIMD2<Double>? {
        if let point = try? args.getCurrentPoint(nil) {
            pointerInWindow = SIMD2(Double(point.position.x), Double(point.position.y))
        }
        guard let point = try? args.getCurrentPoint(self) else { return nil }
        return SIMD2(Double(point.position.x), Double(point.position.y))
    }

    private func isLeftButtonDown(_ args: PointerRoutedEventArgs) -> Bool {
        (try? args.getCurrentPoint(self))?.properties.isLeftButtonPressed == true
    }

    // MARK: Scrolling / 捲動

    /// Also where Escape is noticed: a key goes to the element with focus, which need not be
    /// inside this one, and this is called on every frame of a drag.
    /// 也在這裡察覺 Escape:按鍵會送往擁有焦點的元素，而它未必在這個元素之內；拖動的每一幀都會呼叫這裡。
    func scroll(at previous: SIMD2<Double>) -> SIMD2<Double>? {
        if GetAsyncKeyState(Int32(VK_ESCAPE)) != 0 {
            try? releasePointerCaptures()
            tracker.cancel()
            return nil
        }
        // A ScrollViewer moves its content at the next layout, not in changeView, so where the
        // pointer is in the target is asked again on every frame.
        // ScrollViewer 在下一次排版才移動內容，而不是在 changeView 之中，所以每一幀都重新詢問指標位於目標中的哪裡。
        let location = pointerInWindow.flatMap { pointer in
            xamlRoot?.content.flatMap { convert(pointer, from: $0, to: self) }
        } ?? previous
        let viewers = scrollViewers ?? findScrollViewers(at: location)
        scrollViewers = viewers
        for viewer in viewers {
            guard let point = convert(location, from: self, to: viewer) else { continue }
            let step = SIMD2(
                ReorderAutoScroll.step(at: point.x, in: viewer.actualWidth),
                ReorderAutoScroll.step(at: point.y, in: viewer.actualHeight)
            )
            let before = SIMD2(viewer.horizontalOffset, viewer.verticalOffset)
            let after = SIMD2(
                min(max(before.x + step.x, 0), viewer.scrollableWidth),
                min(max(before.y + step.y, 0), viewer.scrollableHeight)
            )
            guard abs(after.x - before.x) >= 0.5 || abs(after.y - before.y) >= 0.5 else { continue }
            _ = try? viewer.changeView(after.x, after.y, nil, true)
            return location
        }
        let moved = location - previous
        return abs(moved.x) >= 0.5 || abs(moved.y) >= 0.5 ? location : nil
    }

    private func findScrollViewers(at location: SIMD2<Double>) -> [WinUI.ScrollViewer] {
        var found: [WinUI.ScrollViewer] = []
        func search(_ element: WinUI.DependencyObject) {
            guard let count = try? VisualTreeHelper.getChildrenCount(element) else { return }
            for index in 0..<count {
                guard let child = try? VisualTreeHelper.getChild(element, index) else { continue }
                search(child)
                if let viewer = child as? WinUI.ScrollViewer { found.append(viewer) }
            }
        }
        search(self)
        // Two lists side by side: the one the drag began in comes first.
        // 並排的兩個清單：拖動開始之處的那一個排在前面。
        let inside = found.filter { contains($0, location) } + found.filter { !contains($0, location) }
        var around: [WinUI.ScrollViewer] = []
        var current = try? VisualTreeHelper.getParent(self)
        while let candidate = current {
            if let viewer = candidate as? WinUI.ScrollViewer { around.append(viewer) }
            current = try? VisualTreeHelper.getParent(candidate)
        }
        return inside + around
    }

    private func contains(_ viewer: WinUI.ScrollViewer, _ location: SIMD2<Double>) -> Bool {
        guard let point = convert(location, from: self, to: viewer) else { return false }
        return point.x >= 0 && point.y >= 0
            && point.x < viewer.actualWidth && point.y < viewer.actualHeight
    }

    private func convert(
        _ point: SIMD2<Double>, from source: WinUI.UIElement, to destination: WinUI.UIElement
    ) -> SIMD2<Double>? {
        guard let transform = try? source.transformToVisual(destination),
            let converted = try? transform.transformPoint(
                WindowsFoundation.Point(x: Float(point.x), y: Float(point.y))
            )
        else { return nil }
        return SIMD2(Double(converted.x), Double(converted.y))
    }
}
