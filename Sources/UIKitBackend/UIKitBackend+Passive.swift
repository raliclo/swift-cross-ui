@_spi(Backends) import SwiftCrossUI
import UIKit

extension UIKitBackend {
    static func attributedString(
        text: String,
        environment: EnvironmentValues,
        defaultForegroundColor: UIColor = .label
    ) -> NSAttributedString {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment =
            switch environment.multilineTextAlignment {
                case .center:
                    .center
                case .leading:
                    .natural
                case .trailing:
                    UITraitCollection.current.layoutDirection == .rightToLeft ? .left : .right
            }
        paragraphStyle.lineBreakMode = .byWordWrapping

        // This is definitely what these properties were intended for
        let resolvedFont = environment.resolvedFont
        paragraphStyle.minimumLineHeight = CGFloat(resolvedFont.lineHeight + abs(environment.baselineOffset))
        paragraphStyle.maximumLineHeight = CGFloat(resolvedFont.lineHeight + abs(environment.baselineOffset))
        paragraphStyle.lineSpacing = CGFloat(environment.lineSpacing)

        var attributes: [NSAttributedString.Key: Any] = [
            .font: resolvedFont.uiFont,
            .foregroundColor: environment.foregroundColor?
                .resolve(in: environment).uiColor ?? defaultForegroundColor,
            .paragraphStyle: paragraphStyle,
        ]
        // underline(_:), strikethrough(_:), kerning(_:), tracking(_:) and baselineOffset(_:);
        // tracking wins over kerning, as in SwiftUI. Text is measured with this string too.
        // underline(_:)、strikethrough(_:)、kerning(_:)、tracking(_:) 與 baselineOffset(_:);
        // 與 SwiftUI 相同,tracking 優先於 kerning。量測文字也使用這個字串。
        if let underline = environment.underlineStyle {
            attributes[.underlineStyle] = lineStyleMask(underline.pattern)
            if let color = underline.color {
                attributes[.underlineColor] = color.resolve(in: environment).uiColor
            }
        }
        if let strikethrough = environment.strikethroughStyle {
            attributes[.strikethroughStyle] = lineStyleMask(strikethrough.pattern)
            if let color = strikethrough.color {
                attributes[.strikethroughColor] = color.resolve(in: environment).uiColor
            }
        }
        if environment.tracking != 0 {
            attributes[.tracking] = CGFloat(environment.tracking)
        } else if environment.kerning != 0 {
            attributes[.kern] = CGFloat(environment.kerning)
        }
        // baselineOffset(_:): every line is made |offset| taller, and TextKit puts the
        // extra height above the text, so lowering needs nothing more; raising also
        // lifts the glyphs by the offset. Either way the view grows by the offset, as
        // padding does on WinUI and Android and a Pango rise on GTK.
        // baselineOffset(_:):每一行加高 |offset|,而 TextKit 把多出的高度放在文字上方，因此下移不需要其他
        // 處理；上移則再把字形抬高 offset。兩種情況下 view 都會變高 offset,與 WinUI、Android 的 padding 及
        // GTK 的 Pango rise 相同。
        if environment.baselineOffset > 0 {
            attributes[.baselineOffset] = CGFloat(environment.baselineOffset)
        }
        return NSAttributedString(string: text, attributes: attributes)
    }

    /// The `NSUnderlineStyle` bits for a line drawn in `pattern`; UIKit uses the
    /// same bits for underlines and strikethroughs.
    /// 以 `pattern` 畫線時的 `NSUnderlineStyle` 位元;UIKit 的底線與刪除線使用同一組位元。
    static func lineStyleMask(_ pattern: Text.LineStyle.Pattern) -> Int {
        let dashes: NSUnderlineStyle =
            switch pattern {
                case .solid: []
                case .dot: .patternDot
                case .dash: .patternDash
                case .dashDot: .patternDashDot
                case .dashDotDot: .patternDashDotDot
            }
        return NSUnderlineStyle.single.union(dashes).rawValue
    }

    public func createTextView() -> Widget {
        WrapperWidget<TextView>()
    }

