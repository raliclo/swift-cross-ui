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

/// Watches the window's button events before anything gets them, and holds a press back until
/// it is clear whether it is a drag, so a table row is selected, or a button pressed, only by
/// a press that did not become one.
///
/// Not a gesture recognizer: from macOS 27 a table and a scroll view have pan recognizers of
/// their own. `NSTableView`'s took the drag after an `NSPanGestureRecognizer` here had already
/// been allowed to begin, and the one here was not told (P159, 2026-12-29).
///
/// 在任何東西收到之前先觀察視窗的按鍵事件，並扣住一次按壓，直到確定它是否為拖動；所以只有沒有變成拖動的按壓才會選取表格列或按下按鈕。
///
/// 不使用手勢辨識器：自 macOS 27 起，表格與捲動視圖都有自己的 pan 辨識器。此處的 `NSPanGestureRecognizer` 已獲准開始之後，拖動仍被
/// `NSTableView` 的取走，而且這裡的不會收到通知(P159,2026-12-29)。
final class NSReorderTarget: NSView {
    let tracker = ReorderTracker(threshold: 3)
    private var monitor: Any?
    /// The press held back. / 被扣住的按壓。
    private var heldPress: NSEvent?
    /// The press was passed on after ``holdLimit`` and has not been released yet.
    /// 該次按壓在 ``holdLimit`` 之後已轉交出去，且尚未放開。
    private var pressWasPassedOn = false
    /// Events put back into the queue, which are not for this view again.
    /// 被放回佇列的事件，不再由此 view 處理。
    private var passedOn: [NSEvent] = []
    private var holdTimer: Timer?

    /// A press that stays where it is goes on after this long, for what a long press does.
    /// 停在原處的按壓在這麼久之後轉交出去，供長按的功能使用。
    private static let holdLimit = 0.3

    init(wrapping child: NSView) {
        super.init(frame: .zero)
        addSubview(child)
        child.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: leadingAnchor),
            child.topAnchor.constraint(equalTo: topAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var isFlipped: Bool { true }

    /// A monitor lives until it is removed, so it is there only while the view is in a window.
    /// monitor 在被移除之前一直存在，所以只在 view 位於視窗中時才有它。
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            forgetPress()
            tracker.cancel()
        } else if monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(
                matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .keyDown]
            ) { [weak self] event in
                guard let self, event.window === self.window else { return event }
                return self.takes(event) ? nil : event
            }
        }
    }

    /// Whether the event ends here. / 事件是否到此為止。
    private func takes(_ event: NSEvent) -> Bool {
        if let index = passedOn.firstIndex(where: { $0.type == event.type && $0.timestamp == event.timestamp }) {
            passedOn.remove(at: index)
            return false
        }
        switch event.type {
            case .leftMouseDown:
                forgetPress()
                tracker.cancel()
                guard isForReordering(event) else { return false }
                tracker.press(at: location(of: event), needsHold: false)
                heldPress = event
                holdTimer = Timer.scheduledTimer(withTimeInterval: Self.holdLimit, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self, let press = self.heldPress else { return }
                        self.heldPress = nil
                        self.pressWasPassedOn = true
                        self.passOn([press])
                    }
                }
                return true
            case .leftMouseDragged:
                guard tracker.isUndecided || tracker.isFollowing else { return false }
                switch tracker.move(to: location(of: event)) {
                    case .undecided:
                        return heldPress != nil
                    case .claimed:
                        // What has the press already must not wait for its release. The point is
                        // outside everything, so it is no click.
                        // 已收到按壓的東西不能一直等待放開。該點在一切之外，所以不算點擊。
                        if pressWasPassedOn, let release = Self.release(like: event) { passOn([release]) }
                        forgetPress()
                        return true
                    case .following:
                        return true
                    case .refused:
                        guard let press = heldPress else { return false }
                        forgetPress()
                        passOn([press, event])
                        return true
                }
            case .leftMouseUp:
                if tracker.isFollowing {
                    tracker.move(to: location(of: event))
                    tracker.release()
                    return true
                }
                tracker.release()
                let press = heldPress
                forgetPress()
                guard let press else { return false }
                passOn([press, event])
                return true
            case .keyDown:
                guard event.keyCode == 53, tracker.isFollowing else { return false }
                tracker.cancel()
                return true
            default:
                return false
        }
    }

    private func forgetPress() {
        holdTimer?.invalidate()
        holdTimer = nil
        heldPress = nil
        pressWasPassedOn = false
    }

    private func passOn(_ events: [NSEvent]) {
        passedOn = events
        for event in events.reversed() { NSApp.postEvent(event, atStart: true) }
    }

    private static func release(like event: NSEvent) -> NSEvent? {
        NSEvent.mouseEvent(
            with: .leftMouseUp, location: NSPoint(x: -10_000, y: -10_000), modifierFlags: [],
            timestamp: event.timestamp, windowNumber: event.windowNumber, context: nil,
            eventNumber: event.eventNumber, clickCount: 0, pressure: 0
        )
    }

    /// Whether the press is on this view's content, and not on something that is dragged itself.
    /// 按壓是否位於此 view 的內容上，且不是在本身就會被拖動的東西上。
    private func isForReordering(_ event: NSEvent) -> Bool {
        var view = window?.contentView?.superview?.hitTest(event.locationInWindow)
        while let current = view, current !== self {
            if current is NSSlider || current is NSScroller || current is NSTextView || current is NSReorderTarget {
                return false
            }
            if let field = current as? NSTextField, field.isEditable || field.isSelectable {
                return false
            }
            view = current.superview
        }
        return view != nil
    }

    private func location(of event: NSEvent) -> SIMD2<Double> {
        let point = convert(event.locationInWindow, from: nil)
        return SIMD2(Double(point.x), Double(point.y))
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
