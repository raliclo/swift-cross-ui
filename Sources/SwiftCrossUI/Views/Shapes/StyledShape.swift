/// A shape that has style information attached to it, including color and
/// stroke style.
public protocol StyledShape: Shape {
    /// The shape's stroke color.
    var strokeColor: Color? { get }
    /// The shape's fill color.
    var fillColor: Color? { get }
    /// The shape's stroke style.
    var strokeStyle: StrokeStyle? { get }
    /// A fill that is not a flat colour, if one was given.
    ///
    /// Defaulted to `nil` so that adding it did not have to touch every
    /// conformer. When it is set it wins over ``fillColor``, which stays for
    /// the flat case and for backends that cannot paint this.
    /// 若曾指定非平面色的填充，即為此值。
    /// 預設為 `nil`，使得新增它不必更動每一個 conformer。有值時它優先於 ``fillColor``——後者
    /// 保留給平面色的情況，以及無法繪製此填充的 backend 使用。
    var fillStyleOverride: ResolvedFillStyle? { get }
    /// A stroke that is not a flat colour, if one was given.
    /// 若曾指定非平面色的描邊，即為此值。
    var strokeStyleOverride: ResolvedFillStyle? { get }
    /// An unresolved ``ShapeStyle``, if one was given.
    ///
    /// Unresolved, because `fill(_:)` has no environment -- resolution needs
    /// one, and the only place that has it is `commit`. Storing the resolved
    /// value here instead would mean resolving a colour before the colour
    /// scheme is known.
    /// 未解析的 ``ShapeStyle``（若曾指定）。
    ///
    /// 之所以未解析，是因為 `fill(_:)` 拿不到 environment——解析需要它，而唯一持有它的地方是
    /// `commit`。若改為在此存放已解析的值，等於在配色方案已知之前就把顏色定死。
    var fillShapeStyle: (any ShapeStyle)? { get }
    var strokeShapeStyle: (any ShapeStyle)? { get }
}

extension StyledShape {
    public var fillStyleOverride: ResolvedFillStyle? { nil }
    public var strokeStyleOverride: ResolvedFillStyle? { nil }
    public var fillShapeStyle: (any ShapeStyle)? { nil }
    public var strokeShapeStyle: (any ShapeStyle)? { nil }
}

struct StyledShapeImpl<Base: Shape>: Sendable {
    var base: Base
    var strokeColor: Color?
    var fillColor: Color?
    var strokeStyle: StrokeStyle?
    var fillStyleOverride: ResolvedFillStyle?
    var strokeStyleOverride: ResolvedFillStyle?
    var fillShapeStyle: (any ShapeStyle)?
    var strokeShapeStyle: (any ShapeStyle)?

    init(
        base: Base,
        strokeColor: Color? = nil,
        fillColor: Color? = nil,
        strokeStyle: StrokeStyle? = nil,
        fillStyleOverride: ResolvedFillStyle? = nil,
        strokeStyleOverride: ResolvedFillStyle? = nil,
        fillShapeStyle: (any ShapeStyle)? = nil,
        strokeShapeStyle: (any ShapeStyle)? = nil
    ) {
        self.base = base

        if let styledBase = base as? any StyledShape {
            self.strokeColor = strokeColor ?? styledBase.strokeColor
            self.fillColor = fillColor ?? styledBase.fillColor
            self.strokeStyle = strokeStyle ?? styledBase.strokeStyle
            self.fillStyleOverride = fillStyleOverride ?? styledBase.fillStyleOverride
            self.strokeStyleOverride = strokeStyleOverride ?? styledBase.strokeStyleOverride
            self.fillShapeStyle = fillShapeStyle ?? styledBase.fillShapeStyle
            self.strokeShapeStyle = strokeShapeStyle ?? styledBase.strokeShapeStyle
        } else {
            self.strokeColor = strokeColor
            self.fillColor = fillColor
            self.strokeStyle = strokeStyle
            self.fillStyleOverride = fillStyleOverride
            self.strokeStyleOverride = strokeStyleOverride
            self.fillShapeStyle = fillShapeStyle
            self.strokeShapeStyle = strokeShapeStyle
        }
    }
}

