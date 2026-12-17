import AndroidGraphics
import AndroidKit
import SwiftJava

// The Java classes the date pickers call that AndroidKit 0.8.1 binds without the
// members needed here (DatePickerDialog has no constructor, TextView no setTypeface),
// or not at all (android.icu, java.text, android.animation, which AndroidKit does not
// re-export). Until 2026-12-17 the pickers were Kotlin (Kotlin/datepickers/) and called
// these directly; the calls are the same ones, made from Swift.
// 日期選擇器會呼叫、而 AndroidKit 0.8.1 沒有綁到所需成員(DatePickerDialog 沒有建構式、TextView 沒有
// setTypeface)或完全沒有綁定(android.icu、java.text、android.animation,AndroidKit 沒有再匯出)的 Java 類別。
// 2026-12-17 之前選擇器是 Kotlin(Kotlin/datepickers/),直接呼叫它們；現在是同樣的呼叫，改由 Swift 發出。

// MARK: android.icu

@JavaClass("android.icu.text.DateTimePatternGenerator")
class DatePickerPatternGenerator: JavaObject {
    /// Throws for a skeleton the ICU does not know (`C` before ICU 67) and for regions it
    /// has no hour list for (sv_SE, fi_FI, ru_RU on API 36, 2026-10-10).
    /// ICU 不認得的骨架(ICU 67 之前的 `C`)以及它沒有小時清單的地區(API 36 上的 sv_SE、fi_FI、ru_RU,2026-10-10)會丟出例外。
    @JavaMethod
    func getBestPattern(_ skeleton: String) throws -> String
}

extension JavaClass<DatePickerPatternGenerator> {
    @JavaStaticMethod
    func getInstance(_ locale: AndroidKit.Locale?) -> DatePickerPatternGenerator!
}

@JavaClass("android.icu.util.ULocale")
class DatePickerULocale: JavaObject {}

extension JavaClass<DatePickerULocale> {
    @JavaStaticMethod
    func forLocale(_ locale: AndroidKit.Locale?) -> DatePickerULocale!
}

@JavaClass("android.icu.util.TimeZone")
class DatePickerICUTimeZone: JavaObject {}

extension JavaClass<DatePickerICUTimeZone> {
    @JavaStaticMethod
    func getTimeZone(_ id: String) -> DatePickerICUTimeZone!
}

@JavaClass("android.icu.text.DisplayContext")
class DatePickerDisplayContext: JavaObject {}

extension JavaClass<DatePickerDisplayContext> {
    @JavaStaticField(isFinal: true)
    var CAPITALIZATION_FOR_UI_LIST_OR_MENU: DatePickerDisplayContext!
}

@JavaClass("java.util.Date")
class DatePickerJavaDate: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(_ millis: Int64, environment: JNIEnvironment? = nil)
}

@JavaClass("android.icu.text.DateFormatSymbols")
class DatePickerICUSymbols: JavaObject {
    @JavaMethod
    func getWeekdays(_ context: Int32, _ width: Int32) -> [String]

    @JavaMethod
    func setWeekdays(_ names: [String], _ context: Int32, _ width: Int32)
}

extension JavaClass<DatePickerICUSymbols> {
    @JavaStaticField(isFinal: true)
    var FORMAT: Int32

    @JavaStaticField(isFinal: true)
    var STANDALONE: Int32

    @JavaStaticField(isFinal: true)
    var ABBREVIATED: Int32
}

/// `android.icu.text.SimpleDateFormat`. / `android.icu.text.SimpleDateFormat`。
@JavaClass("android.icu.text.SimpleDateFormat")
class DatePickerICUFormat: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(
        _ pattern: String,
        _ locale: DatePickerULocale?,
        environment: JNIEnvironment? = nil
    )

    @JavaMethod
    func setTimeZone(_ zone: DatePickerICUTimeZone?)

    @JavaMethod
    func setContext(_ context: DatePickerDisplayContext?)

    @JavaMethod
    func format(_ date: DatePickerJavaDate?) -> String

    @JavaMethod
    func getDateFormatSymbols() -> DatePickerICUSymbols!

    @JavaMethod
    func setDateFormatSymbols(_ symbols: DatePickerICUSymbols?)
}

/// `android.icu.text.DateFormat`, what `Calendar.getDateTimeFormat` returns.
/// `android.icu.text.DateFormat`,即 `Calendar.getDateTimeFormat` 的回傳型別。
@JavaClass("android.icu.text.DateFormat")
class DatePickerICUDateFormat: JavaObject {
    @JavaMethod
    func format(_ date: DatePickerJavaDate?) -> String
}

extension JavaClass<DatePickerICUDateFormat> {
    @JavaStaticField(isFinal: true)
    var MEDIUM: Int32

    @JavaStaticField(isFinal: true)
    var SHORT: Int32

    @JavaStaticField(isFinal: true)
    var NONE: Int32
}

@JavaClass("android.icu.util.Calendar")
class DatePickerICUCalendar: JavaObject {
    @JavaMethod
    func getFirstDayOfWeek() -> Int32
}

extension JavaClass<DatePickerICUCalendar> {
    @JavaStaticMethod
    func getInstance(_ locale: AndroidKit.Locale?) -> DatePickerICUCalendar!

