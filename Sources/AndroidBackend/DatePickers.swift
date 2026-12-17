import AndroidKit
import SwiftJava

// swiftlint:disable force_try

/// What the three Android date picker styles share: a range, a value kept inside it, the
/// components shown, and the action run on a user edit. `AbstractDatePicker.kt` until
/// 2026-12-17, a LinearLayout subclass; the LinearLayout is a plain one now, and this object
/// rides on it as its tag (`PickerControl.of`), so the frame `createDatePicker` returns
/// still holds one child per style.
///
/// It keeps no strong reference to a view: the layout holds it, and a JNI global reference
/// back would keep both alive (`WeakPickerView`).
///
/// 三種 Android 日期選擇器樣式共有的部分：範圍、維持在範圍內的值、顯示的元件，以及使用者編輯時執行的 action。2026-12-17 之前是
/// `AbstractDatePicker.kt`(LinearLayout 的子類別);現在 LinearLayout 是一般的 LinearLayout,這個物件以 tag 的形式掛在它上面
/// (`PickerControl.of`),所以 `createDatePicker` 回傳的外框仍是每種樣式一個子 view。它不對任何 view 持有強參照:layout 持有它，
/// 反向的 JNI 全域參照會讓兩者都活著(`WeakPickerView`)。
class PickerControl {
    /// `DatePickerComponents` raw values, as the Kotlin's COMPONENT_* constants.
    /// `DatePickerComponents` 的原始值，同 Kotlin 的 COMPONENT_* 常數。
    static let componentDate: Int32 = 0x1C
    static let componentHourMinute: Int32 = 0x60
    static let componentSecond: Int32 = 0x80
    static let componentTime: Int32 = componentHourMinute | componentSecond
    static let componentMask: Int32 = componentDate | componentHourMinute | componentSecond

    var action: (() -> Void)?
    private var minDate = PickerDateTime.min
    private var maxDate = PickerDateTime.max
    let layout: WeakPickerView

    init(layout: AndroidKit.LinearLayout) {
        self.layout = WeakPickerView(layout)
    }

    /// Puts `control` on `layout`, where `of(_:)` finds it. / 把 `control` 掛到 `layout` 上，供 `of(_:)` 找回。
    static func attach(_ control: PickerControl, to layout: AndroidKit.LinearLayout) {
        layout.setTag(SwiftObject(control as AnyObject).as(JavaObject.self))
    }

    /// The control a style's layout carries, if `view` is one. / `view` 若是某樣式的 layout,回傳其所帶的 control。
    static func of(_ view: AndroidKit.View?) -> PickerControl? {
        guard let object = view?.getTag()?.as(SwiftObject.self) else { return nil }
        return object.value() as AnyObject as? PickerControl
    }

    // Overridden by each style. / 由各樣式覆寫。
    var currentValue: PickerDateTime {
        get { .min }
        // swiftlint:disable:next unused_setter_value
        set {}
    }

    var dateView: AndroidKit.View? { nil }
    var timeView: AndroidKit.View? { nil }
    func applyRange(min: PickerDateTime, max: PickerDateTime) {}

    /// Shows `value` in the style's two views.
    ///
    /// The setter calls it after assigning `currentValue`. Assigning alone leaves a date picker
    /// showing the date its widgets were constructed with (today) instead of the date it is bound
    /// to. `.compact` does not show the difference, because a date field reads its own label from
    /// the value it is given; `.graphical` and `.wheel` do (P41: a wheel reading Sep 03 2026 with
    /// "2025-08-23" printed underneath).
    ///
    /// 把 `value` 顯示在該樣式的兩個 view 上。setter 在指派 `currentValue` 之後呼叫它。只指派的話，日期選擇器顯示的是
    /// 「其 widget 建構時所帶的日期」(今天),而不是它所繫結的日期。`.compact` 看不出差別，因為日期欄位會依它所收到的值自行
    /// 更新標籤;`.graphical` 與 `.wheel` 則看得出來(P41:滾輪讀作 Sep 03 2026,而底下印著「2025-08-23」)。
    func applyDate(_ value: PickerDateTime) {}
    func setDateEnabled(_ enabled: Bool) {}
    func setTimeEnabled(_ enabled: Bool) {}
    func setLocale(_ locale: PickerLocale) {}
    /// The label colour of the surrounding text. 周圍文字的標籤色。
    func setForegroundColor(_ color: Int32) {}