extension StyledShapeImpl: StyledShape {
    func path(in bounds: Path.Rect) -> Path {
        return base.path(in: bounds)
    }

    func size(fitting proposal: ProposedViewSize) -> ViewSize {
        return base.size(fitting: proposal)
    }
}

extension Shape {
    public func fill(_ color: Color) -> some StyledShape {
        StyledShapeImpl(base: self, fillColor: color)
    }

    public func stroke(_ color: Color, style: StrokeStyle? = nil) -> some StyledShape {
        StyledShapeImpl(base: self, strokeColor: color, strokeStyle: style)
    }

    /// Fills the shape with a gradient, clipped to the shape.
    ///
    /// Overloads that take a `Gradient` and its geometry directly; the generic
    /// `fill(_:)` below takes any ``ShapeStyle``.
    ///
    /// The points are in the shape's own unit space, which is what distinguishes
    /// this from the gradient *views* -- those fill a rectangle they own and
    /// cannot be clipped to a circle.
    ///
    /// 以漸層填充此形狀，並裁切至形狀範圍。
    ///
    /// 直接接收 `Gradient` 與其幾何參數的多載；下方的泛型 `fill(_:)` 則接受任何 ``ShapeStyle``。
    ///
    /// 這些點位於形狀自身的單位空間中，這正是它與漸層**視圖**的區別——後者填滿的是它自己擁有
    /// 的矩形，無法被裁進一個圓形。
    public func fill(
        _ gradient: Gradient,
        from startPoint: UnitPoint = .top,
        to endPoint: UnitPoint = .bottom
    ) -> some StyledShape {
        StyledShapeImpl(
            base: self,
            fillStyleOverride: .linearGradient(
                gradient,
                startPoint: startPoint,
                endPoint: endPoint
            )
        )
    }

    public func fill(
        _ gradient: Gradient,
        center: UnitPoint,
        startRadius: Double,
        endRadius: Double
    ) -> some StyledShape {
        StyledShapeImpl(
            base: self,
            fillStyleOverride: .radialGradient(
                gradient,
                center: center,
                startRadius: startRadius,
                endRadius: endRadius
            )
        )
    }

    /// Strokes the shape with a gradient, clipped to the stroke.
    ///
    /// Clipped to the **stroke**, which is the part a backend is most likely to
    /// get wrong in a way that looks deliberate: clipping to the fill region
    /// instead gives a shape filled with a gradient where an outline was asked
    /// for. P43's fourth shape exists to catch exactly that -- a gradient ring
    /// whose middle must stay empty.
    ///
    /// 以漸層描邊此形狀，並裁切至描邊範圍。
    ///
    /// 裁切至**描邊**，而這正是 backend 最可能「錯得像是刻意為之」的地方：若改為裁切至填充區域，
    /// 得到的會是一個填滿漸層的形狀，而非所要求的輪廓。P43 的第四個形狀就是為了抓出這件事——
    /// 一個中間必須保持空白的漸層環。
    public func stroke(
        _ gradient: Gradient,
        from startPoint: UnitPoint = .top,
        to endPoint: UnitPoint = .bottom,
        style: StrokeStyle? = nil
    ) -> some StyledShape {
        StyledShapeImpl(
            base: self,
            strokeStyle: style,
            strokeStyleOverride: .linearGradient(
                gradient,
                startPoint: startPoint,
                endPoint: endPoint
            )
        )
    }
    /// Fills the shape with any ``ShapeStyle``.
    ///
    /// The generic that makes the protocol load-bearing. Without a caller, a
    /// conformance can be wrong and still compile.
    ///
    /// The concrete `fill(_ color: Color)` above stays and wins for a `Color`
    /// by overload resolution. It is not redundant: it is the flat path every
    /// existing app already takes, and putting a working path behind a new
    /// generic buys nothing.
    ///
    /// 以任意 ``ShapeStyle`` 填充此形狀。
    ///
    /// 這個泛型才讓該 protocol 真的承重。少了呼叫端，一個 conformance 就算寫錯也照樣能編譯。
    ///
    /// 上方具體的 `fill(_ color: Color)` 保留，且對 `Color` 會依多載解析勝出。它並不多餘：那是
    /// 每一支現有 app 都在走的平面色路徑，把一條可運作的路徑放到新泛型之後，毫無所得。
    public func fill<S: ShapeStyle>(_ style: S) -> some StyledShape {
        StyledShapeImpl(base: self, fillShapeStyle: style)
    }

