@_spi(Backends) import SwiftCrossUI
import AndroidKit
import AndroidGraphics

// swiftlint:disable force_try
extension AndroidBackend: BackendFeatures.Gradients {
    public func createLinearGradientWidget() -> Widget {
        SwiftView(Self.activity, hooks: GradientHooks(environment: Self.env), environment: Self.env)
            .as(AndroidKit.View.self)!
    }

    public func updateLinearGradientWidget(
        _ widget: Widget,
        gradient: SwiftCrossUI.LinearGradient,
        withSize size: SIMD2<Int>,
        in environment: EnvironmentValues
    ) {
        let tileClass = try! JavaClass<AndroidGraphics.Shader.TileMode>()

        let stops = gradient.gradient.stops.map { Float($0.location) }
        let colors = gradient.gradient.stops.map { stop in
            stop.color.resolve(in: environment).asColorInt()
        }

        let density = Float(environment.windowScaleFactor)

        let width = Float(size.x)
        let height = Float(size.y)
        let pxWidth = width * density
        let pxHeight = height * density

        let gradient = AndroidGraphics.LinearGradient(
            Float(gradient.startPoint.x) * pxWidth,
            Float(gradient.startPoint.y) * pxHeight,
            Float(gradient.endPoint.x) * pxWidth,
            Float(gradient.endPoint.y) * pxHeight,
            colors,
            stops,
            tileClass.CLAMP,
            environment: Self.env
        )

        setGradientShader(
            of: widget,
            shader: gradient,
            width: pxWidth,
            height: pxHeight
        )
    }

    public func createRadialGradientWidget() -> Widget {
        SwiftView(Self.activity, hooks: GradientHooks(environment: Self.env), environment: Self.env)
            .as(AndroidKit.View.self)!
    }

    public func updateRadialGradientWidget(
        _ widget: Widget,
        gradient: SwiftCrossUI.RadialGradient,
        withSize size: SIMD2<Int>,
        in environment: EnvironmentValues
    ) {
        let tileClass = try! JavaClass<AndroidGraphics.Shader.TileMode>()

        // adjustedStops, as UIKitBackend: the stops placed between the start and
        // end radius (or angle), reversed when the end is the smaller. The raw
        // stops ignored both, so P27's rings and reversed sweep drew as plain
        // radial and full-circle gradients (2026-10-10).
        // adjustedStops,與 UIKitBackend 相同：色標放在起始與結束半徑(或角度)之間，結束較小時反轉。原始色標兩者都忽略，
        // 所以 P27 的圓環與反向掃描畫成了普通的放射漸層與整圈漸層(2026-10-10)。
        let stops = gradient.adjustedStops.map { Float($0.location) }
        let colors = gradient.adjustedStops.map { stop in
            stop.color.resolve(in: environment).asColorInt()
        }

        let density = Float(environment.windowScaleFactor)

        let width = Float(size.x)
        let height = Float(size.y)
        let pxWidth = width * density
        let pxHeight = height * density

        let centerX = Float(gradient.center.x) * pxWidth
        let centerY = Float(gradient.center.y) * pxHeight

        let gradient = AndroidGraphics.RadialGradient(
            centerX,
            centerY,
            Float(max(gradient.endRadius, gradient.startRadius, 1)) * density,
            colors,
            stops,
            tileClass.CLAMP,
            environment: Self.env
        )

        setGradientShader(
            of: widget,
            shader: gradient,
            width: pxWidth,
            height: pxHeight
        )
    }

    public func createAngularGradientWidget() -> Widget {
        SwiftView(Self.activity, hooks: GradientHooks(environment: Self.env), environment: Self.env)
            .as(AndroidKit.View.self)!
    }

    public func updateAngularGradientWidget(
        _ widget: Widget,
        gradient: SwiftCrossUI.AngularGradient,
        withSize size: SIMD2<Int>,
        in environment: EnvironmentValues
    ) {
        let tileClass = try! JavaClass<AndroidGraphics.Shader.TileMode>()

        let stops = gradient.adjustedStops.map { Float($0.location) }
        let colors = gradient.adjustedStops.map { stop in
            stop.color.resolve(in: environment).asColorInt()
        }

        let density = Float(environment.windowScaleFactor)

        let width = Float(size.x)
        let height = Float(size.y)
        let pxWidth = width * density
        let pxHeight = height * density

        let centerX = Float(gradient.center.x) * pxWidth
        let centerY = Float(gradient.center.y) * pxHeight

        let startAngleDegrees = Float(gradient.startAngle.degrees)

        let gradient = AndroidGraphics.SweepGradient(
            centerX,
            centerY,
            colors,
            stops,
            environment: Self.env
        )

        let scaleX: Float = 1.0
        let scaleY = Float(size.y) / Float(size.x)

        let gradientWidget = setGradientShader(
            of: widget,
            shader: gradient,
            width: pxWidth,
            height: pxHeight
        )

        gradientWidget.setMatrix(
            centerX: centerX,
            centerY: centerY,
            rotationAngle: startAngleDegrees,
            scaleX: scaleX,
            scaleY: scaleY
        )
    }

    /// Gives a gradient view (a `SwiftView` with `GradientHooks`) its shader and the rectangle it
    /// fills, in pixels, and redraws it. Until 2026-12-17 this was `GradientWidget.kt`'s `set`.
    /// 把 shader 與它填滿的矩形(像素)交給漸層 view(帶 `GradientHooks` 的 `SwiftView`)並重畫。2026-12-17 之前這是
    /// `GradientWidget.kt` 的 `set`。
    @discardableResult
    private func setGradientShader(
        of widget: Widget,
        shader: AndroidGraphics.Shader,
        width: Float,
        height: Float
    ) -> GradientHooks {
        let view = widget.as(SwiftView.self)!
        let hooks = view.hooksObject(as: GradientHooks.self)!
        hooks.set(shader: shader, width: width, height: height, view: view)
        return hooks
    }
}
// swiftlint:enable force_try
