import AndroidGraphics
import AndroidKit
import SwiftJava

// swiftlint:disable force_try

/// One month drawn as UIDatePicker's inline calendar, to the measurements taken from
/// UIKitBackend on an iPhone 17 Pro Max simulator (iOS 27, P41, 2026-10-10), in points = dp:
///
///   320 x 324. Title "August 2025" semibold 17 from x 12, centred on y 34, a small tinted
///   chevron after it; previous / next chevrons centred on x 259 and 304.5. Weekday
///   initials (SUN...) semibold 13 in secondary label grey, centred on y 76.5. Days regular
///   20, columns 45.43 apart from x 22.7, rows 38 apart from y 104. The selected day is a
///   38-wide disc in the label colour with the number semibold in the background colour.
///   Tint (0, 136, 255), or (0, 145, 255) on dark.
///
/// Tapping the title swaps the month for a month and year wheel, as UIKit does: the title
/// turns to the tint, its chevron points down, the two arrows go, and a 216-high wheel
/// sits from y 75.7 over a 303 x 34 bar -- month names left-aligned at x 54, years centred
/// on x 228.7. Tapping the title again brings the month back.
///
/// The framework's DatePicker was Material's: a coloured header, 40 dp rows, a purple-grey
/// disc, and no height at all when measured without one.
///
/// A `SwiftViewGroup` driven by this object since 2026-12-17; it was
/// `InlineCalendarView.kt`. The month names and weekday initials are read once per locale
/// here, where the Kotlin read `DateFormatSymbols` on every draw.
///
/// 把一個月畫成 UIDatePicker 的 inline 月曆，尺寸取自 iPhone 17 Pro Max 模擬器上的 UIKitBackend
/// (iOS 27,P41,2026-10-10),單位 pt = dp:320 x 324;標題半粗體 17、自 x 12 起、中心 y 34,後接一個
/// 小的 tint 色箭頭；上／下個月箭頭中心在 x 259 與 304.5;星期縮寫半粗體 13、次要標籤灰、中心 y 76.5;
/// 日期常規 20,欄距 45.43(自 x 22.7)、列距 38(自 y 104);選中的日期是直徑 38、標籤色的圓，數字半粗體、
/// 背景色。tint 為 (0, 136, 255),深色時 (0, 145, 255)。
/// 點標題會把月份換成「月＋年」滾輪，與 UIKit 相同：標題變成 tint 色、箭頭朝下、兩個翻月箭頭消失，一個高 216 的滾輪
/// 從 y 75.7 開始，底下是 303 x 34 的選取列——月份名稱靠左於 x 54,年份置中於 x 228.7。再點一次標題回到月份。
/// 框架的 DatePicker 是 Material 的樣子，而且不給高度時量出來完全沒有高度。
/// 自 2026-12-17 起是由這個物件驅動的 `SwiftViewGroup`;之前是 `InlineCalendarView.kt`。月份名稱與星期縮寫在這裡每個 locale
/// 只讀一次,Kotlin 則是每次繪製都讀 `DateFormatSymbols`。
final class InlineCalendarHooks: SwiftViewGroupHooks {
    let hooks: SwiftHooks = [.measure, .onDraw, .touch]

    var onChange: ((PickerDate) -> Void)?

    var selected: PickerDate {
        didSet {
            shown = (selected.year, selected.month)
            showInWheels()
            invalidate()
        }
    }

    var minDate = PickerDate.min {
        didSet { fillYears() }
    }

    var maxDate = PickerDate.max {
        didSet { fillYears() }
    }

    /// 1 for Monday to 7 for Sunday, as `DayOfWeek.value`. / 星期一為 1、星期日為 7。
    var firstDayOfWeek = 7 {
        didSet {
            weekdayNames = Self.weekdayInitials(locale, firstDayOfWeek: firstDayOfWeek)
            invalidate()
        }
    }

    private(set) var locale: PickerLocale

    /// The label colour; the disc's number takes its opposite. 標籤色；圓內數字取其相反色。
    var foreground: Int32 = PickerColor.black {
        didSet {
            month.foreground = foreground
            year.foreground = foreground
            invalidate()
        }
    }

    private var shown: (year: Int, month: Int)
    private var picking = false
    private var firstYear = 1
    private let month: WheelColumnHooks
    private let year: WheelColumnHooks
    private let density: Float
    private let paint: AndroidGraphics.Paint
    private let path: AndroidGraphics.Path
    private let semibold: AndroidGraphics.Typeface
    private let regular: AndroidGraphics.Typeface
    private let fill: AndroidGraphics.Paint.Style
    private let stroke: AndroidGraphics.Paint.Style
    private let round: (cap: AndroidGraphics.Paint.Cap, join: AndroidGraphics.Paint.Join)
    private let alignments: (left: AndroidGraphics.Paint.Align, center: AndroidGraphics.Paint.Align)
    private var titleEnd: Float = 0
    private var monthNames: [String]
    private var weekdayNames: [String]
    private var centring: [String: Float] = [:]
    private var weakView: WeakPickerView?

