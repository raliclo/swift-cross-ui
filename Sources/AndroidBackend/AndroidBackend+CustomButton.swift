import AndroidKit
@_spi(Backends) import SwiftCrossUI

// swiftlint:disable force_try
extension AndroidBackend {
    public func createButton(wrapping widget: Widget) -> Widget {
        let hooks = CustomButtonHooks()
        let button = SwiftViewGroup(Self.activity, hooks: hooks, environment: Self.env)
        button.setClickable(true)
        button.setFocusable(true)
        // The box is read when the click arrives, so the listener is made once. The view comes
        // with the click rather than being captured: a captured wrapper would be a JNI global
        // reference from the view's own listener back to it.
        // 點擊到達時才讀盒子，所以 listener 只建立一次。view 隨點擊一起送來而不被捕捉：被捕捉的包裝物件會是一個由 view 自己的
        // listener 指回它的 JNI 全域參照。
        let box = hooks.box
        let listener = SwiftCallback(environment: Self.env) { event, arguments in
            if event == .click, let view = arguments.first??.as(AndroidKit.View.self), view.isEnabled() {
                box.action()
            }
            return nil
        }
        button.setOnClickListener(listener.as(AndroidView.View.OnClickListener.self))
        let content = widget.as(AndroidKit.View.self)!
        // The button carries the name; its content must not carry it a second
        // time. Without this a screen reader reads every button twice -- once
        // as the `Button` node's contentDescription and once as the `TextView`
        // inside it. Measured with `uiautomator dump --compressed` on 2026-09-16:
        // `desc='Close'` and `text='X'` both present as separate nodes.
        //
        // `NO_HIDE_DESCENDANTS` rather than `NO`, so a label built from several
        // views loses all of them rather than just its outermost one. The same
        // defect and the same shape of fix as `NSCustomButton`'s
        // `setAccessibilityChildren([button])`.
        //
        // 名字由按鈕承載;它的內容不該再承載第二次。少了這一行,螢幕閱讀器會把每一顆按鈕唸兩次——
        // 一次是 `Button` 節點的 contentDescription,一次是它裡面的 `TextView`。2026-09-16 以
        // `uiautomator dump --compressed` 量到:`desc='Close'` 與 `text='X'` 是兩個各自存在的節點。
        //
        // 用 `NO_HIDE_DESCENDANTS` 而非 `NO`,好讓一個由多個 view 組成的標籤整組消失,而不是只掉最
        // 外層那一個。與 `NSCustomButton` 的 `setAccessibilityChildren([button])` 是同一個缺陷、
        // 同一種形狀的修法。
        content.setImportantForAccessibility(4)
        // Centred at its own size, as `CustomButton.addView` placed every child.
        // 以自身尺寸置中，與 `CustomButton.addView` 放置每個子元件的方式相同。
        button.addView(content, 0, Self.centredWrappingParams())
        return button.as(AndroidKit.View.self)!
    }

    /// The theme's `colorError`, the colour Material gives a destructive
    /// action. Asked only for a destructive button whose app named no colour.
    /// 主題的 `colorError`,Material 給危險動作的顏色。只有在危險按鈕且 app 沒有指定顏色時才會被問到。
    public func destructiveButtonLabelColor(
        in environment: EnvironmentValues
    ) -> SwiftCrossUI.Color? {
        let colorInt = helpers.getErrorColor(Self.activity)
        guard colorInt != 0 else {
            logger.warning(
                "the theme defines no colorError; a destructive button keeps its usual label colour"
            )
            return nil
        }
        return SwiftCrossUI.Color(SwiftCrossUI.Color.Resolved(fromColorInt: colorInt))
    }

