import AndroidKit
import SwiftJava

extension AndroidKit.Context {
    /// The colour a theme colour attribute resolves to in this context, or nil when the theme does
    /// not define it: Kotlin's `theme.resolveAttribute(attr, value, true)` followed by
    /// `getColor(value.resourceId)` or `value.data`, which TableContainer.kt and the toolbar helper
    /// did until 2026-12-17.
    /// 主題色彩屬性在此 context 中解析出的顏色；主題未定義時為 nil。即 Kotlin 的 `theme.resolveAttribute(attr, value, true)`
    /// 再取 `getColor(value.resourceId)` 或 `value.data`,2026-12-17 之前 TableContainer.kt 與工具列 helper 的做法。
    func themeColor(_ attribute: Int32) -> Int32? {
        let value = AndroidKit.TypedValue()
        guard let theme = getTheme(), theme.resolveAttribute(attribute, value, true) else { return nil }
        return value.resourceId != 0 ? getColor(value.resourceId) : value.data
    }
}

/// The `android.R.attr` identifiers this backend resolves. 本 backend 會解析的 `android.R.attr` 識別碼。
enum AndroidAttributes {
    // swiftlint:disable force_try
    static var textColorPrimary: Int32 {
        try! JavaClass<AndroidKit.R.attr>().textColorPrimary
    }

    static var colorControlHighlight: Int32 {
        try! JavaClass<AndroidKit.R.attr>().colorControlHighlight
    }
    // swiftlint:enable force_try
}
