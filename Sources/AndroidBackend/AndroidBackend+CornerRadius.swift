@_spi(Backends) import SwiftCrossUI
import AndroidGraphics
import AndroidKit
import SwiftJava

/// `.cornerRadius()` on Android: a `SwiftViewGroup` that clips its own drawing and its children's
/// to a rounded rectangle. It was `CornerRadiusContainer.kt` (based on
/// https://stackoverflow.com/a/55457959/6253337) until 2026-12-17; the steps are the same, moved
/// into Swift: the path is rebuilt when the size or the radius changes, and both `draw` and
/// `dispatchDraw` clip, because a ViewGroup with no background skips `draw` and calls
/// `dispatchDraw` directly.
///
/// Android 上的 `.cornerRadius()`:一個把自己與子 view 的繪製裁成圓角矩形的 `SwiftViewGroup`。2026-12-17 之前它是
/// `CornerRadiusContainer.kt`;步驟相同、移到 Swift:尺寸或半徑改變時重建路徑,`draw` 與 `dispatchDraw` 都裁切，因為沒有
/// 背景的 ViewGroup 會略過 `draw`、直接呼叫 `dispatchDraw`。
final class CornerRadiusHooks: SwiftViewGroupHooks {
    let hooks: SwiftHooks = [.sizeChanged, .draw, .dispatchDraw]

    private let path: AndroidGraphics.Path
    private var size: (width: Float, height: Float)?
    private var cornerRadius: Float = 0

    init(environment: JNIEnvironment? = nil) {
        path = AndroidGraphics.Path(environment: environment)
    }

    func setCornerRadius(_ newCornerRadius: Float) {
        cornerRadius = newCornerRadius
        resetPath()
    }

    func sizeChanged(_ view: SwiftViewGroup, width: Int32, height: Int32, oldWidth: Int32, oldHeight: Int32) {
        size = (Float(width), Float(height))
        resetPath()
    }

    func draw(_ view: SwiftViewGroup, canvas: AndroidGraphics.Canvas) {
        let save = canvas.save()
        _ = canvas.clipPath(path)
        view.superDraw(canvas)
        canvas.restoreToCount(save)
    }

    func dispatchDraw(_ view: SwiftViewGroup, canvas: AndroidGraphics.Canvas) {
        let save = canvas.save()
        _ = canvas.clipPath(path)
        view.superDispatchDraw(canvas)
        canvas.restoreToCount(save)
    }

    private func resetPath() {
        guard let size else { return }
        path.rewind()
        let rect = AndroidGraphics.RectF(0, 0, size.width, size.height)
        // swiftlint:disable:next force_try
        let clockwise = try! JavaClass<AndroidGraphics.Path.Direction>().CW
        path.addRoundRect(rect, cornerRadius, cornerRadius, clockwise)
        path.close()
    }
}

extension AndroidBackend: BackendFeatures.CornerRadius {
    public func createCornerRadiusContainer(wrapping child: Widget) -> Widget {
        let widget = SwiftViewGroup(
            Self.activity,
            hooks: CornerRadiusHooks(environment: Self.env),
            environment: Self.env
        )
        widget.addView(child)
        return widget
    }

    public func setCornerRadius(of widget: Widget, to radius: Int) {
        let density = AndroidBackend.density { widget.getResources().getDisplayMetrics().density }

        let scaledRadius = Float(radius) * density

        widget.as(SwiftViewGroup.self)!.hooksObject(as: CornerRadiusHooks.self)!
            .setCornerRadius(scaledRadius)
    }
}