    var value: PickerDateTime {
        get { currentValue.clamped(minDate, maxDate) }
        set {
            currentValue = newValue.clamped(minDate, maxDate)
            applyDate(currentValue)
        }
    }

    func setRange(min: PickerDateTime, max: PickerDateTime) {
        minDate = min
        maxDate = max
        applyRange(min: min, max: max)
        // The new bounds may have moved the value; `value`'s getter clamps and
        // the views do not know that.
        // 新的邊界可能已經移動了該值;`value` 的 getter 會做夾限，而那些 view 並不知道這件事。
        applyDate(value)
    }

    func setComponents(_ components: Int32) {
        precondition(components & Self.componentMask == components)
        precondition(components != 0)
        // View.VISIBLE 0, GONE 8. / View.VISIBLE 為 0、GONE 為 8。
        dateView?.setVisibility(components & Self.componentDate != 0 ? 0 : 8)
        timeView?.setVisibility(components & Self.componentTime != 0 ? 0 : 8)
    }

    func setEnabled(_ enabled: Bool) {
        setDateEnabled(enabled)
        setTimeEnabled(enabled)
        layout.view?.setEnabled(enabled)
    }
}

/// The `.compact` style (and `.automatic`): a date field and a time field side by side.
/// It was `CompactDatePicker.kt`. / `.compact` 樣式(與 `.automatic`):並排的日期欄位與時間欄位。之前是 `CompactDatePicker.kt`。
final class CompactPickerControl: PickerControl {
    private let date: DateField
    private let time: TimeField

    private init(layout: AndroidKit.LinearLayout, date: DateField, time: TimeField) {
        self.date = date
        self.time = time
        super.init(layout: layout)
    }

    static func make(
        _ context: AndroidKit.Context?,
        density: Float,
        environment: JNIEnvironment?
    ) -> AndroidKit.LinearLayout {
        let layout = AndroidKit.LinearLayout(context, environment: environment)
        // LinearLayout.HORIZONTAL is 0. / LinearLayout.HORIZONTAL 為 0。
        layout.setOrientation(0)
        let locale = PickerLocale.defaultLocale()
        let now = PickerDateTime.now()
        let (dateButton, date) = DateField.make(context, density: density, locale: locale, today: now.date, environment: environment)
        let (timeButton, time) = TimeField.make(context, density: density, locale: locale, now: now.time, environment: environment)
        let control = CompactPickerControl(layout: layout, date: date, time: time)
        let childAction: () -> Void = { [weak control] in
            guard let control else { return }
            // Clamp to range before calling through to Swift. 呼叫 Swift 之前先夾到範圍內。
            control.time.value = control.value.time
            control.action?()
        }
        date.action = childAction
        time.action = childAction
        // 8 between the date and the time, as UIDatePicker spaces its two fields; on
        // the date so that a time alone carries none. 日期與時間之間留 8,與 UIDatePicker 相同；設在日期上，只有時間時就不帶。
        let params = AndroidKit.LinearLayout.LayoutParams(-2, -2, environment: environment)
        params.setMarginEnd(Int32(javaRound(8 * density)))
        layout.addView(dateButton, params.as(AndroidKit.ViewGroup.LayoutParams.self))
        layout.addView(timeButton)
        attach(control, to: layout)
        return layout
    }

    override var currentValue: PickerDateTime {
        get { PickerDateTime(date: date.value, time: time.value) }
        set {
            date.value = newValue.date
            time.value = newValue.time
        }
    }

    override var dateView: AndroidKit.View? { date.button }
    override var timeView: AndroidKit.View? { time.button }

