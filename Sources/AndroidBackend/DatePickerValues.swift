import AndroidKit
import JavaTime
import SwiftJava

// swiftlint:disable force_try

/// A date on the proleptic ISO calendar, with no zone: what `java.time.LocalDate` was in
/// the Kotlin pickers until 2026-12-17. The day arithmetic is `LocalDate`'s
/// (`toEpochDay`, `ofEpochDay`, `plusYears`), so month lengths, leap years and
/// weekdays come out as they did; it is plain Swift and costs no JNI call.
///
/// 一個沒有時區的 ISO(proleptic)日期：2026-12-17 之前 Kotlin 選擇器裡的 `java.time.LocalDate`。日期運算照抄
/// `LocalDate`(`toEpochDay`、`ofEpochDay`、`plusYears`),所以月份天數、閏年與星期都和過去相同；它是純 Swift,
/// 不花任何 JNI 呼叫。
// `Swift.Comparable`: AndroidKit brings a `Comparable` of its own (java.lang.Comparable).
// `Swift.Comparable`:AndroidKit 自帶一個 `Comparable`(java.lang.Comparable)。
struct PickerDate: Hashable, Swift.Comparable {
    var year: Int
    var month: Int
    var day: Int

    static let min = PickerDate(year: -999_999_999, month: 1, day: 1)
    static let max = PickerDate(year: 999_999_999, month: 12, day: 31)

    static func isLeap(_ year: Int) -> Bool {
        year & 3 == 0 && (year % 100 != 0 || year % 400 == 0)
    }

    static func lengthOfMonth(year: Int, month: Int) -> Int {
        switch month {
            case 2: isLeap(year) ? 29 : 28
            case 4, 6, 9, 11: 30
            default: 31
        }
    }

    var lengthOfMonth: Int { Self.lengthOfMonth(year: year, month: month) }

    static func < (lhs: PickerDate, rhs: PickerDate) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    /// `LocalDate.toEpochDay()`. / 即 `LocalDate.toEpochDay()`。
    var epochDay: Int {
        let y = year
        let m = month
        var total = 365 * y
        if y >= 0 {
            total += (y + 3) / 4 - (y + 99) / 100 + (y + 399) / 400
        } else {
            total -= y / -4 - y / -100 + y / -400
        }
        total += (367 * m - 362) / 12
        total += day - 1
        if m > 2 {
            total -= 1
            if !Self.isLeap(y) { total -= 1 }
        }
        return total - 719_528
    }

    /// `LocalDate.ofEpochDay(_:)`. / 即 `LocalDate.ofEpochDay(_:)`。
    init(epochDay: Int) {
        let cycle = 146_097
        var zeroDay = epochDay + 719_528 - 60
        var adjust = 0
        if zeroDay < 0 {
            let adjustCycles = (zeroDay + 1) / cycle - 1
            adjust = adjustCycles * 400
            zeroDay += -adjustCycles * cycle
        }
        var yearEstimate = (400 * zeroDay + 591) / cycle
        var dayOfYear = zeroDay - (365 * yearEstimate + yearEstimate / 4 - yearEstimate / 100 + yearEstimate / 400)
        if dayOfYear < 0 {
            yearEstimate -= 1
            dayOfYear = zeroDay - (365 * yearEstimate + yearEstimate / 4 - yearEstimate / 100 + yearEstimate / 400)
        }
        yearEstimate += adjust
        let marchMonth = (dayOfYear * 5 + 2) / 153
        self.month = (marchMonth + 2) % 12 + 1
        self.day = dayOfYear - (marchMonth * 306 + 5) / 10 + 1
        self.year = yearEstimate + marchMonth / 10
    }

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// 1 for Monday to 7 for Sunday, as `DayOfWeek.value`. / 星期一為 1、星期日為 7,同 `DayOfWeek.value`。
    var dayOfWeek: Int {
        let shifted = (epochDay + 3) % 7
        return (shifted < 0 ? shifted + 7 : shifted) + 1
    }