    private func dp(_ value: Float) -> Float { value * density }

    private var tint: Int32 {
        PickerColor.isLight(foreground) ? PickerColor.rgb(0, 145, 255) : PickerColor.rgb(0, 136, 255)
    }

    private init(density: Float, locale: PickerLocale, today: PickerDate, environment: JNIEnvironment?) {
        self.density = density
        self.locale = locale
        selected = today
        shown = (today.year, today.month)
        month = WheelColumnHooks(density: density, environment: environment)
        year = WheelColumnHooks(density: density, environment: environment)
        paint = AndroidGraphics.Paint(1, environment: environment)
        path = AndroidGraphics.Path(environment: environment)
        let typeface = try! JavaClass<AndroidGraphics.Typeface>(environment: environment)
        regular = typeface.DEFAULT!
        semibold = typeface.create(typeface.DEFAULT, 600, false)!
        let style = try! JavaClass<AndroidGraphics.Paint.Style>(environment: environment)
        fill = style.FILL!
        stroke = style.STROKE!
        round = (
            try! JavaClass<AndroidGraphics.Paint.Cap>(environment: environment).ROUND!,
            try! JavaClass<AndroidGraphics.Paint.Join>(environment: environment).ROUND!
        )
        let align = try! JavaClass<AndroidGraphics.Paint.Align>(environment: environment)
        alignments = (align.LEFT!, align.CENTER!)
        monthNames = Self.months(locale)
        weekdayNames = Self.weekdayInitials(locale, firstDayOfWeek: 7)
    }

    /// The calendar and its view, showing `today`, as `InlineCalendarView(context)` was.
    /// 月曆與其 view,顯示 `today`,同 `InlineCalendarView(context)`。
    static func make(
        _ context: AndroidKit.Context?,
        density: Float,
        locale: PickerLocale,
        today: PickerDate,
        environment: JNIEnvironment?
    ) -> (SwiftViewGroup, InlineCalendarHooks) {
        let calendar = InlineCalendarHooks(density: density, locale: locale, today: today, environment: environment)
        let view = SwiftViewGroup(context, hooks: calendar, environment: environment)
        calendar.weakView = WeakPickerView(view)
        calendar.month.align = .left
        calendar.month.anchor = Float(54) - Float(36)
        calendar.month.wraps = true
        calendar.year.anchor = Float(228.7) - Float(200)
        calendar.month.items = WheelItems(calendar.monthNames)
        let top = Int32(javaRound(calendar.dp(75.7)))
        let height = Int32(javaRound(calendar.dp(216)))
        let monthParams = AndroidKit.FrameLayout.LayoutParams(Int32(javaRound(calendar.dp(164))), height, environment: environment)
        monthParams.leftMargin = Int32(javaRound(calendar.dp(36)))
        monthParams.topMargin = top
        let monthView = calendar.month.makeView(context, environment: environment)
        view.addView(monthView, monthParams.as(AndroidKit.ViewGroup.LayoutParams.self))
        let yearParams = AndroidKit.FrameLayout.LayoutParams(Int32(javaRound(calendar.dp(110))), height, environment: environment)
        yearParams.leftMargin = Int32(javaRound(calendar.dp(200)))
        yearParams.topMargin = top
        let yearView = calendar.year.makeView(context, environment: environment)
        view.addView(yearView, yearParams.as(AndroidKit.ViewGroup.LayoutParams.self))
        // View.GONE is 8. / View.GONE 為 8。
        monthView.setVisibility(8)
        yearView.setVisibility(8)
        let turned: (Int) -> Void = { [weak calendar] _ in calendar?.turned() }
        calendar.month.onChange = turned
        calendar.year.onChange = turned
        calendar.fillYears()
        return (view, calendar)
    }

    private func turned() {
        // The same day in the month the wheels stopped on, as UIKit keeps it, inside
        // the month's length and the range.
        // 滾輪停下的那個月裡的同一天，與 UIKit 相同，並限制在該月天數與範圍之內。
        let targetYear = firstYear + year.index
        let targetMonth = month.index + 1
        let length = PickerDate.lengthOfMonth(year: targetYear, month: targetMonth)
        var date = PickerDate(year: targetYear, month: targetMonth, day: min(selected.day, length))
        if date < minDate { date = minDate }
        if date > maxDate { date = maxDate }
        if date != selected {
            selected = date
            onChange?(date)
        } else {
            showInWheels()
        }
    }

