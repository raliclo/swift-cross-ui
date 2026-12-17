import AndroidKit
import AndroidView
@_spi(Backends) import SwiftCrossUI
import SwiftJava

extension AndroidBackend {
    /// Scrolls a container so that one of its descendants is visible.
    ///
    /// `ScrollHooks.scrollToChild` does the work and does nothing when the axis it would scroll
    /// is not mounted -- a no-op is right there, because a container with no vertical scroll view
    /// has no vertical position to take. (It was a Kotlin method on `ScrollContainer` until
    /// 2026-12-17, because the scroll views were `private val` there.)
    ///
    /// 捲動某個容器，使它的某個子孫可見。`ScrollHooks.scrollToChild` 負責這件事，並在「它要捲的那個軸沒有被掛載」時
    /// 什麼都不做——在那裡 no-op 是正確的，因為一個沒有垂直捲動視圖的容器，並沒有垂直位置可取。(2026-12-17 之前它是
    /// `ScrollContainer` 上的 Kotlin method,因為捲動視圖在那裡是 `private val`。)
    public func scrollContainer(
        _ scrollView: Widget,
        to child: Widget,
        anchor: UnitPoint?
    ) {
        guard let container = scrollView.as(SwiftViewGroup.self),
            let hooks = container.hooksObject(as: ScrollHooks.self)
        else { return }
        // `-1` for "no anchor", the value `scrollToChild` reads as absent.
        // 以 `-1` 表示「沒有 anchor」,`scrollToChild` 把它讀成缺席。
        hooks.scrollToChild(
            child,
            anchorX: anchor.map { Float($0.x) } ?? -1,
            anchorY: anchor.map { Float($0.y) } ?? -1,
            in: container
        )
    }
}