    public func stroke<S: ShapeStyle>(
        _ style: S,
        style strokeStyle: StrokeStyle? = nil
    ) -> some StyledShape {
        StyledShapeImpl(base: self, strokeStyle: strokeStyle, strokeShapeStyle: style)
    }
}

extension StyledShape {
    @MainActor
    public func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: any ViewGraphNodeChildren,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        let size = size(fitting: proposedSize)
        return ViewLayoutResult.leafView(size: size)
    }

    @MainActor
    @CastBackend<BackendFeatures.Paths>(backendGenericName: "NewBackend")
    public func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: any ViewGraphNodeChildren,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        let bounds = Path.Rect(
            x: 0.0,
            y: 0.0,
            width: layout.size.width,
            height: layout.size.height
        )
        let path = path(in: bounds, widget: widget, environment: environment, backend: backend)

        let storage = children as! ShapeStorage
        let pointsChanged = storage.oldPath?.actions != path.actions
        storage.oldPath = path

        let backendPath = storage.backendPath as! NewBackend.Path
        backend.updatePath(
            backendPath,
            path,
            bounds: bounds,
            pointsChanged: pointsChanged,
            environment: environment
        )

        backend.setSize(of: widget, to: layout.size.vector)
        // Always the style-taking call, even for a flat colour. A backend that
        // has not opted in gets the default, which unwraps straight back to the
        // two-colour method, so the flat path is unchanged; routing flat fills
        // down a second code path would be the thing most likely to break them.
        // 一律走接收樣式的那個呼叫，即使是平面色。尚未加入的 backend 會取得預設實作，而它會直接
        // 解回兩色的方法，因此平面色路徑毫無改變；若讓平面填充改走第二條程式碼路徑，那才是最可能
        // 弄壞它們的做法。
        //
        // A fill or stroke tweens when it changes under an animation -- flat
        // colours, gradients, and one to the other (FillDrawing in
        // StyleAnimation.swift) -- redrawn on each frame with no re-layout.
        // 填色或筆畫在動畫中改變時會補間——平面色、漸層，以及兩者之間(StyleAnimation.swift 的 FillDrawing)——每一幀重畫、
        // 不重新排版。
        let transaction = EffectTransaction.current(in: environment)
        func target(_ style: (any ShapeStyle)?, _ override: ResolvedFillStyle?, _ color: Color?) -> FillDrawing {
            FillDrawing(
                style?._resolve(in: environment) ?? override ?? .color((color ?? .clear).resolve(in: environment)),
                in: environment
            )
        }
        let strokeTween = storage.stroke ?? ParameterTween<FillDrawing>()
        let fillTween = storage.fill ?? ParameterTween<FillDrawing>()
        storage.stroke = strokeTween
        storage.fill = fillTween
        let strokeShown = strokeTween.resolve(
            target(strokeShapeStyle, strokeStyleOverride, strokeColor), transaction: transaction
        )
        let fillShown = fillTween.resolve(target(fillShapeStyle, fillStyleOverride, fillColor), transaction: transaction)
        let strokeStyle = strokeStyle
        let draw = { (stroke: FillDrawing, fill: FillDrawing) in
            backend.renderPath(
                backendPath,
                container: widget,
                strokeStyle: stroke.style(in: environment),
                fillStyle: fill.style(in: environment),
                overrideStrokeStyle: strokeStyle,
                environment: environment
            )
            fill.record(environment, "fill")
            if stroke.isGradient {
                stroke.record(environment, "stroke")
            }
        }
        let redraw: () -> Void = { [weak storage] in
            guard let storage, let stroke = storage.stroke?.drawn, let fill = storage.fill?.drawn else { return }
            draw(stroke, fill)
        }
        strokeTween.onFrame = redraw
        fillTween.onFrame = redraw
        draw(strokeShown, fillShown)
        followContainer(
            in: bounds, widget: widget, storage: storage, environment: environment, backend: backend
        ) { path in
            backend.updatePath(backendPath, path, bounds: bounds, pointsChanged: true, environment: environment)
            redraw()
        }
    }
}