    // The two fields already redraw themselves from a value they are given,
    // so handing them the value is all this needs to do.
    // 這兩個欄位本來就會依所收到的值自行重繪，因此只需把值交給它們。
    override func applyDate(_ value: PickerDateTime) {
        date.value = value.date
        time.value = value.time
    }

    override func applyRange(min: PickerDateTime, max: PickerDateTime) {
        date.setRange(min: min, max: max)
        time.value = value.time
    }

    override func setDateEnabled(_ enabled: Bool) { date.button?.setEnabled(enabled) }
    override func setTimeEnabled(_ enabled: Bool) { time.button?.setEnabled(enabled) }

    override func setForegroundColor(_ color: Int32) {
        date.setTextColor(color)
        time.setTextColor(color)
    }

    override func setLocale(_ locale: PickerLocale) {
        date.setLocale(locale)
        time.setLocale(locale)
    }
}

/// The `.graphical` style: UIKit's inline calendar with the time field under it.
/// It was `GraphicalDatePicker.kt`. / `.graphical` 樣式:UIKit 的 inline 月曆，時間欄位在它下方。之前是 `GraphicalDatePicker.kt`。
final class GraphicalPickerControl: PickerControl {
    // The month as UIDatePicker's inline calendar draws it; see InlineCalendarHooks.
    // The framework's DatePicker measured with no height at all when none was
    // offered, so P41's .graphical cell was empty, and it is Material's calendar
    // where it does show (2026-10-10).
    // 月份依 UIDatePicker 的 inline 月曆繪製；見 InlineCalendarHooks。框架的 DatePicker 在不給高度時量出來完全沒有高度，
    // 所以 P41 的 .graphical 格子是空的；就算顯示出來，也是 Material 的月曆(2026-10-10)。
    private let calendar: InlineCalendarHooks

    // The time is the field the compact style uses, not a TimePicker: UIKit's
    // inline picker shows the time as that same field, and with only a time
    // asked for it is the whole picker. The clock face measured a fraction of
    // its size and P41's .hourAndMinute cell was a dark rectangle (2026-10-10).
    // 時間用的是 compact 樣式的那個欄位，不是 TimePicker:UIKit 的 inline picker 也是用同一個欄位顯示時間，
    // 只要求時間時它就是整個 picker。鐘面量出來只有實際的一小部分,P41 的 .hourAndMinute 格子是一塊深色方塊(2026-10-10)。
    private let time: TimeField

    private var stored: PickerDateTime
    private var locale: PickerLocale?

    private init(layout: AndroidKit.LinearLayout, calendar: InlineCalendarHooks, time: TimeField, now: PickerDateTime) {
        self.calendar = calendar
        self.time = time
        stored = now
        super.init(layout: layout)
    }

    static func make(
        _ context: AndroidKit.Context?,
        density: Float,
        environment: JNIEnvironment?
    ) -> AndroidKit.LinearLayout {
        let layout = AndroidKit.LinearLayout(context, environment: environment)
        let locale = PickerLocale.defaultLocale()
        let now = PickerDateTime.now()
        let (calendarView, calendar) = InlineCalendarHooks.make(
            context, density: density, locale: locale, today: now.date, environment: environment
        )
        let (timeButton, time) = TimeField.make(context, density: density, locale: locale, now: now.time, environment: environment)
        let control = GraphicalPickerControl(layout: layout, calendar: calendar, time: time, now: now)
        calendar.onChange = { [weak control] date in
            guard let control else { return }
            control.stored = PickerDateTime(date: date, time: control.stored.time)
            control.adjustTimeForBounds()
            control.action?()
        }
        time.action = { [weak control] in
            guard let control else { return }
            let chosen = control.time.value
            control.stored.hour = chosen.hour
            control.stored.minute = chosen.minute
            control.adjustTimeForBounds()
            control.action?()
        }
        // The calendar with the time under it at the trailing edge, as
        // UIDatePicker's inline style lays them out. LinearLayout.VERTICAL is 1.
        // 月曆在上，時間在它下方靠後緣，與 UIDatePicker 的 inline 樣式排法相同。LinearLayout.VERTICAL 為 1。
        layout.setOrientation(1)
        layout.addView(calendarView)
        let params = AndroidKit.LinearLayout.LayoutParams(-2, -2, environment: environment)
        // Gravity.END. / Gravity.END。
        params.gravity = 0x0080_0005
        // 8.5 around the field, as UIKit's inline time has: P41's .hourAndMinute
        // cell is 51 high on iOS with the field 19 from its label, not 34 and 10.
        // 欄位四周留 8.5,與 UIKit 的 inline 時間相同:P41 的 .hourAndMinute 格子在 iOS 上高 51、欄位距標籤 19,
        // 而不是 34 與 10。
        let around = Int32(javaRound(8.5 * density))
        params.setMargins(around, around, around, around)
        layout.addView(timeButton, params.as(AndroidKit.ViewGroup.LayoutParams.self))
        control.setLocale(locale)
        attach(control, to: layout)
        return layout
    }

