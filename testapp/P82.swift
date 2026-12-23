import DefaultBackend
import Foundation
@_spi(Backends) import SwiftCrossUI
#if canImport(CGtk)
    import GtkBackend
#elseif os(Android)
    import AndroidBackend
#elseif canImport(UIKitBackend)
    import UIKit
    import UIKitBackend
#elseif canImport(AppKitBackend)
    import AppKitBackend
#elseif canImport(WinUIBackend)
    import WinUIBackend
#endif

// P82: does Button(role: .destructive) look destructive, the platform's way?
//
// The number was checked: `ls testapp` gives P0..P81.
//
// Written 2026-10-07. Until then the role reached every backend and none used
// it: on GtkBackend "button, destructive" drew like any other button. The user
// chose each platform's own destructive style -- the system red label on AppKit
// and UIKit, the theme's colorError on Android, on GTK the system red on the ordinary bezel (as AppKit; not the red-filled destructive-action class;
// until 2026-10-23 the theme's destructive text colour, which read as dark red on dark grey on Windows and WSL),
// the critical system colour on WinUI.
//
// Pass: the three "destructive" buttons are in the platform's warning colour,
// the disabled one dimmed; "save" and "cancel" are not; "destructive, blue set"
// is blue, because an app's colour wins.
//
// P82:Button(role: .destructive) 看起來是否以平台自己的方式呈現危險?編號查過:`ls testapp` 給出 P0..P81。
// 2026-10-07 撰寫。在那之前 role 送到每個 backend,但沒有一個使用它。使用者選了各平台自己的危險樣式。
// 通過：三顆「destructive」按鈕是平台的警示色，停用的那顆變淡;「save」與「cancel」不是;「destructive, blue set」
// 是藍色，因為 app 指定的顏色優先。

