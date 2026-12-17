import AndroidGraphics
import AndroidKit
import SwiftJava

/// A path, and optionally a gradient clipped to it: what a `Shape` draws on Android.
///
/// It was `PathView.kt` until 2026-12-17; it is now a `SwiftView` driven by this object, and the
/// drawing is the same: the fill paint, then the stroke paint, over one path.
///
/// The gradient is described in unit space -- 0 to 1 across the path's own bounding box -- and
/// resolved to pixels against that box, because only the built path knows it. Kotlin resolved it
/// on every draw; here it is resolved on the first draw after the path, a paint or a gradient
/// changed (`shadersStale`), since the box depends on the path alone and the path changes only in
/// `updatePath`, which `renderPath` always follows. A steady draw is the upcall and two
/// `drawPath` calls.
///
/// **Android's `RadialGradient` has no start radius**, and `radialGradient(startRadius:endRadius:)`
/// has one. That is not a reason to degrade: the shader takes explicit stop positions, so a start
/// radius is expressible by remapping them. A stop at location *t* wants to sit at radius
/// `r0 + t*(r1 - r0)`, and the shader's own parameter is a fraction of `r1`, so the position it
/// needs is `(r0 + t*(r1 - r0)) / r1`. CLAMP then paints the inner disc in the first colour, which
/// is what a start radius means.
///
/// 一條路徑，以及(可選的)一個被裁切到該路徑內的漸層:`Shape` 在 Android 上畫出的東西。2026-12-17 之前它是
/// `PathView.kt`;現在是由這個物件驅動的 `SwiftView`,畫法相同：同一條路徑，先用填色 paint、再用筆畫 paint。
///
/// 漸層以單位空間描述——橫跨路徑自身邊界框的 0 到 1——並針對該邊界框解析為像素，因為只有建好的路徑知道它。Kotlin
/// 每次繪製都解析;此處在路徑、paint 或漸層改變後的第一次繪製時解析(`shadersStale`),因為邊界框只取決於路徑，而路徑只在
/// `updatePath` 中改變，且其後一定接著 `renderPath`。穩定狀態下一次繪製是一次上呼叫加兩次 `drawPath`。
///
/// **Android 的 `RadialGradient` 沒有起始半徑**,而 `radialGradient(startRadius:endRadius:)` 有。那不構成降級的理由：該
/// shader 接受明確的 stop 位置，因此起始半徑可以用重新映射來表達。位於位置 *t* 的 stop 應落在半徑 `r0 + t*(r1 - r0)`
/// 處，而 shader 自身的參數是 `r1` 的分數，因此它需要的位置是 `(r0 + t*(r1 - r0)) / r1`。CLAMP 接著把內圈以第一個
/// 顏色填滿，那正是起始半徑的意思。
final class PathViewHooks: SwiftViewHooks {
    let hooks: SwiftHooks = [.onDraw]

    /// A gradient in the unit space of the path's bounds, with its stops.
    /// 以路徑邊界框的單位空間描述的漸層，連同其色標。
    struct GradientSpec {
        enum Kind {
            case linear
            case radial
            /// A conic gradient centred at the unit point (ax, ay). 以單位點 (ax, ay) 為中心的錐形漸層。
            case sweep
        }

        var kind: Kind
        var ax: Float = 0
        var ay: Float = 0
        var bx: Float = 0
        var by: Float = 0
        var startRadius: Float = 0
        var endRadius: Float = 0
        var startDegrees: Float = 0
        var colors: [Int32] = []
        var positions: [Float] = []
    }

    private var path: AndroidGraphics.Path?
    private var fillPaint: AndroidGraphics.Paint?
    private var strokePaint: AndroidGraphics.Paint?
    private var fillGradient: GradientSpec?
    private var strokeGradient: GradientSpec?
    private var shadersStale = true
    /// Display density, for the radial radii, which are points. 顯示密度，用於以點為單位的放射半徑。
    private let density: Float

    init(density: Float) {
        self.density = density
    }

    /// Kotlin's `set`: no invalidate, as before; the gradient setters that follow it invalidate.
    /// 即 Kotlin 的 `set`:與先前相同不觸發重畫;其後的漸層設定會觸發。
    func set(path: AndroidGraphics.Path, fillPaint: AndroidGraphics.Paint, strokePaint: AndroidGraphics.Paint) {
        self.path = path
        self.fillPaint = fillPaint
        self.strokePaint = strokePaint
        shadersStale = true
    }

    /// `nil` clears the gradient, leaving the paint's flat colour. `nil` 清除漸層，留下 paint 的平面色。
    func setGradient(_ spec: GradientSpec?, stroke: Bool, view: SwiftView) {
        if stroke {
            strokeGradient = spec
        } else {
            fillGradient = spec
        }
        shadersStale = true
        view.invalidate()
    }

    func onDraw(_ view: SwiftView, canvas: AndroidGraphics.Canvas) {
        guard let path, let fillPaint, let strokePaint else { return }
        if shadersStale {
            shadersStale = false
            rebuildShaders(path: path, fillPaint: fillPaint, strokePaint: strokePaint)
        }
        canvas.drawPath(path, fillPaint)
        canvas.drawPath(path, strokePaint)
    }

