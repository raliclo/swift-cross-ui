// P90: the wheel date pickers in one region after another (2026-10-10).
//
// A wheel is not the same wheel everywhere. UIDatePicker orders its columns as the region writes a
// date -- August | 24 | 2025 in en_US, 24 | August | 2025 in en_GB, 2025年 | 8月 | 24日 in zh_TW --
// and puts AM/PM before the hours in some (zh, ko) and leaves it out in others (de, fr). P41 only ever
// showed the simulator's own region, so AndroidBackend's wheels were drawn to en_US and en_GB alone.
//
// The buttons set `\.locale` for the three wheels below them: a date, a time, and a date with a time.
// An action file presses one by its text (`taplabel`) and the capture is compared across backends.
//
// Pass: for each region the three wheels show the same columns, in the same order, with the same text
// on every backend that has a wheel style.
//
// P90：一個地區接一個地區地看 wheel 樣式的日期選擇器(2026-10-10)。滾輪並不是到處都一樣:UIDatePicker 依地區書寫日期的
// 方式排欄位——en_US 是 August | 24 | 2025,en_GB 是 24 | August | 2025,zh_TW 是 2025年 | 8月 | 24日——有些地區把
// 上午／下午放在小時之前(zh、ko),有些沒有這一欄(de、fr)。P41 只顯示過模擬器自己的地區，所以 AndroidBackend 的滾輪只照
// en_US 與 en_GB 畫過。按鈕替下方三個滾輪(日期、時間、日期加時間)設定 `\.locale`;動作檔以文字按下其中一個(`taplabel`),
// 擷圖再跨 backend 比對。通過：每個地區的三個滾輪，在每個有 wheel 樣式的 backend 上欄位相同、順序相同、文字相同。

import DefaultBackend
import Foundation
@_spi(Backends) import SwiftCrossUI
#if canImport(CGtk)
    import CGtk
#elseif canImport(UIKitBackend)
    import UIKit
#elseif canImport(AppKitBackend)
    import AppKit
#endif

