import Foundation

/// A text size the user, or ``View/dynamicTypeSize(_:)``, asks for. SwiftUI's `DynamicTypeSize`.
///
/// ``large`` is the default: at it every text style has the size it was designed at.
///
/// Text styles follow the user on every platform. On macOS that takes `UISupportsDynamicType` set to `true` in the app's
/// Info.plist, or a size the user gave the app in System Settings, since most Mac windows are not made for larger text.
///
/// 使用者或 ``View/dynamicTypeSize(_:)`` 所要求的文字大小，即 SwiftUI 的 `DynamicTypeSize`。``large`` 為預設值：此時每個文字樣式都是原本設計的大小。
/// 文字樣式在每個平台都跟隨使用者。在 macOS 上則需要 app 的 Info.plist 中 `UISupportsDynamicType` 為 `true`,或使用者在「系統設定」中為該 app 指定了大小，因為多數 Mac 視窗並未為大字設計。
public enum DynamicTypeSize: Int, Hashable, Comparable, CaseIterable, Sendable {
    case xSmall
    case small
    case medium
    /// The default. / 預設值。
    case large
    case xLarge
    case xxLarge
    case xxxLarge
    case accessibility1
    case accessibility2
    case accessibility3
    case accessibility4
    case accessibility5

    /// Whether this is one of the larger sizes offered for accessibility. / 是否為無障礙用的較大尺寸。
    public var isAccessibilitySize: Bool {
        self >= .accessibility1
    }

    public static func < (a: DynamicTypeSize, b: DynamicTypeSize) -> Bool {
        a.rawValue < b.rawValue
    }
}

extension DynamicTypeSize {
    /// Point size and leading of each text style at each size, in the order of the cases: "iOS, iPadOS Dynamic Type
    /// sizes" and "larger accessibility type sizes" of Apple's Human Interface Guidelines, read 2026-12-29. P160
    /// compares the sizes with `UIFont.preferredFont(forTextStyle:compatibleWith:)` on the simulator.
    /// 各文字樣式在各尺寸(依 case 順序)的點數與行高，取自 Apple Human Interface Guidelines 的兩張表，於 2026-12-29 讀取。P160 在模擬器上與 `UIFont.preferredFont` 比對點數。
    static let appleTable: [Font.TextStyle: [(points: Double, leading: Double)]] = [
        .largeTitle: [
            (31, 38), (32, 39), (33, 40), (34, 41), (36, 43), (38, 46), (40, 48),
            (44, 52), (48, 57), (52, 61), (56, 66), (60, 70),
        ],
        .title: [
            (25, 31), (26, 32), (27, 33), (28, 34), (30, 37), (32, 39), (34, 41),
            (38, 46), (43, 51), (48, 57), (53, 62), (58, 68),
        ],
        .title2: [
            (19, 24), (20, 25), (21, 26), (22, 28), (24, 30), (26, 32), (28, 34),
            (34, 41), (39, 47), (44, 52), (50, 59), (56, 66),
        ],
        .title3: [
            (17, 22), (18, 23), (19, 24), (20, 25), (22, 28), (24, 30), (26, 32),
            (31, 38), (37, 44), (43, 51), (49, 58), (55, 65),
        ],
        .headline: [
            (14, 19), (15, 20), (16, 21), (17, 22), (19, 24), (21, 26), (23, 29),
            (28, 34), (33, 40), (40, 48), (47, 56), (53, 62),
        ],
        .body: [
            (14, 19), (15, 20), (16, 21), (17, 22), (19, 24), (21, 26), (23, 29),
            (28, 34), (33, 40), (40, 48), (47, 56), (53, 62),
        ],
        .callout: [
            (13, 18), (14, 19), (15, 20), (16, 21), (18, 23), (20, 25), (22, 28),
            (26, 32), (32, 39), (38, 46), (44, 52), (51, 60),
        ],
        .subheadline: [
            (12, 16), (13, 18), (14, 19), (15, 20), (17, 22), (19, 24), (21, 28),
            (25, 31), (30, 37), (36, 43), (42, 50), (49, 58),
        ],
        .footnote: [
            (12, 16), (12, 16), (12, 16), (13, 18), (15, 20), (17, 22), (19, 24),
            (23, 29), (27, 33), (33, 40), (38, 46), (44, 52),
        ],
        .caption: [
            (11, 13), (11, 13), (11, 13), (12, 16), (14, 19), (16, 21), (18, 23),
            (22, 28), (26, 32), (32, 39), (37, 44), (43, 51),
        ],
        .caption2: [
            (11, 13), (11, 13), (11, 13), (11, 13), (13, 18), (15, 20), (17, 22),
            (20, 25), (24, 30), (29, 35), (34, 41), (40, 48),
        ],
    ]

    /// How much larger `style` is at this size than at ``large``. / `style` 在此尺寸比在 ``large`` 時大多少。
    func scale(of style: Font.TextStyle) -> (points: Double, leading: Double) {
        guard self != .large, let sizes = Self.appleTable[style] else { return (1, 1) }
        let (size, base) = (sizes[rawValue], sizes[Self.large.rawValue])
        return (size.points / base.points, size.leading / base.leading)
    }

