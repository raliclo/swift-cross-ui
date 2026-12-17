import AndroidGraphics
import AndroidKit
import Foundation
import SwiftJava

// swiftlint:disable force_try

/// UIDatePicker's time wheels, and its date-and-time wheel when `showsDay` is set, to
/// measurements from UIKitBackend in 22 regions (P90, 2026-10-10), in points = dp. 320 x 216
/// over the same 301 x 34 bar as `DateWheelsHooks`.
///
/// What the columns hold comes from the region, as UIKit's do:
///
/// - Hours are 1-12 or 0-23, padded or not, as the region's time pattern has them (9 in
///   en_US, es_ES and ja_JP; 09 in en_GB and de_DE).
/// - The period column is AM/PM, or the region's day periods where it writes those
///   (凌晨 清晨 上午 中午 下午 晚上 in zh_TW; रात सुबह दोपहर शाम in hi_IN). It stands before
///   the hours where the pattern puts it first (zh_TW, ko_KR, hi_IN).
/// - The day column of the date-and-time wheel is the region's weekday, month and day
///   without commas ("Sun Aug 24", "So. 24. Aug.", "8月24日 週日").
///
/// Where they sit is measured, not derived. A time alone has three layouts: hours ending at
/// x 97.6, minutes on 155.3, period on 217 (en_US); period on 102.3, hours ending at 171.6,
/// minutes on 229.3 (period first); hours ending at 131, minutes on 192.3 (24-hour). The
/// date-and-time wheel differs region by region and is in `placements`; a region not in it
/// takes the layout of en_US, zh_TW or en_GB by its kind.
///
/// A `SwiftViewGroup` driven by this object since 2026-12-17; it was `TimeWheels.kt`.
///
/// UIDatePicker 的時間滾輪；設了 `showsDay` 時是它的「日期＋時間」滾輪。尺寸取自 UIKitBackend 在 22 個地區的量測
/// (P90,2026-10-10),單位 pt = dp。320 x 216,選取列與 `DateWheelsHooks` 相同(301 x 34)。
/// 欄位的內容來自地區，與 UIKit 相同：小時是 1-12 或 0-23、補零與否依該地區的時間樣式(en_US、es_ES、ja_JP 是 9;en_GB、
/// de_DE 是 09);時段欄是 AM/PM,或該地區寫的日間時段(zh_TW 是 凌晨 清晨 上午 中午 下午 晚上;hi_IN 是 रात सुबह दोपहर शाम),
/// 樣式把它寫在前面時就排在小時之前(zh_TW、ko_KR、hi_IN);「日期＋時間」滾輪的日那一欄是該地區的星期、月、日，去掉逗號。
/// 位置是量出來的，不是推導的。只有時間時有三種排法(en_US、時段在前、24 小時制);「日期＋時間」滾輪每個地區都不同，放在
/// `placements` 裡，不在表中的地區依其種類採用 en_US、zh_TW 或 en_GB 的排法。
/// 自 2026-12-17 起是由這個物件驅動的 `SwiftViewGroup`;之前是 `TimeWheels.kt`。
final class TimeWheelsHooks: SwiftViewGroupHooks {
    let hooks: SwiftHooks = [.measure, .onDraw]

    var onChange: (() -> Void)?

    let day: WheelColumnHooks
    let hour: WheelColumnHooks
    let minute: WheelColumnHooks
    let period: WheelColumnHooks
    private var columns: [WheelColumnHooks] { [day, hour, minute, period] }
    private let density: Float
    private let paint: AndroidGraphics.Paint
    private var firstDay: PickerDate
    private var minDate = PickerDate.min
    private var maxDate = PickerDate.max
    private var is24Hour = false
    private var periodFirst = false
    private var hourDigits = 1
    private var current: PickerDateTime
    private var weakView: WeakPickerView?
    private(set) var locale: PickerLocale
    /// The day column as last built, and what it was built from: a rebuild with the same
    /// inputs gives the same rows, so their formatted text is kept.
    /// 上次建好的日欄，以及建它所用的輸入：輸入相同時重建出來的列也相同，所以保留已格式化的文字。
    private var builtDays: (key: String, items: WheelItems)?

