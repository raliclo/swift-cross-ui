@_spi(Backends) import SwiftCrossUI

// AppKit follows no text size setting, so the core scales the text styles. Menus and the title bar are drawn by the
// system and keep their size, as they do in Apple's apps. See MacTextSize.
//
// AppKit 不跟隨任何文字大小設定，因此由 core 縮放文字樣式。選單與標題列由系統繪製，維持原本大小，與 Apple 的 app 相同。見 MacTextSize。
extension AppKitBackend: BackendFeatures.TextSizeSettings {
    public var textSizeSetting: TextSizeSetting { textSize.setting }
}