enum P90Log {
    /// Appends a line to p90-debug-events.log (SCUI_DEBUG_EVENTS_DIR) and stdout. / 在 p90-debug-events.log 與 stdout 加一行。
    static func write(_ message: String) {
        FileHandle.standardOutput.write(Data(("[P90] \(message)\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p90-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    /// A label and the middle of it in its window, y downwards. / 一個標籤與它在視窗中的中心，y 向下。
    struct Placed {
        let text: String
        let x: Double
        let y: Double
    }

    /// On macOS both backends show wheels made of ordinary labels, the chosen ones on one line: the line that has the
    /// start date's year, then the first line below it that has its minutes, 46, each from left to right.
    /// macOS 上兩個 backend 的滾輪都由一般標籤組成，被選中的排在同一行：先是含起始日期年份的那一行，再來是其下第一個含分鐘 46
    /// 的那一行，各自由左到右。
    static func chosen(in texts: [Placed]) -> [String] {
        func line(_ anchor: Placed) -> [String] {
            texts.filter { abs($0.y - anchor.y) < 6 }.sorted { $0.x < $1.x }.map(\.text)
        }
        let down = texts.sorted { $0.y < $1.y }
        guard let year = down.first(where: { $0.text.contains("2025") }) else { return [] }
        let minutes = down.first { $0.text == "46" && $0.y > year.y + 40 }
        return line(year) + (minutes.map(line) ?? [])
    }

    /// The row each wheel column has chosen, read from what the platform holds, in the order it is laid out:
    /// UIPickerView's components on iOS, labels on macOS, the lists, drop-down and number fields that make the wheel
    /// with GTK elsewhere. nil where the app does not read them (WinUI, Android), which are read off the capture.
    /// 每個滾輪欄位選中的那一列，依版面順序從平台持有的東西讀出:iOS 上是 UIPickerView 的各 component,macOS 上是標籤，其他平台的
    /// GTK 上是組成滾輪的清單、下拉選單與數字欄位。app 不讀取的平台(WinUI、Android)為 nil,從擷圖讀取。
    @MainActor
    static func columns() -> [String]? {
        #if canImport(CGtk) && os(macOS)
            var texts: [Placed] = []
            func walk(_ widget: UnsafeMutablePointer<GtkWidget>, in window: UnsafeMutablePointer<GtkWidget>) {
                guard gtk_widget_get_opacity(widget) > 0 else { return }  // the column's longest label / 欄位中最長的標籤
                if g_type_check_instance_is_a(UnsafeMutablePointer(OpaquePointer(widget)), gtk_label_get_type()) != 0,
                    gtk_widget_get_mapped(widget) != 0
                {
                    var from = graphene_point_t(
                        x: Float(gtk_widget_get_width(widget)) / 2, y: Float(gtk_widget_get_height(widget)) / 2
                    )
                    var to = graphene_point_t()
                    if gtk_widget_compute_point(widget, window, &from, &to) != 0 {
                        let text = String(cString: gtk_label_get_text(OpaquePointer(widget)))
                        texts.append(Placed(text: text, x: Double(to.x), y: Double(to.y)))
                    }
                }
                var child = gtk_widget_get_first_child(widget)
                while let current = child {
                    walk(current, in: window)
                    child = gtk_widget_get_next_sibling(current)
                }
            }
            let toplevels = gtk_window_list_toplevels()
            defer { g_list_free(toplevels) }
            var node = toplevels
            while let current = node {
                if let raw = current.pointee.data {
                    let window = raw.assumingMemoryBound(to: GtkWidget.self)
                    walk(window, in: window)
                }
                node = current.pointee.next
            }
            return chosen(in: texts)
        #elseif canImport(CGtk)
            var found: [String] = []
            func text(in widget: UnsafeMutablePointer<GtkWidget>) -> String? {
                if g_type_check_instance_is_a(UnsafeMutablePointer(OpaquePointer(widget)), gtk_label_get_type()) != 0 {
                    return String(cString: gtk_label_get_text(OpaquePointer(widget)))
                }
                var child = gtk_widget_get_first_child(widget)
                while let current = child {
                    if let inner = text(in: current) { return inner }
                    child = gtk_widget_get_next_sibling(current)
                }
                return nil
            }
            func walk(_ widget: UnsafeMutablePointer<GtkWidget>) {
                // The time wheel's AM/PM is a drop-down on GTK, beside the hours. / GTK 上時間滾輪的上午/下午是下拉選單，在小時旁邊。
                if g_type_check_instance_is_a(UnsafeMutablePointer(OpaquePointer(widget)), gtk_drop_down_get_type()) != 0 {
                    if let item = gtk_drop_down_get_selected_item(OpaquePointer(widget)),
                        let string = gtk_string_object_get_string(OpaquePointer(item))
                    {
                        found.append(String(cString: string))
                    }
                    return
                }
                // And the hours and minutes are number fields. / 小時與分鐘是數字欄位。
                if g_type_check_instance_is_a(UnsafeMutablePointer(OpaquePointer(widget)), gtk_spin_button_get_type()) != 0 {
                    found.append("\(Int(gtk_spin_button_get_value(OpaquePointer(widget))))")
                    return
                }
                if g_type_check_instance_is_a(UnsafeMutablePointer(OpaquePointer(widget)), gtk_list_box_get_type()) != 0 {
                    if let row = gtk_list_box_get_selected_row(OpaquePointer(widget)) {
                        found.append(text(in: UnsafeMutablePointer<GtkWidget>(OpaquePointer(row))) ?? "")
                    }
                    return
                }
                var child = gtk_widget_get_first_child(widget)
                while let current = child {
                    walk(current)
                    child = gtk_widget_get_next_sibling(current)
                }
            }
            let toplevels = gtk_window_list_toplevels()
            defer { g_list_free(toplevels) }
            var node = toplevels
            while let current = node {
                if let raw = current.pointee.data { walk(raw.assumingMemoryBound(to: GtkWidget.self)) }
                node = current.pointee.next
            }
            return found
        #elseif canImport(UIKitBackend)
            var found: [String] = []
            func texts(in view: UIView) -> [String] {
                if let label = view as? UILabel, let text = label.text, !text.isEmpty { return [text] }
                return view.subviews.flatMap(texts)
            }
            func walk(_ view: UIView) {
                guard let picker = view as? UIPickerView else {
                    view.subviews.forEach(walk)
                    return
                }
                for component in 0..<picker.numberOfComponents {
                    let row = picker.view(forRow: picker.selectedRow(inComponent: component), forComponent: component)
                    found.append(row.map { texts(in: $0).joined(separator: " ") } ?? "")
                }
            }
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).forEach(walk)
            return found
        #elseif canImport(AppKitBackend)
            var texts: [Placed] = []
            func walk(_ view: NSView) {
                // Each column also holds its longest label, at no opacity, to keep its width. / 每一欄還有一個不透明度為 0 的
                // 最長標籤，用來保持寬度。
                guard view.alphaValue > 0 else { return }
                if let field = view as? NSTextField, !field.stringValue.isEmpty {
                    let middle = field.convert(NSPoint(x: field.bounds.midX, y: field.bounds.midY), to: nil)
                    texts.append(Placed(text: field.stringValue, x: middle.x, y: -middle.y))
                }
                view.subviews.forEach(walk)
            }
            NSApplication.shared.windows.compactMap(\.contentView).forEach(walk)
            return chosen(in: texts)
        #else
            return nil
        #endif
    }

    /// zh_TW, the region the action files choose: the date reads year, month, day, and the time wheel puts 上午 or 下午
    /// before the hours. en_US has month, day, year, and AM/PM last. / 動作檔選的 zh_TW:日期依序為年、月、日，時間滾輪
    /// 把上午或下午放在小時之前。en_US 則是月、日、年，且 AM/PM 在最後。
    @MainActor
    static func judge(_ region: String) {
        guard let columns = columns() else {
            write("columns in \(region): not read on this backend")
            return
        }
        write("columns in \(region): \(columns.joined(separator: " | "))")
        guard region == "zh_TW" else { return }
        let right =
            columns.count >= 5 && columns[0].contains("2025") && columns[1].contains("8")
            && (columns[2].contains("24") || columns[2].contains("23"))
            && (columns[3].contains("上午") || columns[3].contains("下午"))
        write(right ? "P90 PASS" : "P90 FAIL (want 2025, 8, 24, then 上午 or 下午 first in the time wheel)")
    }
}

@main
struct P90App: App {
    var body: some Scene {
        WindowGroup("P90 wheels by region") {
            #hotReloadable {
                P90View()
            }
        }
        .defaultSize(width: 400, height: 820)
    }
}

struct P90View: View {
    static let regions: [[String]] = [
        // Five to a row: six were wider than a 411 dp screen, so pressing one of the
        // last two scrolled the page and the capture showed the wheels cut off.
        // 一列五個：六個比 411 dp 的螢幕寬，按最後兩個時整頁會被捲動，擷圖裡的滾輪就被切掉。
        ["en_US", "en_GB", "de_DE", "fr_FR", "es_ES"],
        ["it_IT", "nl_NL", "sv_SE", "fi_FI", "pl_PL"],
        ["hu_HU", "ru_RU", "tr_TR", "pt_BR", "zh_TW"],
        ["zh_CN", "ja_JP", "ko_KR", "th_TH", "hi_IN"],
        ["he_IL", "ar_SA"],
    ]

    static let start = Date(timeIntervalSince1970: 1_756_000_000)

    @State var region = "en_US"
    @State var date = P90View.start
    @State var time = P90View.start
    @State var both = P90View.start

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("P90: wheels in \(region)")
                .font(.system(size: 13))

            ForEach(P90View.regions, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { name in
                        Button(name) { region = name }
                            .font(.system(size: 13))
                    }
                }
            }

            // On macOS too since 2026-10-18: AppKit and GTK draw the wheel in Swift.
            // 自 2026-10-18 起 macOS 上也有:AppKit 與 GTK 以 Swift 畫滾輪。
            DatePicker("", selection: $date, displayedComponents: .date)
                .datePickerStyle(.wheel)
            DatePicker("", selection: $time, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel)
            DatePicker("", selection: $both, displayedComponents: [.date, .hourAndMinute])
                .datePickerStyle(.wheel)
        }
        .environment(\.locale, Locale(identifier: region))
        .padding(8)
        // Clear of the floating view-mode control at the top left. 避開左上角浮動的檢視模式控制項。
        .padding(.top, 28)
        .onAppear { P90Log.write("RENDER COMPLETE -- P90 ready") }
        .onChange(of: region) {
            let wanted = region
            // Long enough for the wheels to be rebuilt and to settle. / 足夠讓滾輪重建並停穩。
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                MainActor.assumeIsolated { P90Log.judge(wanted) }
            }
        }
    }
}