    func setLocale(_ newLocale: PickerLocale) {
        locale = newLocale
        monthNames = Self.months(newLocale)
        weekdayNames = Self.weekdayInitials(newLocale, firstDayOfWeek: firstDayOfWeek)
        month.items = WheelItems(monthNames)
        invalidate()
    }

    /// `DateFormatSymbols(locale).months.take(12)`. / 即 `DateFormatSymbols(locale).months.take(12)`。
    private static func months(_ locale: PickerLocale) -> [String] {
        Array(DatePickerTextSymbols(locale.java).getMonths().prefix(12))
    }

    /// The seven weekday initials in drawing order, upper-cased as the Kotlin did with
    /// `uppercase(locale)` (Java's `toUpperCase(Locale)`).
    /// 依繪製順序排列的七個星期縮寫，以 `uppercase(locale)`(Java 的 `toUpperCase(Locale)`)轉大寫，與 Kotlin 相同。
    private static func weekdayInitials(_ locale: PickerLocale, firstDayOfWeek: Int) -> [String] {
        let weekdays = DatePickerTextSymbols(locale.java).getShortWeekdays()
        return (0..<7).map { column in
            let day = (firstDayOfWeek - 1 + column) % 7 + 1
            // DayOfWeek 1 = Monday; DateFormatSymbols 1 = Sunday.
            // DayOfWeek 的 1 是星期一;DateFormatSymbols 的 1 是星期日。
            let name = weekdays[day % 7 + 1]
            return JavaString(name).as(DatePickerJavaString.self)!.toUpperCase(locale.java)
        }
    }

    private func fillYears() {
        firstYear = min(max(minDate.year, 1), 9999)
        let lastYear = min(max(maxDate.year, firstYear), 9999)
        year.items = WheelItems(count: lastYear - firstYear + 1) { [first = firstYear] in String(first + $0) }
        showInWheels()
    }

    private func showInWheels() {
        month.index = shown.month - 1
        year.index = min(max(shown.year - firstYear, 0), max(year.items.count - 1, 0))
    }

    private func invalidate() {
        weakView?.view?.invalidate()
    }

    /// `InlineCalendarView.setEnabled`: the frame, its two wheels, and a redraw.
    /// 外框、兩個滾輪，再重畫。
    func setEnabled(_ enabled: Bool) {
        weakView?.view?.setEnabled(enabled)
        month.view?.setEnabled(enabled)
        year.view?.setEnabled(enabled)
        invalidate()
    }

    var view: AndroidKit.View? { weakView?.view }

    func measure(_ view: SwiftViewGroup, widthSpec: Int32, heightSpec: Int32) {
        view.superOnMeasure(
            exactlyMeasureSpec(javaRound(dp(320))),
            exactlyMeasureSpec(javaRound(dp(324)))
        )
    }

    private func leadingBlanks() -> Int {
        let first = PickerDate(year: shown.year, month: shown.month, day: 1).dayOfWeek
        return (first - firstDayOfWeek + 7) % 7
    }

    /// A chevron pointing right, left (`turns` 2) or down (`turns` 1).
    /// 指向右、左(`turns` 2)或下(`turns` 1)的箭頭。
    private func chevron(
        _ canvas: AndroidGraphics.Canvas,
        _ centreX: Float,
        _ centreY: Float,
        _ height: Float,
        _ turns: Int,
        enabled: Bool
    ) {
        let half = height / 2
        let reach = height * 0.29
        path.rewind()
        path.moveTo(-reach, -half)
        path.lineTo(reach, 0)
        path.lineTo(-reach, half)
        paint.setStyle(stroke)
        paint.setStrokeWidth(height * 0.17)
        paint.setStrokeCap(round.cap)
        paint.setStrokeJoin(round.join)
        paint.setColor(tint)
        paint.setAlpha(enabled ? 255 : 77)
        let save = canvas.save()
        canvas.translate(centreX, centreY)
        canvas.rotate(90 * Float(turns))
        canvas.drawPath(path, paint)
        canvas.restoreToCount(save)
        paint.setStyle(fill)
    }

    /// `centreY - (descent + ascent) / 2` with the paint as it is now; the metrics are read
    /// once per typeface and size. / 以目前的 paint 計算;字體度量每個字型與字級只讀一次。
    private func centredBaseline(_ centreY: Float, _ key: String) -> Float {
        if let known = centring[key] { return centreY - known / 2 }
        let sum = paint.descent() + paint.ascent()
        centring[key] = sum
        return centreY - sum / 2
    }