    @JavaStaticField(isFinal: true)
    var HOUR_OF_DAY: Int32

    @JavaStaticField(isFinal: true)
    var MINUTE: Int32
}

@JavaClass("android.icu.util.GregorianCalendar")
class DatePickerGregorianCalendar: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(environment: JNIEnvironment? = nil)

    @JavaMethod
    func set(_ year: Int32, _ month: Int32, _ date: Int32)

    @JavaMethod
    func set(_ field: Int32, _ value: Int32)

    @JavaMethod
    func getDateTimeFormat(
        _ dateStyle: Int32,
        _ timeStyle: Int32,
        _ locale: AndroidKit.Locale?
    ) -> DatePickerICUDateFormat!

    @JavaMethod
    func getTime() -> DatePickerJavaDate!
}

// MARK: java.text, java.lang

@JavaClass("java.text.DateFormatSymbols")
class DatePickerTextSymbols: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(_ locale: AndroidKit.Locale?, environment: JNIEnvironment? = nil)

    @JavaMethod
    func getMonths() -> [String]

    @JavaMethod
    func getShortWeekdays() -> [String]
}

@JavaClass("java.text.DateFormat")
class DatePickerTextDateFormat: JavaObject {}

extension JavaClass<DatePickerTextDateFormat> {
    @JavaStaticMethod
    func getTimeInstance(_ style: Int32, _ locale: AndroidKit.Locale?) -> DatePickerTextDateFormat!

    @JavaStaticField(isFinal: true)
    var LONG: Int32
}

@JavaClass("java.text.SimpleDateFormat")
class DatePickerTextSimpleDateFormat: JavaObject {
    @JavaMethod
    func toPattern() -> String
}

@JavaClass("java.text.DecimalFormatSymbols")
class DatePickerDecimalSymbols: JavaObject {
    @JavaMethod
    func getZeroDigit() -> UInt16
}

extension JavaClass<DatePickerDecimalSymbols> {
    @JavaStaticMethod
    func getInstance(_ locale: AndroidKit.Locale?) -> DatePickerDecimalSymbols!
}

/// `java.lang.String`, for `toUpperCase(Locale)`, which is what Kotlin's
/// `String.uppercase(locale)` calls. / `java.lang.String`,為了 `toUpperCase(Locale)`(Kotlin 的
/// `String.uppercase(locale)` 呼叫的就是它)。
@JavaClass("java.lang.String")
class DatePickerJavaString: JavaObject {
    @JavaMethod
    func toUpperCase(_ locale: AndroidKit.Locale?) -> String
}

// MARK: android.animation

@JavaInterface("android.animation.TimeInterpolator")
struct DatePickerTimeInterpolator {}

@JavaInterface("android.animation.ValueAnimator$AnimatorUpdateListener")
struct DatePickerAnimatorUpdateListener {}

@JavaInterface("android.animation.Animator$AnimatorListener")
struct DatePickerAnimatorListener {}

@JavaClass("android.animation.StateListAnimator")
class DatePickerStateListAnimator: JavaObject {}

@JavaClass("android.animation.ValueAnimator")
class DatePickerValueAnimator: JavaObject {
    @JavaMethod
    func setDuration(_ duration: Int64) -> DatePickerValueAnimator!

    @JavaMethod
    func setInterpolator(_ interpolator: DatePickerTimeInterpolator?)

    @JavaMethod
    func addUpdateListener(_ listener: DatePickerAnimatorUpdateListener?)

    @JavaMethod
    func addListener(_ listener: DatePickerAnimatorListener?)

    @JavaMethod
    func getAnimatedValue() -> JavaObject!

    @JavaMethod
    func start()

    @JavaMethod
    func cancel()
}

extension JavaClass<DatePickerValueAnimator> {
    @JavaStaticMethod
    func ofFloat(_ values: [Float]) -> DatePickerValueAnimator!
}

// MARK: android.widget, android.app

/// The `TextView` members AndroidKit leaves out. Reached with `as(...)` on a Button.
/// AndroidKit 沒有綁的 `TextView` 成員；在 Button 上以 `as(...)` 取用。
@JavaClass("android.widget.TextView")
class DatePickerTextViewExtras: JavaObject {
    @JavaMethod
    func setTypeface(_ typeface: AndroidGraphics.Typeface?)

    @JavaMethod
    func setStateListAnimator(_ animator: DatePickerStateListAnimator?)
}

@JavaClass("android.app.DatePickerDialog")
class DatePickerDialogBinding: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(
        _ context: AndroidKit.Context?,
        _ listener: AndroidKit.DatePickerDialog.OnDateSetListener?,
        _ year: Int32,
        _ month: Int32,
        _ dayOfMonth: Int32,
        environment: JNIEnvironment? = nil
    )

    @JavaMethod
    func getDatePicker() -> AndroidKit.DatePicker!
}

@JavaClass("android.app.TimePickerDialog")
class TimePickerDialogBinding: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(
        _ context: AndroidKit.Context?,
        _ listener: AndroidKit.TimePickerDialog.OnTimeSetListener?,
        _ hourOfDay: Int32,
        _ minute: Int32,
        _ is24HourView: Bool,
        environment: JNIEnvironment? = nil
    )

    @JavaMethod
    func updateTime(_ hourOfDay: Int32, _ minute: Int32)
}
