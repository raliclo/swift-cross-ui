@_spi(Backends) import SwiftCrossUI
import UIKit

final class ButtonWidget: WrapperWidget<UIButton> {
    private let event: UIControl.Event

    var onTap: (() -> Void)? {
        didSet {
            if oldValue == nil {
                child.addTarget(self, action: #selector(buttonTapped), for: event)
            }
        }
    }

    @objc
    func buttonTapped() {
        onTap?()
    }

    init() {
        #if os(tvOS)
            event = .primaryActionTriggered
        #else
            event = .touchUpInside
        #endif
        super.init(child: UIButton(type: .system))
    }
}

final class TextFieldWidget: WrapperWidget<UITextField>, UITextFieldDelegate, KeyboardAvoidingWidget {
    var ignoresKeyboard = false
    var onChange: ((String) -> Void)?
    var onSubmit: (() -> Void)?

    @objc
    func textChanged() {
        onChange?(child.text ?? "")
    }

    init() {
        super.init(child: UITextField())

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(textChanged),
            name: UITextField.textDidChangeNotification,
            object: child
        )
        child.delegate = self
    }

    // Refused inside `.focusDisabled` (UIKitBackend+FocusEffects.swift): a tap,
    // `.focused` and Tab all begin editing through here.
    // 在 `.focusDisabled` 之內拒絕(UIKitBackend+FocusEffects.swift):點按、`.focused` 與 Tab 都經由這裡開始編輯。
    func textFieldShouldBeginEditing(_ field: UITextField) -> Bool {
        !UIKitFocusMarks.excludes(field)
    }

    func textFieldShouldReturn(_: UITextField) -> Bool {
        onSubmit?()
        return false
    }
}

class TextEditorWidget: WrapperWidget<UITextView>, UITextViewDelegate, KeyboardAvoidingWidget {
    var ignoresKeyboard = false
    var onChange: ((String) -> Void)?
    var isEditable: Bool = true {
        didSet {
            #if os(tvOS)
                if !isEditable {
                    child.resignFirstResponder()
                }
            #else
                child.isEditable = isEditable
            #endif
        }
    }

    init(textView: UITextView = UITextView()) {
        super.init(child: textView)
        child.delegate = self
    }

    func textViewDidChange(_: UITextView) {
        onChange?(child.text ?? "")
    }

    func textViewShouldBeginEditing(_: UITextView) -> Bool {
        return isEditable && !UIKitFocusMarks.excludes(child)
    }
}