    public func updateTextView(
        _ textView: Widget,
        content: String,
        environment: EnvironmentValues
    ) {
        let wrapper = textView as! WrapperWidget<TextView>
        wrapper.child.overrideUserInterfaceStyle = environment.colorScheme.userInterfaceStyle
        // Through `resolvedForegroundColor`, so a Text in a disabled scope takes
        // the dimmed default as AppKit's text already does. Measured with P21 on
        // 2026-09-30: the labels of the disabled Toggle and ToggleSwitch were
        // grey on macOS and full black on iOS beside dimmed switches, because
        // this path used `.label` without consulting `isEnabled`. Only here and
        // not in `attributedString`, which buttons share and dim by alpha
        // themselves.
        //
        // 經由 `resolvedForegroundColor`，使停用範圍內的 Text 採用調暗後的預設色，與 AppKit 的文字
        // 一致。2026-09-30 以 P21 實測：停用的 Toggle 與 ToggleSwitch 的標籤在 macOS 上是灰的，在 iOS
        // 上卻在調暗的開關旁維持全黑，因為這條路徑用的是 `.label`、沒有查看 `isEnabled`。只改這裡而不改
        // `attributedString`，因為按鈕也共用它，並且自行以 alpha 調暗。
        // A gradient paints through the glyphs, so they are drawn opaque
        // (TextView.draw). / 漸層透過字形上色，所以字形以不透明色繪製(TextView.draw)。
        let gradient = environment.textGradient
        wrapper.child.gradientEnvironment = environment
        wrapper.child.textGradient = gradient
        let textEnvironment = gradient == nil ? environment : environment.with(\.foregroundColor, .black)
        wrapper.child.attributedText = UIKitBackend.attributedString(
            text: content,
            environment: textEnvironment,
            defaultForegroundColor: UIKitBackend.resolvedForegroundColor(textEnvironment)
        )
        wrapper.child.isSelectable = environment.isTextSelectionEnabled
    }

    public func size(
        of text: String,
        whenDisplayedIn widget: Widget,
        proposedWidth: Int?,
        proposedHeight: Int?,
        environment: EnvironmentValues
    ) -> SIMD2<Int> {
        // Measured once per attributed string and proposal: UIKitTextSizes.
        // 每個帶屬性字串與提議尺寸只量一次:UIKitTextSizes。
        let attributedString = UIKitBackend.attributedString(text: text, environment: environment)
        let key = UIKitTextSizes.Key(
            string: attributedString, width: proposedWidth, height: proposedHeight, method: 0)
        let size = UIKitTextSizes.size(key) {
            attributedString.boundingRect(
                with: CGSize(
                    width: proposedWidth.map(Double.init) ?? .greatestFiniteMagnitude,
                    height: proposedHeight.map(Double.init) ?? .greatestFiniteMagnitude
                ),
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                context: nil
            ).size
        }

        var height = size.height

        if let lineLimitSettings = environment.lineLimitSettings {
            let limitedHeight =
                Double(max(lineLimitSettings.limit, 1)) * environment.resolvedFont.lineHeight

            if limitedHeight < height || lineLimitSettings.reservesSpace {
                height = limitedHeight
            }
        }

        return SIMD2(
            Int(size.width.rounded(.awayFromZero)),
            Int(height.rounded(.awayFromZero))
        )
    }

    public func createImageView() -> Widget {
        WrapperWidget<UIImageView>()
    }

    public func updateImageView(
        _ imageView: Widget,
        rgbaData: [UInt8],
        width: Int,
        height: Int,
        targetWidth: Int,
        targetHeight: Int,
        dataHasChanged: Bool,
        environment: EnvironmentValues
    ) {
        guard dataHasChanged else { return }
        let wrapper = imageView as! WrapperWidget<UIImageView>
        let ciImage = CIImage(
            bitmapData: Data(ImagePixels.premultiplied(rgbaData)),  // CIImage reads premultiplied / 讀取預乘
            bytesPerRow: width * 4,
            size: CGSize(width: CGFloat(width), height: CGFloat(height)),
            format: .RGBA8,
            colorSpace: .init(name: CGColorSpace.sRGB)
        )
        wrapper.child.image = .init(ciImage: ciImage)
    }
}

extension UIKitBackend {
    public final class TextView: UIView {
        public var isSelectable: Bool = false