enum P82Log {
    /// Appends a line to p82-debug-events.log (SCUI_DEBUG_EVENTS_DIR) and stdout. / 在 p82-debug-events.log 與 stdout 加一行。
    static func write(_ message: String) {
        FileHandle.standardOutput.write(Data(("[P82] \(message)\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p82-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    nonisolated(unsafe) static var presses: [String] = []

    static func finish(_ failures: [String]) {
        write(failures.isEmpty ? "P82 PASS" : "P82 FAIL (\(failures.joined(separator: "; ")))")
    }
}

/// Reads back what a view drew, through the backend's own BackendFeatures.WidgetSnapshots, so the verdict is
/// about pixels and is the same on every backend. / 經由 backend 自己的 WidgetSnapshots 讀回 view 畫出的像素，
/// 所以判定看的是像素，在每個 backend 上都相同。
@MainActor
enum P82Probe {
    static var takes: [String: @MainActor () -> WidgetSnapshot?] = [:]

    /// A snapshot addressed in the view's own points. / 以 view 自己的點為座標的快照。
    struct Shot {
        let pixels: WidgetSnapshot
        let scale: Double

        /// Red, green and blue at a point, 0-255; white where nothing was drawn. / 某一點的紅綠藍；沒有畫的地方為白。
        func colour(_ x: Double, _ y: Double) -> [Int] {
            let column = min(max(Int(x * scale), 0), pixels.width - 1)
            let row = min(max(Int(y * scale), 0), pixels.height - 1)
            let start = (row * pixels.width + column) * 4
            let alpha = Int(pixels.rgbaData[start + 3])
            return (0..<3).map { min(255, Int(pixels.rgbaData[start + $0]) + 255 - alpha) }
        }

        /// The points of a region whose colour passes, one a pixel. / 某區域中顏色符合的點，每像素一個。
        func points(
            x: ClosedRange<Double>, y: ClosedRange<Double>, where passes: ([Int]) -> Bool
        ) -> [SIMD2<Double>] {
            var found: [SIMD2<Double>] = []
            for py in stride(from: y.lowerBound, through: y.upperBound, by: 1 / scale) {
                for px in stride(from: x.lowerBound, through: x.upperBound, by: 1 / scale)
                where passes(colour(px, py)) {
                    found.append(SIMD2(px, py))
                }
            }
            return found
        }
    }

    /// The view's pixels, or nil when the backend gave none. / view 的像素；backend 給不出時為 nil。
    static func shot(_ name: String, width: Double) -> Shot? {
        guard let pixels = takes[name]?(), pixels.width > 0, pixels.height > 0 else { return nil }
        return Shot(pixels: pixels, scale: Double(pixels.width) / width)
    }

    static func close(_ got: [Int], _ want: [Int], within tolerance: Int = 30) -> Bool {
        zip(got, want).allSatisfy { abs($0 - $1) <= tolerance }
    }
}

/// Registers its content's widget with P82Probe under a name. / 以名稱向 P82Probe 登記內容的 widget。
struct P82Probed<Content: SwiftCrossUI.View>: SwiftCrossUI.View {
    @SwiftCrossUI.Environment(\.backend) var backend
    let name: String
    let content: Content

    var body: some SwiftCrossUI.View {
        #if !canImport(CGtk) && canImport(UIKitBackend)
            content.inspect(.afterUpdate) { (native: UIView) in
                guard let backend = backend as? DefaultBackend, let widget = native as? DefaultBackend.Widget
                else { return }
                P82Probe.takes[name] = { backend.snapshotWidget(widget) }
            }
        #else
            content.inspect(.afterUpdate) { (widget: DefaultBackend.Widget) in
                guard let backend = backend as? DefaultBackend else { return }
                P82Probe.takes[name] = { backend.snapshotWidget(widget) }
            }
        #endif
    }
}

@main
@HotReloadable
struct P82DestructiveApp: App {
    @State var pressed = "nothing"
    @State var note = ""

    func press(_ name: String) {
        pressed = name
        P82Log.presses.append(name)
        P82Log.write("pressed: \(name)")
        // "cancel" ends the action files' sequence. / 「cancel」是動作檔序列的最後一步。
        // Judged once the press is drawn: read inside it, GTK on macOS gave no pixels for the pressed button
        // (CI run 51364333343). / 等按壓畫完再判定：在按壓之中讀取時,macOS 上的 GTK 對被按的按鈕給不出像素。
        if name == "cancel" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                MainActor.assumeIsolated { P82Log.finish(judge()) }
            }
        }
    }

    /// The presses the action files make -- the disabled button's must not arrive -- and the colour of each label,
    /// read from the button's own pixels. / 動作檔按過的按鈕(停用的那顆不可以出現),以及從按鈕自己的像素讀出的標籤顏色。
    @MainActor
    func judge() -> [String] {
        var failures: [String] = []
        let wanted = ["destructive, bordered", "destructive, borderless", "cancel"]
        if P82Log.presses != wanted { failures.append("pressed \(P82Log.presses), want \(wanted)") }
        /// The strongest pixel of a button, by how far one channel is above the others. / 按鈕中某色版超出其他色版最多的像素。
        func strongest(_ name: String, _ measure: ([Int]) -> Int) -> Int {
            guard let pixels = P82Probe.takes[name]?(), pixels.width > 0 else {
                failures.append("\(name): no pixels")
                return 0
            }
            let shot = P82Probe.Shot(pixels: pixels, scale: 1)
            var best = 0
            for y in 0..<pixels.height {
                for x in 0..<pixels.width { best = max(best, measure(shot.colour(Double(x), Double(y)))) }
            }
            return best
        }
        func red(_ c: [Int]) -> Int { c[0] - max(c[1], c[2]) }
        func blue(_ c: [Int]) -> Int { c[2] - c[0] }
        let bordered = strongest("bordered", red)
        if bordered < 70 { failures.append("bordered is not red (\(bordered))") }
        let borderless = strongest("borderless", red)
        if borderless < 70 { failures.append("borderless is not red (\(borderless))") }
        let disabled = strongest("disabled", red)
        if disabled > bordered - 20 { failures.append("disabled is not dimmed (\(disabled) beside \(bordered))") }
        for name in ["save", "cancel", "blue set"] {
            let value = strongest(name, red)
            if value > 40 { failures.append("\(name) is red (\(value))") }
        }
        let set = strongest("blue set", blue)
        if set < 70 { failures.append("blue set is not blue (\(set))") }
        return failures
    }

    var body: some Scene {
        WindowGroup("P82 destructive buttons") {
            #hotReloadable {
                VStack(alignment: .leading, spacing: 10) {
                    Text("P82: destructive buttons")
                        .font(.system(size: 18))
                    Text("backend -> \(String(describing: DefaultBackend.self))")
                    Text("pressed: \(pressed)")

                    P82Probed(name: "save", content: Button("save") { press("save") })
                    P82Probed(name: "bordered", content: Button("destructive, bordered", role: .destructive) {
                        press("destructive, bordered")
                    }
                    .buttonStyle(.bordered))
                    P82Probed(name: "borderless", content: Button("destructive, borderless", role: .destructive) {
                        press("destructive, borderless")
                    }
                    .buttonStyle(.borderless))
                    P82Probed(name: "disabled", content: Button("destructive, disabled", role: .destructive) {
                        press("destructive, disabled")
                    }
                    .disabled(true))
                    P82Probed(name: "blue set", content: Button("destructive, blue set", role: .destructive) {
                        press("destructive, blue set")
                    }
                    .foregroundColor(.blue))
                    P82Probed(name: "cancel", content: Button("cancel", role: .cancel) { press("cancel") })
                    #if canImport(UIKitBackend)
                        // Compiles only if `.foregroundColor` inside a toolbar still
                        // picks the ToolbarItem overload (see KeyboardToolbar.swift).
                        TextField("keyboard toolbar check", text: $note)
                            .keyboardToolbar {
                                Button("done") {}.foregroundColor(.red)
                            }
                    #endif

                    Text("pass: the destructive ones in the warning colour, the disabled one dimmed;")
                    Text("save and cancel ordinary; blue set stays blue.")
                }
                .padding(20)
                .onAppear { P82Log.write("RENDER COMPLETE -- P82 ready") }
            }
        }
        .defaultSize(width: 480, height: 460)
    }
}
