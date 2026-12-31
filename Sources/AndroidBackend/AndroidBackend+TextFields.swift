import AndroidKit
@_spi(Backends) import SwiftCrossUI
import SwiftJava

// implements BackendFeatures.TextFields & BackendFeatures.SecureFields & BackendFeatures.TextEditors
extension AndroidBackend {
    public func createTextField() -> Widget {
        makeTextInput(isSecure: false)
    }

    /// A `SwiftEditText` driven by `TextInputHooks`, with the editor-action listener that
    /// submits, already plain (see `makePlain`). What `CustomEditText(activity:)` and
    /// `SecureEditText(activity:)` built until 2026-12-17.
    /// 由 `TextInputHooks` 驅動的 `SwiftEditText`,帶有負責送出的編輯器動作 listener,一開始就是 plain(見 `makePlain`)。
    /// 即 2026-12-17 之前 `CustomEditText(activity:)` 與 `SecureEditText(activity:)` 建出的東西。
    func makeTextInput(isSecure: Bool) -> SwiftEditText {
        makeTextInput(hooks: TextInputHooks(isSecure: isSecure))
    }

    func makeTextInput(hooks: TextInputHooks) -> SwiftEditText {
        let field = SwiftEditText(Self.activity, hooks: hooks, environment: Self.env)
        // Every field has the listener, as CustomEditText installed it in its init; it
        // returns false unless the action submits and a handler is set.
        // 每個欄位都有這個 listener,如同 CustomEditText 在 init 中安裝的;除非該動作會送出且有 handler,否則回傳 false。
        let listener = SwiftCallback(environment: Self.env) { event, args in
            guard event == .editorAction, args.count >= 2,
                let view = args[0]?.as(AndroidKit.TextView.self),
                let actionId = args[1]?.as(JavaInteger.self)?.intValue()
            else { return nil }
            return SwiftCallback.boolean(hooks.editorAction(view, actionId: actionId))
        }
        field.setOnEditorActionListener(listener.as(AndroidKit.TextView.OnEditorActionListener.self))
        Self.makePlain(field)
        return field
    }

    /// `.automatic`/`.plain` from the start: no background, no inset, no
    /// minimum height. The core measures a field (`computeLayout`) before it
    /// applies the style (`commit`), so a field created with the theme's
    /// underline was laid out 45 dp tall and kept that height after the style
    /// removed it: P31 showed a strip of empty field under the text (2026-10-10).
    /// 一開始就是 `.automatic`/`.plain`:沒有背景、沒有內縮、沒有最小高度。核心在套用樣式(`commit`)之前就量測
    /// 欄位(`computeLayout`),所以帶著主題底線建立的欄位被排成 45 dp 高，樣式拿掉底線之後仍維持那個高度:P31 的文字
    /// 底下留著一段空白欄位(2026-10-10)。
    static func makePlain(_ field: AndroidKit.EditText) {
        field.setBackground(nil)
        field.setPadding(0, 0, 0, 0)
        field.setMinHeight(0)
        field.setMinimumHeight(0)
    }

