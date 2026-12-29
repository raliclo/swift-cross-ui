import Dispatch
@_spi(Backends) import SwiftCrossUI
import WindowsFoundation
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
        WindowsTextSize.setting
    }

    /// Calls `action` when the user changes Settings > Accessibility > Text size. The value is watched where Windows keeps
    /// it, not through `UISettings.textScaleFactorChanged`: that event did not come in 40 s after the value changed
    /// (P160, Windows Server 2025, run 52513555950), while a new `UISettings` had the new factor.
    /// 使用者改變「設定 > 協助工具 > 文字大小」時呼叫 `action`。直接監看 Windows 存放它的地方，而不用 `UISettings.textScaleFactorChanged`:值改變後 40 秒內
    /// 該事件都沒有到達(P160,Windows Server 2025,run 52513555950),而新建的 `UISettings` 已有新的倍率。
    func followTextSize(_ action: @escaping @Sendable @MainActor () -> Void) {
        let isFirst = textSizeAction == nil
        textSizeAction = action
        guard isFirst else { return }
        // The backend lives as long as the process. / backend 與行程同壽。
        WindowsTextSize.observe(context: Unmanaged.passRetained(self).toOpaque()) { context in
            nonisolated(unsafe) let context = context
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let context else { return }
                    Unmanaged<WinUIBackend>.fromOpaque(context).takeUnretainedValue().textSizeAction?()
                }
            }
        }
    }

    /// The size of a text box that has not been rendered, whose `measure` gives nothing: 64 wide, and as high as its line
    /// with the default theme's 10 + 1 of padding and border around it, 32 at least. (TextControlThemePadding is
    /// 10,5,6,6 and TextControlBorderThemeThickness 1.)
    /// 尚未繪製的文字框的尺寸，它的 `measure` 不給任何結果：寬 64,高為一行文字加上預設主題的內距與框線，至少 32。(TextControlThemePadding 為 10,5,6,6,TextControlBorderThemeThickness 為 1。)
    static func unrenderedTextBoxSize(fontSize: Double) -> SIMD2<Int> {
        let line = TextBlock()
        line.text = "Ag"
        line.fontSize = fontSize
        line.isTextScaleFactorEnabled = false
        return SIMD2(64, max(32, measure(line, proposedWidth: nil, proposedHeight: nil).y + 5 + 6 + 2))
    }

    /// The height in which text measured `height` high shows all its lines. XAML rounds a line to pixels: at 125 % a line of 23
    /// is 23.2 high, so three lines do not fit in 69 and the third became an ellipsis (P160). The block that measures is in
    /// no window, so it measured 69. / 量得高度為 `height` 的文字顯示全部各行所需的高度。XAML 會把行高捨入到像素：在 125 % 下 23 的行高為 23.2,三行放不進 69,第三行便成了省略號(P160)。負責量測的區塊不在任何視窗中，所以量到的是 69。
    static func heightOfAllLines(_ height: Int, lineHeight: Double, scale: Double) -> Int {
        guard lineHeight > 0, scale > 0 else { return height }
        let lines = (Double(height) / lineHeight).rounded()
        let needed = lines * (lineHeight * scale).rounded() / scale
        return lines > 1 && needed > Double(height) + 0.001 ? Int(needed.rounded(.up)) : height
    }
}