    public func updateButton(
        _ button: Widget,
        environment: EnvironmentValues,
        action: @escaping () -> Void
    ) {
        let buttonStyle = environment.resolvedButtonStyle.kotlinRepresentation
        let isEnabled = environment.isEnabled
        let isDarkMode = environment.colorScheme == .dark
        // The click action lives in a Swift box the click listener calls through, so a new
        // closure is one assignment here and not new Java objects. Every update used to build a
        // `SwiftAction` and a `SwiftObject`, and swift-java looks each class up through the app's
        // class loader on every construction: 25.5 ms of a 104 ms update in P2 on Android
        // (simpleperf, 2026-10-05). The style is applied only when the style, enabled state or
        // colour scheme actually changes.
        //
        // 點擊動作放在一個 Swift 盒子裡，由點擊 listener 轉呼叫，因此換一個新的 closure 在這裡只是一次指派，而不是新的 Java
        // 物件。原本每次更新都建立一個 `SwiftAction` 與一個 `SwiftObject`,而 swift-java 每次建構都要經由 app 的 class
        // loader 查找類別：在 Android 上 P2 一次 104 ms 的更新中佔了 25.5 ms(simpleperf,2026-10-05)。只有在樣式、啟用狀態
        // 或配色真的改變時才套用樣式。
        if var state = Self.buttonStates.value(for: button) {
            state.box.action = action
            guard
                state.buttonStyle != buttonStyle
                    || state.isEnabled != isEnabled
                    || state.isDarkMode != isDarkMode
            else { return }
            state.buttonStyle = buttonStyle
            state.isEnabled = isEnabled
            state.isDarkMode = isDarkMode
            Self.buttonStates.set(state, for: button)
            applyButtonStyle(button, buttonStyle: buttonStyle, isEnabled: isEnabled, isDarkMode: isDarkMode)
            return
        }

        let box = button.as(SwiftViewGroup.self)!.hooksObject(as: CustomButtonHooks.self)!.box
        box.action = action
        Self.buttonStates.set(
            ButtonSetState(
                box: box,
                buttonStyle: buttonStyle,
                isEnabled: isEnabled,
                isDarkMode: isDarkMode
            ),
            for: button
        )
        applyButtonStyle(button, buttonStyle: buttonStyle, isEnabled: isEnabled, isDarkMode: isDarkMode)
    }

    /// What `CustomButton.set` and `updateButtonStyle` did: enabled state, a 38% fade when
    /// disabled (https://m2.material.io/design/interaction/states.html#disabled), the bordered
    /// background and padding or none, the theme's press ripple while enabled, and the name.
    /// 即 `CustomButton.set` 與 `updateButtonStyle` 所做的：啟用狀態、停用時淡化到 38%
    /// (https://m2.material.io/design/interaction/states.html#disabled)、有框背景與內距或無、啟用時的主題按壓波紋，以及名稱。
    private func applyButtonStyle(_ button: Widget, buttonStyle: Int16, isEnabled: Bool, isDarkMode: Bool) {
        button.setEnabled(isEnabled)
        button.setAlpha(isEnabled ? 1 : 0.38)
        let density = AndroidBackend.density { button.getResources().getDisplayMetrics().density }
        let bordered =
            buttonStyle != CustomButtonConstants.plainButtonStyle
            && buttonStyle != CustomButtonConstants.borderlessButtonStyle
        if bordered {
            let background = AndroidGraphics.GradientDrawable(environment: Self.env)
            background.setShape(CustomButtonConstants.rectangleShape)
            background.setColor(isDarkMode ? CustomButtonConstants.darkGray : CustomButtonConstants.lightGray)
            background.setCornerRadius(3 * density)
            button.setBackground(background)
            let horizontal = Int32(Float(CustomButtonConstants.horizontalPadding) * density)
            let vertical = Int32(Float(CustomButtonConstants.verticalPadding) * density)
            button.setPadding(horizontal, vertical, horizontal, vertical)
        } else {
            button.setBackground(nil)
            button.setPadding(0, 0, 0, 0)
        }
        // Sets or removes the press ripple effect. 設定或移除按壓波紋。
        if isEnabled {
            let attribute =
                bordered ? CustomButtonConstants.borderedRipple : CustomButtonConstants.borderlessRipple
            let context = button.getContext()!
            let value = AndroidKit.TypedValue(environment: Self.env)
            _ = context.getTheme().resolveAttribute(attribute, value, true)
            button.setForeground(context.as(ButtonDrawableContext.self)!.getDrawable(value.resourceId))
        } else {
            button.setForeground(nil)
        }
        // Named for TalkBack from the texts below it. A FrameLayout is not focusable by default,
        // so the description alone would not be announced; both are needed.
        // 依底下的文字為 TalkBack 命名。FrameLayout 預設不可取得焦點，光有描述不會被唸出來；兩者都必要。
        let name = Self.joinedText(button)
        button.setContentDescription(name.map(Self.charSequence(from:)))
        button.setFocusable(name != nil)
    }