    /// The period each hour of the day belongs to, as an index into the period column.
    /// 一天中每個小時所屬的時段，以時段欄的索引表示。
    private var periodOfHour = (0..<24).map { $0 < 12 ? 0 : 1 }

    /// The date-and-time wheel as measured on UIKit: where the day text ends (or, negative,
    /// where it starts), where the hours end, the middle of the minutes, and the middle of
    /// the period column (0 without one).
    /// UIKit 上量到的「日期＋時間」滾輪：日的文字結束於何處(負數表示開始於何處)、小時結束於何處、分的中心、時段欄的中心(沒有則為 0)。
    private static let placements: [String: [Float]] = [
        "en_US": [138.3, 179.6, 227.3, 282],
        "en_GB": [163.6, 205.6, 257.3, 0],
        "de_DE": [162.6, 208.6, 260.3, 0],
        "fr_FR": [167.6, 211.6, 263.3, 0],
        "es_ES": [163, 207.6, 258.3, 0],
        "it_IT": [163, 207.6, 259.3, 0],
        "nl_NL": [157, 196.6, 248.3, 0],
        "sv_SE": [162.6, 208.6, 260.3, 0],
        "fi_FI": [143.3, 191.6, 242.3, 0],
        "pl_PL": [161.6, 211, 263.1, 0],
        "hu_HU": [-55.3, 212.6, 263.3, 0],
        "ru_RU": [143.3, 208.6, 260.3, 0],
        "tr_TR": [158.3, 206.6, 258.3, 0],
        "pt_BR": [185, 224.6, 276.3, 0],
        "zh_TW": [152.3, 255.6, 300.6, 192.3],
        "zh_CN": [177.3, 216.6, 268.3, 0],
        "ja_JP": [167, 206.6, 257.3, 0],
        "ko_KR": [137, 237, 284, 174.5],
        "th_TH": [173, 220, 271, 0],
        "hi_IN": [126, 241.6, 289.3, 179.6],
        "he_IL": [165, 218.6, 269.3, 0],
        "ar_SA": [177.6, 212.6, 251.3, 299.3],
    ]

    var showsDay = false {
        didSet {
            if oldValue != showsDay { arrange() }
        }
    }

    var foreground: Int32 = PickerColor.black {
        didSet {
            for column in columns { column.foreground = foreground }
            weakView?.view?.invalidate()
        }
    }

    var value: PickerDateTime {
        get { current }
        set {
            current = newValue
            show(newValue)
        }
    }

    private init(density: Float, locale: PickerLocale, now: PickerDateTime, environment: JNIEnvironment?) {
        self.density = density
        self.locale = locale
        firstDay = now.date
        current = now
        day = WheelColumnHooks(density: density, environment: environment)
        hour = WheelColumnHooks(density: density, environment: environment)
        minute = WheelColumnHooks(density: density, environment: environment)
        period = WheelColumnHooks(density: density, environment: environment)
        paint = AndroidGraphics.Paint(1, environment: environment)
    }

    /// The wheels and their view, showing `now`, as `TimeWheels(context)` was.
    /// 滾輪與其 view,顯示 `now`,同 `TimeWheels(context)`。
    static func make(
        _ context: AndroidKit.Context?,
        density: Float,
        locale: PickerLocale,
        now: PickerDateTime,
        environment: JNIEnvironment?
    ) -> (SwiftViewGroup, TimeWheelsHooks) {
        let wheels = TimeWheelsHooks(density: density, locale: locale, now: now, environment: environment)
        let view = SwiftViewGroup(context, hooks: wheels, environment: environment)
        wheels.weakView = WeakPickerView(view)
        wheels.hour.align = .right
        wheels.hour.wraps = true
        wheels.minute.wraps = true
        for column in wheels.columns {
            view.addView(
                column.makeView(context, environment: environment),
                AndroidKit.FrameLayout.LayoutParams(-1, -1, environment: environment)
                    .as(AndroidKit.ViewGroup.LayoutParams.self)
            )
        }
        wheels.day.onChange = { [weak wheels] _ in wheels?.read(periodTurned: false) }
        wheels.hour.onChange = { [weak wheels] _ in wheels?.read(periodTurned: false) }
        wheels.minute.onChange = { [weak wheels] _ in wheels?.read(periodTurned: false) }
        wheels.period.onChange = { [weak wheels] _ in wheels?.read(periodTurned: true) }
        wheels.fill()
        wheels.arrange()
        wheels.show(wheels.current)
        return (view, wheels)
    }