    func updateTextField(
        _ textField: SwiftEditText,
        placeholder: String,
        environment: EnvironmentValues,
        onChange: @escaping (String) -> Void,
        onSubmit: (() -> Void)?,
        isMultiline: Bool
    ) {
        let hooks = textField.hooksObject(as: TextInputHooks.self)!
        textField.setHint(Self.charSequence(from: placeholder))
        // The text arrives with the change: TextView passes its whole buffer to onTextChanged.
        // 文字隨變更一起送達:TextView 把整個緩衝區傳給 onTextChanged。
        hooks.onChange = onChange
        textField.setEnabled(environment.isEnabled)
        textField.setMaxLines(isMultiline ? .max : 1)

        let expectedInputType =
            Self.inputType(for: environment.keyboardType, isMultiline: isMultiline)
                ?? environment.textContentType.toInputType(isMultiline: isMultiline)
        if textField.getInputType() != expectedInputType {
            hooks.applyInputType(textField, expectedInputType)
        }

        hooks.setOnSubmit(textField, onSubmit)
        hooks.applyKeyboard(textField, environment: environment)
        // Disabled, the text in the default colour at 30% unless the app chose
        // one, as UIKitBackend's resolvedForegroundColor colours a text field and
        // a text editor: P29's disabled editor read black on Android, grey on
        // iOS (2026-10-10).
        // 停用時，除非 app 選了顏色，文字用預設顏色的 30%,與 UIKitBackend 的 resolvedForegroundColor 為文字欄位
        // 與文字編輯器上色的方式相同:P29 停用的編輯器在 Android 上是黑字，在 iOS 上是灰字(2026-10-10)。
        let textEnvironment =
            environment.isEnabled || environment.foregroundColor != nil
            ? environment
            : environment.with(\.foregroundColor, environment.suggestedForegroundColor.opacity(0.3))
        getTextStyle(from: textEnvironment).apply(to: textField)
        // The placeholder in the current foreground at 30%, as UIKit's
        // placeholderText follows the window's scheme. The theme's hint colour
        // stayed light-theme grey under preferredColorScheme(.dark) and nearly
        // vanished on black (P15-DARK, 2026-10-09).
        // 佔位文字用目前前景色的 30%,如同 UIKit 的 placeholderText 跟著視窗的配色。主題的 hint 顏色在
        // preferredColorScheme(.dark) 下仍是淺色主題的灰，在黑底上幾乎看不見(P15-DARK,2026-10-09)。
        let foreground = environment.suggestedForegroundColor.resolve(in: environment).asColorInt()
        textField.setHintTextColor((foreground & 0x00FF_FFFF) | 0x4D00_0000)
    }

    public func updateTextField(
        _ textField: Widget,
        placeholder: String,
        environment: EnvironmentValues,
        onChange: @escaping (String) -> Void,
        onSubmit: @escaping () -> Void
    ) {
        let editText = textField.as(SwiftEditText.self)!
        updateTextField(
            editText,
            placeholder: placeholder,
            environment: environment,
            onChange: onChange,
            onSubmit: onSubmit,
            isMultiline: false
        )
        // Applied in this overload and not in the private one above, which is
        // the shared body. `updateTextEditor` also calls that body, and
        // `createTextEditor` deliberately strips the EditText's background and
        // padding to zero; applying a text *field* style there would restore
        // the chrome a text editor just took off, on every update.
        //
        // `updateSecureField` does route through here, so a secure field runs
        // this too -- always with `.automatic`, because `SecureField` does not
        // set `backendTextFieldStyle`. `apply` returns early once the style
        // and scheme are unchanged, which is the correct behaviour for a
        // control with no style to choose.
        //
        // 在此 overload 中套用，而非在上方那個私有的共用實作中。`updateTextEditor` 同樣會呼叫該共用
        // 實作，而 `createTextEditor` 是刻意把 EditText 的背景與 padding 歸零的；若在那裡套用文字
        // **輸入框**的樣式，等於每次更新都把文字編輯器剛拿掉的外框裝飾又裝回去。
        //
        // `updateSecureField` 確實會經過這裡，因此安全欄位也會執行到——且永遠是 `.automatic`，
        // 因為 `SecureField` 不會設定 `backendTextFieldStyle`。樣式與配色不變時 `apply` 會提早返回；
        // 對一個沒有樣式可選的控制項而言，這正是
        // 正確的行為。
        apply(environment.backendTextFieldStyle, to: editText, key: textField, in: environment)
    }

