import AndroidKit
@_spi(Backends) import SwiftCrossUI

// implements BackendFeatures.ScrollContainers
extension AndroidBackend {
    public var scrollBarWidth: Int { 0 }

    public func createScrollContainer(for child: Widget) -> Widget {
        ScrollHooks.makeContainer(Self.activity, child: child, environment: Self.env)
    }

    public func updateScrollContainer(
        _ scrollView: Widget,
        environment: EnvironmentValues,
        bounceHorizontally _: Bool,
        bounceVertically _: Bool,
        hasHorizontalScrollBar: Bool,
        hasVerticalScrollBar: Bool
    ) {
        let container = scrollView.as(SwiftViewGroup.self)!
        container.hooksObject(as: ScrollHooks.self)!.updateScroll(
            vertical: hasVerticalScrollBar,
            horizontal: hasHorizontalScrollBar,
            in: container
        )
    }
}