    func plusDays(_ days: Int) -> PickerDate {
        PickerDate(epochDay: epochDay + days)
    }

    /// `LocalDate.plusYears`: the 29th of February becomes the 28th in a common year.
    /// 即 `LocalDate.plusYears`:平年裡 2 月 29 日變成 28 日。
    func plusYears(_ years: Int) -> PickerDate {
        let newYear = year + years
        return PickerDate(
            year: newYear,
            month: month,
            day: Swift.min(day, Self.lengthOfMonth(year: newYear, month: month))
        )
    }

    /// The day `days` after `self` is `other`: `ChronoUnit.DAYS.between(self, other)`.
    /// `ChronoUnit.DAYS.between(self, other)`。
    func days(until other: PickerDate) -> Int {
        other.epochDay - epochDay
    }

    /// Midnight UTC of this day plus `extra` milliseconds, as the Kotlin wrote
    /// `toEpochDay() * 86_400_000L + extra`. / 這一天 UTC 午夜加上 `extra` 毫秒。
    func epochMillis(plus extra: Int64) -> Int64 {
        Int64(epochDay) * 86_400_000 + extra
    }
}

/// A date and a time of day to the second: `java.time.LocalDateTime` as the pickers used it.
/// 精確到秒的日期與時間：選擇器所用的 `java.time.LocalDateTime`。
struct PickerDateTime: Hashable, Swift.Comparable {
    var date: PickerDate
    var hour: Int
    var minute: Int
    var second: Int

    static let min = PickerDateTime(date: .min, hour: 0, minute: 0, second: 0)
    static let max = PickerDateTime(date: .max, hour: 23, minute: 59, second: 59)

    static func < (lhs: PickerDateTime, rhs: PickerDateTime) -> Bool {
        (lhs.date, lhs.hour, lhs.minute, lhs.second) < (rhs.date, rhs.hour, rhs.minute, rhs.second)
    }

    /// The time of day alone, compared as `LocalTime` is. / 只取一天中的時間，比較方式同 `LocalTime`。
    var time: PickerTime { PickerTime(hour: hour, minute: minute, second: second) }

    init(date: PickerDate, hour: Int, minute: Int, second: Int) {
        self.date = date
        self.hour = hour
        self.minute = minute
        self.second = second
    }

    init(date: PickerDate, time: PickerTime) {
        self.init(date: date, hour: time.hour, minute: time.minute, second: time.second)
    }

    /// `coerceIn(min, max)`. / 即 `coerceIn(min, max)`。
    func clamped(_ low: PickerDateTime, _ high: PickerDateTime) -> PickerDateTime {
        if self < low { return low }
        if self > high { return high }
        return self
    }

    /// Milliseconds from 1970-01-01T00:00 to this, read as a local date-time:
    /// `LocalDateTime.of(1970, 1, 1, 0, 0).until(self, ChronoUnit.MILLIS)`, which is what
    /// DateButton handed to DatePicker.setMinDate.
    /// 從 1970-01-01T00:00 到此刻的毫秒數(當作本地日期時間):DateButton 交給 DatePicker.setMinDate 的值。
    var millisSinceEpoch: Int64 {
        let seconds = Int64(date.epochDay) * 86_400 + Int64(hour * 3600 + minute * 60 + second)
        // Saturated where the Kotlin threw ArithmeticException (beyond about 292 million
        // years); the backend never passes such a bound. / Kotlin 會丟 ArithmeticException 之處(約 2.92 億年之外)改為飽和;backend 從不傳這樣的邊界。
        let (millis, overflow) = seconds.multipliedReportingOverflow(by: 1000)
        return overflow ? (seconds < 0 ? .min : .max) : millis
    }
}

struct PickerTime: Hashable {
    var hour: Int
    var minute: Int
    var second: Int
}