    /// Gives a text field (a `SwiftEditText`) one of the four ``BackendTextFieldStyle``
    /// shapes.
    ///
    /// Android is the only one of the five with no border property at all.
    /// `EditText` has no `hasFrame` (Gtk), no `borderThickness` (WinUI), no
    /// `bezelStyle` (AppKit) and no `borderStyle` (UIKit) -- a `View`'s frame
    /// *is* its background `Drawable`, and the platform look is a drawable the
    /// theme supplies. So the bordered shapes are built rather than selected,
    /// with `GradientDrawable`, which is exactly what this backend's own
    /// `CustomButton.kt` does for a bordered button (`borderedBackground`).
    ///
    /// Two things follow from the background *being* the border, and both are
    /// easy to get wrong:
    ///
    /// - **Padding travels with it.** A background `Drawable` supplies a
    ///   `View`'s padding on Android, so swapping the background silently
    ///   changes the text inset. Every arm here sets padding explicitly, and
    ///   `.automatic` is `.plain`: no background and no padding. (The saved
    ///   theme chrome, CustomEditText.restoreDefaultChrome, had no caller and went
    ///   with that class on 2026-12-17.)
    /// - **Everything is in pixels.** `GradientDrawable` takes device pixels,
    ///   not dp, so a 1dp stroke on a 3x screen must be passed as 3. The
    ///   density comes from the display metrics, the same conversion
    ///   `AndroidBackend+CornerRadius.swift` does (`AndroidBackend.density`).
    ///
    /// The stroke colour is derived from the environment's foreground colour at
    /// a quarter opacity rather than being a fixed grey, so it follows dark
    /// mode and any `foregroundColor(_:)` in scope. `CustomButton.kt` uses a
    /// hard-coded adaptive grey for its button, which only handles the first of
    /// those two.
    ///
    /// Android 是五者中唯一完全沒有邊框屬性的。`EditText` 沒有 `hasFrame`（Gtk）、沒有
    /// `borderThickness`（WinUI）、沒有 `bezelStyle`（AppKit），也沒有 `borderStyle`（UIKit）
    /// ——一個 `View` 的外框**就是**它的背景 `Drawable`，而平台外觀則是主題提供的一個 drawable。
    /// 因此帶邊框的外形是被「建造」而非「挑選」出來的，使用 `GradientDrawable`；本 backend 自己的
    /// `CustomButton.kt` 為帶邊框按鈕所做的正是同一件事（`borderedBackground`）。
    ///
    /// 「背景即邊框」帶來兩項後果，而兩者都很容易弄錯：
    ///
    /// - **padding 會跟著一起走。** 在 Android 上，背景 `Drawable` 會提供 `View` 的 padding，因此
    ///   替換背景也會悄悄改變文字的內縮。此處每一個分支都明確設定 padding;`.automatic` 即 `.plain`:沒有背景、
    ///   沒有 padding。(存下的主題外框 CustomEditText.restoreDefaultChrome 沒有呼叫者，2026-12-17 隨該類別
    ///   一併移除。)
    /// - **一切都以像素計。** `GradientDrawable` 收的是裝置像素而非 dp，因此 1dp 的描邊在 3 倍螢幕
    ///   上必須以 3 傳入。density 取自 display metrics，與
    ///   `AndroidBackend+CornerRadius.swift` 所做的換算(`AndroidBackend.density`)相同。
    ///
    /// 描邊顏色由 environment 的前景色以四分之一不透明度導出，而非固定的灰色，如此便能跟隨深色模式
    /// 以及作用範圍內任何的 `foregroundColor(_:)`。`CustomButton.kt` 為其按鈕使用的是寫死的自適應
    /// 灰，那只處理了上述兩者中的第一項。
    /// The style last applied to each field. 每個欄位上次套用的樣式。
    @MainActor static let textFieldStyles = LastSet<String>()
    @MainActor static var relayoutPending = false

    /// Lays every window out again, as a size change does.
    /// 讓每個視窗重新排版，如同尺寸改變時一樣。
    func requestRelayout() {
        // One pass for however many fields ask in the same commit.
        // 同一次 commit 裡不論多少欄位要求，都只排一次。
        if Self.relayoutPending { return }
        Self.relayoutPending = true
        runInMainThread { [self] in
            Self.relayoutPending = false
            for window in Self.windows.compactMap(\.window) {
                window.resizeHandler?(size(ofWindow: window))
            }
        }
    }

