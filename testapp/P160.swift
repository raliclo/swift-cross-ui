#if canImport(CGtk)
    import CGtk
#endif
import DefaultBackend
import Foundation
@_spi(Backends) import SwiftCrossUI

#if canImport(UIKit)
    import UIKit
#endif

// P160: text follows the user's text size (Dynamic Type).
//
//   (no argument)    at the system's default size: Text in a text style is as large as under `.dynamicTypeSize(.large)`;
//                    `.dynamicTypeSize(_:)` makes text, a button and a text field larger by what the size says; a range
//                    caps it; `Font.system(size:)` stays; `@ScaledMetric` grows with the text. On iOS, every size of
//                    the core's table is what UIKit gives its own fonts.
//   -p160 pinned     the same, with the large samples held at `.large`: must FAIL.
//   -p160 live       waits for the system's setting to change, which a driver does (test_support/p160_*): the text has
//                    to grow in place, by as much as `@ScaledMetric` says and no more (a toolkit that scales it too
//                    would double it), fixed text has to stay, the layout has to be made again, and all of it has to
//                    come back when the setting does.
//   -p160 deaf       live, with the samples held at `.large`: must FAIL when the setting changes.
//   -p160 launch     started while the setting is large: the text has to be large from the start.
//
// The text is measured in the layout and in what the backend drew. Logs "P160 PASS (...)" or "P160 FAIL (...)".
//
// P160:文字跟隨使用者的文字大小(Dynamic Type)。無參數：系統為預設大小時，使用文字樣式的 Text 與 `.dynamicTypeSize(.large)` 之下一樣大；`.dynamicTypeSize(_:)` 讓文字、按鈕與文字欄位依該尺寸變大；範圍會設上限；
// `Font.system(size:)` 不變；`@ScaledMetric` 隨文字變大。在 iOS 上,core 表格中的每個尺寸都與 UIKit 自己的字型相同。`-p160 pinned`:同上，但大的樣本固定在 `.large`,必須 FAIL。`-p160 live`:等待 driver 改變系統設定(test_support/p160_*):
// 文字必須就地變大，幅度與 `@ScaledMetric` 相同而不多(toolkit 若也縮放就會變成兩倍)，固定大小的文字不變，版面重新計算，而設定改回時全部復原。`-p160 deaf`:與 live 相同，但樣本固定在 `.large`:設定改變時必須 FAIL。
// `-p160 launch`:在設定為大字時啟動：文字從一開始就必須是大的。文字同時以版面與 backend 實際畫出的內容量測。
//
// Build this file as a standalone app target.

enum P160 {
    static let title = "P160 Dynamic Type"
    static func has(_ word: String) -> Bool { CommandLine.arguments.contains(word) }
    static let isPinned = has("pinned")
    static let isDeaf = has("deaf")
    static let isLive = has("live") || isDeaf
    static let isLaunch = has("launch")

    /// What each sample measured last. / 每個樣本最近一次量到的尺寸。
    @MainActor static var sizes: [String: ViewSize] = [:]
    @MainActor static var takes: [String: @MainActor () -> WidgetSnapshot?] = [:]

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p160-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    /// The width of what is drawn in a sample, in points: the columns that differ from its corner.
    /// 樣本中實際畫出內容的寬度，以點為單位：與角落顏色不同的各欄。
    @MainActor
    static func ink(_ name: String) -> Double {
        guard let shot = takes[name]?(), shot.width > 0, shot.height > 0, let size = sizes[name],
            let paper = shot.pixel(x: 0, y: 0)
        else { return 0 }
        func isInk(_ x: Int) -> Bool {
            (0..<shot.height).contains { y in
                guard let pixel = shot.pixel(x: x, y: y) else { return false }
                return abs(Int(pixel.r) - Int(paper.r)) + abs(Int(pixel.g) - Int(paper.g))
                    + abs(Int(pixel.b) - Int(paper.b)) + abs(Int(pixel.a) - Int(paper.a)) > 60
            }
        }
        let columns = (0..<shot.width).filter(isInk)
        guard let first = columns.first, let last = columns.last else { return 0 }
        return Double(last - first + 1) * size.width / Double(shot.width)
    }

