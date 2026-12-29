@_spi(Backends) import SwiftCrossUI
import UIKit

extension UIKitBackend: BackendFeatures.ReorderGestures {
    public func createReorderTarget(wrapping child: Widget) -> Widget {
        ReorderTargetWidget(child: child)
    }

    public func updateReorderTarget(
        _ target: Widget,
        environment: EnvironmentValues,
        shouldBegin: @escaping (SIMD2<Double>, SIMD2<Double>) -> Bool,
        onMove: @escaping (SIMD2<Double>) -> Void,
        onEnd: @escaping (Bool) -> Void
    ) {
        let tracker = (target as! ReorderTargetWidget).tracker
        tracker.shouldBegin = shouldBegin
        tracker.onMove = onMove
        tracker.onEnd = onEnd
    }

    public func scrollForReordering(
        in target: Widget,
        at location: SIMD2<Double>
    ) -> SIMD2<Double>? {
        (target as! ReorderTargetWidget).scroll(at: location)
    }
}

/// A long press around the items. A finger that moves before the press is long enough fails
/// the recognizer, so the scroll view around or inside still scrolls.
///
/// 圍繞各項目的長按。在按壓夠久之前就移動的手指會讓辨識器失敗，因此外圍或內部的捲動視圖仍可捲動。
final class ReorderTargetWidget: ContainerWidget, UIGestureRecognizerDelegate {
    let tracker = ReorderTracker()

    override init(child: some WidgetProtocol) {
        super.init(child: child)
        let recognizer = UILongPressGestureRecognizer(
            target: self, action: #selector(handlePress(_:))
        )
        recognizer.delegate = self
        child.view.addGestureRecognizer(recognizer)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        tracker.press(at: location(of: gestureRecognizer), needsHold: true)
        return tracker.hold()
    }

    @objc private func handlePress(_ recognizer: UILongPressGestureRecognizer) {
        switch recognizer.state {
            case .began, .changed:
                tracker.move(to: location(of: recognizer))
            case .ended:
                tracker.move(to: location(of: recognizer))
                tracker.release()
            case .cancelled, .failed:
                tracker.cancel()
            default:
                break
        }
    }

    private func location(of recognizer: UIGestureRecognizer) -> SIMD2<Double> {
        let point = recognizer.location(in: child.view)
        return SIMD2(Double(point.x), Double(point.y))
    }

    // MARK: Scrolling / 捲動

    func scroll(at location: SIMD2<Double>) -> SIMD2<Double>? {
        guard let content = child.view, content.bounds.width > 0, content.bounds.height > 0 else {
            return nil
        }
        let point = CGPoint(x: location.x, y: location.y)
        // Dragged out of the target, the finger scrolls what is at its nearest point.
        // 手指被拖出目標時，捲動離它最近之點處的東西。
        let inside = CGPoint(
            x: min(max(point.x, 0), content.bounds.width - 1),
            y: min(max(point.y, 0), content.bounds.height - 1)
        )
        var view: UIView? = content.hitTest(inside, with: nil) ?? content
        while let current = view {
            if let scrollView = current as? UIScrollView, scrollView.isScrollEnabled,
                let offset = offset(of: scrollView, for: scrollView.convert(point, from: content))
            {
                let inWindow = content.convert(point, to: nil)
                scrollView.contentOffset = offset
                // The finger stayed; the target may have moved under it.
                // 手指沒有移動；目標可能在它之下移動了。
                let moved = content.convert(inWindow, from: nil)
                return SIMD2(Double(moved.x), Double(moved.y))
            }
            view = current.superview
        }
        return nil
    }

    /// The offset to scroll to; `nil` when the finger is away from the edges or there is no more
    /// to show. `point` is in the scroll view's content, as its bounds are.
    /// 要捲到的位移；手指不在邊緣附近或沒有更多內容時為 `nil`。`point` 位於捲動視圖的內容座標，與它的 bounds 相同。
    private func offset(of scrollView: UIScrollView, for point: CGPoint) -> CGPoint? {
        let bounds = scrollView.bounds
        let inset = scrollView.adjustedContentInset
        func moved(_ position: CGFloat, _ start: CGFloat, _ length: CGFloat, _ content: CGFloat, _ before: CGFloat, _ after: CGFloat) -> CGFloat {
            let step = ReorderAutoScroll.step(
                at: Double(position - start - before), in: Double(length - before - after)
            )
            let first = -before
            let last = max(first, content + after - length)
            return step == 0 ? start : min(max(start + step, first), last)
        }
        let offset = CGPoint(
            x: moved(point.x, bounds.minX, bounds.width, scrollView.contentSize.width, inset.left, inset.right),
            y: moved(point.y, bounds.minY, bounds.height, scrollView.contentSize.height, inset.top, inset.bottom)
        )
        guard abs(offset.x - bounds.minX) >= 0.5 || abs(offset.y - bounds.minY) >= 0.5 else {
            return nil
        }
        return offset
    }
}
