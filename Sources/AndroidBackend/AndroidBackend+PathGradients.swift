import AndroidKit
import SwiftJava

@_spi(Backends) import SwiftCrossUI

/// Painting a gradient into a shape on Android, rather than flattening it.
///
/// Without this overload `BackendFeatures.Paths` supplies a default that
/// flattens both styles to a single colour and warns. P43 showed what that
/// looks like: three shapes that are supposed to carry a red-to-blue ramp,
/// drawn in flat red.
///
/// **Flat to the first stop, not to a midpoint.** The default calls
/// `ResolvedFillStyle.midpoint(of:)`, which takes the stop nearest location 0.5
/// via `min(by:)`. For the ordinary two-stop gradient both stops are exactly
/// 0.5 away, `min(by:)` keeps the first, and the "midpoint" is the start
/// colour. That is worth knowing wherever the default is still in use; it is no
/// longer in use here.
///
/// 在 Android 上把漸層畫進形狀裡，而不是把它壓平。
///
/// 若沒有這個 overload，`BackendFeatures.Paths` 會提供一個預設實作：把兩種樣式都壓成單一顏色並發出
/// 警告。P43 呈現了那看起來是什麼樣子：三個本應帶有紅到藍漸變的形狀，被畫成平面的紅色。
///
/// **壓平後得到的是第一個 stop，而不是中點。** 該預設實作呼叫 `ResolvedFillStyle.midpoint(of:)`，
/// 它以 `min(by:)` 取「位置最接近 0.5」的 stop。對於常見的雙 stop 漸層，兩個 stop 距 0.5 都恰好是
/// 0.5，`min(by:)` 保留第一個，於是「中點」就是起始色。在任何仍在使用該預設實作的地方，這件事都值得
/// 知道；而此處已不再使用它。
extension AndroidBackend {
    public func renderPath(
        _ path: Path,
        container: Widget,
        strokeStyle: ResolvedFillStyle,
        fillStyle: ResolvedFillStyle,
        overrideStrokeStyle: StrokeStyle?,
        environment: EnvironmentValues
    ) {
        // The flat call first, so every Paint property is set exactly as the
        // flat style sets it. A gradient is a Shader on top of that
        // colour, and the colour is what remains if the shader cannot be built
        // -- a zero-extent path, a zero radius.
        //
        // 先呼叫平面色的版本，使每一個 Paint 屬性都與平面樣式所設定的完全相同。漸層是疊在該顏色
        // 之上的一個 Shader，而當該 shader 無法被建構時（範圍為零的路徑、半徑為零），留下的就是
        // 這個顏色。
        renderPath(
            path,
            container: container,
            strokeColor: strokeStyle.flattened(in: environment),
            fillColor: fillStyle.flattened(in: environment),
            overrideStrokeStyle: overrideStrokeStyle
        )

        let view = container.as(SwiftView.self)!
        let hooks = view.hooksObject(as: PathViewHooks.self)!
        hooks.setGradient(Self.gradientSpec(fillStyle, environment: environment), stroke: false, view: view)
        hooks.setGradient(Self.gradientSpec(strokeStyle, environment: environment), stroke: true, view: view)
    }

    /// Unit space throughout: `PathViewHooks` resolves against the path's own bounds when it
    /// draws. See PathView.swift. `nil` for a flat colour.
    ///
    /// The stops travel with the spec now that the hooks are Swift: until 2026-12-17 each stop was
    /// one JNI call to `PathView.kt` (`addGradientStop`), because that call took no arrays.
    ///
    /// 全程使用單位空間:`PathViewHooks` 繪製時針對路徑自身的邊界框解析。見 PathView.swift。平面色回傳 `nil`。
    /// hooks 改為 Swift 之後，色標隨規格一起傳遞：2026-12-17 之前每個色標都是一次對 `PathView.kt` 的 JNI 呼叫
    /// (`addGradientStop`),因為那個呼叫不收陣列。
    private static func gradientSpec(
        _ style: ResolvedFillStyle,
        environment: EnvironmentValues
    ) -> PathViewHooks.GradientSpec? {
        var spec: PathViewHooks.GradientSpec
        let stops: [SwiftCrossUI.Gradient.Stop]
        switch style {
            case .color:
                return nil

            case .linearGradient(let gradient, let start, let end):
                spec = PathViewHooks.GradientSpec(kind: .linear)
                spec.ax = Float(start.x)
                spec.ay = Float(start.y)
                spec.bx = Float(end.x)
                spec.by = Float(end.y)
                stops = gradient.stops

            case .radialGradient(let gradient, let center, let startRadius, let endRadius):
                spec = PathViewHooks.GradientSpec(kind: .radial)
                spec.ax = Float(center.x)
                spec.ay = Float(center.y)
                spec.bx = Float(center.x)
                spec.by = Float(center.y)
                spec.startRadius = Float(startRadius)
                spec.endRadius = Float(endRadius)
                stops = gradient.stops

            case .angularGradient(let gradient, let center, let startAngle, let endAngle):
                spec = PathViewHooks.GradientSpec(kind: .sweep)
                spec.ax = Float(center.x)
                spec.ay = Float(center.y)
                spec.startDegrees = Float(startAngle.degrees)
                stops = ResolvedFillStyle.angularTurnStops(gradient, startAngle: startAngle, endAngle: endAngle)
        }
        spec.colors = stops.map { $0.color.resolve(in: environment).asColorInt() }
        spec.positions = stops.map { Float($0.location) }
        return spec
    }
}