    /// Where `UIFontMetrics` does not go by the leading in Apple's table: measured on iOS 27.1 (P160, 2026-12-29), as a
    /// leading over that of ``large``. / `UIFontMetrics` 不依照 Apple 表格行高之處：在 iOS 27.1 上量得(P160,2026-12-29),以行高除以 ``large`` 的行高表示。
    func uiFontMetricsScale(of style: Font.TextStyle) -> Double? {
        switch (style, self) {
            case (.title, .xLarge): 36.0 / 34
            case (.title, .xxLarge): 38.0 / 34
            case (.title, .accessibility4): 61.0 / 34
            case (.headline, .accessibility4): 51.0 / 22
            case (.subheadline, .xxxLarge): 26.0 / 20
            case (.subheadline, .accessibility2): 36.0 / 20
            case (.caption, .accessibility1): 27.0 / 16
            case (.caption2, .accessibility2): 29.0 / 13
            default: nil
        }
    }

    /// The size whose body text is nearest to `scale` times the default. / 內文最接近預設值 `scale` 倍的尺寸。
    init(nearestToBodyScale scale: Double) {
        self = .large
        guard scale > 0, scale.isFinite else { return }
        func distance(_ size: DynamicTypeSize) -> Double {
            let candidate = size.scale(of: .body).points
            return max(candidate / scale, scale / candidate)
        }
        for size in Self.allCases where distance(size) < distance(self) {
            self = size
        }
    }
}

/// The user's text size as a backend read it, or the one a view was given.
///
/// iOS and macOS name one of ``DynamicTypeSize``'s steps. Android, Windows and GNOME have a factor, which can lie
/// between two steps; the text then has exactly the size the platform gives its own, and ``dynamicTypeSize`` is the
/// nearest step.
///
/// backend 讀到的使用者文字大小，或某個 view 被指定的大小。iOS 與 macOS 給的是 ``DynamicTypeSize`` 的其中一級;Android、Windows 與 GNOME 給的是倍率，可能落在兩級之間：
/// 此時文字大小與平台自己的文字完全相同，``dynamicTypeSize`` 則是最接近的一級。
public struct TextSizeSetting: Hashable, Sendable {
    /// The nearest step. / 最接近的一級。
    public let dynamicTypeSize: DynamicTypeSize
    /// The platform's own scale of each style; `nil` to go by the step. / 平台對各樣式的倍率；`nil` 表示依級數。
    private let scales: [Font.TextStyle: Double]?

    /// The setting nobody has changed. / 沒有人改過的設定。
    public static let standard = TextSizeSetting(.large)

    public init(_ dynamicTypeSize: DynamicTypeSize) {
        self.dynamicTypeSize = dynamicTypeSize
        scales = nil
    }

    /// A platform's own scaling: `scaledSize` returns the point size it gives text of the size it is passed.
    /// 平台自己的縮放:`scaledSize` 回傳平台給予該點數文字的實際點數。
    public init(for deviceClass: DeviceClass, scaledSize: (Double) -> Double) {
        var scales: [Font.TextStyle: Double] = [:]
        for style in Font.TextStyle.allCases {
            let size = style.resolve(for: deviceClass).pointSize
            let scale = scaledSize(size) / size
            // A rounding error is not a setting. / 捨入誤差不是設定。
            scales[style] = scale.isFinite && scale > 0 && abs(scale - 1) > 0.001 ? scale : 1
        }
        if scales.values.allSatisfy({ $0 == 1 }) {
            self = .standard
        } else {
            self.scales = scales
            dynamicTypeSize = DynamicTypeSize(nearestToBodyScale: scales[.body] ?? 1)
        }
    }

    /// WinUI's own scaling, for a text scale factor of 1 to 2.25: `TextFormatting::GetScaledFontSize` in
    /// microsoft-ui-xaml, which enlarges small text more than large.
    /// WinUI 自己的縮放，文字倍率為 1 到 2.25:取自 microsoft-ui-xaml 的 `TextFormatting::GetScaledFontSize`,小字放大得比大字多。
    @_spi(Backends) public static func windows(factor: Double) -> TextSizeSetting {
        TextSizeSetting(for: .desktop) { size in
            size + max(18 - exp(1) * log(size), 0) * (factor - 1)
        }
    }

    /// How much larger `style` is than at the default. / `style` 比預設值大多少。
    public func scale(of style: Font.TextStyle) -> Double {
        scales?[style] ?? (scales == nil ? dynamicTypeSize.scale(of: style).points : 1)
    }

    /// How much larger a ``ScaledMetric`` relative to `style` is than at the default. At a step it is the leading's
    /// growth and not the points', as UIKit's `UIFontMetrics` has it (P160 compares all of them on iOS).
    /// 以 `style` 為準的 ``ScaledMetric`` 比預設值大多少。依級數時取行高而非點數的增幅，與 UIKit 的 `UIFontMetrics` 相同(P160 在 iOS 上逐一比對)。
    public func metricScale(of style: Font.TextStyle) -> Double {
        guard scales == nil else { return scale(of: style) }
        return dynamicTypeSize.uiFontMetricsScale(of: style) ?? dynamicTypeSize.scale(of: style).leading
    }

    /// `resolved` at this text size. / 此文字大小下的 `resolved`。
    func applied(to resolved: Font.TextStyle.Resolved, of style: Font.TextStyle) -> Font.TextStyle.Resolved {
        guard self != .standard else { return resolved }
        let scale = scale(of: style)
        let leading = scales == nil ? dynamicTypeSize.scale(of: style).leading : scale
        var resolved = resolved
        // Apple's sizes are whole points; dividing first would leave 27.999999999999996. / Apple 的尺寸是整數點；先除再乘會留下 27.999999999999996。
        resolved.pointSize = Self.withoutNoise(resolved.pointSize * scale)
        resolved.lineHeight = Self.withoutNoise(resolved.lineHeight * leading).rounded(.up)
        return resolved
    }

    private static func withoutNoise(_ value: Double) -> Double {
        (value * 1024).rounded() / 1024
    }
}
