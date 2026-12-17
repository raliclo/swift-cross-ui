@_spi(Backends) import SwiftCrossUI
import AndroidKit
import SwiftJava
import Foundation

extension AndroidBackend: BackendFeatures.DatePickers {
    public func createDatePicker() -> Widget {
        // TODO(bbrk24): Once DatePickerStyle is more like PickerStyle, the FrameLayout wrapper will
        //   be unnecessary
        AndroidKit.FrameLayout(Self.activity, environment: Self.env)
    }

    /// The date's wall-clock fields in `timeZone`, with the ISO year (1 BC is year 0), as the
    /// pickers read a `LocalDateTime`. / 該日期在 `timeZone` 中的牆上時鐘欄位，年份採 ISO(西元前 1 年為 0 年),
    /// 與選擇器讀 `LocalDateTime` 的方式相同。
    private static func getPickerDateTime(
        date: Foundation.Date,
        timeZone: Foundation.TimeZone
    ) -> PickerDateTime {
        var calendar = Foundation.Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        let components = calendar.dateComponents(
            [.era, .year, .month, .day, .hour, .minute, .second],
            from: date
        )

        // era 0 = BC, 1 = AD
        let year = components.era == 0 ? 1 - components.year! : components.year!

        return PickerDateTime(
            date: PickerDate(year: year, month: components.month!, day: components.day!),
            hour: components.hour!,
            minute: components.minute!,
            second: components.second!
        )
    }

    private static func getFoundationDate(
        pickerDateTime: PickerDateTime,
        timeZone: Foundation.TimeZone
    ) -> Foundation.Date {
        var calendar = Foundation.Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        let year = pickerDateTime.date.year

        let components = DateComponents(
            calendar: calendar,
            timeZone: timeZone,
            era: year <= 0 ? 0 : 1,
            year: year <= 0 ? 1 - year : year,
            month: pickerDateTime.date.month,
            day: pickerDateTime.date.day,
            hour: pickerDateTime.hour,
            minute: pickerDateTime.minute,
            second: pickerDateTime.second
        )

        return calendar.date(from: components)!
    }

    public func updateDatePicker(
        _ datePicker: Widget,
        environment: EnvironmentValues,
        date: Foundation.Date,
        range: ClosedRange<Foundation.Date>,
        components: DatePickerComponents,
        onChange: @escaping (Foundation.Date) -> Void
    ) {
        let frame = datePicker.as(AndroidKit.FrameLayout.self)!
        var control = PickerControl.of(frame.getChildAt(0))
        let density = AndroidBackend.density { frame.getResources().getDisplayMetrics().density }

        // Each style is a LinearLayout carrying its control (see `PickerControl`); a change
        // of style replaces the frame's child, as it did when the styles were Kotlin classes.
        // 每種樣式都是帶著其 control 的 LinearLayout(見 `PickerControl`);樣式改變時替換外框的子 view,
        // 與這些樣式還是 Kotlin 類別時相同。
        let wanted: PickerControl.Type
        switch environment.backendDatePickerStyle {
            case .automatic, .compact:
                wanted = CompactPickerControl.self
            case .graphical:
                wanted = GraphicalPickerControl.self
            case .wheel:
                // Drawn to UIDatePicker's wheel rather than with the platform's Holo spinners;
                // see `WheelPickerControl`.
                // 依 UIDatePicker 的滾輪繪製，而不是用平台的 Holo 滾輪；見 `WheelPickerControl`。
                wanted = WheelPickerControl.self
        }
        if let current = control, type(of: current) == wanted {
            // The style this frame already shows. / 外框已經顯示的樣式。
        } else {
            frame.removeAllViews()
            let layout: AndroidKit.LinearLayout
            if wanted == CompactPickerControl.self {
                layout = CompactPickerControl.make(Self.activity, density: density, environment: Self.env)
            } else if wanted == GraphicalPickerControl.self {
                layout = GraphicalPickerControl.make(Self.activity, density: density, environment: Self.env)
            } else {
                layout = WheelPickerControl.make(Self.activity, density: density, environment: Self.env)
            }
            frame.addView(layout)
            control = PickerControl.of(layout)
        }

        guard let control else {
            preconditionFailure("datePicker must be set by switch above, but was not")
        }

        // Every style: the calendar and the wheels draw their own text. 每種樣式都要：月曆與滾輪自己畫文字。
        control.setForegroundColor(
            environment.suggestedForegroundColor.resolve(in: environment).asColorInt()
        )
        control.setComponents(Int32(components.rawValue))
        control.setRange(
            min: Self.getPickerDateTime(date: range.lowerBound, timeZone: environment.timeZone),
            max: Self.getPickerDateTime(date: range.upperBound, timeZone: environment.timeZone)
        )
        control.value = Self.getPickerDateTime(date: date, timeZone: environment.timeZone)
        control.setEnabled(environment.isEnabled)
        control.setLocale(PickerLocale.of(getJavaLocale(for: environment.locale)))

        control.action = { [weak control] in
            guard let control else { return }
            let date = Self.getFoundationDate(
                pickerDateTime: control.value,
                timeZone: environment.timeZone
            )
            onChange(date)
        }
    }
}
