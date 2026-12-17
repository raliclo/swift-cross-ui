import AndroidGraphics
import AndroidKit
import SwiftJava

// swiftlint:disable force_try

/// UIDatePicker's date wheels: month, day and year columns over one selection bar, to
/// measurements from UIKitBackend (P41 and P90, 2026-10-10), in points = dp. 320 x 216; the
/// bar 301 x 34 across the middle, (118, 118, 128) at 8%, fully rounded.
///
/// The columns follow the region, as UIKit's do. Their order is the order the region writes
/// a date in (the `yMMMMd` pattern): August | 24 | 2025 in en_US, 24 | August | 2025 in
/// en_GB, 2025年 | 8月 | 24日 in zh_TW. Their text is the region's pattern for that one field
/// (`d` is "24." in de_DE and "24日" in ja_JP; `y` is "2025." in hu_HU). They are laid out
/// as wide as their widest text plus padding and centred together on x 156.45: a month
/// name left-aligned 17.2 into its column with 7.8 after it, a number centred with 18.8
/// either side. That is what en_US, en_GB and it_IT measure (August from x 28, 24 on
/// x 180.5, 2025 on x 256.8 in en_US; Italian's shorter months move its day 3 right and
/// its year 4 left).
///
/// A `SwiftViewGroup` (a FrameLayout) driven by this object since 2026-12-17; it was
/// `DateWheels.kt`, and every step below is that file's.
///
/// UIDatePicker 的日期滾輪：月、日、年三欄共用一條選取列，尺寸取自 UIKitBackend(P41 與 P90,2026-10-10),單位 pt = dp。
/// 320 x 216;選取列 301 x 34 橫過中央、(118, 118, 128) 8%、兩端全圓。欄位跟著地區走，與 UIKit 相同：順序是該地區書寫日期的
/// 順序(`yMMMMd` 樣式):en_US 是 August | 24 | 2025,en_GB 是 24 | August | 2025,zh_TW 是 2025年 | 8月 | 24日;文字是
/// 該地區對那一個欄位的樣式(`d` 在 de_DE 是「24.」、在 ja_JP 是「24日」;`y` 在 hu_HU 是「2025.」)。每一欄的寬度是它最寬的文字加內距,
/// 三欄合起來以 x 156.45 為中心：月份名稱靠左、欄內前留 17.2 後留 7.8;數字置中、兩側各 18.8。這是 en_US、en_GB 與 it_IT 量到的
/// 結果(en_US:August 自 x 28、24 在 x 180.5、2025 在 x 256.8;義大利文的月份較短，日右移 3、年左移 4)。
/// 自 2026-12-17 起是由這個物件驅動的 `SwiftViewGroup`(FrameLayout);之前是 `DateWheels.kt`,下方每一步都照那個檔案。
final class DateWheelsHooks: SwiftViewGroupHooks {
    let hooks: SwiftHooks = [.measure, .onDraw]

    var onChange: (() -> Void)?

    let month: WheelColumnHooks
    let day: WheelColumnHooks
    let year: WheelColumnHooks
    private let density: Float
    private let paint: AndroidGraphics.Paint
    private var firstYear = 1
    private var lastYear = 9999
    private var dayPattern = "d"
    private var yearPattern = "y"
    private var weakView: WeakPickerView?
    private(set) var locale: PickerLocale

    var foreground: Int32 = PickerColor.black {
        didSet {
            month.foreground = foreground
            day.foreground = foreground
            year.foreground = foreground
            weakView?.view?.invalidate()
        }
    }

    private init(density: Float, locale: PickerLocale, environment: JNIEnvironment?) {
        self.density = density
        self.locale = locale
        month = WheelColumnHooks(density: density, environment: environment)
        day = WheelColumnHooks(density: density, environment: environment)
        year = WheelColumnHooks(density: density, environment: environment)
        paint = AndroidGraphics.Paint(1, environment: environment)
    }