    func onDraw(_ view: SwiftViewGroup, canvas: AndroidGraphics.Canvas) {
        view.superOnDraw(canvas)
        let enabled = view.isEnabled()
        let title = "\(monthNames[shown.month - 1]) \(shown.year)"
        _ = paint.setTypeface(semibold)
        paint.setTextSize(dp(17))
        paint.setTextAlign(alignments.left)
        paint.setColor(picking ? tint : foreground)
        paint.setAlpha(enabled ? 255 : 77)
        canvas.drawText(title, dp(12), centredBaseline(dp(34), "semibold 17"), paint)
        titleEnd = dp(12) + paint.measureText(title)
        chevron(canvas, titleEnd + dp(11), dp(34), dp(12), picking ? 1 : 0, enabled: enabled)

        if picking {
            paint.setColor(PickerColor.argb(PickerColor.isLight(foreground) ? 46 : 20, 118, 118, 128))
            canvas.drawRoundRect(dp(7.5), dp(183.7 - 17), dp(310.6), dp(183.7 + 17), dp(17), dp(17), paint)
            return
        }

        chevron(canvas, dp(259), dp(34), dp(17), 2, enabled: enabled)
        chevron(canvas, dp(304.5), dp(34), dp(17), 0, enabled: enabled)

        _ = paint.setTypeface(semibold)
        paint.setTextSize(dp(13))
        paint.setTextAlign(alignments.center)
        // secondaryLabel: (60, 60, 67) at 60%, or (235, 235, 245) at 60% on dark.
        // secondaryLabel:(60, 60, 67) 60%,深色時 (235, 235, 245) 60%。
        paint.setColor(
            PickerColor.isLight(foreground) ? PickerColor.argb(153, 235, 235, 245) : PickerColor.argb(153, 60, 60, 67)
        )
        let weekdayBaseline = centredBaseline(dp(76.5), "semibold 13")
        for (column, name) in weekdayNames.enumerated() {
            canvas.drawText(name, dp(22.7 + 45.43 * Float(column)), weekdayBaseline, paint)
        }

        let blanks = leadingBlanks()
        let length = PickerDate.lengthOfMonth(year: shown.year, month: shown.month)
        paint.setTextSize(dp(20))
        for day in 1...length {
            let cell = blanks + day - 1
            let x = dp(22.7 + 45.43 * Float(cell % 7))
            let y = dp(104 + 38 * Float(cell / 7))
            let date = PickerDate(year: shown.year, month: shown.month, day: day)
            let isSelected = date == selected
            let inRange = !(date < minDate) && !(date > maxDate)
            let key: String
            if isSelected {
                paint.setColor(foreground)
                paint.setAlpha(enabled ? 255 : 77)
                canvas.drawCircle(x, y, dp(19), paint)
                paint.setColor(PickerColor.isLight(foreground) ? PickerColor.black : PickerColor.rgb(255, 255, 255))
                _ = paint.setTypeface(semibold)
                key = "semibold 20"
            } else {
                paint.setColor(foreground)
                paint.setAlpha(enabled && inRange ? 255 : 77)
                _ = paint.setTypeface(regular)
                key = "regular 20"
            }
            canvas.drawText(String(day), x, centredBaseline(y, key), paint)
        }
    }

    private func setPicking(_ value: Bool) {
        picking = value
        showInWheels()
        // View.VISIBLE 0, GONE 8. / View.VISIBLE 為 0、GONE 為 8。
        month.view?.setVisibility(value ? 0 : 8)
        year.view?.setVisibility(value ? 0 : 8)
        invalidate()
    }

    func touchEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        if !view.isEnabled() { return false }
        // MotionEvent.ACTION_DOWN 0, ACTION_UP 1. / MotionEvent.ACTION_DOWN 為 0、ACTION_UP 為 1。
        let action = event.getActionMasked()
        if action == 0 { return true }
        if action != 1 { return true }
        let x = event.getX() / density
        let y = event.getY() / density
        if y < 56 {
            if x <= titleEnd / density + 24 {
                setPicking(!picking)
            } else if !picking && x >= 282 {
                shown = Self.month(after: shown, by: 1)
                invalidate()
            } else if !picking && x >= 236 {
                shown = Self.month(after: shown, by: -1)
                invalidate()
            }
            return true
        }
        if picking || y < 85 { return true }
        let column = min(max(Int(x / 45.43), 0), 6)
        let row = Int((y - 85) / 38)
        let day = row * 7 + column - leadingBlanks() + 1
        let length = PickerDate.lengthOfMonth(year: shown.year, month: shown.month)
        if day < 1 || day > length { return true }
        let date = PickerDate(year: shown.year, month: shown.month, day: day)
        if date < minDate || date > maxDate || date == selected { return true }
        selected = date
        onChange?(date)
        return true
    }

    /// `YearMonth.plusMonths`. / 即 `YearMonth.plusMonths`。
    private static func month(after month: (year: Int, month: Int), by count: Int) -> (year: Int, month: Int) {
        let total = month.year * 12 + (month.month - 1) + count
        let monthIndex = floorMod(total, 12)
        return ((total - monthIndex) / 12, monthIndex + 1)
    }
}

// swiftlint:enable force_try