/// `Math.round(Float)`: half away from negative infinity, which is what Kotlin's
/// `roundToInt()` and `Math.round` did in the pickers. Swift's `rounded()` takes half away
/// from zero, and the two differ at -0.5.
/// `Math.round(Float)`:半數往正無限大取整，即選擇器裡 Kotlin 的 `roundToInt()` 與 `Math.round`。Swift 的
/// `rounded()` 是半數遠離零，兩者在 -0.5 處不同。
func javaRound(_ value: Float) -> Int {
    Int((value + 0.5).rounded(.down))
}

/// `Math.round(Double)`. / 即 `Math.round(Double)`。
func javaRound(_ value: Double) -> Int {
    Int((value + 0.5).rounded(.down))
}

/// `Math.floorMod`. / 即 `Math.floorMod`。
func floorMod(_ value: Int, _ divisor: Int) -> Int {
    let remainder = value % divisor
    return remainder != 0 && (remainder < 0) != (divisor < 0) ? remainder + divisor : remainder
}

/// `android.graphics.Color` arithmetic on a colour int, done in Swift rather than
/// through a JNI call per channel. / 對 color int 做 `android.graphics.Color` 的運算，在 Swift 中完成，
/// 不必每個通道一次 JNI 呼叫。
enum PickerColor {
    static func argb(_ alpha: Int, _ red: Int, _ green: Int, _ blue: Int) -> Int32 {
        Int32(bitPattern: UInt32(truncatingIfNeeded: (alpha << 24) | (red << 16) | (green << 8) | blue))
    }

    static func rgb(_ red: Int, _ green: Int, _ blue: Int) -> Int32 {
        argb(255, red, green, blue)
    }

    static func red(_ color: Int32) -> Int { Int((UInt32(bitPattern: color) >> 16) & 0xFF) }
    static func green(_ color: Int32) -> Int { Int((UInt32(bitPattern: color) >> 8) & 0xFF) }
    static func blue(_ color: Int32) -> Int { Int(UInt32(bitPattern: color) & 0xFF) }

    static let black: Int32 = argb(255, 0, 0, 0)

    /// The pickers' test for a light label colour, which means a dark background.
    /// 選擇器判斷標籤色是否為淺色(也就是背景為深色)的方式。
    static func isLight(_ color: Int32) -> Bool {
        (red(color) * 299 + green(color) * 587 + blue(color) * 114) / 1000 > 127
    }
}

/// `MeasureSpec.makeMeasureSpec(size, EXACTLY)`. / 即 `MeasureSpec.makeMeasureSpec(size, EXACTLY)`。
func exactlyMeasureSpec(_ size: Int) -> Int32 {
    Int32(size & 0x3FFF_FFFF) | (1 << 30)
}

/// A `java.util.Locale` with what the pickers read from it, read once per locale.
/// 一個 `java.util.Locale`,連同選擇器要從它讀的東西，每個 locale 只讀一次。
final class PickerLocale {
    let java: AndroidKit.Locale
    let language: String
    let country: String
    /// The digit zero `String.format(locale, "%d", n)` writes with: java.util.Formatter
    /// adds each digit to `DecimalFormatSymbols.getInstance(locale).getZeroDigit()`, so
    /// ar writes ٢٠٢٥. / `String.format(locale, "%d", n)` 所用的數字零:java.util.Formatter 把每位數字加到
    /// `DecimalFormatSymbols.getInstance(locale).getZeroDigit()` 上，所以 ar 寫成 ٢٠٢٥。
    let zeroDigit: Unicode.Scalar

    init(_ java: AndroidKit.Locale) {
        self.java = java
        language = java.getLanguage()
        country = java.getCountry()
        let zero = try! JavaClass<DatePickerDecimalSymbols>().getInstance(java)!.getZeroDigit()
        zeroDigit = Unicode.Scalar(zero) ?? "0"
    }

    /// One `PickerLocale` per Locale object: `getJavaLocale(for:)` hands out the same object
    /// for the same Foundation locale, so an update does not read the locale again.
    /// 每個 Locale 物件一個 `PickerLocale`:`getJavaLocale(for:)` 對同一個 Foundation locale 給出同一個物件，
    /// 所以每次更新不必再讀一次 locale。
    nonisolated(unsafe) private static var made: [(AndroidKit.Locale, PickerLocale)] = []

