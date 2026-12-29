/// A material or a glass with its colours resolved: what a backend is asked to draw behind a
/// view. See ``BackendFeatures/BackdropEffects``.
///
/// 顏色已解析的材質或玻璃，即要求 backend 畫在某個 view 後方的內容。見 ``BackendFeatures/BackdropEffects``。
///
public struct BackdropEffect: Equatable, Sendable {
    public enum Style: Equatable, Sendable {
        /// Nothing is drawn. / 什麼都不畫。
        case identity
        case material(Material.Kind)
        case regularGlass
        case clearGlass
    }

    public var style: Style
    public var tint: Color.Resolved?
    /// Glass that answers a press. / 會對按壓做出反應的玻璃。
    public var isInteractive = false
    /// A press the core already knows about: a glass button's.
    /// 核心已經知道的按壓：玻璃按鈕的。
    public var isPressed = false
    public var isDark = false

    public init(style: Style, tint: Color.Resolved? = nil, isDark: Bool = false) {
        self.style = style
        self.tint = tint
        self.isDark = isDark
    }

    @MainActor
    init(_ glass: Glass, in environment: EnvironmentValues) {
        switch glass.variant {
            case .regular: style = .regularGlass
            case .clear: style = .clearGlass
            case .identity: style = .identity
        }
        tint = glass.tintColor?.resolve(in: environment)
        isInteractive = glass.isInteractive
        isPressed = glass.isPressed
        isDark = environment.colorScheme == .dark
    }

    public var isGlass: Bool { style == .regularGlass || style == .clearGlass }

    /// How a backend whose platform has no such material draws one: the backdrop blurred, its
    /// saturation raised, a fill over it, and for glass a bright line inside the edge. One
    /// recipe for GTK, WinUI and Android, so they agree; the Apple backends use the system's.
    ///
    /// 平台沒有這種材質的 backend 如何畫出它：把背景模糊、提高飽和度、覆蓋一層填色，玻璃再沿邊緣內側加一道亮線。GTK、WinUI 與
    /// Android 共用同一份配方，因此彼此一致;Apple 的 backend 使用系統自己的。
    public struct Drawing: Equatable, Sendable {
        /// The Gaussian's standard deviation, in points. / 高斯模糊的標準差，單位為點。
        public var blurRadius: Double
        public var saturation: Double
        public var fill: Color.Resolved
        /// The line inside the edge; opacity 0 for none. / 邊緣內側的線;opacity 為 0 表示沒有。
        public var edge: Color.Resolved
    }

    /// nil for ``Style/identity``. `isPressed` is the backend's own press or the core's.
    /// ``Style/identity`` 時為 nil。`isPressed` 是 backend 自己看到的或核心已知的按壓。
    public func drawing(isPressed backendPress: Bool = false) -> Drawing? {
        let blurRadius: Double
        let saturation: Double
        var opacity: Float
        switch style {
            case .identity:
                return nil
            case .material(let kind):
                blurRadius = 20
                saturation = 1.8
                opacity =
                    switch kind {
                        case .ultraThin: 0.35
                        case .thin: 0.5
                        case .regular: 0.65
                        case .thick: 0.78
                        case .ultraThick: 0.88
                        case .bar: 0.72
                    }
            case .regularGlass:
                blurRadius = 12
                saturation = 1.6
                opacity = 0.35
            case .clearGlass:
                blurRadius = 5
                saturation = 1.3
                opacity = 0.08
        }
        if isPressed || backendPress {
            opacity = min(opacity + 0.25, 1)
        }
        let grey: Float = isDark ? (isPressed || backendPress ? 0.35 : 0.12) : 0.98
        var fill = Color.Resolved(red: grey, green: grey, blue: grey, opacity: opacity)
        if let tint {
            // The tint over the fill, both over the blur, as one colour.
            // 染色疊在填色上，兩者再疊在模糊上，合成為一個顏色。
            let over = tint.opacity * 0.6
            let alpha = over + fill.opacity * (1 - over)
            func mix(_ top: Float, _ bottom: Float) -> Float {
                alpha > 0 ? (top * over + bottom * fill.opacity * (1 - over)) / alpha : 0
            }
            fill = Color.Resolved(
                red: mix(tint.red, fill.red),
                green: mix(tint.green, fill.green),
                blue: mix(tint.blue, fill.blue),
                opacity: alpha
            )
        }
        return Drawing(
            blurRadius: blurRadius,
            saturation: saturation,
            fill: fill,
            edge: Color.Resolved(
                red: 1, green: 1, blue: 1, opacity: isGlass ? (isDark ? 0.3 : 0.6) : 0
            )
        )
    }
}

/// The outline a backdrop effect fills, in the widget's own coordinates.
/// 背景效果所填滿的外形，座標為該 widget 自身的座標。
///
public struct BackdropShape: Equatable, Sendable {
    public var size: ViewSize
    public var path: Path
    /// The radius of all four corners where the shape is a rectangle with round corners -- a
    /// rectangle, a capsule and a circle included -- and nil for any other path. The platforms'
    /// own glass takes a corner radius, not a path.
    /// 形狀是四角同半徑的矩形(包含矩形、膠囊與圓)時的圓角半徑；其他路徑為 nil。平台自己的玻璃接受的是圓角半徑，而不是路徑。
    public var cornerRadius: Double?

    public init(size: ViewSize, path: Path, cornerRadius: Double?) {
        self.size = size
        self.path = path
        self.cornerRadius = cornerRadius
    }

    @MainActor
    init(_ shape: some Shape, size: ViewSize) {
        let half = min(size.width, size.height) / 2
        let radius: Double?
        switch shape {
            case let rounded as RoundedRectangle: radius = min(rounded.cornerRadius, half)
            case is Capsule, is DefaultGlassEffectShape: radius = half
            case is Rectangle: radius = 0
            case is Circle where abs(size.width - size.height) < 0.5: radius = half
            default: radius = nil
        }
        self.init(
            size: size,
            path: shape.path(in: Path.Rect(x: 0, y: 0, width: size.width, height: size.height)),
            cornerRadius: radius
        )
    }

    public static func == (lhs: BackdropShape, rhs: BackdropShape) -> Bool {
        lhs.size == rhs.size && lhs.cornerRadius == rhs.cornerRadius
            && lhs.path.actions == rhs.path.actions && lhs.path.fillRule == rhs.path.fillRule
    }
}
