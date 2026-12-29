import DummyBackend
import Testing

@testable @_spi(Backends) import SwiftCrossUI

/// Text styles follow the text size, `Font.system(size:)` does not, and at the default nothing moves.
/// 文字樣式跟隨文字大小，`Font.system(size:)` 不會，而在預設大小下什麼都不變。
@MainActor
struct DynamicTypeTests {
    static let deviceClasses: [DeviceClass] = [.desktop, .phone, .tablet, .tv, .watch]

    func context(_ setting: TextSizeSetting, _ deviceClass: DeviceClass) -> Font.Context {
        Font.Context(
            overlay: Font.Overlay(), deviceClass: deviceClass, textSizeSetting: setting,
            resolveTextStyle: { $0.resolve(for: deviceClass) }
        )
    }

    func environment(_ size: DynamicTypeSize) -> EnvironmentValues {
        ViewGraphHelpers.environment.with(\.dynamicTypeSize, size)
    }

    @Test("At the default size every style is what its table says, however the default was read")
    func defaultIsUnchanged() {
        for deviceClass in Self.deviceClasses {
            for setting in [
                TextSizeSetting.standard, TextSizeSetting(.large), .windows(factor: 1),
                TextSizeSetting(for: deviceClass) { $0 }, TextSizeSetting(for: deviceClass) { $0 * 1.000001 },
            ] {
                #expect(setting == .standard)
                for style in Font.TextStyle.allCases {
                    let resolved = Font.system(style).resolve(in: context(setting, deviceClass))
                    let table = style.resolve(for: deviceClass)
                    #expect(resolved.pointSize == table.pointSize)
                    #expect(resolved.lineHeight == table.lineHeight)
                    #expect(resolved.weight == table.weight)
                    #expect(setting.scale(of: style) == 1)
                }
            }
        }
        #expect(EnvironmentValues(backend: DummyBackend()).dynamicTypeSize == .large)
    }

    @Test("On a phone each style has Apple's size and leading at every step")
    func applesTable() {
        for size in DynamicTypeSize.allCases {
            for style in Font.TextStyle.allCases {
                let resolved = Font.system(style).resolve(in: context(TextSizeSetting(size), .phone))
                let expected = DynamicTypeSize.appleTable[style]![size.rawValue]
                #expect(resolved.pointSize == expected.points, "\(style) at \(size)")
                #expect(resolved.lineHeight == expected.leading, "\(style) at \(size)")
            }
        }
    }

    @Test("No style shrinks from one step to the next, on any device")
    func monotonic() {
        for deviceClass in Self.deviceClasses {
            for style in Font.TextStyle.allCases {
                let sizes = DynamicTypeSize.allCases.map {
                    Font.system(style).resolve(in: context(TextSizeSetting($0), deviceClass)).pointSize
                }
                #expect(sizes == sizes.sorted())
                #expect(sizes.first! <= style.resolve(for: deviceClass).pointSize)
                #expect(sizes.last! > style.resolve(for: deviceClass).pointSize * 1.7)
            }
        }
    }

    @Test("A font with a point size of its own stays")
    func fixedSizes() {
        for font in [Font.system(size: 17), .body.pointSize(17), .title.pointSize(17).italic()] {
            let normal = font.resolve(in: context(.standard, .phone))
            #expect(font.resolve(in: context(TextSizeSetting(.accessibility5), .phone)) == normal)
            #expect(normal.pointSize == 17)
        }
        // `scaled(by:)` scales what the style gives. / `scaled(by:)` 縮放樣式所給的大小。
        let scaled = Font.body.scaled(by: 2).resolve(in: context(TextSizeSetting(.xLarge), .phone))
        #expect(scaled.pointSize == 38)
    }