    /// The wheels and their view, showing `today`, as `DateWheels(context)` was.
    /// 滾輪與其 view,顯示 `today`,同 `DateWheels(context)`。
    static func make(
        _ context: AndroidKit.Context?,
        density: Float,
        locale: PickerLocale,
        today: PickerDate,
        environment: JNIEnvironment?
    ) -> (SwiftViewGroup, DateWheelsHooks) {
        let wheels = DateWheelsHooks(density: density, locale: locale, environment: environment)
        let view = SwiftViewGroup(context, hooks: wheels, environment: environment)
        wheels.weakView = WeakPickerView(view)
        wheels.month.wraps = true
        wheels.day.wraps = true
        for column in [wheels.month, wheels.day, wheels.year] {
            // FrameLayout's own default, MATCH_PARENT both ways; arrange() replaces it.
            // FrameLayout 自己的預設(兩向 MATCH_PARENT);arrange() 會取代它。
            view.addView(
                column.makeView(context, environment: environment),
                AndroidKit.FrameLayout.LayoutParams(-1, -1, environment: environment)
                    .as(AndroidKit.ViewGroup.LayoutParams.self)
            )
        }
        wheels.arrange()
        let changed: (Int) -> Void = { [weak wheels] _ in
            guard let wheels else { return }
            // The day column follows the month's length. 日那一欄跟著該月的天數。
            let current = wheels.value
            wheels.day.items = wheels.days(current.lengthOfMonth)
            wheels.day.index = current.day - 1
            wheels.onChange?()
        }
        wheels.month.onChange = changed
        wheels.day.onChange = changed
        wheels.year.onChange = changed
        wheels.value = today
        return (view, wheels)
    }

    func setLocale(_ newLocale: PickerLocale) {
        locale = newLocale
        let shown = value
        arrange()
        value = shown
    }

    var value: PickerDate {
        get {
            let shownYear = firstYear + year.index
            let shownMonth = month.index + 1
            let length = PickerDate.lengthOfMonth(year: shownYear, month: shownMonth)
            return PickerDate(year: shownYear, month: shownMonth, day: min(day.index + 1, length))
        }
        set {
            year.index = min(max(newValue.year - firstYear, 0), lastYear - firstYear)
            month.index = newValue.month - 1
            day.items = days(newValue.lengthOfMonth)
            day.index = newValue.day - 1
        }
    }

    /// A one-field pattern with its number put in: "d日" and 24 give "24日".
    /// 把數字填進只有一個欄位的樣式:「d日」與 24 得到「24日」。
    private func fill(_ pattern: String, _ letter: Unicode.Scalar, _ number: Int) -> String {
        var text = String.UnicodeScalarView()
        var written = false
        var quoted = false
        for character in pattern.unicodeScalars {
            if character == "'" {
                quoted.toggle()
            } else if !quoted && character == letter {
                if !written { text.append(contentsOf: locale.number(number).unicodeScalars) }
                written = true
            } else {
                text.append(character)
            }
        }
        return String(text)
    }

    private func days(_ count: Int) -> WheelItems {
        let pattern = dayPattern
        return WheelItems(count: count) { [weak self] index in
            self?.fill(pattern, "d", index + 1) ?? ""
        }
    }

    private func years() -> WheelItems {
        let pattern = yearPattern
        let first = firstYear
        return WheelItems(count: lastYear - firstYear + 1) { [weak self] index in
            self?.fill(pattern, "y", first + index) ?? ""
        }
    }

    /// The width UIKit's 23-point text takes: 13 a digit, and the rest as measured here.
    /// UIKit 23 點字的寬度：每個數字 13,其餘照這裡量。
    private func width(_ text: String) -> Float {
        paint.setTextSize(23)
        let scalars = text.unicodeScalars
        let digits = scalars.filter(\.isPickerDigit).count
        var others = String.UnicodeScalarView()
        others.append(contentsOf: scalars.filter { !$0.isPickerDigit })
        // Arabic-Indic digits are narrower in UIKit's font: 10 each (٢٠٢٥ is 38 wide).
        // 阿拉伯-印度數字在 UIKit 的字型裡較窄：每個 10(٢٠٢٥ 寬 38)。
        let digit: Float = scalars.contains { ("٠"..."٩").contains($0) } ? 10 : 13
        return digit * Float(digits) + paint.measureText(String(others))
    }

    private struct Placed {
        let column: WheelColumnHooks
        let isName: Bool
        let widest: Float
        let isYear: Bool
        let isMonth: Bool
    }