    /// WRAP_CONTENT both ways, centred: how the button-style views hold their label.
    /// 兩個方向都 WRAP_CONTENT 並置中：按鈕樣式的 view 放置標籤的方式。
    static func centredWrappingParams() -> AndroidKit.ViewGroup.LayoutParams {
        AndroidKit.FrameLayout.LayoutParams(
            GestureContainerConstants.wrapContent,
            GestureContainerConstants.wrapContent,
            GestureContainerConstants.gravityCenter,
            environment: Self.env
        ).as(AndroidKit.ViewGroup.LayoutParams.self)!
    }

    public func buttonPadding(in environment: EnvironmentValues) -> SIMD2<Int> {
        return switch environment.resolvedButtonStyle.kind {
            case .bordered:
                SIMD2(
                    Int(CustomButtonConstants.horizontalPadding) * 2,
                    Int(CustomButtonConstants.verticalPadding) * 2
                )
            case .plain, .borderless: SIMD2(0, 0)
        }
    }

    /// The label environment for a button, matching UIKit on a phone: a
    /// borderless label is drawn in the platform's tint -- the theme's
    /// colorPrimary here, as a Material text button is -- unless the app named
    /// a colour, and a disabled one is a 30% grey. A bordered button keeps the
    /// theme's button text.
    /// 按鈕的標籤環境，與手機上的 UIKit 一致：無框標籤用平台的強調色(此處是主題的 colorPrimary,如 Material 文字按鈕),
    /// 除非 app 指定了顏色;停用時是 30% 的灰。有框按鈕維持主題的按鈕文字。
    public func computeButtonLabelEnvironment(
        from environment: EnvironmentValues
    ) -> EnvironmentValues {
        guard environment.resolvedButtonStyle.kind == .borderless else { return environment }
        if !environment.isEnabled {
            return environment.with(
                \.foregroundColor,
                environment.suggestedForegroundColor.opacity(0.3)
            )
        }
        // A `.tint` first, then colorPrimary. 先用 `.tint`,再用 colorPrimary。
        guard environment.foregroundColor == nil, let primary = accentColor(for: environment)
        else { return environment }
        return environment.with(\.foregroundColor, primary)
    }

    /// colorPrimary, read once per colour scheme rather than on every layout.
    /// colorPrimary,每種配色只讀一次，而不是每次排版都讀。
    func primaryColor(for environment: EnvironmentValues) -> SwiftCrossUI.Color? {
        let key = environment.colorScheme == .dark
        if let cached = Self.primaryColors[key] { return cached }
        let colorInt = helpers.getPrimaryColor(Self.activity)
        let color =
            colorInt == 0
            ? nil : SwiftCrossUI.Color(SwiftCrossUI.Color.Resolved(fromColorInt: colorInt))
        Self.primaryColors[key] = color
        return color
    }

    @MainActor static var primaryColors: [Bool: SwiftCrossUI.Color?] = [:]