#if os(tvOS)
    final class SwitchWidget: WrapperWidget<UISegmentedControl> {
        var onChange: ((Bool) -> Void)?

        @objc
        func switchFlipped() {
            onChange?(child.selectedSegmentIndex == 1)
        }

        init() {
            // TODO: localization?
            super.init(
                child: UISegmentedControl(items: [
                    "OFF" as NSString,
                    "ON" as NSString,
                ])
            )

            child.addTarget(self, action: #selector(switchFlipped), for: .valueChanged)
        }

        func setOn(_ on: Bool) {
            child.selectedSegmentIndex = on ? 1 : 0
        }

        /// The selected ("ON" or "OFF") segment in the tint; nil is the default.
        /// 選取的區段用 tint;nil 是預設。
        func setTint(_ tint: UIColor?) {
            child.selectedSegmentTintColor = tint
        }
    }
#else
    final class SwitchWidget: WrapperWidget<UISwitch> {
        var onChange: ((Bool) -> Void)?

        @objc
        func switchFlipped() {
            onChange?(child.isOn)
        }

        init() {
            super.init(child: UISwitch())

            // On iOS 14 and later, UISwitch can be either a switch or a checkbox (and I believe
            // it's a checkbox by default on Mac Catalyst). We have no control over this on
            // iOS 13, but when possible, prefer a switch.
            if #available(iOS 14, macCatalyst 14, *) {
                child.preferredStyle = .sliding
            }

            child.addTarget(self, action: #selector(switchFlipped), for: .valueChanged)
        }

        func setOn(_ on: Bool) {
            child.setOn(on, animated: true)
        }

        /// The on track in the tint; nil gives UISwitch's green back.
        /// 開啟的軌道用 tint;nil 還原 UISwitch 的綠色。
        func setTint(_ tint: UIColor?) {
            child.onTintColor = tint
        }
    }
#endif

final class TappableWidget: ContainerWidget, UIGestureRecognizerDelegate {
    private var tapGestureRecognizer: UITapGestureRecognizer?
    private var longPressGestureRecognizer: UILongPressGestureRecognizer?

    var onTap: (() -> Void)? {
        didSet {
            if onTap != nil && tapGestureRecognizer == nil {
                let gestureRecognizer = UITapGestureRecognizer(
                    target: self,
                    action: #selector(viewTouched)
                )
                child.view.addGestureRecognizer(gestureRecognizer)
                gestureRecognizer.delegate = self
                self.tapGestureRecognizer = gestureRecognizer
            } else if onTap == nil, let tapGestureRecognizer {
                child.view.removeGestureRecognizer(tapGestureRecognizer)
                self.tapGestureRecognizer = nil
            }
        }
    }

    var onLongPress: (() -> Void)? {
        didSet {
            if onLongPress != nil && longPressGestureRecognizer == nil {
                let gestureRecognizer = UILongPressGestureRecognizer(
                    target: self,
                    action: #selector(viewLongPressed(sender:))
                )
                child.view.addGestureRecognizer(gestureRecognizer)
                self.longPressGestureRecognizer = gestureRecognizer
            } else if onLongPress == nil, let longPressGestureRecognizer {
                child.view.removeGestureRecognizer(longPressGestureRecognizer)
                self.longPressGestureRecognizer = nil
            }
        }
    }

    @objc
    func viewTouched() {
        onTap?()
    }

    @objc
    func viewLongPressed(sender: UILongPressGestureRecognizer) {
        // GTK emits the event once as soon as the gesture is recognized.
        // UIKit reports `.began`, `.changed` for each move while held, then
        // `.ended`; only `.began` is the long press.
        // GTK 在辨識成立時發出一次。UIKit 報 `.began`、按住移動時每次 `.changed`、最後 `.ended`;只有 `.began` 是長按。
        if sender.state == .began {
            onLongPress?()
        }
    }

    // With both handlers (onTapAndLongPressGesture) the tap waits for the long
    // press to fail, so a held press is not also a tap. A delegate rather than
    // `require(toFail:)`, which cannot be undone when a handler goes away.
    // 兩個 handler 都在時(onTapAndLongPressGesture),點按要等長按失敗，所以按住不放不會同時是點按。用委派而非
    // `require(toFail:)`,因為後者在 handler 移除時無法撤銷。
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer === tapGestureRecognizer && otherGestureRecognizer === longPressGestureRecognizer
    }

    // A touch outside a content shape -- on this wrapper or on the content the
    // recogniser is attached to -- is not a tap. `BaseViewWidget.hitTest` already
    // passes such a touch through; this covers content whose view is not one.
    // content shape 之外的觸控——無論是在本包裝層上，或在辨識器所附著的內容上——都不是點按。
    // `BaseViewWidget.hitTest` 已會讓這種觸控穿透；此處涵蓋 view 不是 BaseViewWidget 的內容。
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldReceive touch: UITouch
    ) -> Bool {
        !UIKitContentShapes.excludes(touch.location(in: child.view), of: child.view)
            && !UIKitContentShapes.excludes(touch.location(in: view), of: view)
    }
}

#if !os(tvOS)
    final class HoverableWidget: ContainerWidget {
        private var hoverGestureRecognizer: UIHoverGestureRecognizer?

        var hoverChangesHandler: ((Bool) -> Void)? {
            didSet {
                if hoverChangesHandler != nil && hoverGestureRecognizer == nil {
                    let gestureRecognizer = UIHoverGestureRecognizer(
                        target: self,
                        action: #selector(hoveringChanged(_:))
                    )
                    child.view.addGestureRecognizer(gestureRecognizer)
                    self.hoverGestureRecognizer = gestureRecognizer
                } else if hoverChangesHandler == nil, let hoverGestureRecognizer {
                    child.view.removeGestureRecognizer(hoverGestureRecognizer)
                    self.hoverGestureRecognizer = nil
                }
            }
        }

        // A hover the system cancels (the pointer leaves the app, a gesture takes
        // over) ends it as surely as `.ended` does, so it reports false too.
        // 被系統取消的懸停(指標離開 app、被別的手勢接手)與 `.ended` 一樣結束了懸停，因此同樣回報 false。
        //
        // While the recogniser runs, every move is checked against the content
        // shape of this wrapper and of anything above it, so the pointer is
        // inside only where the shape is: a move from the shape to a corner of
        // the frame reports false, and back reports true.
        // 辨識器執行期間，每次移動都會對照本包裝層及其上任何東西的 content shape,因此只有在形狀之內才算
        // 在內：從形狀移到 frame 的角落回報 false,移回來回報 true。
        private var isInside = false

        @objc
        func hoveringChanged(_ recognizer: UIHoverGestureRecognizer) {
            switch recognizer.state {
                case .began, .changed:
                    let inside = !UIKitContentShapes.excludes(
                        recognizer.location(in: view), from: view)
                    guard inside != isInside else { return }
                    isInside = inside
                    hoverChangesHandler?(inside)
                case .ended, .cancelled, .failed:
                    guard isInside else { return }
                    isInside = false
                    hoverChangesHandler?(false)
                default: break
            }
        }
    }