    private func apply(
        _ style: BackendTextFieldStyle,
        to textField: SwiftEditText,
        // The widget the core holds: `as` makes a new wrapper per call, which a `LastSet` cannot key on.
        key: AnyObject,
        in environment: EnvironmentValues
    ) {
        // Once per style and scheme: the arms below build drawables and set
        // padding. 每種樣式與配色只做一次：下面的分支會建立 drawable 並設定 padding。
        let styleKey = "\(style)|\(environment.colorScheme)"
        let previous = Self.textFieldStyles.value(for: key)
        if previous == styleKey { return }
        Self.textFieldStyles.set(styleKey, for: key)
        // A bordered field is taller than a plain one, and the core measured
        // this field (computeLayout) before this ran (commit): without another
        // layout P36's rounded field kept the plain 24 dp and its border cut
        // through the text (2026-10-10). UIKitBackend got one by chance.
        // The first application too: the font is set in the same commit, so a
        // plain field was measured with the theme's font (24 dp, not 20 dp).
        // 第一次套用也要：字型在同一次 commit 才設定，所以無框欄位是用主題的字型量的(24 dp 而非 20 dp)。
        // 有框的欄位比無框的高，而核心在這裡執行(commit)之前就量了這個欄位(computeLayout):少了再一次排版,
        // P36 的圓角欄位維持無框的 24 dp,框線切過文字(2026-10-10)。UIKitBackend 碰巧有得到一次。
        let isBordered = style == .roundedBorder || style == .squareBorder
        let wasBordered = previous.map {
            $0.hasPrefix("\(BackendTextFieldStyle.roundedBorder)|")
                || $0.hasPrefix("\(BackendTextFieldStyle.squareBorder)|")
        } ?? false
        defer {
            if previous == nil || isBordered != wasBordered { requestRelayout() }
        }
        switch style {
            // `.automatic` as `.plain`, as UIKitBackend maps both to
            // `UITextField.BorderStyle.none`: an unstyled field on iOS has no
            // border, and Android's theme underline with its inset put P31's
            // field 4 dp right of iOS's and pushed the rows below it down
            // (2026-10-10).
            // `.automatic` 與 `.plain` 相同，如同 UIKitBackend 把兩者都對應到 `UITextField.BorderStyle.none`:
            // iOS 上未加樣式的欄位沒有框線，而 Android 主題的底線與它的內縮讓 P31 的欄位比 iOS 右移 4 dp,
            // 並把下方的列往下推(2026-10-10)。
            case .automatic, .plain:
                // The same pair `createTextEditor` uses, and for the same
                // reason: with no background there is no drawable to supply an
                // inset, and the theme's leftover padding would read as a
                // stray indent.
                // 與 `createTextEditor` 所用的是同一對，理由也相同：沒有背景就沒有 drawable 來提供
                // 內縮，而主題殘留的 padding 會看起來像一段莫名的縮排。
                textField.setBackground(nil)
                textField.setPadding(0, 0, 0, 0)
                // And no minimum height: the theme's 48 dp kept a strip of empty
                // field under the text (P31). 也不設最小高度：主題的 48 dp 讓文字底下留著一段空白欄位(P31)。
                textField.setMinHeight(0)
                textField.setMinimumHeight(0)
            case .roundedBorder, .squareBorder:
                let density = AndroidBackend.density { textField.getResources().getDisplayMetrics().density }

                var strokeColor = environment.suggestedForegroundColor
                    .resolve(in: environment)
                strokeColor.opacity *= 0.25

                // No `setShape(RECTANGLE)`: `GradientDrawable`'s own default
                // shape is `RECTANGLE`, so the call would be a `JavaClass`
                // lookup and a JNI round trip per update to assert the status
                // quo. `CustomButton.kt` sets it because it is written in
                // Kotlin, where it costs a field write.
                //
                // 不呼叫 `setShape(RECTANGLE)`：`GradientDrawable` 自身的預設形狀就是 `RECTANGLE`，
                // 因此該呼叫只會是每次更新多一次 `JavaClass` 查找與一趟 JNI 往返，去主張現狀。
                // `CustomButton.kt` 之所以會設定它，是因為它是用 Kotlin 寫的，在那裡代價僅是一次
                // 欄位寫入。
                let background = GradientDrawable(environment: Self.env)
                background.setStroke(
                    Int32(density.rounded()),
                    strokeColor.asColorInt()
                )
                background.setCornerRadius(style == .roundedBorder ? 4 * density : 0)

                textField.setBackground(background)
                let horizontal = Int32((8 * density).rounded())
                let vertical = Int32((6 * density).rounded())
                textField.setPadding(horizontal, vertical, horizontal, vertical)
        }
    }

    public func setContent(ofTextField textField: Widget, to content: String) {
        let textField = textField.as(SwiftEditText.self)!
        textField.hooksObject(as: TextInputHooks.self)!.setText(textField, content)
    }

    public func getContent(ofTextField textField: Widget) -> String {
        let textField = textField.as(AndroidKit.TextView.self)!
        return textField.getText().toString()
    }

    public func createSecureField() -> Widget {
        makeTextInput(isSecure: true)
    }

    public func updateSecureField(
        _ secureField: Widget,
        placeholder: String,
        environment: EnvironmentValues,
        onChange: @escaping (String) -> Void,
        onSubmit: @escaping () -> Void
    ) {
        updateTextField(
            secureField,
            placeholder: placeholder,
            environment: environment,
            onChange: onChange,
            onSubmit: onSubmit
        )
    }