        /// **Setting the text also publishes it to VoiceOver.**
        ///
        /// This view draws its own text through TextKit, so it is a plain
        /// `UIView` and a plain `UIView` is not an accessibility element.
        /// Without this, the whole of P69 resolves to one `StaticText` in the
        /// XCUITest tree -- the test harness's own UIKit button -- and every
        /// piece of text SwiftCrossUI draws is an unnamed `Other`: an app that
        /// looks right in a screenshot and is silent to a screen reader.
        ///
        /// Set here rather than once at init because the text changes: a
        /// readout that updates would otherwise keep announcing whatever it
        /// said first.
        ///
        /// **設定文字的同時,也把它發布給 VoiceOver。**
        ///
        /// 這個 view 以 TextKit 自行繪製文字,因此它是一個普通的 `UIView`,而普通的 `UIView` 不是
        /// 無障礙元素。少了這一步,整支 P69 在 XCUITest 樹中只解析出**一個** `StaticText`——測試載具
        /// 自己的 UIKit 按鈕——而 SwiftCrossUI 畫出的每一段文字都是沒有名字的 `Other`:一支在截圖上
        /// 看起來是對的、對螢幕閱讀器卻是沉默的 app。
        ///
        /// 設在此處而非 init 一次設定,因為文字會變:否則一個會更新的讀數,會永遠宣讀它最初說過的話。
        public var attributedText: NSAttributedString {
            get {
                textStorage
            }
            set {
                textStorage.setAttributedString(newValue)
                let string = newValue.string
                isAccessibilityElement = !string.isEmpty
                accessibilityLabel = string.isEmpty ? nil : string
                setNeedsDisplay()
            }
        }

        public var text: String {
            attributedText.string
        }

        public var layoutManager: NSLayoutManager
        public var textStorage: NSTextStorage
        public var textContainer: NSTextContainer

        public override init(frame: CGRect) {
            layoutManager = NSLayoutManager()

            textStorage = NSTextStorage(attributedString: NSAttributedString(string: ""))
            textStorage.addLayoutManager(layoutManager)

            textContainer = NSTextContainer(size: frame.size)
            textContainer.lineBreakMode = .byTruncatingTail
            textContainer.lineFragmentPadding = 0
            layoutManager.addTextContainer(textContainer)

            super.init(frame: frame)

            isOpaque = false
            accessibilityTraits = .staticText

            // Inspired by https://medium.com/kinandcartacreated/making-uilabel-accessible-5f3d5c342df4
            // Thank you to Sam Dods for the base idea
            #if !os(tvOS)
                let longPress = UILongPressGestureRecognizer(
                    target: self,
                    action: #selector(didLongPress)
                )
                addGestureRecognizer(longPress)
                isUserInteractionEnabled = true
            #endif
        }

        public required init?(coder aDecoder: NSCoder) {
            fatalError("init?(coder:) not implemented")
        }

        public override var canBecomeFirstResponder: Bool {
            isSelectable
        }

        // The copy menu's long press begins only on selectable text. Otherwise
        // it fails, and a long press on an ancestor (onLongPressGesture,
        // onTapAndLongPressGesture) is recognised instead: being the deeper
        // recogniser, this one would win the hold every time (P103's emoji).
        // 複製選單的長按只在可選取的文字上開始。否則它會失敗，改由祖先上的長按(onLongPressGesture、
        // onTapAndLongPressGesture)辨識成立：身為較深層的辨識器，它原本每次都會搶走這次按住(P103 的 emoji)。
        public override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer is UILongPressGestureRecognizer, gestureRecognizer.view === self {
                return isSelectable && !text.isEmpty
            }
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }

        public override func layoutSubviews() {
            super.layoutSubviews()
            if textContainer.size != bounds.size {
                textContainer.size = bounds.size
                setNeedsDisplay()
            }
        }

        /// The gradient the text is painted with (`EnvironmentValues.textGradient`);
        /// nil draws it in its own colour.
        /// 文字所用的漸層(`EnvironmentValues.textGradient`);nil 時以文字自己的顏色繪製。
        var textGradient: ResolvedFillStyle? {
            didSet { setNeedsDisplay() }
        }
        var gradientEnvironment: EnvironmentValues?