    func setLocale(_ newLocale: PickerLocale) {
        locale = newLocale
        fill()
        arrange()
        fillDays(around: current.date)
        show(current)
    }

    private func number(_ value: Int, digits: Int) -> String {
        locale.number(value, digits: digits)
    }

    /// The pattern with its quoted parts taken out: `replace(Regex("'[^']*'"), "")`.
    /// 去掉引號部分的樣式。
    private static func unquoted(_ pattern: String) -> [Unicode.Scalar] {
        var result: [Unicode.Scalar] = []
        let scalars = Array(pattern.unicodeScalars)
        var index = 0
        while index < scalars.count {
            if scalars[index] == "'", let close = scalars[(index + 1)...].firstIndex(of: "'") {
                index = close + 1
                continue
            }
            result.append(scalars[index])
            index += 1
        }
        return result
    }

    private func fill() {
        let generator = try! JavaClass<DatePickerPatternGenerator>().getInstance(locale.java)!
        // `C` asks for the region's preferred hour with the day periods it writes
        // (B); an ICU without it throws, and `j` is the same question without them.
        // It also throws ArrayIndexOutOfBounds for regions it has no hour list for
        // (sv_SE, fi_FI and ru_RU on API 36), which took the app down (2026-10-10).
        // `C` 問的是該地區偏好的小時寫法，連同它所寫的日間時段(B);沒有它的 ICU 會丟例外,`j` 是不含時段的同一個問題。
        // 對於它沒有小時清單的地區(API 36 上的 sv_SE、fi_FI 與 ru_RU),它也會丟 ArrayIndexOutOfBounds,曾讓 app 當掉(2026-10-10)。
        let pattern = (try? generator.getBestPattern("Cm")) ?? (try! generator.getBestPattern("jm"))
        let bare = Self.unquoted(pattern)
        let bareText = String(String.UnicodeScalarView(bare))
        is24Hour = bare.contains { $0 == "H" || $0 == "k" }
        hourDigits = bareText.contains("HH") || bareText.contains("hh") || bareText.contains("kk") ? 2 : 1
        let periodLetter = bare.first { $0 == "a" || $0 == "b" || $0 == "B" }
        if let periodLetter, let periodIndex = bare.firstIndex(of: periodLetter) {
            let hourIndex = bare.firstIndex { $0 == "h" || $0 == "K" } ?? -1
            periodFirst = periodIndex < hourIndex
        } else {
            periodFirst = false
        }

        hour.items = WheelItems(
            is24Hour
                ? (0...23).map { number($0, digits: hourDigits) }
                : [12, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11].map { number($0, digits: hourDigits) }
        )
        minute.items = WheelItems((0...59).map { number($0, digits: 2) })

        // The period of every hour, and the column as those in the order the day meets
        // them. With `a` that is AM and PM; with `B` it is the region's day periods.
        // 每個小時所屬的時段，以及依一天中出現順序排列的欄位內容。用 `a` 時是 AM 與 PM;用 `B` 時是該地區的日間時段。
        let names = DatePickerICUFormat(periodLetter == "B" ? "B" : "a", locale.uLocale)
        names.setTimeZone(try! JavaClass<DatePickerICUTimeZone>().getTimeZone("UTC"))
        let perHour = (0..<24).map { names.format(DatePickerJavaDate(Int64($0) * 3_600_000 + 1_800_000)) }
        var ordered: [String] = []
        for name in perHour where !ordered.contains(name) { ordered.append(name) }
        period.items = WheelItems(ordered)
        periodOfHour = perHour.map { ordered.firstIndex(of: $0) ?? -1 }
    }

    private func place(_ column: WheelColumnHooks, _ left: Float, _ right: Float, _ anchor: Float, _ align: WheelAlign) {
        guard let view = column.view else { return }
        view.setVisibility(0)
        column.align = align
        column.anchor = anchor - left
        let params = AndroidKit.FrameLayout.LayoutParams(
            Int32(javaRound((right - left) * density)),
            Int32(javaRound(216 * density))
        )
        params.leftMargin = Int32(javaRound(left * density))
        view.setLayoutParams(params.as(AndroidKit.ViewGroup.LayoutParams.self))
    }

