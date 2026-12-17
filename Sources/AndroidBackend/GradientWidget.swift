import AndroidGraphics
import AndroidKit
import SwiftJava

/// A rectangle filled with a gradient shader: `LinearGradient`, `RadialGradient` and
/// `AngularGradient` as views on Android.
///
/// It was `GradientWidget.kt` until 2026-12-17; it is now a `SwiftView` driven by this object,
/// drawing the same rectangle path with the same anti-aliased fill paint. The path is rebuilt in
/// `set`, not per draw, so a draw is the upcall and one `drawPath`.
///
/// 以漸層 shader 填滿的矩形：Android 上作為 view 的 `LinearGradient`、`RadialGradient` 與 `AngularGradient`。
/// 2026-12-17 之前它是 `GradientWidget.kt`;現在是由這個物件驅動的 `SwiftView`,以同樣的反鋸齒填色 paint 畫同樣的矩形路徑。
/// 路徑在 `set` 中重建、不在每次繪製時重建，所以一次繪製是一次上呼叫加一次 `drawPath`。
final class GradientHooks: SwiftViewHooks {
    let hooks: SwiftHooks = [.onDraw]

    private let path: AndroidGraphics.Path
    private let fillPaint: AndroidGraphics.Paint
    private var shader: AndroidGraphics.Shader?
    private var matrix: AndroidGraphics.Matrix?

    init(environment: JNIEnvironment? = nil) {
        path = AndroidGraphics.Path(environment: environment)
        fillPaint = AndroidGraphics.Paint(environment: environment)
        // swiftlint:disable:next force_try
        fillPaint.setStyle(try! JavaClass<AndroidGraphics.Paint.Style>(environment: environment).FILL)
        fillPaint.setAntiAlias(true)
    }

    /// The shader and the rectangle it fills, in pixels. A new shader redraws the view, whether or
    /// not its size changed: a tweened gradient keeps its size, and AppKit's gradient view, which
    /// redrew only on a size change, stayed drawn as before (P109).
    /// shader 與它填滿的矩形(像素)。新的 shader 會重畫 view,不論尺寸是否改變：補間中的漸層尺寸不變，而只在尺寸改變時
    /// 重畫的 AppKit 漸層 view 曾維持舊的畫面(P109)。
    func set(shader: AndroidGraphics.Shader, width: Float, height: Float, view: SwiftView) {
        self.shader = shader
        _ = fillPaint.setShader(shader)
        path.rewind()
        // swiftlint:disable:next force_try
        path.addRect(0, 0, width, height, try! JavaClass<AndroidGraphics.Path.Direction>().CW)
        view.invalidate()
    }

    /// A rotation and scale about (centerX, centerY) on the current shader; call after `set`.
    /// 對目前的 shader 套上以 (centerX, centerY) 為中心的旋轉與縮放；在 `set` 之後呼叫。
    func setMatrix(centerX: Float, centerY: Float, rotationAngle: Float, scaleX: Float, scaleY: Float) {
        let localMatrix = matrix ?? AndroidGraphics.Matrix()
        matrix = localMatrix
        localMatrix.reset()
        _ = localMatrix.postRotate(rotationAngle, centerX, centerY)
        _ = localMatrix.postScale(scaleX, scaleY, centerX, centerY)
        shader?.setLocalMatrix(localMatrix)
    }

    func onDraw(_ view: SwiftView, canvas: AndroidGraphics.Canvas) {
        canvas.drawPath(path, fillPaint)
    }
}