    private func arrange() {
        let generator = try! JavaClass<DatePickerPatternGenerator>().getInstance(locale.java)!
        // Each field as the region's full date writes it: the letters of the field and
        // whatever is written straight after them. "d. MMMM y" makes the day "24." in
        // de_DE; "y年M月d日" makes "2025年", "8月" and "24日"; "MMMM d, y" makes "24", a
        // comma being left out as UIKit leaves it out. The month is in the form the
        // date uses (elokuuta in fi_FI, not elokuu).
        // 每個欄位都照該地區完整日期的寫法：欄位的字母，加上緊接在後面寫的東西。「d. MMMM y」讓 de_DE 的日成為「24.」;
        // 「y年M月d日」得到「2025年」「8月」「24日」;「MMMM d, y」得到「24」(逗號略去,UIKit 也略去)。月份用日期中的
        // 詞形(fi_FI 是 elokuuta,不是 elokuu)。
        let full = try! generator.getBestPattern("yMMMMd")
        let scalars = Array(full.unicodeScalars)
        var counts: [Unicode.Scalar: Int] = [:]
        var suffixes: [Unicode.Scalar: String] = [:]
        let stops = Set("yMLdE,".unicodeScalars)
        var index = 0
        while index < scalars.count {
            let letter = scalars[index]
            if letter != "y" && letter != "M" && letter != "L" && letter != "d" {
                if letter == "'" {
                    index = scalars[(index + 1)...].firstIndex(of: "'") ?? scalars.count
                }
                index += 1
                continue
            }
            var end = index
            while end < scalars.count && scalars[end] == letter { end += 1 }
            var suffix = String.UnicodeScalarView()
            var after = end
            var quoted = false
            while after < scalars.count {
                let character = scalars[after]
                if character == "'" {
                    quoted.toggle()
                } else if !quoted && (character.isPickerWhitespace || stops.contains(character)) {
                    break
                } else {
                    suffix.append(character)
                }
                after += 1
            }
            let field: Unicode.Scalar = letter == "L" ? "M" : letter
            counts[field] = end - index
            suffixes[field] = String(suffix)
            index = end
        }
        dayPattern = "d'\(suffixes["d"] ?? "")'"
        // An Arabic year carries its era, as UIKit writes it: ٢٠٢٥ م. The region's own
        // pattern for a date has no era in it, so this one is by language.
        // 阿拉伯文的年帶著紀元，與 UIKit 的寫法相同:٢٠٢٥ م。該地區自己的日期樣式裡沒有紀元，所以這一條是依語言決定的。
        let era: String
        if locale.language == "ar" {
            let names = DatePickerICUFormat("G", locale.uLocale)
            era = " " + names.format(DatePickerJavaDate(1_000_000_000_000))
        } else {
            era = ""
        }
        yearPattern = "y'\(suffixes["y"] ?? "")\(era)'"
        let monthLetters = counts["M"] ?? 4
        let monthSuffix = suffixes["M"] ?? ""
        let monthNames: [String]
        if monthLetters >= 3 {
            let names = DatePickerICUFormat("MMMM", locale.uLocale)
            names.setTimeZone(try! JavaClass<DatePickerICUTimeZone>().getTimeZone("UTC"))
            // Capitalised where the region capitalises an item in a list (Августа in
            // ru_RU, agosto in pt_BR), as UIKit shows them.
            // 該地區會把清單項目大寫時就大寫(ru_RU 是 Августа,pt_BR 是 agosto),與 UIKit 顯示的相同。
            names.setContext(try! JavaClass<DatePickerDisplayContext>().CAPITALIZATION_FOR_UI_LIST_OR_MENU)
            monthNames = (1...12).map {
                let noon = PickerDate(year: 2001, month: $0, day: 15).epochMillis(plus: 43_200_000)
                return names.format(DatePickerJavaDate(noon)) + monthSuffix
            }
        } else {
            monthNames = (1...12).map { locale.number($0) + monthSuffix }
        }
        month.items = WheelItems(monthNames)
        year.items = years()
        day.items = days(31)

        let order = Array(full.unicodeScalars.map { $0 == "L" ? "M" : $0 })
        let columns: [(Unicode.Scalar, WheelColumnHooks)] = [("y", year), ("M", month), ("d", day)]
        let sorted = columns.enumerated().sorted { lhs, rhs in
            let left = order.firstIndex(of: lhs.element.0) ?? 99
            let right = order.firstIndex(of: rhs.element.0) ?? 99
            return left != right ? left < right : lhs.offset < rhs.offset
        }.map(\.element)
        // Each column is its widest text and its padding; the three together are
        // centred on x 156.45, the middle of the selection bar less its inset.
        // 每一欄是它最寬的文字加上內距；三欄合起來以 x 156.45 為中心(選取列的中心扣掉其內縮)。
        let placed = sorted.map { letter, column -> Placed in
            let isName = letter == "M" && !monthNames.contains { $0.unicodeScalars.contains(where: \.isPickerDigit) }
            let widest: Float
            switch letter {
                case "M": widest = monthNames.map { width($0) }.max() ?? 0
                case "d": widest = width(fill(dayPattern, "d", 28))
                default: widest = width(fill(yearPattern, "y", 2028))
            }
            return Placed(column: column, isName: isName, widest: widest, isYear: letter == "y", isMonth: letter == "M")
        }
        func before(_ item: Placed) -> Float { item.isName ? 17.2 : 18.8 }
        // A year that is not the last column has the next one close behind it: 17
        // between 2025. and augusztus in hu_HU, 19 between 2025年 and 8月 in zh_TW,
        // where a day is followed at 36.
        // 不是最後一欄的年，下一欄緊跟在後:hu_HU 的 2025. 與 augusztus 之間是 17,zh_TW 的 2025年 與 8月 之間是 19;
        // 日的後面則隔 36。
        func after(_ item: Placed, last: Bool) -> Float {
            if item.isName { return 7.8 }
            if item.isYear && !last { return -3 }
            // A month written as a number (8月) has the day 43 after it, not 50.
            // 以數字寫的月份(8月)後面的日隔 43,不是 50。
            if item.isMonth { return 12 }
            return 18.8
        }
        var total = 0.0
        for (position, item) in placed.enumerated() {
            total += Double(before(item) + item.widest + after(item, last: position == placed.count - 1))
        }
        var x = 156.45 - Float(total) / 2
        for (position, item) in placed.enumerated() {
            item.column.align = item.isName ? .left : .center
            item.column.anchor = item.isName ? before(item) : before(item) + item.widest / 2
            let span = before(item) + item.widest + after(item, last: position == placed.count - 1)
            let params = AndroidKit.FrameLayout.LayoutParams(
                Int32(javaRound(span * density)),
                Int32(javaRound(216 * density))
            )
            params.leftMargin = Int32(javaRound(x * density))
            item.column.view?.setLayoutParams(params.as(AndroidKit.ViewGroup.LayoutParams.self))
            x += span
        }
        weakView?.view?.requestLayout()
    }

