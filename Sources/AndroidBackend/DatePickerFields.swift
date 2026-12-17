import AndroidGraphics
import AndroidKit
import SwiftJava

// swiftlint:disable force_try

/// A Button drawn as UIDatePicker's compact field: a capsule of tertiarySystemFill
/// (118, 118, 128 at 12%), 34 high, 17-point regular text, 12 of inset.
/// The framework's raised grey button with bold text was what P41 showed.
/// 把 Button 畫成 UIDatePicker 的 compact 欄位:tertiarySystemFill(118, 118, 128、12%)的膠囊、高 34、
/// 17 點的常規字、內縮 12。P41 原本顯示的是框架的凸起灰色粗體按鈕。
private func styleAsPickerField(_ button: AndroidKit.Button, density: Float, environment: JNIEnvironment?) {
    let fill = AndroidGraphics.GradientDrawable(environment: environment)
    fill.setCornerRadius(17 * density)
    fill.setColor(PickerColor.argb(31, 118, 118, 128))
    button.setBackground(fill)
    let extras = button.as(DatePickerTextViewExtras.self)!
    extras.setStateListAnimator(nil)
    button.setAllCaps(false)
    extras.setTypeface(try! JavaClass<AndroidGraphics.Typeface>(environment: environment).DEFAULT)
    button.setLetterSpacing(0)
    // TypedValue.COMPLEX_UNIT_SP is 2. / TypedValue.COMPLEX_UNIT_SP 為 2。
    button.setTextSize(2, 17)
    button.setMinWidth(0)
    button.setMinimumWidth(0)
    button.setMinHeight(0)
    button.setMinimumHeight(0)
    let inset = Int32(javaRound(12 * density))
    button.setPadding(inset, 0, inset, 0)
    button.setHeight(Int32(javaRound(34 * density)))
}

/// A `java.lang.Integer` argument of a listener, as an Int. / listener 的 `java.lang.Integer` 參數，轉成 Int。
private func intArgument(_ args: [JavaObject?], _ index: Int) -> Int {
    guard index < args.count, let value = args[index]?.as(JavaInteger.self) else { return 0 }
    return Int(value.intValue())
}

/// A press on a field's button opens its dialog in a fresh `SwiftDialogFragment`.
/// 按下欄位的按鈕時，以新的 `SwiftDialogFragment` 開啟其對話框。
private func fieldClickListener(
    environment: JNIEnvironment?,
    open: @escaping (FragmentActivity) -> Void
) -> AndroidView.View.OnClickListener? {
    let callback = SwiftCallback(environment: environment) { event, args in
        guard event == .click,
            let button = (args.first ?? nil)?.as(AndroidKit.View.self),
            let activity = button.getContext()?.as(FragmentActivity.self)
        else { return nil }
        open(activity)
        return nil
    }
    return callback.as(AndroidView.View.OnClickListener.self)
}

/// The compact style's date: a field showing the date in the region's medium format, which
/// opens the platform's DatePickerDialog. It was `DateButton.kt` until 2026-12-17; the
/// Button is a plain one now and this object holds what the subclass held.
/// compact 樣式的日期：以地區中等長度格式顯示日期的欄位，按下開啟平台的 DatePickerDialog。2026-12-17 之前是
/// `DateButton.kt`;現在 Button 是一般的 Button,這個物件持有過去子類別持有的東西。
final class DateField {
    private var minDate = Int64.min
    private var maxDate = Int64.max
    private var current: PickerDate
    private var locale: PickerLocale
    var action: (() -> Void)?
    private var weakButton: WeakPickerView?
    /// The dialog while one is shown: `DialogFragment.getDialog()` in the Kotlin, which is
    /// null again once the fragment's view is destroyed. / 對話框顯示期間的它。
    private var dialog: JavaWeakReference?

    private init(locale: PickerLocale, today: PickerDate) {
        self.locale = locale
        current = today
    }

    static func make(
        _ context: AndroidKit.Context?,
        density: Float,
        locale: PickerLocale,
        today: PickerDate,
        environment: JNIEnvironment?
    ) -> (AndroidKit.Button, DateField) {
        let field = DateField(locale: locale, today: today)
        let button = AndroidKit.Button(context, environment: environment)
        field.weakButton = WeakPickerView(button)
        styleAsPickerField(button, density: density, environment: environment)
        button.setOnClickListener(fieldClickListener(environment: environment) { [weak field] activity in
            field?.open(in: activity)
        })
        field.updateText()
        return (button, field)
    }

    var button: AndroidKit.View? { weakButton?.view }

    private var datePicker: AndroidKit.DatePicker? {
        dialog?.get()?.as(DatePickerDialogBinding.self)?.getDatePicker()
    }

