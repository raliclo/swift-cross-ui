import AndroidKit
@_spi(Backends) import SwiftCrossUI
import SwiftJava

// swiftlint:disable force_try

// implements BackendFeatures.Pickers
//
// Every style is a platform widget set up here; until 2026-12-17 four Kotlin subclasses did it
// (CustomRadioGroup, CustomSegmentedGroup, CustomSpinner, and CustomNumberPicker's update). Which
// style a widget is, and the menu's last reported row, live in a `PickerState` in the widget's tag.
// What remains in Kotlin is what runs per layout or per draw: the wheel's measure override
// (CustomNumberPicker.kt) and the menu's label adapter and chevrons (SpinnerLabelAdapter.kt).
//
// 每一種樣式都是在這裡設定的平台 widget;2026-12-17 之前由四個 Kotlin 子類別負責(CustomRadioGroup、
// CustomSegmentedGroup、CustomSpinner,以及 CustomNumberPicker 的 update)。widget 是哪一種樣式、選單上次回報的列，
// 存在 widget tag 中的 `PickerState`。留在 Kotlin 的是每次排版或繪製都會執行的：滾輪的 measure 覆寫
// (CustomNumberPicker.kt),以及選單的標籤 adapter 與箭頭(SpinnerLabelAdapter.kt)。
extension AndroidBackend {
    public var supportedPickerStyles: [BackendPickerStyle] {
        // `.segmented`: a horizontal RadioGroup styled in `updateSegmentedGroup`.
        // `.segmented`:在 `updateSegmentedGroup` 中樣式化的水平 RadioGroup。
        [.menu, .radioGroup, .wheel, .segmented]
    }

    public func createPicker(style: BackendPickerStyle) -> Widget {
        let widget: AndroidKit.View
        let pickerStyle: PickerState.Style
        switch style {
            case .radioGroup:
                widget = AndroidKit.RadioGroup(Self.activity, environment: Self.env).as(AndroidKit.View.self)!
                pickerStyle = .radioGroup
            case .menu:
                // MODE_DROPDOWN, as CustomSpinner asked for, then CustomSpinner's init: no
                // background, padding or minimum size (see SpinnerLabelAdapter.kt).
                // MODE_DROPDOWN,與 CustomSpinner 相同，接著是 CustomSpinner 的 init:沒有背景、內距與最小尺寸
                // (見 SpinnerLabelAdapter.kt)。
                let spinner = DropdownSpinner(Self.activity, Self.spinnerModeDropdown, environment: Self.env)
                    .as(AndroidKit.Spinner.self)!
                spinner.setBackground(nil)
                spinner.setPadding(0, 0, 0, 0)
                spinner.setMinimumHeight(0)
                spinner.setMinimumWidth(0)
                widget = spinner.as(AndroidKit.View.self)!
                pickerStyle = .menu
            case .wheel:
                let wheel = CustomNumberPicker(Self.activity, environment: Self.env)
                wheel.as(AndroidKit.NumberPicker.self)!.setMinValue(0)
                widget = wheel.as(AndroidKit.View.self)!
                pickerStyle = .wheel
            case .segmented:
                // A styled horizontal RadioGroup rather than Material's
                // MaterialButtonToggleGroup, which is a library this backend does
                // not link. 以樣式化的水平 RadioGroup 實作,而非 Material 的
                // MaterialButtonToggleGroup——那是本 backend 沒有連結的函式庫。
                let group = AndroidKit.RadioGroup(Self.activity, environment: Self.env)
                group.setOrientation(Self.linearLayoutHorizontal)
                widget = group.as(AndroidKit.View.self)!
                pickerStyle = .segmented
        }
        widget.setTag(SwiftObject(PickerState(style: pickerStyle), environment: Self.env).as(JavaObject.self))
        return widget
    }