    static func of(_ java: AndroidKit.Locale) -> PickerLocale {
        if let found = made.first(where: { $0.0 === java }) { return found.1 }
        let locale = PickerLocale(java)
        made.append((java, locale))
        return locale
    }

    static func defaultLocale() -> PickerLocale {
        PickerLocale(try! JavaClass<AndroidKit.Locale>().getDefault()!)
    }

    func isSame(as other: PickerLocale?) -> Bool {
        guard let other else { return false }
        return other === self || java.equals(other.java)
    }

    /// `String.format(locale, "%0<digits>d", value)` for a value that is not negative.
    /// 對非負值的 `String.format(locale, "%0<digits>d", value)`。
    func number(_ value: Int, digits: Int = 1) -> String {
        var text = String(value)
        if text.count < digits {
            text = String(repeating: "0", count: digits - text.count) + text
        }
        guard zeroDigit != "0" else { return text }
        let shift = zeroDigit.value - Unicode.Scalar("0").value
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if let shifted = Unicode.Scalar(scalar.value + shift), ("0"..."9").contains(scalar) {
                scalars.append(shifted)
            } else {
                scalars.append(scalar)
            }
        }
        return String(scalars)
    }

    var uLocale: DatePickerULocale {
        try! JavaClass<DatePickerULocale>().forLocale(java)!
    }
}

/// What Kotlin's `Char` tests meant, for one scalar of a pattern or a label.
/// Kotlin 的 `Char` 判斷式在一個 scalar 上的意思。
extension Unicode.Scalar {
    /// `Char.isDigit()`: the Nd category. / 即 `Char.isDigit()`:Nd 類別。
    var isPickerDigit: Bool { properties.generalCategory == .decimalNumber }

    /// `Char.isWhitespace()`. / 即 `Char.isWhitespace()`。
    var isPickerWhitespace: Bool { properties.isWhitespace }

    /// Java regex `\s`: space, tab, newline, vertical tab, form feed, carriage return.
    /// Java 正規式的 `\s`。
    var isRegexSpace: Bool { value == 0x20 || (0x09...0x0D).contains(value) }
}

/// The view a hooks object drives, held weakly on the Java side: the view holds the hooks
/// object, so a strong reference back would be a JNI global reference that keeps both
/// alive (`JavaWeakReference`).
/// hooks 物件所驅動的 view,在 Java 那一側以弱參照持有:view 持有 hooks 物件，強參照回去會是讓兩者都活著的 JNI 全域參照
/// (見 `JavaWeakReference`)。
final class WeakPickerView {
    private let reference: JavaWeakReference

    init(_ view: AndroidKit.View) {
        reference = JavaWeakReference(view)
    }

    var view: AndroidKit.View? {
        reference.get()?.as(AndroidKit.View.self)
    }
}

extension PickerDateTime {
    /// `LocalDateTime.now()`, read from Java: the device's zone, which Foundation does not find
    /// on Android (P41-turn-the-month-wheel.actions, 2026-09-03).
    /// 從 Java 讀的 `LocalDateTime.now()`:裝置的時區,Foundation 在 Android 上找不到它(2026-09-03)。
    static func now() -> PickerDateTime {
        let now = try! JavaClass<LocalDateTime>().now()!
        let date = PickerDate(year: Int(now.getYear()), month: Int(now.getMonthValue()), day: Int(now.getDayOfMonth()))
        return PickerDateTime(date: date, hour: Int(now.getHour()), minute: Int(now.getMinute()), second: Int(now.getSecond()))
    }
}

extension PickerDate {
    /// `LocalDate.now()`. / 即 `LocalDate.now()`。
    static func today() -> PickerDate { PickerDateTime.now().date }
}

// swiftlint:enable force_try
