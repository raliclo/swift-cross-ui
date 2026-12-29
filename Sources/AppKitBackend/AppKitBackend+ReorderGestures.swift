import AppKit
@_spi(Backends) import SwiftCrossUI

extension AppKitBackend: BackendFeatures.ReorderGestures {
    public func createReorderTarget(wrapping child: Widget) -> Widget {
        NSReorderTarget(wrapping: child)
    }

    public func updateReorderTarget(
        _ target: Widget,
        environment: EnvironmentValues,
        shouldBegin: @escaping (SIMD2<Double>, SIMD2<Double>) -> Bool,
        onMove: @escaping (SIMD2<Double>) -> Void,
        onEnd: @escaping (Bool) -> Void
    ) {
        let tracker = (target as! NSReorderTarget).tracker
        tracker.shouldBegin = shouldBegin
        tracker.onMove = onMove
        tracker.onEnd = onEnd
    }

    public func scrollForReordering(
        in target: Widget,
        at location: SIMD2<Double>
    ) -> SIMD2<Double>? {
        (target as! NSReorderTarget).scroll(at: location)
    }
}

/// A pan recognizer around the items. It delays the button events it may take over, so a
/// table row is selected, or a button pressed, only by a press that did not become a drag.
///
/// 圍繞各項目的 pan 辨識器。它會延遲可能接管的按鍵事件，所以只有沒有變成拖動的按壓才會選取表格列或按下按鈕。
final class NSReorderTarget: NSView, NSGestureRecognizerDelegate {
    /// The recognizer has its own slop. / 辨識器有自己的容許位移。
    let tracker = ReorderTracker(threshold: 0)
    private var escapeMonitor: Any?

    init(wrapping child: NSView) {
        super.init(frame: .zero)
        addSubview(child)
        child.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: leadingAnchor),
            child.topAnchor.constraint(equalTo: topAnchor),
        ])
        let recognizer = NSPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        recognizer.delaysPrimaryMouseButtonEvents = true
        recognizer.delegate = self
        addGestureRecognizer(recognizer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var isFlipped: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            tracker.cancel()
            stopWatchingForEscape()
        }
    }

    /// A press on something that is dragged itself is left to it.
    /// 按在本身就會被拖動的東西上時，留給它處理。
    func gestureRecognizer(
        _ gestureRecognizer: NSGestureRecognizer,
        shouldAttemptToRecognizeWith event: NSEvent
    ) -> Bool {
        let point = convert(event.locationInWindow, from: nil)
        var view = hitTest(superview?.convert(point, from: self) ?? point)
        while let current = view, current !== self {
            if current is NSSlider || current is NSScroller || current is NSTextView { return false }
            if let field = current as? NSTextField, field.isEditable || field.isSelectable {
                return false
            }
            view = current.superview
        }
        return true
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: NSGestureRecognizer) -> Bool {
        guard let recognizer = gestureRecognizer as? NSPanGestureRecognizer else { return true }
        let location = self.location(of: recognizer)
        let translation = recognizer.translation(in: self)
        let start = location - SIMD2(Double(translation.x), Double(translation.y))
        tracker.press(at: start, needsHold: false)
        guard tracker.move(to: location) == .claimed else {
            tracker.release()
            return false
        }
        watchForEscape()
        return true
    }

    @objc private func handlePan(_ recognizer: NSPanGestureRecognizer) {
        switch recognizer.state {
            case .began, .changed:
                tracker.move(to: location(of: recognizer))
            case .ended:
                stopWatchingForEscape()
                tracker.move(to: location(of: recognizer))
                tracker.release()
            case .cancelled, .failed:
                stopWatchingForEscape()
                tracker.cancel()
            default:
                break
        }
    }

    private func location(of recognizer: NSGestureRecognizer) -> SIMD2<Double> {
        let point = recognizer.location(in: self)
        return SIMD2(Double(point.x), Double(point.y))
    }

    private func watchForEscape() {
        stopWatchingForEscape()
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53, let self, self.tracker.isFollowing else { return event }
            self.tracker.cancel()
            return nil
        }
    }

    private func stopWatchingForEscape() {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
    }

    // MARK: Scrolling / 捲動

    func scroll(at location: SIMD2<Double>) -> SIMD2<Double>? {
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let point = NSPoint(x: location.x, y: location.y)
        // Dragged out of the target, the pointer scrolls what is at its nearest point.
        // 指標被拖出目標時，捲動離它最近之點處的東西。
        let inside = NSPoint(
            x: min(max(point.x, 0), bounds.width - 1), y: min(max(point.y, 0), bounds.height - 1)
        )
        var view = hitTest(superview?.convert(inside, from: self) ?? inside) ?? self
        while true {
            if let scrollView = view as? NSScrollView,
                let origin = origin(of: scrollView, for: point)
            {
                let inWindow = convert(point, to: nil)
                let clip = scrollView.contentView
                clip.scroll(to: origin)
                scrollView.reflectScrolledClipView(clip)
                // The pointer stayed; the target may have moved under it.
                // 指標沒有移動；目標可能在它之下移動了。
                let moved = convert(inWindow, from: nil)
                return SIMD2(Double(moved.x), Double(moved.y))
            }
            guard let parent = view.superview else { return nil }
            view = parent
        }
    }

    /// Where the clip view would scroll to; `nil` when the pointer is away from the edges or
    /// there is no more to show.
    /// clip view 會捲到哪裡；指標不在邊緣附近或沒有更多內容時為 `nil`。
    private func origin(of scrollView: NSScrollView, for point: NSPoint) -> NSPoint? {
        let clip = scrollView.contentView
        let position = scrollView.convert(point, from: self)
        let size = scrollView.bounds.size
        let fromTop = scrollView.isFlipped ? position.y : size.height - position.y
        let across = ReorderAutoScroll.step(at: Double(position.x), in: Double(size.width))
        let down = ReorderAutoScroll.step(at: Double(fromTop), in: Double(size.height))
        guard across != 0 || down != 0 else { return nil }
        var proposed = clip.bounds
        proposed.origin.x += across
        proposed.origin.y += clip.isFlipped ? down : -down
        let origin = clip.constrainBoundsRect(proposed).origin
        guard abs(origin.x - clip.bounds.origin.x) >= 0.5 || abs(origin.y - clip.bounds.origin.y) >= 0.5
        else { return nil }
        return origin
    }
}