    public func updatePicker(
        _ picker: Widget,
        options: [String],
        environment: EnvironmentValues,
        onChange: @escaping (Int?) -> Void
    ) {
        guard let state = PickerState.of(picker) else {
            // Logged, not fatal: one widget this backend did not create must not take
            // the whole app down. The picker keeps the options it last showed.
            // 記錄而非中止:一個不是本 backend 建立的 widget,不該拖垮整個 app。picker 保留它上次顯示的選項。
            log("picker: updatePicker on an unexpected widget \(picker.toString()); options not updated")
            return
        }
        // The listeners read the picker from their own arguments rather than capturing it: the
        // picker holds the listener, and a captured wrapper is a JNI global reference back to the
        // picker, so neither collector could ever free the pair.
        // listener 從自己的引數讀取 picker,而不是捕捉它:picker 持有 listener,而被捕捉的包裝物件是指回 picker 的 JNI
        // 全域參照，兩邊的回收機制都永遠釋放不了這一對。
        switch state.style {
            case .radioGroup, .segmented:
                let group = picker.as(AndroidKit.RadioGroup.self)!
                let textStyle = getTextStyle(from: environment)
                if state.style == .radioGroup {
                    updateRadioGroup(group, options: options, isEnabled: environment.isEnabled, textStyle: textStyle)
                } else {
                    updateSegmentedGroup(group, options: options, isEnabled: environment.isEnabled, textStyle: textStyle)
                }
                let listener = SwiftCallback(environment: Self.env) { event, args in
                    if event == .radioCheckedChange,
                        let group = args.first??.as(AndroidKit.RadioGroup.self)
                    {
                        let selectedOption = group.getCheckedRadioButtonId()
                        onChange(selectedOption < 0 ? nil : Int(selectedOption))
                    }
                    return nil
                }
                group.setOnCheckedChangeListener(listener.as(AndroidKit.RadioGroup.OnCheckedChangeListener.self))
            case .menu:
                let spinner = picker.as(AndroidKit.Spinner.self)!
                // The label colour as UIButtonPicker's; see tintedLabelEnvironment.
                // 標籤色與 UIButtonPicker 相同;見 tintedLabelEnvironment。
                let textStyle = getTextStyle(from: tintedLabelEnvironment(environment))
                let adapter = SpinnerLabelAdapter(
                    Self.activity,
                    options,
                    textStyle.color,
                    textStyle.fontSize,
                    textStyle.lineHeightPixels,
                    textStyle.typeface,
                    environment: Self.env
                )
                spinner.setAdapter(adapter.as(AndroidKit.SpinnerAdapter.self))
                let invalidPosition = Self.invalidPosition
                // A row is reported only when it differs from the last one, as CustomSpinner did:
                // "without this (and the check in onItemSelected), update() was being spammed,
                // making it impossible for the user to select anything."
                // 只在與上一列不同時回報，與 CustomSpinner 相同：少了這個檢查，update() 會被洗版，使用者根本選不了任何東西。
                let listener = SwiftCallback(environment: Self.env) { event, args in
                    let position: Int32
                    switch event {
                        case .itemSelected:
                            position = args.count > 2 ? args[2]?.as(JavaInteger.self)?.intValue() ?? invalidPosition : invalidPosition
                        case .nothingSelected:
                            position = invalidPosition
                        default:
                            return nil
                    }
                    if position != state.lastPosition {
                        let selected =
                            args.first??.as(AndroidKit.AdapterView.self)?.getSelectedItemPosition() ?? invalidPosition
                        onChange(selected == invalidPosition ? nil : Int(selected))
                    }
                    state.lastPosition = position
                    return nil
                }
                spinner.setOnItemSelectedListener(listener.as(AndroidKit.AdapterView.OnItemSelectedListener.self))
                spinner.setEnabled(environment.isEnabled)
            case .wheel:
                let wheel = picker.as(AndroidKit.NumberPicker.self)!
                // Row 0 is the empty "no selection" row. 第 0 列是空白的「未選取」列。
                wheel.setMaxValue(Int32(options.count))
                wheel.setDisplayedValues([""] + options)
                let listener = SwiftCallback(environment: Self.env) { event, args in
                    if event == .numberValueChange,
                        let wheel = args.first??.as(AndroidKit.NumberPicker.self)
                    {
                        let selectedOption = wheel.getValue()
                        onChange(selectedOption == 0 ? nil : Int(selectedOption - 1))
                    }
                    return nil
                }
                wheel.setOnValueChangedListener(listener.as(AndroidKit.NumberPicker.OnValueChangeListener.self))
                wheel.setEnabled(environment.isEnabled)
        }
    }