    var value: PickerDate {
        get { current }
        set {
            current = newValue
            datePicker?.updateDate(Int32(newValue.year), Int32(newValue.month - 1), Int32(newValue.day))
            updateText()
        }
    }

    func setLocale(_ newLocale: PickerLocale) {
        if !newLocale.isSame(as: locale) {
            locale = newLocale
            updateText()
        }
    }

    func setTextColor(_ color: Int32) {
        button?.as(AndroidKit.TextView.self)?.setTextColor(color)
    }

    private func updateText() {
        let calendar = DatePickerGregorianCalendar()
        calendar.set(Int32(current.year), Int32(current.month - 1), Int32(current.day))
        let styles = try! JavaClass<DatePickerICUDateFormat>()
        let text = calendar.getDateTimeFormat(styles.MEDIUM, styles.NONE, locale.java)!.format(calendar.getTime())
        button?.as(AndroidKit.TextView.self)?.setText(JavaString(text).as(CharSequence.self))
    }

    func setRange(min: PickerDateTime, max: PickerDateTime) {
        minDate = min.millisSinceEpoch
        maxDate = max.millisSinceEpoch
        let picker = datePicker
        picker?.setMinDate(minDate)
        picker?.setMaxDate(maxDate)
    }

    private func open(in activity: FragmentActivity) {
        let fragment = SwiftDialogFragment(hooks: DateFieldDialog(field: self, activity: activity))
        fragment.showIn(activity, "DateButton.DialogFragment")
    }

    /// What `DateButton.DialogFragment.onCreateDialog` built. / 即 `DateButton.DialogFragment.onCreateDialog` 所建的對話框。
    fileprivate func makeDialog(_ context: AndroidKit.Context?) -> AndroidKit.Dialog? {
        let listener = SwiftCallback { [weak self] event, args in
            guard event == .dateSet, let self else { return nil }
            let newValue = PickerDate(
                year: intArgument(args, 1),
                month: intArgument(args, 2) + 1,
                day: intArgument(args, 3)
            )
            if newValue != self.current {
                self.current = newValue
                self.updateText()
                self.action?()
            }
            return nil
        }
        let dialog = DatePickerDialogBinding(
            context,
            listener.as(AndroidKit.DatePickerDialog.OnDateSetListener.self),
            Int32(current.year),
            Int32(current.month - 1),
            Int32(current.day)
        )
        let picker = dialog.getDatePicker()!
        picker.setMinDate(minDate)
        picker.setMaxDate(maxDate)
        picker.setFirstDayOfWeek(try! JavaClass<DatePickerICUCalendar>().getInstance(locale.java)!.getFirstDayOfWeek())
        self.dialog = JavaWeakReference(dialog)
        return dialog.as(AndroidKit.Dialog.self)
    }

    fileprivate func dialogGone() {
        dialog = nil
    }
}

/// The fragment that shows a `DateField`'s dialog. / 顯示 `DateField` 對話框的 fragment。
private final class DateFieldDialog: SwiftDialogFragmentHooks {
    let hooks: SwiftDialogFragment.Hooks = [.createDialog, .lifecycle]
    private let field: DateField
    private let activity: JavaWeakReference

    init(field: DateField, activity: FragmentActivity) {
        self.field = field
        self.activity = JavaWeakReference(activity)
    }

    func createDialog(_ fragment: SwiftDialogFragment, savedInstanceState: AndroidOS.Bundle?) -> AndroidKit.Dialog? {
        guard let context = activity.get()?.as(AndroidKit.Context.self) else {
            return fragment.superOnCreateDialog(savedInstanceState)
        }
        return field.makeDialog(context)
    }

    func lifecycle(_ fragment: SwiftDialogFragment, _ event: SwiftDialogFragment.Event, dialog: JavaObject?) {
        if event == .destroyView { field.dialogGone() }
    }
}

/// The compact and graphical styles' time: a field showing the time in the region's short
/// format, which opens the platform's TimePickerDialog. It was `TimeButton.kt` until
/// 2026-12-17. / compact 與 graphical 樣式的時間：以地區短格式顯示時間的欄位，按下開啟平台的 TimePickerDialog。
/// 2026-12-17 之前是 `TimeButton.kt`。
final class TimeField {
    private var current: PickerTime
    private var locale: PickerLocale
    var action: (() -> Void)?
    private var weakButton: WeakPickerView?
    private var dialog: JavaWeakReference?

    private init(locale: PickerLocale, now: PickerTime) {
        self.locale = locale
        current = now
    }

