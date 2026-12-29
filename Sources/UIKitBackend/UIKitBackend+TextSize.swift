@_spi(Backends) import SwiftCrossUI
import UIKit

// `Font+UIFont.swift` makes fonts of an exact size, which UIKit does not scale, so nothing is scaled twice.
// `Font+UIFont.swift` 建立的是固定點數的字型,UIKit 不會縮放它們，所以不會縮放兩次。
extension UIKitBackend: BackendFeatures.TextSizeSettings {
    public var textSizeSetting: TextSizeSetting {
        let size: DynamicTypeSize =
            switch UIApplication.shared.preferredContentSizeCategory {
                case .extraSmall: .xSmall
                case .small: .small
                case .medium: .medium
                case .extraLarge: .xLarge
                case .extraExtraLarge: .xxLarge
                case .extraExtraExtraLarge: .xxxLarge
                case .accessibilityMedium: .accessibility1
                case .accessibilityLarge: .accessibility2
                case .accessibilityExtraLarge: .accessibility3
                case .accessibilityExtraExtraLarge: .accessibility4
                case .accessibilityExtraExtraExtraLarge: .accessibility5
                // `.large`, and `.unspecified` before the first window. / `.large`,以及第一個視窗之前的 `.unspecified`。
                default: .large
            }
        return TextSizeSetting(size)
    }
}
