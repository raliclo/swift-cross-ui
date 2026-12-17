import AndroidKit
@_spi(Backends) import SwiftCrossUI
import SwiftJava

/// Scroll offsets from this backend's own scroll container (`ScrollHooks`),
/// whose inner ScrollView and HorizontalScrollView call a listener from
/// `onScrollChanged` -- a drag, a fling and `scrollTo` alike. The offsets are
/// pixels there and points here, divided by the display density as
/// `originInWindow` divides.
///
/// 從本 backend 自有的捲動容器(`ScrollHooks`)取得捲動位移：其內部的 ScrollView 與 HorizontalScrollView 在
/// `onScrollChanged` 中呼叫一個 listener——拖曳、甩動與 `scrollTo` 皆然。位移在那裡是像素、在這裡是點，
/// 與 `originInWindow` 一樣除以螢幕密度。
extension AndroidBackend: BackendFeatures.ScrollOffsetReporting {
    public func contentOffset(ofScrollContainer scrollView: Widget) -> SIMD2<Double> {
        guard let container = scrollView.as(SwiftViewGroup.self),
            let hooks = container.hooksObject(as: ScrollHooks.self)
        else { return .zero }
        let density = Double(AndroidBackend.density { container.getResources().getDisplayMetrics().density })
        guard density > 0 else { return .zero }
        let offset = hooks.contentOffset(in: container)
        return SIMD2(
            Double(offset.x) / density,
            Double(offset.y) / density
        )
    }

    public func setContentOffsetHandler(
        ofScrollContainer scrollView: Widget,
        to handler: (@MainActor (SIMD2<Double>) -> Void)?
    ) {
        guard let container = scrollView.as(SwiftViewGroup.self),
            let hooks = container.hooksObject(as: ScrollHooks.self)
        else { return }
        guard let handler else {
            hooks.setScrollAction(nil, view: container)
            return
        }
        // The widget, not `container`: the widget is the reference the view
        // graph already keeps across updates, and `as` makes a fresh wrapper.
        // 捕捉 widget 而非 `container`:widget 是 view graph 本來就跨更新保留的參照,`as` 會產生新的包裝。
        hooks.setScrollAction(
            { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    handler(self.contentOffset(ofScrollContainer: scrollView))
                }
            },
            view: container
        )
    }
}