    public func setContent(ofSecureField secureField: Widget, to content: String) {
        setContent(ofTextField: secureField, to: content)
    }

    public func getContent(ofSecureField secureField: Widget) -> String {
        getContent(ofTextField: secureField)
    }

    public func createTextEditor() -> Widget {
        makeTextInput(isSecure: false)
    }

    public func updateTextEditor(
        _ textEditor: Widget,
        environment: EnvironmentValues,
        onChange: @escaping (String) -> Void
    ) {
        updateTextField(
            textEditor.as(SwiftEditText.self)!,
            placeholder: "",
            environment: environment,
            onChange: onChange,
            onSubmit: nil,
            isMultiline: true
        )
    }

    public func setContent(ofTextEditor textEditor: Widget, to content: String) {
        setContent(ofTextField: textEditor, to: content)
    }

    public func getContent(ofTextEditor textEditor: Widget) -> String {
        getContent(ofTextField: textEditor)
    }
}

@JavaClass("android.text.InputType")
class InputType: JavaObject {
}

extension JavaClass where JavaClass_T == InputType {
    @JavaStaticField(isFinal: true)
    var TYPE_CLASS_NUMBER: Int32

    @JavaStaticField(isFinal: true)
    var TYPE_CLASS_PHONE: Int32

    @JavaStaticField(isFinal: true)
    var TYPE_CLASS_TEXT: Int32

    @JavaStaticField(isFinal: true)
    var TYPE_NUMBER_FLAG_DECIMAL: Int32

    @JavaStaticField(isFinal: true)
    var TYPE_NUMBER_FLAG_SIGNED: Int32

    @JavaStaticField(isFinal: true)
    var TYPE_NUMBER_VARIATION_NORMAL: Int32

    @JavaStaticField(isFinal: true)
    var TYPE_TEXT_FLAG_MULTI_LINE: Int32

    @JavaStaticField(isFinal: true)
    var TYPE_TEXT_VARIATION_EMAIL_ADDRESS: Int32

    @JavaStaticField(isFinal: true)
    var TYPE_TEXT_VARIATION_NORMAL: Int32

    @JavaStaticField(isFinal: true)
    var TYPE_TEXT_VARIATION_PERSON_NAME: Int32

    @JavaStaticField(isFinal: true)
    var TYPE_TEXT_VARIATION_URI: Int32
}

// swiftlint:disable force_try
extension TextContentType {
    public func toInputType(isMultiline: Bool) -> Int32 {
        let inputType = try! JavaClass<InputType>()

        var type: Int32 = 0
        switch self {
            case .text:
                type |= inputType.TYPE_CLASS_TEXT
                type |= inputType.TYPE_TEXT_VARIATION_NORMAL
                if isMultiline {
                    type |= inputType.TYPE_TEXT_FLAG_MULTI_LINE
                }
            case .digits:
                type |= inputType.TYPE_CLASS_NUMBER
                type |= inputType.TYPE_NUMBER_VARIATION_NORMAL
            case .url:
                type |= inputType.TYPE_CLASS_TEXT
                type |= inputType.TYPE_TEXT_VARIATION_URI
                if isMultiline {
                    type |= inputType.TYPE_TEXT_FLAG_MULTI_LINE
                }
            case .phoneNumber:
                type |= inputType.TYPE_CLASS_PHONE
            case .name:
                type |= inputType.TYPE_CLASS_TEXT
                type |= inputType.TYPE_TEXT_VARIATION_PERSON_NAME
                if isMultiline {
                    type |= inputType.TYPE_TEXT_FLAG_MULTI_LINE
                }
            case .decimal(let signed):
                type |= inputType.TYPE_CLASS_NUMBER
                type |= inputType.TYPE_NUMBER_FLAG_DECIMAL
                type |= inputType.TYPE_NUMBER_VARIATION_NORMAL
                if signed {
                    type |= inputType.TYPE_NUMBER_FLAG_SIGNED
                }
            case .emailAddress:
                type |= inputType.TYPE_CLASS_TEXT
                type |= inputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS
                if isMultiline {
                    type |= inputType.TYPE_TEXT_FLAG_MULTI_LINE
                }
        }
        return type
    }
}
// swiftlint:enable force_try
