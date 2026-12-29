/// A button on Liquid Glass, as SwiftUI's `.buttonStyle(.glass)`.
///
/// A ``ButtonStyle`` that draws the label on ``View/glassEffect(_:in:)``, so the glass is the
/// platform's own wherever the platform has one.
///
/// Liquid Glass 上的按鈕，即 SwiftUI 的 `.buttonStyle(.glass)`。它是把 label 畫在 ``View/glassEffect(_:in:)`` 上的
/// ``ButtonStyle``,因此平台有自己的玻璃時，用的就是平台的玻璃。
public struct GlassButtonStyle: ButtonStyle {
    var glass: Glass

    public nonisolated init() {
        glass = .regular
    }

    public nonisolated init(_ glass: Glass) {
        self.glass = glass
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .glassEffect(glass.interactive().pressed(configuration.isPressed))
    }
}

/// A button on tinted glass for the action that matters most, as SwiftUI's
/// `.buttonStyle(.glassProminent)`. The colour is the environment's ``View/tint(_:)``, or blue.
///
/// 染色玻璃上的按鈕，用於最重要的動作，即 SwiftUI 的 `.buttonStyle(.glassProminent)`。顏色取自環境的
/// ``View/tint(_:)``,沒有設定時為藍色。
public struct GlassProminentButtonStyle: ButtonStyle {
    public nonisolated init() {}

    public func makeBody(configuration: Configuration) -> some View {
        ProminentLabel(configuration: configuration)
    }

    struct ProminentLabel: View {
        @Environment(\.tint) var tint
        var configuration: ButtonStyleConfiguration

        var body: some View {
            configuration.label
                .foregroundColor(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .glassEffect(
                    Glass.regular.tint(tint ?? .blue).interactive().pressed(configuration.isPressed)
                )
        }
    }
}

extension ButtonStyle where Self == GlassButtonStyle {
    /// A button on Liquid Glass. / Liquid Glass 上的按鈕。
    public static var glass: GlassButtonStyle { GlassButtonStyle() }

    /// A button on the given glass. / 在指定玻璃上的按鈕。
    public static func glass(_ glass: Glass) -> GlassButtonStyle { GlassButtonStyle(glass) }
}

extension ButtonStyle where Self == GlassProminentButtonStyle {
    /// A button on tinted glass. / 染色玻璃上的按鈕。
    public static var glassProminent: GlassProminentButtonStyle { GlassProminentButtonStyle() }
}