    public func setSelectedOption(ofPicker picker: Widget, to selectedOption: Int?) {
        guard let state = PickerState.of(picker) else {
            // Logged, not fatal: one widget this backend did not create must not take
            // the whole app down. The selection is left as it is.
            // 記錄而非中止:一個不是本 backend 建立的 widget,不該拖垮整個 app。選取狀態維持原樣。
            log("picker: setSelectedOption on an unexpected widget \(picker.toString()); left as it is")
            return
        }
        let index = Int32(selectedOption ?? -1)
        switch state.style {
            case .radioGroup:
                // Button ids are their indices (updateRadioGroup). 按鈕的 id 就是索引(updateRadioGroup)。
                let group = picker.as(AndroidKit.RadioGroup.self)!
                let oldIndex = group.getCheckedRadioButtonId()
                if oldIndex == index { return }
                if oldIndex >= 0 {
                    group.getChildAt(oldIndex)?.as(AndroidKit.CompoundButton.self)?.setChecked(false)
                }
                if index >= 0 {
                    group.getChildAt(index)?.as(AndroidKit.CompoundButton.self)?.setChecked(true)
                }
            case .segmented:
                let group = picker.as(AndroidKit.RadioGroup.self)!
                if group.getCheckedRadioButtonId() == index { return }
                if index >= 0 && index < group.getChildCount() {
                    group.check(index)
                } else {
                    group.clearCheck()
                }
            case .menu:
                let position = selectedOption.map { Int32($0) } ?? Self.invalidPosition
                picker.as(AndroidKit.Spinner.self)!.setSelection(position)
                state.lastPosition = position
            case .wheel:
                picker.as(AndroidKit.NumberPicker.self)!.setValue(selectedOption.map { Int32($0 + 1) } ?? 0)
        }
    }

    /// How a disabled option is dimmed. `setTextColor` with a plain colour replaces RadioButton's
    /// own colour state list, so a disabled group's labels stayed full black while iOS dims them
    /// (P74, 2026-10-04). Segments dim the same way.
    /// 停用選項的淡化方式。`setTextColor` 傳入單一顏色會取代 RadioButton 自己的顏色狀態清單，所以停用的群組標籤一直是
    /// 全黑，而 iOS 會淡化(P74,2026-10-04)。分段以同樣方式淡化。
    private static let disabledAlpha: Float = 0.4

    // Platform constants (stable since API 1): LinearLayout.HORIZONTAL, Spinner.MODE_DROPDOWN,
    // AdapterView.INVALID_POSITION, Gravity.CENTER. 平台常數(自 API 1 起不變)。
    private static let linearLayoutHorizontal: Int32 = 0
    private static let spinnerModeDropdown: Int32 = 1
    private static let invalidPosition: Int32 = -1
    private static let gravityCenter: Int32 = 17

    private func applyOptionText(
        _ button: AndroidKit.RadioButton,
        _ text: String,
        isEnabled: Bool,
        textStyle: TextStyle
    ) {
        let typedValue = try! JavaClass<AndroidKit.TypedValue>(environment: Self.env)
        button.setText(Self.charSequence(from: text))
        button.setEnabled(isEnabled)
        button.setTextColor(textStyle.color)
        button.setTextSize(typedValue.COMPLEX_UNIT_DIP, textStyle.fontSize)
        button.setLineHeight(textStyle.lineHeightPixels)
        button.setTypeface(textStyle.typeface)
    }