    override var currentValue: PickerDateTime {
        get { stored }
        set { stored = newValue }
    }

    override var dateView: AndroidKit.View? { calendar.view }
    override var timeView: AndroidKit.View? { time.button }

    override func applyRange(min: PickerDateTime, max: PickerDateTime) {
        calendar.minDate = min.date
        calendar.maxDate = max.date
        calendar.view?.invalidate()
        adjustTimeForBounds()
    }

    override func applyDate(_ value: PickerDateTime) {
        if calendar.selected != value.date {
            calendar.selected = value.date
        }
        time.value = value.time
    }

    private func adjustTimeForBounds() {
        time.value = value.time
    }

    override func setDateEnabled(_ enabled: Bool) { calendar.setEnabled(enabled) }
    override func setTimeEnabled(_ enabled: Bool) { time.button?.setEnabled(enabled) }

    override func setForegroundColor(_ color: Int32) {
        calendar.foreground = color
        time.setTextColor(color)
    }

    override func setLocale(_ newLocale: PickerLocale) {
        if newLocale.isSame(as: locale) { return }
        locale = newLocale
        calendar.setLocale(newLocale)
        // ICU counts Sunday as 1; DayOfWeek counts Monday as 1.
        // ICU 的星期日是 1;DayOfWeek 的星期一是 1。
        let icuFirst = Int(try! JavaClass<DatePickerICUCalendar>().getInstance(newLocale.java)!.getFirstDayOfWeek())
        calendar.firstDayOfWeek = (icuFirst + 5) % 7 + 1
        time.setLocale(newLocale)
    }
}

/// The `.wheel` date picker style on Android, drawn to UIDatePicker's measurements.
///
/// A date alone is `DateWheelsHooks`; a time alone is `TimeWheelsHooks`; a date and a time
/// together are `TimeWheelsHooks` with its day column, because that is one wheel on UIKit --
/// "Sun Aug 24" beside the hours -- and not the date wheels next to the time wheels.
///
/// Drawn here rather than with the platform's Holo spinners. Month lengths and leap years come
/// from the ISO calendar (`PickerDate`), and what the Holo pickers draw -- three flat rows
/// between blue rules, abbreviated months, a month calendar beside them -- is not the wheel the
/// other backends show (P41). It was `WheelDatePicker.kt` until 2026-12-17.
///
/// Android 上的 `.wheel` 日期選擇器樣式，依 UIDatePicker 的尺寸繪製。只有日期時是 `DateWheelsHooks`;只有時間時是
/// `TimeWheelsHooks`;日期與時間都有時是帶「日」欄的 `TimeWheelsHooks`,因為在 UIKit 上那是一個滾輪(「Sun Aug 24」在小時
/// 旁邊),而不是日期滾輪旁邊再放時間滾輪。不用平台的 Holo 滾輪：月份天數與閏年來自 ISO 曆(`PickerDate`),而 Holo 畫出來的
/// ——兩條藍線之間三列平的、縮寫月份、旁邊還有一個月曆——並不是其他 backend 顯示的那種滾輪(P41)。2026-12-17 之前是
/// `WheelDatePicker.kt`。
final class WheelPickerControl: PickerControl {
    private let dateWheels: DateWheelsHooks
    private let timeWheels: TimeWheelsHooks
    private var stored: PickerDateTime
    private var locale: PickerLocale?