    private func arrange() {
        // View.GONE is 8, VISIBLE 0. / View.GONE 為 8、VISIBLE 為 0。
        day.view?.setVisibility(8)
        period.view?.setVisibility(8)
        if !showsDay {
            if is24Hour {
                place(hour, 80, 155, 131, .right)
                place(minute, 155, 240, 192.3, .center)
            } else if periodFirst {
                place(period, 50, 140, 102.3, .center)
                place(hour, 140, 195, 171.6, .right)
                place(minute, 195, 270, 229.3, .center)
            } else {
                // Arabic hours end 8 further right on UIKit (٩ ends at 104).
                // 阿拉伯文的小時在 UIKit 上結束於更右邊 8 處(٩ 結束於 104)。
                let hourEnd: Float = locale.language == "ar" ? 106 : 97.6
                place(hour, 40, 120, hourEnd, .right)
                place(minute, 120, 186, 155.3, .center)
                place(period, 186, 260, 217, .center)
            }
            weakView?.view?.requestLayout()
            return
        }
        let measured =
            Self.placements["\(locale.language)_\(locale.country)"]
            ?? (is24Hour ? Self.placements["en_GB"]! : periodFirst ? Self.placements["zh_TW"]! : Self.placements["en_US"]!)
        let hourEnd = measured[1]
        let minuteMiddle = measured[2]
        let periodMiddle: Float = is24Hour ? 0 : measured[3]
        let hourStart = hourEnd - 34
        let minuteStart = hourEnd + (minuteMiddle - 13 - hourEnd) / 2
        if periodMiddle > 0 && periodMiddle < hourEnd {
            // day | period | hours | minutes
            let periodStart = periodMiddle - 28
            if measured[0] < 0 {
                place(day, 0, periodStart, -measured[0], .left)
            } else {
                place(day, 0, periodStart, measured[0], .right)
            }
            place(period, periodStart, hourStart, periodMiddle, .center)
            place(hour, hourStart, minuteStart, hourEnd, .right)
            place(minute, minuteStart, 320, minuteMiddle, .center)
        } else {
            if measured[0] < 0 {
                place(day, 0, hourStart, -measured[0], .left)
            } else {
                place(day, 0, hourStart, measured[0], .right)
            }
            place(hour, hourStart, minuteStart, hourEnd, .right)
            if periodMiddle > 0 {
                let periodStart = minuteMiddle + (periodMiddle - minuteMiddle) / 2
                place(minute, minuteStart, periodStart, minuteMiddle, .center)
                place(period, periodStart, 320, periodMiddle, .center)
            } else {
                place(minute, minuteStart, 320, minuteMiddle, .center)
            }
        }
        weakView?.view?.requestLayout()
    }