    private func rebuildShaders(
        path: AndroidGraphics.Path,
        fillPaint: AndroidGraphics.Paint,
        strokePaint: AndroidGraphics.Paint
    ) {
        let usable = { (spec: GradientSpec?) in spec.map { !$0.colors.isEmpty } ?? false }
        guard usable(fillGradient) || usable(strokeGradient) else {
            _ = fillPaint.setShader(nil)
            _ = strokePaint.setShader(nil)
            return
        }
        let bounds = AndroidGraphics.RectF()
        path.computeBounds(bounds, true)
        let box = Bounds(left: bounds.left, top: bounds.top, width: bounds.width(), height: bounds.height())
        _ = fillPaint.setShader(shader(for: fillGradient, in: box))
        _ = strokePaint.setShader(shader(for: strokeGradient, in: box))
    }

    private struct Bounds {
        var left: Float
        var top: Float
        var width: Float
        var height: Float

        func x(_ unit: Float) -> Float { left + unit * width }
        func y(_ unit: Float) -> Float { top + unit * height }
    }

    private func shader(for spec: GradientSpec?, in box: Bounds) -> AndroidGraphics.Shader? {
        guard let spec, !spec.colors.isEmpty else { return nil }
        guard box.width > 0, box.height > 0 else {
            // A zero-extent path leaves a gradient nowhere to run. The flat colour already on the
            // Paint keeps the shape visible, which is what GtkBackend does with the same case.
            // 範圍為零的路徑會讓漸層無處延展。Paint 上既有的平面色可讓形狀保持可見，GtkBackend 對同一情況也是如此。
            return nil
        }

        // Android needs at least two. One stop is a solid colour and the Paint already carries it,
        // but returning nil there would drop a legitimate single-stop gradient's colour, so it is
        // doubled instead.
        // Android 至少需要兩個。單一 stop 就是純色、Paint 本來就帶著它；但在該情況回傳 nil 會丟掉合法的單 stop 漸層的
        // 顏色，因此改為複製一份。
        let colors: [Int32] = spec.colors.count == 1 ? [spec.colors[0], spec.colors[0]] : spec.colors
        let positions: [Float] = spec.positions.count == 1 ? [0, 1] : spec.positions
        // swiftlint:disable:next force_try
        let clamp = try! JavaClass<AndroidGraphics.Shader.TileMode>().CLAMP

        switch spec.kind {
            case .sweep:
                return Self.sweepShader(
                    centerX: box.x(spec.ax),
                    centerY: box.y(spec.ay),
                    startDegrees: spec.startDegrees,
                    colors: colors,
                    positions: positions
                )
            case .linear:
                return AndroidGraphics.LinearGradient(
                    box.x(spec.ax),
                    box.y(spec.ay),
                    box.x(spec.bx),
                    box.y(spec.by),
                    colors,
                    positions,
                    clamp
                )
            case .radial:
                // The radii are points, as in SwiftUI's RadialGradient, so dp to px here and nothing
                // from the shape; same rule as GtkBackend and the Apple backends.
                // 半徑以點為單位(同 SwiftUI 的 RadialGradient),此處只做 dp 到 px 的換算，不隨形狀縮放;與 GtkBackend
                // 及兩個 Apple backend 的規則相同。
                let outer = spec.endRadius * density
                guard outer > 0 else { return nil }
                let inner = spec.startRadius * density
                let remapped: [Float] = positions.map { position in
                    min(max((inner + position * (outer - inner)) / outer, 0), 1)
                }
                return AndroidGraphics.RadialGradient(
                    box.x(spec.ax),
                    box.y(spec.ay),
                    outer,
                    colors,
                    remapped,
                    clamp
                )
        }
    }

    /// A conic gradient as SwiftUI's AngularGradient draws it: a full turn clockwise from three
    /// o'clock, rotated to start at `startDegrees`, with the stops of that turn
    /// (`ResolvedFillStyle.angularTurnStops`). SweepGradient wants positions from 0 to 1, so the
    /// first colour is put at 0 and the last at 1 when the stops do not reach them. Kotlin's
    /// `scuiSweepShader`, which FittedTextView.kt still uses.
    /// 同 SwiftUI 的 AngularGradient 的錐形漸層：自三點鐘方向順時針一整圈，旋轉到 `startDegrees` 起始，色標是那一圈的。
    /// SweepGradient 要求位置從 0 到 1,色標沒涵蓋時在 0 補第一個顏色、在 1 補最後一個顏色。即 Kotlin 的
    /// `scuiSweepShader`(FittedTextView.kt 仍在使用)。
    static func sweepShader(
        centerX: Float,
        centerY: Float,
        startDegrees: Float,
        colors: [Int32],
        positions: [Float]
    ) -> AndroidGraphics.Shader {
        var colors = colors
        var positions = positions
        if let first = positions.first, first > 0 {
            colors.insert(colors[0], at: 0)
            positions.insert(0, at: 0)
        }
        if let last = positions.last, last < 1 {
            colors.append(colors[colors.count - 1])
            positions.append(1)
        }
        let shader = AndroidGraphics.SweepGradient(centerX, centerY, colors, positions)
        let matrix = AndroidGraphics.Matrix()
        matrix.setRotate(startDegrees, centerX, centerY)
        shader.setLocalMatrix(matrix)
        return shader
    }
}