        /// With a gradient, the glyphs (drawn opaque) are the mask the gradient
        /// is painted through: drawn into a transparency layer, then the
        /// gradient over them with `sourceIn`, as AppKitBackend's text field does.
        /// 有漸層時，字形(以不透明色繪製)就是漸層透過的遮罩：先畫進透明圖層，再以 `sourceIn` 在其上畫漸層，與 AppKitBackend 的文字欄位相同。
        public override func draw(_ rect: CGRect) {
            let range = layoutManager.glyphRange(for: textContainer)
            guard let textGradient, let gradientEnvironment, let context = UIGraphicsGetCurrentContext() else {
                layoutManager.drawBackground(forGlyphRange: range, at: bounds.origin)
                layoutManager.drawGlyphs(forGlyphRange: range, at: bounds.origin)
                return
            }
            layoutManager.drawBackground(forGlyphRange: range, at: bounds.origin)
            context.saveGState()
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            layoutManager.drawGlyphs(forGlyphRange: range, at: bounds.origin)
            context.setBlendMode(.sourceIn)
            drawResolvedFill(textGradient, in: bounds, environment: gradientEnvironment, context: context)
            context.endTransparencyLayer()
            context.restoreGState()
        }

        @objc private func didLongPress(_ gesture: UILongPressGestureRecognizer) {
            #if !os(tvOS)
                guard
                    isSelectable,
                    gesture.state == .began,
                    !text.isEmpty
                else {
                    return
                }
                window?.endEditing(true)
                guard becomeFirstResponder() else { return }

                let menu = UIMenuController.shared
                if !menu.isMenuVisible {
                    menu.showMenu(from: self, rect: bounds)
                }
            #endif
        }

        public override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
            return action == #selector(copy(_:))
        }

        private func cancelSelection() {
            #if !os(tvOS)
                let menu = UIMenuController.shared
                menu.hideMenu(from: self)
            #endif
        }

        @objc public override func copy(_ sender: Any?) {
            #if !os(tvOS)
                cancelSelection()
                let board = UIPasteboard.general
                board.string = text
            #endif
        }
    }
}

extension UIKitBackend {
    /// The colour to paint with: what the application asked for, or the
    /// platform's own label colour when it asked for nothing.
    ///
    /// The same rule `attributedString(text:environment:defaultForegroundColor:)`
    /// already followed, extracted so the sites that were NOT following it can.
    /// `environment.suggestedForegroundColor` is never `nil`, so obeying it
    /// unconditionally paints plain black or white whenever the application
    /// chose nothing, and `UIColor.label`'s secondary, disabled and
    /// increased-contrast variants are lost with it.
    ///
    /// 要拿來繪製的顏色:應用程式所要求的顏色,或在它什麼都沒要求時,該平台自己的 label 色。
    ///
    /// 這正是 `attributedString(text:environment:defaultForegroundColor:)` 已經在遵守的規則,把它抽出來,
    /// 好讓那些**沒有**在遵守的地方也能用。`environment.suggestedForegroundColor` 永遠不會是 `nil`,
    /// 因此無條件照用它,會在應用程式什麼都沒選時畫成純黑或純白,而 `UIColor.label` 的次要、停用與
    /// 「提高對比」等變體也一併失去。
    static func resolvedForegroundColor(
        _ environment: EnvironmentValues,
        default defaultColor: UIColor = .label
    ) -> UIColor {
        if let chosen = environment.foregroundColor {
            return chosen.resolve(in: environment).uiColor
        }
        // UIKit has no `UIColor.disabled`, so the alpha is the framework's own
        // disabled opacity rather than a platform constant -- 0.3, the value
        // `Buttons.swift` already uses for a disabled bordered label, so a
        // disabled text field and a disabled button agree.
        //
        // Only the default path is dimmed: an application that chose a colour
        // keeps it. Filling in a missing value and overriding a chosen one are
        // different decisions.
        //
        // UIKit 沒有 `UIColor.disabled`,因此這個 alpha 是本框架自己的停用透明度,而不是某個平台常數
        // ——0.3,那正是 `Buttons.swift` 已經用在停用的 bordered 標籤上的值,如此一來「停用的文字欄位」
        // 與「停用的按鈕」才會一致。
        //
        // 只調暗預設路徑:選了顏色的應用程式會保留它。「補上缺失的值」與「覆寫已選的值」是兩個不同的決定。
        return environment.isEnabled ? defaultColor : defaultColor.withAlphaComponent(0.3)
    }
}