    @Test("A platform's factor is used as it is, and named by the nearest step")
    func platformFactors() {
        let gnome = TextSizeSetting(for: .desktop) { $0 * 1.25 }
        #expect(gnome.dynamicTypeSize == .xxLarge)
        #expect(Font.body.resolve(in: context(gnome, .desktop)).pointSize == 16.25)
        #expect(Font.largeTitle.resolve(in: context(gnome, .desktop)).pointSize == 32.5)
        #expect(TextSizeSetting(for: .desktop) { $0 * 1.03 }.dynamicTypeSize == .large)
        #expect(TextSizeSetting(for: .desktop) { $0 * 1.03 }.scale(of: .body) > 1.02)
        #expect(TextSizeSetting(for: .phone) { $0 * 9 }.dynamicTypeSize == .accessibility5)
        #expect(TextSizeSetting(for: .phone) { $0 * 0.5 }.dynamicTypeSize == .xSmall)

        // XAML's curve: 13 + (18 - e ln 13) * 1.25. / XAML 的曲線。
        let windows = TextSizeSetting.windows(factor: 2.25)
        #expect(abs(windows.scale(of: .body) * 13 - 26.785) < 0.01)
        #expect(windows.scale(of: .largeTitle) < windows.scale(of: .body))
    }

    @Test("dynamicTypeSize(_:) sets a size, and a range moves only what is outside it")
    func modifiers() {
        func width(_ size: DynamicTypeSize, _ view: some View) -> Double {
            let node = ViewGraphNode(
                for: view, backend: ViewGraphHelpers.backend, environment: environment(size))
            return node.computeLayout(proposedSize: .unspecified, environment: environment(size)).size.width
        }
        let text = Text("Hello, text size")
        let normal = width(.large, text)
        #expect(width(.accessibility5, text) > normal * 2)
        #expect(width(.xSmall, text) < normal)
        #expect(width(.accessibility5, text.dynamicTypeSize(.large)) == normal)
        #expect(width(.large, text.dynamicTypeSize(.accessibility5)) == width(.accessibility5, text))
        #expect(width(.accessibility5, text.dynamicTypeSize(...DynamicTypeSize.large)) == normal)
        #expect(width(.medium, text.dynamicTypeSize(...DynamicTypeSize.large)) == width(.medium, text))
        #expect(width(.xSmall, text.dynamicTypeSize(DynamicTypeSize.large...)) == normal)
        #expect(width(.accessibility5, text.dynamicTypeSize(.small ... .xLarge)) == width(.xLarge, text))
        #expect(width(.accessibility5, text.dynamicTypeSize(.small ..< .xLarge)) == normal)
        #expect(width(.accessibility5, text.font(.system(size: 13))) == width(.large, text.font(.system(size: 13))))
    }

    @Test("A platform's factor survives a range that has it, and not a size")
    func factorInRange() {
        let base = ViewGraphHelpers.environment.with(\.textSizeSetting, TextSizeSetting(for: .desktop) { $0 * 1.3 })
        #expect(base.dynamicTypeSize == .xxxLarge || base.dynamicTypeSize == .xxLarge)
        func width(_ view: some View) -> Double {
            ViewGraphNode(for: view, backend: ViewGraphHelpers.backend, environment: base)
                .computeLayout(proposedSize: .unspecified, environment: base).size.width
        }
        let text = Text("Hello, text size")
        #expect(width(text.dynamicTypeSize(...DynamicTypeSize.accessibility1)) == width(text))
        #expect(width(text.dynamicTypeSize(base.dynamicTypeSize)) != width(text))
    }

    struct Metric: View {
        @Environment(\.dynamicTypeSize) var size
        @ScaledMetric var body17 = 17.0
        @ScaledMetric(relativeTo: .largeTitle) var title34: Float = 34

        var body: some View {
            Color.clear.frame(width: body17, height: Double(title34))
            Text(size.isAccessibilitySize ? "accessibility" : "ordinary")
        }
    }

