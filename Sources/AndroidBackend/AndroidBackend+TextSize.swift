import AndroidKit
@_spi(Backends) import SwiftCrossUI
import SwiftJava

// swiftlint:disable force_try
// Text used to be set in sp, which Android scales whatever the font is. SwiftUI scales text styles and leaves
// `Font.system(size:)` alone, so the scaling moved into the font: each style is converted once from sp, which from
// Android 14 (API 34) goes through the platform's own non-linear curve, and the text is then set in dp.
//
// 文字原本以 sp 設定，不論何種字型 Android 都會縮放。SwiftUI 只縮放文字樣式，不動 `Font.system(size:)`,因此縮放移到字型裡：每個樣式由 sp 換算一次
// (自 Android 14、API 34 起會經過平台自己的非線性曲線)，之後文字以 dp 設定。
extension AndroidBackend: BackendFeatures.TextSizeSettings {
    public var textSizeSetting: TextSizeSetting {
        let resources = Self.activity.getResources()!
        guard resources.getConfiguration()!.fontScale != 1 else { return .standard }
        let metrics = resources.getDisplayMetrics()!
        let typedValue = try! JavaClass<AndroidKit.TypedValue>()
        let density = Double(metrics.density)
        return TextSizeSetting(for: deviceClass) { size in
            Double(typedValue.applyDimension(typedValue.COMPLEX_UNIT_SP, Float(size), metrics)) / density
        }
    }
}
// swiftlint:enable force_try