#endif

@available(tvOS, unavailable)
final class SliderWidget: WrapperWidget<UISlider> {
    var onChange: ((Double) -> Void)?
    /// Called with `true` when a drag begins and `false` when it ends.
    ///
    /// `UISlider` reports both directly as control events, so nothing here has
    /// to infer a boundary from the value: `.touchDown` begins, and the three
    /// ways a touch can finish -- inside, outside, cancelled -- all end it. The
    /// third matters on a phone, where a system gesture can take the touch away
    /// mid-drag; without it the slider would stay "being edited" forever.
    ///
    /// 在拖曳開始時以 `true` 呼叫、結束時以 `false` 呼叫。
    ///
    /// `UISlider` 以控制事件直接回報兩者，因此此處不需要從數值去推斷界線：`.touchDown` 是開始，
    /// 而一次觸控結束的三種方式——在內放開、在外放開、被取消——都算結束。第三種在手機上很重要：
    /// 系統手勢可能在拖曳途中把該次觸控收走，少了它，這個滑桿會永遠停在「正在被編輯」的狀態。
    var onEditingChanged: ((Bool) -> Void)?

    @objc
    func editingBegan() {
        onEditingChanged?(true)
    }

    @objc
    func editingEnded() {
        onEditingChanged?(false)
    }

    private var _decimalPlaces = 17
    var decimalPlaces: Int {
        get { _decimalPlaces }
        set {
            _decimalPlaces = max(0, min(newValue, 17))
        }
    }

    @objc
    func sliderMoved() {
        onChange?(
            (Double(child.value) * pow(10.0, Double(decimalPlaces)))
                .rounded(.toNearestOrEven)
                / pow(10.0, Double(decimalPlaces))
        )
    }