    /// How much below the last thing drawn in a sample is empty, in points: a line that was cut off leaves its place.
    /// 樣本中最後畫出的內容下方有多少空白，以點為單位：被截掉的一行會留下空位。
    @MainActor
    static func emptyBelow(_ name: String) -> Double {
        guard let shot = takes[name]?(), shot.width > 0, shot.height > 0, let size = sizes[name],
            let paper = shot.pixel(x: 0, y: 0)
        else { return .infinity }
        let last = (0..<shot.height).last { y in
            (0..<shot.width).contains { x in
                guard let pixel = shot.pixel(x: x, y: y) else { return false }
                return abs(Int(pixel.r) - Int(paper.r)) + abs(Int(pixel.g) - Int(paper.g))
                    + abs(Int(pixel.b) - Int(paper.b)) + abs(Int(pixel.a) - Int(paper.a)) > 60
            }
        }
        return Double(shot.height - 1 - (last ?? 0)) * size.height / Double(shot.height)
    }

    /// Why there may be nothing to read of a sample. / 樣本可能讀不到內容的原因。
    @MainActor static var states: [String: @MainActor () -> String] = [:]
    @MainActor
    static func state(_ name: String) -> String {
        let shot = takes[name]?()
        return "\(shot.map { "\($0.width)x\($0.height), ink \(ink(name))" } ?? "no picture"), \(states[name]?() ?? "")"
    }

    /// Where the core's sizes differ from UIKit's; empty on other platforms. / core 的尺寸與 UIKit 不同之處；其他平台為空。
    @MainActor
    static func differencesFromUIKit() -> [String] {
        var differences: [String] = []
        #if canImport(UIKit)
            let categories: [UIContentSizeCategory] = [
                .extraSmall, .small, .medium, .large, .extraLarge, .extraExtraLarge, .extraExtraExtraLarge,
                .accessibilityMedium, .accessibilityLarge, .accessibilityExtraLarge,
                .accessibilityExtraExtraLarge, .accessibilityExtraExtraExtraLarge,
            ]
            let styles: [(SwiftCrossUI.Font.TextStyle, UIFont.TextStyle)] = [
                (.largeTitle, .largeTitle), (.title, .title1), (.title2, .title2), (.title3, .title3),
                (.headline, .headline), (.body, .body), (.callout, .callout), (.subheadline, .subheadline),
                (.footnote, .footnote), (.caption, .caption1), (.caption2, .caption2),
            ]
            for (category, size) in zip(categories, DynamicTypeSize.allCases) {
                let traits = UITraitCollection(preferredContentSizeCategory: category)
                var metrics: [String] = []
                for (style, native) in styles {
                    let theirs = Double(
                        UIFont.preferredFont(forTextStyle: native, compatibleWith: traits).pointSize)
                    let ours = style.resolve(for: .phone).pointSize * TextSizeSetting(size).scale(of: style)
                    if abs(theirs - ours) > 0.01 {
                        differences.append("\(style) at \(size): \(ours), UIKit \(theirs)")
                    }
                    let scaled = UIFontMetrics(forTextStyle: native).scaledValue(for: 100, compatibleWith: traits)
                    let ourMetric = 100 * TextSizeSetting(size).metricScale(of: style)
                    if abs(Double(scaled) - ourMetric) > 1 {
                        differences.append("a metric of 100 for \(style) at \(size): \(ourMetric), UIKit \(scaled)")
                    }
                    metrics.append("\(Int(scaled.rounded()))/\(Int(ourMetric.rounded()))")
                }
                log("P160 UIFontMetrics/ScaledMetric of 100 at \(size): \(metrics.joined(separator: " "))")
            }
        #endif
        return differences
    }
}

struct P160Recorder: SwiftCrossUI.View {
    var name: String
    var size: ViewSize

    var body: some SwiftCrossUI.View {
        P160.sizes[name] = size
        return Color.clear
    }
}

/// A view whose size is recorded, and whose pixels can be read. / 記錄尺寸、並可讀取像素的 view。
struct P160Sample<Content: SwiftCrossUI.View>: SwiftCrossUI.View {
    @SwiftCrossUI.Environment(\.backend) var backend
    let name: String
    let content: Content

    init(_ name: String, _ content: Content) {
        self.name = name
        self.content = content
    }

    var body: some SwiftCrossUI.View {
        probed.background(GeometryReader { proxy in P160Recorder(name: name, size: proxy.size) })
    }

