import Dispatch
@_spi(Backends) import SwiftCrossUI
import UWP
import WinUI

// XAML scales every text by the user's text scale factor, unless `IsTextScaleFactorEnabled` is false. SwiftUI scales text
// styles and leaves `Font.system(size:)` alone, and a view can be given another size, so the scaling moved into the font
// and is turned off on every block and control that gets one (`EnvironmentValues.apply(to:)`). The curve is XAML's
// own. What XAML draws without our font, such as a menu or a date picker's flyout, it still scales itself.
//
// XAML 會依使用者的文字倍率縮放每段文字，除非 `IsTextScaleFactorEnabled` 為 false。SwiftUI 只縮放文字樣式，不動 `Font.system(size:)`,view 也可以被指定另一個大小，因此縮放移到字型裡，
// 並在每個得到字型的區塊與控制項上關閉(`EnvironmentValues.apply(to:)`)。曲線是 XAML 自己的。XAML 不使用我們的字型所畫的部分(例如選單或日期選擇器的 flyout)仍由它自己縮放。
extension WinUIBackend: BackendFeatures.TextSizeSettings {
    public var textSizeSetting: TextSizeSetting {
        .windows(factor: UWP.UISettings().textScaleFactor)
    }

    /// Calls `action` when the user changes Settings > Accessibility > Text size. The event comes on another thread.
    /// 使用者改變「設定 > 協助工具 > 文字大小」時呼叫 `action`。事件在另一個執行緒上到達。
    func followTextSize(_ action: @escaping @Sendable @MainActor () -> Void) {
        let settings = UWP.UISettings()
        settings.textScaleFactorChanged.addHandler { _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { action() } }
        }
        textSizeSettings = settings
    }
}