    @Test("ScaledMetric follows its text style, and a change is laid out again")
    func scaledMetric() {
        let environments = [environment(.large), environment(.accessibility5), environment(.large)]
        let node = ViewGraphNode(
            for: Metric(), backend: ViewGraphHelpers.backend, environment: environments[0])
        var sizes: [ViewSize] = []
        for environment in environments {
            sizes.append(node.computeLayout(proposedSize: .unspecified, environment: environment).size)
            _ = node.commit()
        }
        let line = { (size: DynamicTypeSize) in self.environment(size).resolvedFont.lineHeight }
        #expect(sizes[1].height - line(.accessibility5) > sizes[0].height - line(.large) + 20)
        #expect(sizes[2] == sizes[0])
    }

    @Test("A ScaledMetric grows as UIFontMetrics does: with the leading")
    func metricScale() {
        #expect(TextSizeSetting(.accessibility5).metricScale(of: .body) == 62.0 / 22)
        #expect(TextSizeSetting(.xSmall).metricScale(of: .body) == 19.0 / 22)
        #expect(TextSizeSetting(.accessibility4).metricScale(of: .headline) == 51.0 / 22)
        #expect(TextSizeSetting.standard.metricScale(of: .body) == 1)
        let windows = TextSizeSetting.windows(factor: 1.5)
        #expect(windows.metricScale(of: .body) == windows.scale(of: .body))
    }

    /// Its height is measured from the widget, so the widget needs the new font by then. / 高度是從 widget 量得的，所以那時 widget 必須已有新的字型。
    @Test("A field has its new font when it is measured, and is not updated before its first commit")
    func fieldFont() {
        func check(_ field: some View) {
            let node = ViewGraphNode(for: field, backend: ViewGraphHelpers.backend, environment: environment(.large))
            func font() -> Font.Resolved? { (node.widget as? DummyBackend.TextField)?.font }
            _ = node.computeLayout(proposedSize: .unspecified, environment: environment(.large))
            #expect(font() == nil)
            _ = node.commit()
            #expect(font() == environment(.large).resolvedFont)
            _ = node.computeLayout(proposedSize: .unspecified, environment: environment(.accessibility5))
            #expect(font() == environment(.accessibility5).resolvedFont)
        }
        check(SecureFieldImplementation(placeholder: "", text: .constant("")))
        check(_BuiltinTextFieldImplementation(style: .automatic, placeholder: "", text: .constant("")))
    }

    @Test("The backend's setting reaches the root environment")
    func rootEnvironment() {
        let backend = DummyBackend()
        let base = EnvironmentValues(backend: backend)
        backend.textSizeSetting = TextSizeSetting(.xxLarge)
        #expect(backend.computeRootEnvironment(defaultEnvironment: base).dynamicTypeSize == .xxLarge)
        backend.textSizeSetting = .standard
        #expect(backend.computeRootEnvironment(defaultEnvironment: base).dynamicTypeSize == .large)
    }

    #if os(macOS)
        @Test("macOS's setting: the app's own size, else the global one if the app declares support")
        func macSetting() {
            func size(_ categories: [String: Any]?, _ app: String? = "a.b", declared: Bool = true) -> DynamicTypeSize {
                MacTextSize.setting(from: categories, app: app, followsGlobal: declared).dynamicTypeSize
            }
            #expect(size(nil) == .large)
            #expect(size(["global": "DEFAULT"]) == .large)
            #expect(size(["global": "AX1"]) == .accessibility1)
            #expect(size(["global": "AX1"], nil) == .accessibility1)
            #expect(size(["global": "AX1", "a.b": "UseGlobal"]) == .accessibility1)
            #expect(size(["global": "AX1", "a.b": "XXXL"]) == .xxxLarge)
            #expect(size(["global": "AX1", "c.d": "XXXL"]) == .accessibility1)
            #expect(size(["global": "XXXS"]) == .xSmall)
            #expect(size(["global": "something new"]) == .large)
            #expect(size(["global": "AX1"], declared: false) == .large)
            #expect(size(["global": "AX1", "a.b": "UseGlobal"], declared: false) == .large)
            #expect(size(["global": "AX1", "a.b": "XXXL"], declared: false) == .xxxLarge)
        }
    #endif
}