    /// The environment for a label drawn in the tint, as UIKit draws a plain
    /// UIButton's and a menu picker's: the app's foreground colour, else
    /// colorPrimary (UIKit's .link), and 30% grey when disabled.
    /// 以 tint 色繪製的標籤所用的 environment,與 UIKit 繪製單純 UIButton 及選單 picker 的方式相同:app 的前景色，
    /// 否則 colorPrimary(UIKit 的 .link),停用時是 30% 的灰。
    func tintedLabelEnvironment(_ environment: EnvironmentValues) -> EnvironmentValues {
        if !environment.isEnabled {
            return environment.with(
                \.foregroundColor, environment.suggestedForegroundColor.opacity(0.3)
            )
        }
        // A `.tint` first, then colorPrimary. 先用 `.tint`,再用 colorPrimary。
        guard environment.foregroundColor == nil, let primary = accentColor(for: environment)
        else { return environment }
        return environment.with(\.foregroundColor, primary)
    }

    public func defaultButtonStyle() -> PrimitiveButtonStyle {
        // Borderless, as UIKit's default on a phone (Android lines up with
        // iOS here). A Material bordered button's padding made
        // every row of buttons wider and taller than on iOS -- P4's top row
        // wrapped "Fe/wer rows" and showed 7 callback rows to iOS's 9.
        // 無框，與手機上 UIKit 的預設相同(Android 在此與 iOS 對齊)。Material 有框按鈕的內距讓每一排
        // 按鈕都比 iOS 寬且高——P4 頂端那排斷成「Fe/wer rows」,只顯示 7 列 callback,iOS 是 9 列。
        .borderless
    }

    /// Each button's action box and what was last applied; see `LastSet`.
    /// 每顆按鈕的動作盒子，以及上一次套用的值；見 `LastSet`。
    @MainActor static let buttonStates = LastSet<ButtonSetState>()
}

/// The closure a button's click listener runs, swapped in place on each update.
/// 按鈕的點擊 listener 所執行的 closure,每次更新時就地替換。
final class ButtonActionBox {
    var action: () -> Void

    init(_ action: @escaping () -> Void) {
        self.action = action
    }
}

struct ButtonSetState {
    let box: ButtonActionBox
    var buttonStyle: Int16
    var isEnabled: Bool
    var isDarkMode: Bool
}

/// The button's constants: what `CustomButton.kt`'s companion held until 2026-12-17 (points and
/// style codes), and the platform values it used. `android.R.attr` ids are read once; the colours
/// and the shape are `static final int`s of the SDK, which javac inlines into every app.
/// 按鈕的常數:2026-12-17 之前 `CustomButton.kt` 的 companion 所持有的(點數與樣式代碼),以及它用到的平台值。
/// `android.R.attr` 的 id 只讀一次；顏色與形狀是 SDK 的 `static final int`,javac 會把它們內嵌進每個 app。
@MainActor
enum CustomButtonConstants {
    static let horizontalPadding: Int32 = 11
    static let verticalPadding: Int32 = 5
    static let borderedButtonStyle: Int16 = 0
    static let plainButtonStyle: Int16 = 1
    static let borderlessButtonStyle: Int16 = 2

    static let rectangleShape: Int32 = 0  // GradientDrawable.RECTANGLE
    static let darkGray = Int32(bitPattern: 0xFF44_4444)  // Color.DKGRAY
    static let lightGray = Int32(bitPattern: 0xFFCC_CCCC)  // Color.LTGRAY
    static let borderedRipple: Int32 = try! JavaClass<AndroidR.R.attr>().selectableItemBackground
    static let borderlessRipple: Int32 = try! JavaClass<AndroidR.R.attr>().selectableItemBackgroundBorderless
}

extension PrimitiveButtonStyle {
    @MainActor
    var kotlinRepresentation: Int16 {
        return switch self.kind {
            case .bordered: CustomButtonConstants.borderedButtonStyle
            case .plain: CustomButtonConstants.plainButtonStyle
            case .borderless: CustomButtonConstants.borderlessButtonStyle
        }
    }
}
// swiftlint:enable force_try