    /// `.radioGroup`: one RadioButton per option, ids equal to indices; extra buttons removed from
    /// the end. `.radioGroup`:每個選項一顆 RadioButton,id 等於索引；多出的按鈕從尾端移除。
    private func updateRadioGroup(
        _ group: AndroidKit.RadioGroup,
        options: [String],
        isEnabled: Bool,
        textStyle: TextStyle
    ) {
        let existing = Int(group.getChildCount())
        for (index, option) in options.enumerated() {
            let button: AndroidKit.RadioButton
            if index < existing {
                button = group.getChildAt(Int32(index))!.as(AndroidKit.RadioButton.self)!
            } else {
                button = AndroidKit.RadioButton(Self.activity, environment: Self.env)
                button.setId(Int32(index))
            }
            applyOptionText(button, option, isEnabled: isEnabled, textStyle: textStyle)
            button.setAlpha(isEnabled ? 1 : Self.disabledAlpha)
            if index >= existing {
                group.addView(button)
            }
        }
        if options.count < existing {
            for index in (options.count..<existing).reversed() {
                group.removeViewAt(Int32(index))
            }
        }
    }

    /// `.segmented` on Android: one row of joined segments, the chosen one filled.
    ///
    /// Android has no platform segmented control (Material's button toggle group is a library,
    /// not the platform), so this is a horizontal RadioGroup -- which already gives single
    /// choice, keyboard and accessibility semantics -- with the radio dots removed and each
    /// button drawn as a bordered segment. The listener is cleared while the buttons are rebuilt.
    ///
    /// `.segmented` 在 Android 上：一列相連的分段，選中的那一段填色。Android 平台本身沒有分段控制項(Material 的 button
    /// toggle group 是函式庫，不是平台),所以這是一個水平的 RadioGroup——它本來就提供單選、鍵盤與無障礙語意——拿掉圓點、
    /// 把每顆按鈕畫成有邊框的一段。重建按鈕期間先清掉 listener。
    private func updateSegmentedGroup(
        _ group: AndroidKit.RadioGroup,
        options: [String],
        isEnabled: Bool,
        textStyle: TextStyle
    ) {
        group.setOnCheckedChangeListener(nil)
        let existing = Int(group.getChildCount())
        if options.count < existing {
            for index in (options.count..<existing).reversed() {
                group.removeViewAt(Int32(index))
            }
        }
        let environment = Self.env
        let metrics = Self.activity.getResources().getDisplayMetrics()
        let typedValue = try! JavaClass<AndroidKit.TypedValue>(environment: environment)
        func dp(_ value: Float) -> Int32 {
            Int32(typedValue.applyDimension(typedValue.COMPLEX_UNIT_DIP, value, metrics))
        }
        let accent = textStyle.color
        func shape(_ fill: Int32) -> AndroidKit.GradientDrawable {
            let drawable = AndroidKit.GradientDrawable(environment: environment)
            drawable.setColor(fill)
            drawable.setStroke(dp(1), accent)
            drawable.setCornerRadius(Float(dp(6)))
            return drawable
        }
        // Color.argb(70, red, green, blue) of the accent. accent 的 Color.argb(70, 紅, 綠, 藍)。
        let selectedFill = (70 << 24) | (accent & 0x00FF_FFFF)
        let stateChecked = try! JavaClass<AndroidR.R.attr>(environment: environment).state_checked
        let transparent = try! JavaClass<AndroidKit.ColorStateList>(environment: environment).valueOf(0)

        for (index, option) in options.enumerated() {
            let button: AndroidKit.RadioButton
            if index < Int(group.getChildCount()) {
                button = group.getChildAt(Int32(index))!.as(AndroidKit.RadioButton.self)!
            } else {
                button = AndroidKit.RadioButton(Self.activity, environment: environment)
                button.setId(Int32(index))
                group.addView(button)
            }
            applyOptionText(button, option, isEnabled: isEnabled, textStyle: textStyle)
            button.setButtonDrawable(nil as AndroidKit.Drawable?)
            button.setButtonTintList(transparent)
            button.setGravity(Self.gravityCenter)
            button.setPadding(dp(14), dp(6), dp(14), dp(6))
            let background = AndroidKit.StateListDrawable(environment: environment)
            background.addState([stateChecked], shape(selectedFill))
            background.addState([], shape(0))
            button.setBackground(background)
            // Disabled segments are dimmed, as every Android control is.
            // 停用的分段變淡，和每個 Android 控制項一樣。
            button.setAlpha(isEnabled ? 1 : Self.disabledAlpha)
        }
    }
}

