@_spi(Backends) import SwiftCrossUI
import UIKit

extension Font.Resolved {
    var uiFont: UIFont {
        let uiFont: UIFont
        switch identifier.kind {
            case .system:
                let weight: UIFont.Weight =
                    switch weight {
                        case .ultraLight:
                            .ultraLight
                        case .thin:
                            .thin
                        case .light:
                            .light
                        case .regular:
                            .regular
                        case .medium:
                            .medium
                        case .semibold:
                            .semibold
                        case .bold:
                            .bold
                        case .heavy:
                            .heavy
                        case .black:
                            .black
                    }

                switch design {
                    case .monospaced:
                        uiFont = .monospacedSystemFont(ofSize: CGFloat(pointSize), weight: weight)
                    case .default:
                        uiFont = .systemFont(ofSize: CGFloat(pointSize), weight: weight)
                }
        }

        if isItalic {
            // The traits it has as well, or a bold font would come out regular. / 連同既有的特徵一起，否則粗體會變成一般字重。
            let traits = uiFont.fontDescriptor.symbolicTraits.union(.traitItalic)
            let descriptor = uiFont.fontDescriptor.withSymbolicTraits(traits)
            return UIFont(
                descriptor: descriptor ?? uiFont.fontDescriptor,
                size: CGFloat(pointSize)
            )
        } else {
            return uiFont
        }
    }
}