    static func make(
        _ context: AndroidKit.Context?,
        density: Float,
        locale: PickerLocale,
        now: PickerTime,
        environment: JNIEnvironment?
    ) -> (AndroidKit.Button, TimeField) {
        let field = TimeField(locale: locale, now: now)
        let button = AndroidKit.Button(context, environment: environment)
        field.weakButton = WeakPickerView(button)
        styleAsPickerField(button, density: density, environment: environment)
        button.setOnClickListener(fieldClickListener(environment: environment) { [weak field] activity in
            field?.open(in: activity)
        })
        field.updateText()
        return (button, field)
    }

    var button: AndroidKit.View? { weakButton?.view }

    var value: PickerTime {
        get { current }
        set {
            if newValue != current {
                current = newValue
                dialog?.get()?.as(TimePickerDialogBinding.self)?.updateTime(Int32(newValue.hour), Int32(newValue.minute))
                updateText()
            }
        }
    }

    func setLocale(_ newLocale: PickerLocale) {
        if !newLocale.isSame(as: locale) {
            locale = newLocale
            updateText()
        }
    }

    func setTextColor(_ color: Int32) {
        button?.as(AndroidKit.TextView.self)?.setTextColor(color)
    }

    private func updateText() {
        let calendar = DatePickerGregorianCalendar()
        let fields = try! JavaClass<DatePickerICUCalendar>()
        calendar.set(fields.HOUR_OF_DAY, Int32(current.hour))
        calendar.set(fields.MINUTE, Int32(current.minute))
        let styles = try! JavaClass<DatePickerICUDateFormat>()
        let text = calendar.getDateTimeFormat(styles.NONE, styles.SHORT, locale.java)!.format(calendar.getTime())
        button?.as(AndroidKit.TextView.self)?.setText(JavaString(text).as(CharSequence.self))
    }

    private func open(in activity: FragmentActivity) {
        let fragment = SwiftDialogFragment(hooks: TimeFieldDialog(field: self, activity: activity))
        fragment.showIn(activity, "TimeButton.DialogFragment")
    }

    fileprivate func makeDialog(_ context: AndroidKit.Context?) -> AndroidKit.Dialog? {
        let listener = SwiftCallback { [weak self] event, args in
            guard event == .timeSet, let self else { return nil }
            let newValue = PickerTime(hour: intArgument(args, 1), minute: intArgument(args, 2), second: 0)
            if newValue != self.current {
                self.current = newValue
                self.updateText()
                self.action?()
            }
            return nil
        }
        let dialog = TimePickerDialogBinding(
            context,
            listener.as(AndroidKit.TimePickerDialog.OnTimeSetListener.self),
            Int32(current.hour),
            Int32(current.minute),
            Self.is24Hour(locale)
        )
        self.dialog = JavaWeakReference(dialog)
        return dialog.as(AndroidKit.Dialog.self)
    }

    fileprivate func dialogGone() {
        dialog = nil
    }

    /// Whether the region writes the hour 0-23: an unquoted `H` in its long time pattern.
    /// Based on
    /// https://cs.android.com/android/platform/superproject/+/android-latest-release:frameworks/base/core/java/android/text/format/DateFormat.java;drc=8b53f4656c9760da39d5b55b86dde5b311ed131d;l=214
    /// 該地區是否以 0-23 寫小時：其長時間樣式中有未加引號的 `H`。
    static func is24Hour(_ locale: PickerLocale) -> Bool {
        let formats = try! JavaClass<DatePickerTextDateFormat>()
        guard
            let natural = formats.getTimeInstance(formats.LONG, locale.java)?
            .as(DatePickerTextSimpleDateFormat.self)
        else { return false }
        var insideQuote = false
        for character in natural.toPattern().unicodeScalars {
            if character == "'" {
                insideQuote.toggle()
            } else if !insideQuote && character == "H" {
                return true
            }
        }
        return false
    }
}

/// The fragment that shows a `TimeField`'s dialog. / 顯示 `TimeField` 對話框的 fragment。
private final class TimeFieldDialog: SwiftDialogFragmentHooks {
    let hooks: SwiftDialogFragment.Hooks = [.createDialog, .lifecycle]
    private let field: TimeField
    private let activity: JavaWeakReference

    init(field: TimeField, activity: FragmentActivity) {
        self.field = field
        self.activity = JavaWeakReference(activity)
    }

    func createDialog(_ fragment: SwiftDialogFragment, savedInstanceState: AndroidOS.Bundle?) -> AndroidKit.Dialog? {
        guard let context = activity.get()?.as(AndroidKit.Context.self) else {
            return fragment.superOnCreateDialog(savedInstanceState)
        }
        return field.makeDialog(context)
    }

    func lifecycle(_ fragment: SwiftDialogFragment, _ event: SwiftDialogFragment.Event, dialog: JavaObject?) {
        if event == .destroyView { field.dialogGone() }
    }
}

// swiftlint:enable force_try