    func setRange(min: PickerDate, max: PickerDate) {
        let current = value
        firstYear = Swift.min(Swift.max(min.year, 1), 9999)
        lastYear = Swift.min(Swift.max(max.year, firstYear), 9999)
        year.items = years()
        value = current
    }

    /// `DateWheels.setEnabled`: the frame and its three columns. / 外框與三個欄位。
    func setEnabled(_ enabled: Bool) {
        weakView?.view?.setEnabled(enabled)
        for column in [month, day, year] { column.view?.setEnabled(enabled) }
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

/// The 301 x 34 bar behind the selected row of the date and time wheels.
/// 日期與時間滾輪選取列後方那條 301 x 34 的橫條。
enum PickerSelectionBar {
    static func draw(
        _ canvas: AndroidGraphics.Canvas,
        paint: AndroidGraphics.Paint,
        foreground: Int32,
        height: Int32,
        density: Float
    ) {
        paint.setColor(PickerColor.argb(PickerColor.isLight(foreground) ? 46 : 20, 118, 118, 128))
        let middle = Float(height) / 2
        canvas.drawRoundRect(
            9.3 * density, middle - 17 * density, 310.3 * density, middle + 17 * density,
            17 * density, 17 * density, paint
        )
    }
}

// swiftlint:enable force_try