    var probed: some SwiftCrossUI.View {
        #if !canImport(CGtk) && canImport(UIKitBackend)
            content.inspect(.afterUpdate) { (native: UIView) in
                guard let backend = backend as? DefaultBackend, let widget = native as? DefaultBackend.Widget
                else { return }
                P160.takes[name] = { backend.snapshotWidget(widget) }
            }
        #else
            content.inspect(.afterUpdate) { (widget: DefaultBackend.Widget) in
                guard let backend = backend as? DefaultBackend else { return }
                P160.takes[name] = { backend.snapshotWidget(widget) }
                #if canImport(CGtk)
                    P160.states[name] = {
                        let pointer = widget.widgetPointer
                        let clock = gtk_widget_get_frame_clock(pointer)
                        return "mapped \(gtk_widget_get_mapped(pointer)), frame \(clock.map { gdk_frame_clock_get_frame_counter($0) } ?? -1), "
                            + "\(gtk_widget_get_width(pointer))x\(gtk_widget_get_height(pointer)), bodies \(P160Seen.bodies)"
                    }
                #endif
            }
        #endif
    }
}

struct P160Metric: SwiftCrossUI.View {
    @ScaledMetric var width = 40.0

    var body: some SwiftCrossUI.View {
        Color(red: 0.2, green: 0.45, blue: 0.9).frame(width: width, height: 8)
    }
}

@main
struct P160App: App {
    var body: some Scene {
        WindowGroup(P160.title) {
            P160View()
        }
        .defaultSize(width: 380, height: 620)
    }
}

struct P160View: SwiftCrossUI.View {
    @SwiftCrossUI.Environment(\.dynamicTypeSize) var size
    @SwiftCrossUI.Environment(\.backend) var backend
    @State var status = "Measuring"
    @State var field = "Field"

    /// The size the large samples are given. / 大樣本所用的尺寸。
    var big: DynamicTypeSize { P160.isPinned ? .large : .accessibility3 }
    var bodySize: Double { Font.TextStyle.body.resolve(for: backend.deviceClass).pointSize }