// swiftlint:enable force_try

/// Which style a picker widget is, and for `.menu` the last row reported; kept in the widget's
/// tag. It holds no reference to the widget, so the tag does not keep its own view alive.
/// picker widget 是哪一種樣式，以及 `.menu` 上次回報的列；存在 widget 的 tag 中。它不持有 widget 的參照，所以 tag 不會讓
/// 自己的 view 無法回收。
final class PickerState {
    enum Style {
        case radioGroup, menu, wheel, segmented
    }

    let style: Style
    /// AdapterView.INVALID_POSITION until a row is reported. 回報某列之前為 AdapterView.INVALID_POSITION。
    var lastPosition: Int32 = -1

    init(style: Style) {
        self.style = style
    }

    static func of(_ widget: AndroidKit.View) -> PickerState? {
        widget.getTag()?.as(SwiftObject.self)?.value() as? PickerState
    }
}

/// `android.widget.Spinner(Context, int mode)`, which AndroidKit's Spinner does not bind.
/// AndroidKit 的 Spinner 沒有綁定的 `android.widget.Spinner(Context, int mode)`。
@JavaClass("android.widget.Spinner", extends: AndroidKit.AbsSpinner.self)
class DropdownSpinner: AndroidKit.AbsSpinner {
    @JavaMethod
    @_nonoverride convenience init(_ context: AndroidKit.Context?, _ mode: Int32, environment: JNIEnvironment? = nil)
}

/// Kotlin/SpinnerLabelAdapter.kt. Kotlin/SpinnerLabelAdapter.kt 的 Swift 側。
@JavaClass("dev.swiftcrossui.androidbackend.SpinnerLabelAdapter")
class SpinnerLabelAdapter: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(
        _ context: AndroidKit.Context?,
        _ options: [String],
        _ labelColor: Int32,
        _ labelSize: Float,
        _ labelLineHeight: Int32,
        _ labelTypeface: AndroidKit.Typeface?,
        environment: JNIEnvironment? = nil
    )
}

/// The `Drawable` and `ColorStateList` forms of CompoundButton's button setters, which AndroidKit
/// leaves out. AndroidKit 沒綁的 CompoundButton 按鈕 setter(`Drawable` 與 `ColorStateList` 版本)。
extension AndroidKit.CompoundButton {
    @JavaMethod
    func setButtonDrawable(_ drawable: AndroidKit.Drawable?)

    @JavaMethod
    func setButtonTintList(_ tint: AndroidKit.ColorStateList?)
}

/// Kotlin/CustomNumberPicker.kt: a NumberPicker with UIKit's wheel size.
/// Kotlin/CustomNumberPicker.kt:帶 UIKit 滾輪尺寸的 NumberPicker。
@JavaClass(
    "dev.swiftcrossui.androidbackend.CustomNumberPicker",
    extends: AndroidKit.NumberPicker.self
)
class CustomNumberPicker: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(
        _ activity: AndroidKit.Activity?,
        environment: JNIEnvironment? = nil
    )
}