    private init(
        layout: AndroidKit.LinearLayout,
        dateWheels: DateWheelsHooks,
        timeWheels: TimeWheelsHooks,
        now: PickerDateTime
    ) {
        self.dateWheels = dateWheels
        self.timeWheels = timeWheels
        stored = now
        super.init(layout: layout)
    }

    static func make(
        _ context: AndroidKit.Context?,
        density: Float,
        environment: JNIEnvironment?
    ) -> AndroidKit.LinearLayout {
        let layout = AndroidKit.LinearLayout(context, environment: environment)
        layout.setOrientation(0)
        let locale = PickerLocale.defaultLocale()
        let now = PickerDateTime.now()
        let (dateView, dateWheels) = DateWheelsHooks.make(
            context, density: density, locale: locale, today: now.date, environment: environment
        )
        let (timeView, timeWheels) = TimeWheelsHooks.make(
            context, density: density, locale: locale, now: now, environment: environment
        )
        let control = WheelPickerControl(layout: layout, dateWheels: dateWheels, timeWheels: timeWheels, now: now)
        dateWheels.onChange = { [weak control] in
            guard let control else { return }
            control.stored = PickerDateTime(date: control.dateWheels.value, time: control.stored.time)
            control.settle()
        }
        timeWheels.onChange = { [weak control] in
            guard let control else { return }
            control.stored = control.timeWheels.value
            control.settle()
        }
        layout.addView(dateView)
        layout.addView(timeView)
        // The Kotlin set the default locale here too, rebuilding both wheels in it.
        // Kotlin 在這裡也設了預設 locale,以它重建兩組滾輪。
        control.setLocale(locale)
        attach(control, to: layout)
        return layout
    }

    /// Back inside the range when the wheels were let go outside it. 滾輪停在範圍外時，拉回範圍內。
    private func settle() {
        let kept = value
        if kept.date != dateWheels.value {
            dateWheels.value = kept.date
        }
        if kept != timeWheels.value {
            timeWheels.value = kept
        }
        action?()
    }

    override var currentValue: PickerDateTime {
        get { stored }
        set { stored = newValue }
    }

    override var dateView: AndroidKit.View? { dateWheels.view }
    override var timeView: AndroidKit.View? { timeWheels.view }

    override func setComponents(_ components: Int32) {
        super.setComponents(components)
        let hasDate = components & Self.componentDate != 0
        let hasTime = components & Self.componentTime != 0
        timeWheels.showsDay = hasDate && hasTime
        dateWheels.view?.setVisibility(hasDate && !hasTime ? 0 : 8)
    }

    override func setLocale(_ newLocale: PickerLocale) {
        if newLocale.isSame(as: locale) { return }
        locale = newLocale
        dateWheels.setLocale(newLocale)
        timeWheels.setLocale(newLocale)
    }

    override func applyRange(min: PickerDateTime, max: PickerDateTime) {
        dateWheels.setRange(min: min.date, max: max.date)
        timeWheels.setRange(min: min.date, max: max.date)
    }

    override func applyDate(_ value: PickerDateTime) {
        if dateWheels.value != value.date {
            dateWheels.value = value.date
        }
        if timeWheels.value != value {
            timeWheels.value = value
        }
    }

    override func setDateEnabled(_ enabled: Bool) { dateWheels.setEnabled(enabled) }
    override func setTimeEnabled(_ enabled: Bool) { timeWheels.setEnabled(enabled) }

    override func setForegroundColor(_ color: Int32) {
        dateWheels.foreground = color
        timeWheels.foreground = color
    }
}

// swiftlint:enable force_try