    var body: some SwiftCrossUI.View {
        // Read here, so a change of the setting runs this body. / 在此讀取，設定改變時就會執行這個 body。
        let name = P160Seen.note(size)
        VStack(alignment: .leading, spacing: 6) {
            Text(P160.title)
            Text(status).font(.system(size: 11)).lineLimit(3)
            if P160.isLive || P160.isLaunch {
                if P160.isDeaf {
                    system(name).dynamicTypeSize(.large)
                } else {
                    system(name)
                }
            } else {
                samples(name)
            }
        }
        .padding(12)
        .frame(width: 380, alignment: .leading)
        .task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if P160.isLive {
                await live()
            } else {
                finish(P160.isLaunch ? launched() : fixedSetting())
            }
        }
    }

    /// What follows the system's setting. / 跟隨系統設定的部分。
    func system(_ name: String) -> some SwiftCrossUI.View {
        VStack(alignment: .leading, spacing: 6) {
            Text("dynamicTypeSize: \(name)")
            P160Sample("plain", Text("Text size"))
            P160Sample("fixed", Text("Text size").font(.system(size: bodySize)))
            P160Sample("metric", P160Metric())
            P160Sample("title", Text("Title").font(.title))
            P160Sample("caption", Text("Caption").font(.caption))
            P160Sample("button", Button("Button") {})
            P160Sample("field", TextField("Field", text: $field).frame(width: 200))
            P160Sample("paragraph", Text("The text size changes in the system's settings while this window is open, and every line here is laid out again."))
        }
        .background(GeometryReader { proxy in P160Recorder(name: "all", size: proxy.size) })
    }

    func samples(_ name: String) -> some SwiftCrossUI.View {
        VStack(alignment: .leading, spacing: 6) {
            Text("dynamicTypeSize: \(name)")
            HStack(spacing: 16) {
                P160Sample("plain", Text("Text size"))
                P160Sample("large", Text("Text size")).dynamicTypeSize(.large)
                P160Sample("small", Text("Text size")).dynamicTypeSize(.xSmall)
            }
            P160Sample("big", Text("Text size")).dynamicTypeSize(big)
            P160Sample("capped", Text("Text size")).dynamicTypeSize(...DynamicTypeSize.large).dynamicTypeSize(big)
            HStack(spacing: 16) {
                P160Sample("fixed", Text("Text size").font(.system(size: bodySize)))
                P160Sample("fixed big", Text("Text size").font(.system(size: bodySize))).dynamicTypeSize(big)
            }
            HStack(spacing: 16) {
                P160Sample("metric", P160Metric())
                P160Sample("metric big", P160Metric()).dynamicTypeSize(big)
            }
            HStack(spacing: 16) {
                P160Sample("button", Button("Button") {})
                P160Sample("button big", Button("Button") {}).dynamicTypeSize(big)
            }
            P160Sample("field", TextField("Field", text: $field).frame(width: 200))
            P160Sample("field big", TextField("Field", text: $field).frame(width: 200)).dynamicTypeSize(big)
            HStack(spacing: 16) {
                P160Sample("title", Text("Title").font(.title))
                P160Sample("title big", Text("Title").font(.title)).dynamicTypeSize(big)
            }
        }
    }

    @MainActor
    func finish(_ failures: [String], _ passed: String = "") {
        let verdict =
            failures.isEmpty
            ? "P160 PASS (\(passed.isEmpty ? (P160.isLaunch ? "launched at \(size)" : "text styles follow, fixed sizes stay") : passed))"
            : "P160 FAIL (\(failures.joined(separator: "; ")))"
        P160.log(verdict)
        status = verdict
    }

    @MainActor func width(_ name: String) -> Double { P160.sizes[name]?.width ?? 0 }
    @MainActor func height(_ name: String) -> Double { P160.sizes[name]?.height ?? 0 }

    static func near(_ a: Double, _ b: Double, _ tolerance: Double = 0.12) -> Bool {
        a > 0 && b > 0 && abs(a / b - 1) <= tolerance
    }

    func text(_ value: Double) -> String { String(format: "%.2f", value) }

    @MainActor
    func fixedSetting() -> [String] {
        var failures = P160.differencesFromUIKit()
        for name in P160.sizes.keys.sorted() {
            P160.log("P160 \(name): \(text(width(name)))x\(text(height(name))), drawn \(text(P160.ink(name)))")
        }
        func check(_ isRight: Bool, _ what: String) { if !isRight { failures.append(what) } }
        let scale = TextSizeSetting(.accessibility3).scale(of: .body)
        check(size == .large, "the system is at \(size), not at its default")
        check(P160.sizes["plain"] == P160.sizes["large"], "plain text is not as at .large")
        check(width("plain") == width("fixed"), "body is not \(bodySize) points")
        check(width("small") < width("large"), "xSmall is not smaller")
        // AppKit spaces small letters wider, so the layout grows by less than the points: 2.05 at 2.35. / AppKit 的小字字距較寬，版面增幅小於點數：2.35 倍時為 2.05。
        check(Self.near(width("big"), width("large") * scale, 0.15), "big text is \(text(width("big") / width("large"))) times, not \(text(scale))")
        check(Self.near(P160.ink("big"), P160.ink("large") * scale), "big text is drawn \(text(P160.ink("big") / P160.ink("large"))) times, not \(text(scale))")
        check(P160.sizes["capped"] == P160.sizes["large"], "a range did not cap the text")
        check(P160.sizes["fixed big"] == P160.sizes["fixed"], "fixed text moved")
        let metric = TextSizeSetting(.accessibility3).metricScale(of: .body)
        check(abs(width("metric big") - 40 * metric) <= 1, "ScaledMetric is \(text(width("metric big") / 40)) times, not \(text(metric))")
        check(width("metric") == 40, "ScaledMetric is not 40")
        check(width("button big") > width("button") + 10, "the button's text did not grow")
        check(height("button big") > height("button") + 5, "the button did not grow")
        // Adwaita keeps a field 34 high until its text needs more. / Adwaita 的欄位在文字需要更多空間之前維持 34 高。
        check(height("field big") > height("field") + 2, "the field did not grow")
        check(width("title big") > width("title") * 1.2, "the title did not grow")
        return failures
    }

    /// The text beside fixed text of the default size. / 與預設大小的固定文字並排比較。
    @MainActor
    func launched() -> [String] {
        let scale = width("metric") / 40
        P160.log("P160 launched at \(size), scale \(text(scale)), text \(text(width("plain"))), fixed \(text(width("fixed")))")
        var failures: [String] = []
        if size == .large || scale < 1.1 { failures.append("the text size is the default") }
        if !Self.near(width("plain"), width("fixed") * scale) {
            failures.append("text is \(text(width("plain") / width("fixed"))) times fixed text, not \(text(scale))")
        }
        if !Self.near(P160.ink("plain"), P160.ink("fixed") * scale) {
            failures.append("text is drawn \(text(P160.ink("plain") / P160.ink("fixed"))) times fixed text, not \(text(scale))")
        }
        return failures
    }

    @MainActor
    func live() async {
        let names = ["plain", "fixed", "metric", "title", "caption", "button", "field", "paragraph", "all"]
        // `size` in here is that of the first body; the text on screen names the new one. / 這裡的 `size` 是第一次 body 的值。
        let start = P160.sizes
        let ink = (P160.ink("plain"), P160.ink("fixed"))
        func now() -> String {
            names.map { "\($0) \(text(width($0)))x\(text(height($0)))" }.joined(separator: ", ")
        }
        func wait(_ seconds: Double, _ isDone: @MainActor () -> Bool) async -> Bool {
            for _ in 0..<Int(seconds * 4) {
                if isDone() {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)  // let it settle / 等它穩定
                    return isDone()
                }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            return false
        }
        P160.log("P160 LIVE READY at \(size): \(now())")
        let first = P160Seen.size
        guard await wait(120, { P160Seen.size != first }) else {
            finish(["no change of the text size arrived in 120 s"])
            return
        }
        // The picture is of the last frame drawn; none is there between a change and the next frame. / 畫面取自最後畫出的一幀；在改變與下一幀之間沒有畫面。
        let changed = Date()
        var polls = 0
        _ = await wait(10) {
            if polls % 8 == 0 { P160.log("P160 LIVE PICTURE: \(P160.state("plain")); fixed: \(P160.state("fixed"))") }
            polls += 1
            return P160.ink("plain") > 0 && P160.ink("fixed") > 0
        }
        P160.log("P160 DRAWN after \(text(Date().timeIntervalSince(changed) - 1.5)) s more")
        let scale = width("metric") / 40
        P160.log("P160 LIVE CHANGED to \(P160Seen.size.map { "\($0)" } ?? "?"), scale \(text(scale)): \(now()); drawn \(text(ink.0)) to \(text(P160.ink("plain")))")
        var failures: [String] = []
        func grew(_ name: String) -> Double { width(name) / (start[name]?.width ?? 1) }
        if scale < 1.1 { failures.append("ScaledMetric is \(text(scale)) times") }
        if grew("plain") < 1.1 { failures.append("the text did not grow") }
        if !Self.near(grew("plain"), scale) { failures.append("text grew \(text(grew("plain"))) times, not \(text(scale))") }
        if !Self.near(P160.ink("plain") / ink.0, scale) {
            failures.append("text is drawn \(text(P160.ink("plain") / ink.0)) times, not \(text(scale))")
        }
        if P160.sizes["fixed"] != start["fixed"] { failures.append("fixed text moved") }
        if !Self.near(P160.ink("fixed"), ink.1, 0.03) { failures.append("fixed text is drawn \(text(P160.ink("fixed") / ink.1)) times") }
        // Android enlarges what is large already by less: at 1.5, 28 sp become about 29. / Android 對原本就大的字放大得較少：1.5 倍時 28 sp 約成為 29。
        // Adwaita, WinUI and Android have a least height for a field, which larger text may still fit in. / Adwaita、WinUI 與 Android 的欄位有最小高度，較大的文字可能仍放得下。
        if let field = start["field"]?.height, field < 26, height("field") < field + 2 { failures.append("the field did not grow") }
        for name in ["title", "caption", "button"] where grew(name) < (name == "title" ? 1.01 : 1.03) {
            failures.append("\(name) did not grow")
        }
        let paragraph = height("paragraph") / (start["paragraph"]?.height ?? 1)
        if paragraph < scale * 0.97 { failures.append("the paragraph is \(text(paragraph)) times as high; are all its lines there?") }
        let empty = P160.emptyBelow("paragraph")
        P160.log("P160 EMPTY below the paragraph: \(text(empty)) of a line of \(text(height("plain")))")
        if empty > height("plain") * 0.8 { failures.append("the paragraph lost its last line") }
        if height("all") < (start["all"]?.height ?? 0) + 20 { failures.append("the layout did not grow") }
        guard failures.isEmpty else {
            finish(failures)
            return
        }
        P160.log("P160 LIVE GREW \(text(scale)) times")
        status = "Grew \(text(scale)) times"
        let isBack = await wait(120) { names.allSatisfy { P160.sizes[$0] == start[$0] } && P160Seen.size == first }
        P160.log("P160 LIVE BACK: \(now())")
        finish(
            isBack ? [] : ["it did not come back to its first size: \(names.filter { P160.sizes[$0] != start[$0] }.joined(separator: ", "))"],
            "live: the text grew \(text(scale)) times in place and came back")
    }
}

/// The text size the last body saw. / 最近一次 body 看到的文字大小。
@MainActor
enum P160Seen {
    static var size: DynamicTypeSize?, bodies = 0

    static func note(_ seen: DynamicTypeSize) -> String {
        (size, bodies) = (seen, bodies + 1)
        return "\(seen)"
    }
}