    /// Weekday, month and day in the region's order, as the day column writes them.
    /// 依地區順序排列的星期、月、日，即日欄的寫法。
    private func dayPattern() -> String {
        let generator = try! JavaClass<DatePickerPatternGenerator>().getInstance(locale.java)!
        // Without the comma UIKit also leaves out: "Sun Aug 24" in en_US, "Sun 24 Aug" in en_GB.
        // The weekday stands apart and bare, as UIKit writes it: 8月24日 日 where
        // the pattern is M月d日(EEE), 8月24日 周日 where it is M月d日EEE.
        // 去掉 UIKit 同樣省略的逗號:en_US 是「Sun Aug 24」,en_GB 是「Sun 24 Aug」。星期獨立而不加括號，與 UIKit 的寫法相同：
        // 樣式是 M月d日(EEE) 時寫成 8月24日 日，是 M月d日EEE 時寫成 8月24日 周日。
        let raw = try! generator.getBestPattern("EEEMMMd")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "،", with: "")
            .replacingOccurrences(of: "(", with: " ")
            .replacingOccurrences(of: ")", with: "")
        // `(?<=[^\sEc])(?=[Ec])`: a space before an E or c that follows anything else.
        // `(?<=[^\sEc])(?=[Ec])`:在前一個字元不是空白、E、c 的 E 或 c 之前插入空格。
        var spaced = String.UnicodeScalarView()
        var previous: Unicode.Scalar?
        for scalar in raw.unicodeScalars {
            if scalar == "E" || scalar == "c", let previous,
                !previous.isRegexSpace, previous != "E", previous != "c"
            {
                spaced.append(" ")
            }
            spaced.append(scalar)
            previous = scalar
        }
        // ` +` to one space, then `trim()`. / ` +` 收成一個空格，再 `trim()`。
        var collapsed = String.UnicodeScalarView()
        for scalar in spaced where !(scalar == " " && collapsed.last == " ") {
            collapsed.append(scalar)
        }
        var kept = Array(collapsed)
        while let first = kept.first, first.isPickerWhitespace { kept.removeFirst() }
        while let last = kept.last, last.isPickerWhitespace { kept.removeLast() }
        let pattern = String(String.UnicodeScalarView(kept))
        // Hebrew and Arabic have the weekday after the date on UIKit (24 באוג׳ יום א׳,
        // ٢٤ أغسطس أحد), where the pattern has it first. By language: it is what was measured.
        // 希伯來文與阿拉伯文在 UIKit 上把星期放在日期之後(24 באוג׳ יום א׳、٢٤ أغسطس أحد),樣式卻把它放在前面。依語言決定：這是量到的結果。
        guard ["he", "iw", "ar"].contains(locale.language) else { return pattern }
        let scalars = Array(pattern.unicodeScalars)
        var letters = 0
        while letters < scalars.count && (scalars[letters] == "E" || scalars[letters] == "c") { letters += 1 }
        guard letters > 0, letters < scalars.count, scalars[letters] == " " else { return pattern }
        let weekday = String(String.UnicodeScalarView(scalars[0..<letters]))
        let rest = String(String.UnicodeScalarView(scalars[(letters + 1)...]))
        return rest + " " + weekday
    }

    /// `removePrefix("ال")`. / 即 `removePrefix("ال")`。
    private static func withoutArticle(_ name: String) -> String {
        let scalars = Array(name.unicodeScalars)
        guard scalars.count >= 2, scalars[0] == "ا", scalars[1] == "ل" else { return name }
        return String(String.UnicodeScalarView(scalars[2...]))
    }

    private func fillDays(around: PickerDate) {
        let threeBefore = around.plusYears(-3)
        let threeAfter = around.plusYears(3)
        let from = threeBefore < minDate ? minDate : threeBefore
        let to = threeAfter > maxDate ? maxDate : threeAfter
        firstDay = from
        let pattern = dayPattern()
        let today = PickerDate.today()
        let count = max(from.days(until: to), 0)
        let key = "\(pattern)|\(locale.java.toString())|\(from.epochDay)|\(count)|\(today.epochDay)"
        if let builtDays, builtDays.key == key {
            day.items = builtDays.items
            return
        }
        // ICU's formatter for ICU's pattern: java.time rejects letters these patterns use
        // (ccc in ru_RU and fi_FI), and the wheel took the process down with it.
        // 用 ICU 的格式器處理 ICU 的樣式:java.time 不接受這些樣式會用到的字母(ru_RU、fi_FI 的 ccc),滾輪曾因此讓整個行程當掉。
        let format = DatePickerICUFormat(pattern, locale.uLocale)
        format.setTimeZone(try! JavaClass<DatePickerICUTimeZone>().getTimeZone("UTC"))
        // Capitalised where the region capitalises a list item (Dom. 24 de ago. in pt_BR).
        // 該地區會把清單項目大寫時就大寫(pt_BR 是 Dom. 24 de ago.)。
        format.setContext(try! JavaClass<DatePickerDisplayContext>().CAPITALIZATION_FOR_UI_LIST_OR_MENU)
        let symbolClass = try! JavaClass<DatePickerICUSymbols>()
        // Thai weekdays as UIKit abbreviates them (อาทิตย์, พฤหัส), which are not the
        // abbreviations Android's data has (อา., พฤ.).
        // 泰文的星期用 UIKit 的縮寫(อาทิตย์、พฤหัส),那不是 Android 資料裡的縮寫(อา.、พฤ.)。
        if locale.language == "th" {
            let names = ["", "อาทิตย์", "จันทร์", "อังคาร", "พุธ", "พฤหัส", "ศุกร์", "เสาร์"]
            let symbols = format.getDateFormatSymbols()!
            symbols.setWeekdays(names, symbolClass.FORMAT, symbolClass.ABBREVIATED)
            symbols.setWeekdays(names, symbolClass.STANDALONE, symbolClass.ABBREVIATED)
            format.setDateFormatSymbols(symbols)
        }
        // Arabic weekdays without the article, as UIKit writes them (أحد, not الأحد).
        // 阿拉伯文的星期不帶冠詞，與 UIKit 的寫法相同(أحد,不是 الأحد)。
        if locale.language == "ar" {
            let symbols = format.getDateFormatSymbols()!
            for context in [symbolClass.FORMAT, symbolClass.STANDALONE] {
                let names = symbols.getWeekdays(context, symbolClass.ABBREVIATED).map {
                    Self.withoutArticle($0)
                }
                symbols.setWeekdays(names, context, symbolClass.ABBREVIATED)
            }
            format.setDateFormatSymbols(symbols)
        }
        let items = WheelItems(count: count + 1) { index in
            let date = from.plusDays(index)
            if date == today { return "Today" }
            return format.format(DatePickerJavaDate(date.epochMillis(plus: 43_200_000)))
        }
        builtDays = (key, items)
        day.items = items
    }

    private func show(_ shown: PickerDateTime) {
        let offset = firstDay.days(until: shown.date)
        if day.items.count == 0 || offset < 0 || offset >= day.items.count {
            fillDays(around: shown.date)
        }
        day.index = firstDay.days(until: shown.date)
        hour.index = is24Hour ? shown.hour : shown.hour % 12
        minute.index = shown.minute
        period.index = periodOfHour[shown.hour]
    }

    /// The value the wheels now show. The hour wheel says which hour of twelve; the period
    /// says which half of the day. When the period wheel was the one turned and no hour of
    /// that name has this number (中午 with 9), the hour whose period is nearest to the one
    /// asked for is taken and the period wheel settles on it.
    /// 滾輪現在顯示的值。小時滾輪說的是十二個小時中的哪一個，時段說的是一天的哪一半。轉的是時段滾輪、而那個時段裡沒有這個數字的
    /// 小時(「中午」配 9)時，取時段最接近所要求者的那個小時，時段滾輪再停到它上面。
    private func read(periodTurned: Bool) {
        let hours: Int
        if is24Hour {
            hours = hour.index
        } else {
            let morning = hour.index
            let evening = hour.index + 12
            let wanted = period.index
            if periodOfHour[morning] == wanted {
                hours = morning
            } else if periodOfHour[evening] == wanted {
                hours = evening
            } else if !periodTurned {
                hours = current.hour < 12 ? morning : evening
            } else if abs(periodOfHour[evening] - wanted) <= abs(periodOfHour[morning] - wanted) {
                hours = evening
            } else {
                hours = morning
            }
        }
        let date = showsDay ? firstDay.plusDays(day.index) : current.date
        current = PickerDateTime(date: date, hour: hours, minute: minute.index, second: current.second)
        if period.index != periodOfHour[hours] {
            period.index = periodOfHour[hours]
        }
        onChange?()
    }

    func setRange(min: PickerDate, max: PickerDate) {
        minDate = min
        maxDate = max
        fillDays(around: current.date)
        show(current)
    }

    /// `TimeWheels.setEnabled`: the frame and its four columns. / 外框與四個欄位。
    func setEnabled(_ enabled: Bool) {
        weakView?.view?.setEnabled(enabled)
        for column in columns { column.view?.setEnabled(enabled) }
    }

    var view: AndroidKit.View? { weakView?.view }

    func measure(_ view: SwiftViewGroup, widthSpec: Int32, heightSpec: Int32) {
        view.superOnMeasure(
            exactlyMeasureSpec(javaRound(320 * density)),
            exactlyMeasureSpec(javaRound(216 * density))
        )
    }

    func onDraw(_ view: SwiftViewGroup, canvas: AndroidGraphics.Canvas) {
        view.superOnDraw(canvas)
        PickerSelectionBar.draw(canvas, paint: paint, foreground: foreground, height: view.getHeight(), density: density)
    }
}

// swiftlint:enable force_try