    init() {
        super.init(child: UISlider())
        child.addTarget(self, action: #selector(sliderMoved), for: .valueChanged)
        child.addTarget(self, action: #selector(editingBegan), for: .touchDown)
        child.addTarget(
            self,
            action: #selector(editingEnded),
            for: [.touchUpInside, .touchUpOutside, .touchCancel]
        )
    }
}

@available(tvOS, unavailable)
final class DatePickerWidget: WrapperWidget<UIDatePicker> {
    var onChange: ((Date) -> Void)? {
        didSet {
            if oldValue == nil {
                child.addTarget(self, action: #selector(dateChanged), for: .valueChanged)
            }
        }
    }

    @objc
    func dateChanged(sender: UIDatePicker) {
        onChange?(sender.date)
    }

    override var intrinsicContentSize: CGSize {
        return child.sizeThatFits(UIView.layoutFittingCompressedSize)
    }
}

extension UIKitBackend {
    public func createSimpleButton() -> Widget {
        ButtonWidget()
    }

    /// Takes the `UIButton`, not the wrapper, so a toggle can share it.
    ///
    /// `ToggleWidget` is a `WrapperWidget<UIButton>` too but not a
    /// `ButtonWidget`, and the title logic below -- the tvOS branch in
    /// particular -- is worth having in one place rather than two.
    /// 接受 `UIButton` 而非 wrapper，好讓 toggle 也能共用。
    ///
    /// `ToggleWidget` 同樣是 `WrapperWidget<UIButton>`，但並非 `ButtonWidget`；而下方的標題處理
    /// 邏輯——尤其是 tvOS 那一支——值得只存在一處，而非兩處。
    func setSimpleButtonTitle(
        _ buttonWidget: ButtonWidget,
        _ label: String,
        environment: EnvironmentValues
    ) {
        setButtonTitle(buttonWidget.child, label, environment: environment)
    }

    func setButtonTitle(
        _ button: UIButton,
        _ label: String,
        environment: EnvironmentValues
    ) {
        // tvOS's buttons change foreground color when focused. If we set an
        // attributed string for `.normal` we also have to set another for
        // `.focused` with a colour that's readable on a white background.
        // However, with that approach the label's color animates too slowly
        // and all round looks quite sloppy. Therefore, it's safest to just
        // ignore foreground color for buttons on tvOS until we have a better
        // solution.
        #if os(tvOS)
            button.setTitle(label, for: .normal)
        #else
            button.setAttributedTitle(
                UIKitBackend.attributedString(
                    text: label,
                    environment: environment,
                    // Handle Mac Catalyst; on a phone the title is in the tint, else .link.
                    // 處理 Mac Catalyst;手機上標題用 tint,否則 .link。
                    defaultForegroundColor: deviceClass == .desktop
                        ? .label : environment.tint?.resolve(in: environment).uiColor ?? .link
                ),
                for: .normal
            )
        #endif
    }

    public func updateSimpleButton(
        _ button: Widget,
        label: String,
        environment: EnvironmentValues,
        action: @escaping () -> Void
    ) {
        let buttonWidget = button as! ButtonWidget

        setSimpleButtonTitle(buttonWidget, label, environment: environment)

        buttonWidget.onTap = action
        buttonWidget.child.isEnabled = environment.isEnabled
    }

    public func createTextField() -> Widget {
        TextFieldWidget()
    }

    public func updateTextField(
        _ textField: Widget,
        placeholder: String,
        environment: EnvironmentValues,
        onChange: @escaping (String) -> Void,
        onSubmit: @escaping () -> Void
    ) {
        let textFieldWidget = textField as! TextFieldWidget

        textFieldWidget.child.isEnabled = environment.isEnabled
        textFieldWidget.child.placeholder = placeholder
        textFieldWidget.child.font = environment.resolvedFont.uiFont
        textFieldWidget.child.textColor = UIKitBackend.resolvedForegroundColor(environment)
        textFieldWidget.onChange = onChange
        textFieldWidget.onSubmit = onSubmit

        let (keyboardType, contentType) = splitTextContentType(environment.textContentType)
        if environment.keyboardType == nil {
            textFieldWidget.child.keyboardType = keyboardType
        }
        textFieldWidget.child.textContentType = contentType
        Self.updateKeyboardTraits(
            of: textFieldWidget.child, in: textFieldWidget, environment: environment
        )

        // UIKit names all four shapes on one property, so there is nothing to
        // synthesise -- see `Self.borderStyle(for:)`. Assigned unconditionally
        // rather than only on change, matching every other line in this
        // function; `borderStyle` is a plain stored property and setting it to
        // the value it already holds is not a relayout.
        //
        // UIKit 在單一屬性上為四種外形全部命名，因此沒有東西需要合成——見 `Self.borderStyle(for:)`。
        // 此處無條件指派，與本函式中其他每一行一致；`borderStyle` 是一個單純的儲存屬性，把它設成
        // 它已持有的值並不會觸發重新佈局。
        textFieldWidget.child.borderStyle = Self.borderStyle(
            for: environment.backendTextFieldStyle
        )

        #if os(iOS)
            if let updateToolbar = environment.updateToolbar {
                let toolbar =
                    (textFieldWidget.child.inputAccessoryView as? KeyboardToolbar)
                        ?? KeyboardToolbar()
                updateToolbar(toolbar, environment)
                textFieldWidget.child.inputAccessoryView = toolbar
            } else {
                textFieldWidget.child.inputAccessoryView = nil
            }
        #endif
    }

    /// Maps a ``BackendTextFieldStyle`` onto `UITextField.BorderStyle`.
    ///
    /// UIKit is the cheapest of the five to satisfy: `UITextField.BorderStyle`
    /// already enumerates exactly the shapes wanted, so this is a rename rather
    /// than an implementation. No layer work, no corner radius, no border
    /// width -- `layer.cornerRadius` and `layer.borderWidth` are used elsewhere
    /// in this backend (`UIKitBackend+Container.swift`, `RootScrollHost.swift`)
    /// and are deliberately not used here, because a hand-drawn border would
    /// not track Dynamic Type, dark mode or the system's own inset metrics the
    /// way `borderStyle` does.
    ///
    /// **`automatic` and `plain` both give `.none`, and that is correct rather
    /// than a gap.** A bare `UITextField` has `borderStyle == .none`, and a
    /// bare SwiftUI `TextField` on iOS shows no border either -- borderless
    /// *is* the platform convention here, which is what
    /// ``BackendTextFieldStyle/automatic`` promises to preserve. iOS is the
    /// mirror image of macOS, where `automatic` and `squareBorder` coincide
    /// instead.
    ///
    /// `squareBorder` is `.bezel` and not `.line`: `.line` draws a single rule
    /// under the text, which is an underline rather than a border, and would
    /// leave `squareBorder` looking like a different control from
    /// `roundedBorder` rather than the same one with different corners.
    ///
    /// UIKit 是五者中最省事的：`UITextField.BorderStyle` 本來就列舉了正好想要的那些外形，因此這裡
    /// 是一次改名而非一次實作。沒有 layer 的操作、沒有圓角半徑、沒有邊框寬度——`layer.cornerRadius`
    /// 與 `layer.borderWidth` 在本 backend 的其他地方有用到，但此處刻意不用，因為手繪的邊框不會像
    /// `borderStyle` 那樣跟隨 Dynamic Type、深色模式與系統自身的內縮度量。
    ///
    /// **`automatic` 與 `plain` 同樣得到 `.none`，這是正確的，而不是一個缺口。** 一個未加設定的
    /// `UITextField` 其 `borderStyle` 就是 `.none`，而 iOS 上未加修飾的 SwiftUI `TextField` 同樣不
    /// 顯示邊框——無邊框**就是**此處的平台慣例，而那正是 ``BackendTextFieldStyle/automatic`` 承諾要
    /// 保留的東西。iOS 是 macOS 的鏡像，後者則是 `automatic` 與 `squareBorder` 重合。
    ///
    /// `squareBorder` 對應 `.bezel` 而非 `.line`：`.line` 只在文字下方畫一條線，那是底線而非邊框，
    /// 會讓 `squareBorder` 看起來像是與 `roundedBorder` 不同的控制項，而不是同一個控制項換了轉角。
    static func borderStyle(
        for style: BackendTextFieldStyle
    ) -> UITextField.BorderStyle {
        switch style {
            case .automatic, .plain:
                .none
            case .roundedBorder:
                .roundedRect
            case .squareBorder:
                .bezel
        }
    }

    public func setContent(ofTextField textField: Widget, to content: String) {
        (textField as! TextFieldWidget).child.text = content
    }

    public func getContent(ofTextField textField: Widget) -> String {
        (textField as! TextFieldWidget).child.text ?? ""
    }

    public func createSecureField() -> Widget {
        let textField = TextFieldWidget()
        textField.child.isSecureTextEntry = true
        return textField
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
        let widget = TextEditorWidget()
        configureTextEditor(widget)
        return widget
    }

    func configureTextEditor(_ widget: TextEditorWidget) {
        widget.child.backgroundColor = .clear
        widget.child.textContainer.lineFragmentPadding = 0
        widget.child.textContainerInset = .zero
    }

    public func updateTextEditor(
        _ textEditor: Widget,
        environment: EnvironmentValues,
        onChange: @escaping (String) -> Void
    ) {
        let textEditorWidget = textEditor as! TextEditorWidget

        textEditorWidget.child.font = environment.resolvedFont.uiFont
        textEditorWidget.child.textColor = UIKitBackend.resolvedForegroundColor(environment)
        textEditorWidget.onChange = onChange
        applyTextEditorEnvironment(environment, to: textEditorWidget)
    }

    /// All of the environment but the font and colour of the text. / 環境中除文字的字型與顏色以外的部分。
    func applyTextEditorEnvironment(_ environment: EnvironmentValues, to textEditorWidget: TextEditorWidget) {
        textEditorWidget.isEditable = environment.isEnabled

        let (keyboardType, contentType) = splitTextContentType(environment.textContentType)
        if environment.keyboardType == nil {
            textEditorWidget.child.keyboardType = keyboardType
        }
        textEditorWidget.child.textContentType = contentType
        Self.updateKeyboardTraits(
            of: textEditorWidget.child, in: textEditorWidget, environment: environment
        )

        #if os(iOS)
            if let updateToolbar = environment.updateToolbar {
                let toolbar =
                    (textEditorWidget.child.inputAccessoryView as? KeyboardToolbar)
                        ?? KeyboardToolbar()
                updateToolbar(toolbar, environment)
                textEditorWidget.child.inputAccessoryView = toolbar
            } else {
                textEditorWidget.child.inputAccessoryView = nil
            }

            textEditorWidget.child.alwaysBounceVertical =
                environment.scrollDismissesKeyboardMode != .never
            textEditorWidget.child.keyboardDismissMode =
                switch environment.scrollDismissesKeyboardMode {
                    case .automatic:
                        textEditorWidget.child.inputAccessoryView == nil
                            ? .interactive : .interactiveWithAccessory
                    case .immediately:
                        textEditorWidget.child.inputAccessoryView == nil
                            ? .onDrag : .onDragWithAccessory
                    case .interactively:
                        textEditorWidget.child.inputAccessoryView == nil
                            ? .interactive : .interactiveWithAccessory
                    case .never:
                        .none
                }
        #endif
    }

    public func setContent(ofTextEditor textEditor: Widget, to content: String) {
        let textEditorWidget = textEditor as! TextEditorWidget
        textEditorWidget.child.text = content
    }

    public func getContent(ofTextEditor textEditor: Widget) -> String {
        let textEditorWidget = textEditor as! TextEditorWidget
        return textEditorWidget.child.text ?? ""
    }

    // Splits a SwiftCrossUI TextContentType into a UIKit keyboard type and
    // text content type.
    private func splitTextContentType(
        _ textContentType: TextContentType
    ) -> (UIKeyboardType, UITextContentType?) {
        switch textContentType {
            case .text:
                return (.default, nil)
            case .digits(ascii: false):
                return (.numberPad, nil)
            case .digits(ascii: true):
                return (.asciiCapableNumberPad, nil)
            case .url:
                return (.URL, .URL)
            case .phoneNumber:
                return (.phonePad, .telephoneNumber)
            case .name:
                return (.namePhonePad, .name)
            case .decimal(signed: false):
                return (.decimalPad, nil)
            case .decimal(signed: true):
                return (.numbersAndPunctuation, nil)
            case .emailAddress:
                return (.emailAddress, .emailAddress)
        }
    }

    public func createSwitch() -> Widget {
        SwitchWidget()
    }

    public func updateSwitch(
        _ switchWidget: Widget,
        environment: EnvironmentValues,
        onChange: @escaping (Bool) -> Void
    ) {
        let wrapper = switchWidget as! SwitchWidget
        wrapper.onChange = onChange
        wrapper.child.isEnabled = environment.isEnabled
        wrapper.setTint(environment.tint?.resolve(in: environment).uiColor)
    }

    public func setState(ofSwitch switchWidget: Widget, to state: Bool) {
        let wrapper = switchWidget as! SwitchWidget
        wrapper.setOn(state)
    }

    #if os(iOS) || os(visionOS) || targetEnvironment(macCatalyst)
        public func createSlider() -> Widget {
            SliderWidget()
        }

        public func updateSlider(
            _ slider: Widget,
            minimum: Double,
            maximum: Double,
            decimalPlaces: Int,
            environment: EnvironmentValues,
            onChange: @escaping (Double) -> Void,
            onEditingChanged: @escaping (Bool) -> Void
        ) {
            let sliderWidget = slider as! SliderWidget
            sliderWidget.child.minimumValue = Float(minimum)
            sliderWidget.child.maximumValue = Float(maximum)
            sliderWidget.child.isEnabled = environment.isEnabled
            sliderWidget.onChange = onChange
            sliderWidget.onEditingChanged = onEditingChanged
            sliderWidget.decimalPlaces = decimalPlaces
            // The filled (minimum) track in the tint; nil is UISlider's own.
            // 已填滿(最小值側)的軌道用 tint;nil 是 UISlider 自己的顏色。
            sliderWidget.child.minimumTrackTintColor = environment.tint?
                .resolve(in: environment).uiColor
        }

        public func setValue(ofSlider slider: Widget, to value: Double) {
            let sliderWidget = slider as! SliderWidget
            sliderWidget.child.setValue(Float(value), animated: true)
        }
    #else
        public func createSlider() -> Widget {
            fatalError("\(Self.self): \(#function) not implemented")
        }

        public func updateSlider(
            _ slider: Widget,
            minimum: Double,
            maximum: Double,
            decimalPlaces: Int,
            environment: EnvironmentValues,
            onChange: @escaping (Double) -> Void,
            onEditingChanged: @escaping (Bool) -> Void
        ) {
            fatalError("\(Self.self): \(#function) not implemented")
        }

        public func setValue(ofSlider slider: Widget, to value: Double) {
            fatalError("\(Self.self): \(#function) not implemented")
        }
    #endif
}

extension UIKitBackend: BackendFeatures.TapGestures {
    public func createTapGestureTarget(wrapping child: Widget, gesture _: TapGesture) -> Widget {
        TappableWidget(child: child)
    }

    public func updateTapGestureTarget(
        _ tapGestureTarget: Widget,
        gesture: TapGesture,
        environment: EnvironmentValues,
        action: @escaping () -> Void
    ) {
        let wrapper = tapGestureTarget as! TappableWidget
        switch gesture.kind {
            case .primary:
                wrapper.onTap = environment.isEnabled ? action : {}
                wrapper.onLongPress = nil
            case .secondary, .longPress:
                wrapper.onTap = nil
                wrapper.onLongPress = environment.isEnabled ? action : {}
        }
    }
}

#if os(iOS) || os(visionOS) || targetEnvironment(macCatalyst)
    extension UIKitBackend: BackendFeatures.HoverGestures {
        public func createHoverTarget(wrapping child: Widget) -> Widget {
            HoverableWidget(child: child)
        }

        public func updateHoverTarget(
            _ hoverTarget: any WidgetProtocol,
            environment: EnvironmentValues,
            action: @escaping (Bool) -> Void
        ) {
            let wrapper = hoverTarget as! HoverableWidget
            wrapper.hoverChangesHandler = action
        }
    }

    extension UIKitBackend: BackendFeatures.DatePickers {
        public nonisolated var supportedDatePickerStyles: [BackendDatePickerStyle] {
            if #available(iOS 14, macCatalyst 14, *) {
                [.automatic, .graphical, .compact, .wheel]
            } else if #available(iOS 13.4, macCatalyst 13.4, *) {
                [.automatic, .compact, .wheel]
            } else {
                [.automatic]
            }
        }

        public func createDatePicker() -> Widget {
            DatePickerWidget()
        }

        public func updateDatePicker(
            _ datePicker: Widget,
            environment: EnvironmentValues,
            date: Date,
            range: ClosedRange<Date>,
            components: DatePickerComponents,
            onChange: @escaping (Date) -> Void
        ) {
            let datePickerWidget = datePicker as! DatePickerWidget

            datePickerWidget.child.date = date
            datePickerWidget.onChange = onChange

            datePickerWidget.child.isEnabled = environment.isEnabled
            datePickerWidget.child.calendar = environment.calendar
            // The region too: it decides the order of the wheel's columns, the text in
            // them and whether there is an AM/PM column. Left unset, a picker under
            // `.environment(\.locale, ...)` kept the device's region while
            // AndroidBackend's followed the environment (P90, 2026-10-10).
            // 地區也要：它決定滾輪欄位的順序、欄位裡的文字，以及有沒有上午／下午那一欄。不設的話,`.environment(\.locale, ...)`
            // 底下的 picker 仍是裝置的地區，而 AndroidBackend 的會跟著 environment(P90,2026-10-10)。
            datePickerWidget.child.locale = environment.locale
            datePickerWidget.child.timeZone = environment.timeZone
            datePickerWidget.child.minimumDate = range.lowerBound
            datePickerWidget.child.maximumDate = range.upperBound

            datePickerWidget.child.datePickerMode =
                switch components {
                    case [.date, .hourAndMinute]:
                        .dateAndTime
                    case .date:
                        .date
                    case .hourAndMinute:
                        .time
                    default:
                        // Crashing upon receiving [] is consistent with SwiftUI.
                        fatalError("Unexpected Components: \(components)")
                }

            if #available(iOS 13.4, macCatalyst 13.4, *) {
                switch environment.backendDatePickerStyle {
                    case .automatic:
                        datePickerWidget.child.preferredDatePickerStyle = .automatic
                    case .compact:
                        datePickerWidget.child.preferredDatePickerStyle = .compact
                    case .graphical:
                        guard #available(iOS 14, macCatalyst 14, *) else {
                            preconditionFailure(
                                "DatePickerStyle.graphical is only available on iOS 14 or newer"
                            )
                        }
                        datePickerWidget.child.preferredDatePickerStyle = .inline
                    case .wheel:
                        datePickerWidget.child.preferredDatePickerStyle = .wheels
                }
            }
        }
    }
#endif
