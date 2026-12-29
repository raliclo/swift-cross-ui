/// A background that blurs what is drawn behind it and lays a translucent fill over the
/// blur, as SwiftUI's `Material`.
///
/// Use one as a background, `.background(.regularMaterial, in: Capsule())`, or to
/// fill a shape, `Circle().fill(.thinMaterial)`. From ``ultraThin`` to ``ultraThick`` less and
/// less of the backdrop comes through; ``bar`` is the material of a toolbar.
///
/// "Behind" is what the same window has drawn before the view. It is sampled live: when the
/// backdrop changes, so does the material.
///
/// This is not a ``ShapeStyle``. A `ShapeStyle` here resolves to paint -- a colour or a
/// gradient -- and a material has none until something is behind it, so
/// `Text("…").foregroundStyle(.regularMaterial)` does not compile rather than drawing a flat
/// colour in the name of a material.
///
/// 會模糊其後方內容、並在模糊之上覆蓋一層半透明填色的背景，即 SwiftUI 的 `Material`。可當成背景
/// (`.background(.regularMaterial, in:)`)或用來填滿形狀(`Circle().fill(.thinMaterial)`)。由 ``ultraThin`` 到
/// ``ultraThick``,透出的背景越來越少;``bar`` 是工具列的材質。「後方」指同一視窗中在該 view 之前畫好的內容，而且是即時取樣：
/// 背景改變時材質也跟著改變。
///
/// 它不是 ``ShapeStyle``:此處的 `ShapeStyle` 會解析為顏料(顏色或漸層),而材質在後方有東西之前沒有顏料，因此
/// `Text("…").foregroundStyle(.regularMaterial)` 無法編譯，而不是以材質之名畫出一個平面色。
public struct Material: Hashable, Sendable {
    /// The six materials, thinnest first, then the bar. / 六種材質，由薄到厚，最後是 bar。
    public enum Kind: Hashable, Sendable, CaseIterable {
        case ultraThin, thin, regular, thick, ultraThick, bar
    }

    public let kind: Kind

    /// Mostly translucent. / 大部分透光。
    public static let ultraThin = Material(kind: .ultraThin)
    /// More translucent than opaque. / 透光多於不透明。
    public static let thin = Material(kind: .thin)
    /// Somewhat translucent. / 有些透光。
    public static let regular = Material(kind: .regular)
    /// More opaque than translucent. / 不透明多於透光。
    public static let thick = Material(kind: .thick)
    /// Mostly opaque. / 大部分不透明。
    public static let ultraThick = Material(kind: .ultraThick)
    /// The material of system toolbars. / 系統工具列的材質。
    public static let bar = Material(kind: .bar)

    /// SwiftUI's names for the same five as a style, `.background(.regularMaterial)`.
    /// 同樣五種材質在 SwiftUI 中作為樣式的名稱。
    public static var ultraThinMaterial: Material { .ultraThin }
    public static var thinMaterial: Material { .thin }
    public static var regularMaterial: Material { .regular }
    public static var thickMaterial: Material { .thick }
    public static var ultraThickMaterial: Material { .ultraThick }
}
