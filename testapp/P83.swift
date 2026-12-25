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

// P83: does .listStyle(.sidebar) change how a List is drawn?
//
// The number was checked: `ls testapp` gives P0..P82.
//
// Written 2026-10-08. GTK (navigation-sidebar) and WinUI (the NavigationView
// pane) honoured the style; AppKit, UIKit and Android drew both lists the same.
// Two lists with the same rows, none chosen at first, side by side: the left
// one default, the right one .sidebar. Pass: the right list looks like the
// platform's sidebar (its background, its selection) and the left does not.
// Fail: the two are identical.
//
// P83:.listStyle(.sidebar) 是否改變 List 的畫法?編號查過:`ls testapp` 給出 P0..P82。2026-10-08 撰寫。
// 兩個列相同、一開始都沒有選取的清單左右並排：左邊預設，右邊 .sidebar。通過：右邊看起來是平台的側邊欄，左邊不是。
// 失敗：兩者一模一樣。

enum P83Log {
    /// Appends a line to p83-debug-events.log (SCUI_DEBUG_EVENTS_DIR) and stdout. / 在 p83-debug-events.log 與 stdout 加一行。
    static func write(_ message: String) {
        FileHandle.standardOutput.write(Data(("[P83] \(message)\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p83-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    nonisolated(unsafe) static var look: Double?

    static func finish(_ failures: [String]) {
        write(failures.isEmpty ? "P83 PASS" : "P83 FAIL (\(failures.joined(separator: "; ")))")
    }
}

/// Reads back what a view drew, through the backend's own BackendFeatures.WidgetSnapshots, so the verdict is
/// about pixels and is the same on every backend. / 經由 backend 自己的 WidgetSnapshots 讀回 view 畫出的像素，
/// 所以判定看的是像素，在每個 backend 上都相同。
@MainActor
enum P83Probe {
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

/// Registers its content's widget with P83Probe under a name. / 以名稱向 P83Probe 登記內容的 widget。
struct P83Probed<Content: SwiftCrossUI.View>: SwiftCrossUI.View {
    @SwiftCrossUI.Environment(\.backend) var backend
    let name: String
    let content: Content

    var body: some SwiftCrossUI.View {
        #if !canImport(CGtk) && canImport(UIKitBackend)
            content.inspect(.afterUpdate) { (native: UIView) in
                guard let backend = backend as? DefaultBackend, let widget = native as? DefaultBackend.Widget
                else { return }
                P83Probe.takes[name] = { backend.snapshotWidget(widget) }
            }
        #else
            content.inspect(.afterUpdate) { (widget: DefaultBackend.Widget) in
                guard let backend = backend as? DefaultBackend else { return }
                P83Probe.takes[name] = { backend.snapshotWidget(widget) }
            }
        #endif
    }
}

@main
@HotReloadable
struct P83ListStyleApp: App {
    // Nothing chosen at first: the list that has the focus draws its selected row in another colour, which made two
    // lists of the same style differ by 27% (CI run 51336300630, with .listStyle taken out on purpose).
    // 一開始什麼都不選：有焦點的清單會用另一種顏色畫被選取的列，使兩個相同樣式的清單也相差 27%(CI run 51336300630,
    // 刻意拿掉 .listStyle)。
    @State var left: String?
    @State var right: String?
    let rows = ["Inbox", "Drafts", "Sent", "Archive"]

    /// The share of the two lists' pixels that differ, or nil without pixels. / 兩個清單中相異像素的比例；沒有像素時為 nil。
    @MainActor
    static func difference() -> Double? {
        guard let left = P83Probe.takes["left"]?(), let right = P83Probe.takes["right"]?(), left.width > 0,
            left.height > 0
        else { return nil }
        // With alpha: over white, as Shot.colour has it, a dark theme's white text on a clear list is not there.
        // 連同 alpha 比較：像 Shot.colour 那樣疊在白色上時，深色主題畫在透明清單上的白字就看不見了。
        func colour(_ shot: WidgetSnapshot, _ x: Int, _ y: Int) -> [Int] {
            shot.pixel(x: x, y: y).map { [Int($0.r), Int($0.g), Int($0.b), Int($0.a)] } ?? []
        }
        // A style may make the rows, and so the list, taller; what one has beyond the other counts as different.
        // 樣式可能讓列變高、清單也跟著變高；一方多出來的部分算作相異。
        let (width, height) = (max(left.width, right.width), max(left.height, right.height))
        let (sharedWidth, sharedHeight) = (min(left.width, right.width), min(left.height, right.height))
        var different = width * height - sharedWidth * sharedHeight
        for y in 0..<sharedHeight {
            for x in 0..<sharedWidth
            where !P83Probe.close(colour(left, x, y), colour(right, x, y), within: 6) {
                different += 1
            }
        }
        return Double(different) / Double(width * height)
    }

    /// The verdict, once the action files have picked Drafts on the left and Sent on the right.
    /// 動作檔在左邊選了 Drafts、右邊選了 Sent 之後的判定。
    func selected() {
        P83Log.write("left: \(left ?? "none") right: \(right ?? "none")")
        guard left != nil, right != nil else { return }
        var failures: [String] = []
        if left != "Drafts" || right != "Sent" {
            failures.append("selected \(left ?? "none") and \(right ?? "none"), want Drafts and Sent")
        }
        if let look = P83Log.look {
            P83Log.write("the lists differed in \(String(format: "%.1f", look * 100))% of their pixels")
            if look < 0.005 { failures.append("the two lists look alike") }
        } else {
            failures.append("no pixels")
        }
        P83Log.finish(failures)
    }

    var body: some Scene {
        WindowGroup("P83 list styles") {
            #hotReloadable {
                VStack(alignment: .leading, spacing: 10) {
                    Text("P83: list styles").font(.system(size: 18))
                    Text("backend -> \(String(describing: DefaultBackend.self))")
                    Text("left: \(left ?? "none")   right: \(right ?? "none")")
                    HStack(spacing: 16) {
                        VStack(alignment: .leading) {
                            Text("default")
                            P83Probed(name: "left", content: List(rows, id: \.self, selection: $left) { Text($0) }
                                .frame(width: 180, height: 200))
                        }
                        VStack(alignment: .leading) {
                            Text(".sidebar")
                            P83Probed(name: "right", content: List(rows, id: \.self, selection: $right) { Text($0) }
                                .listStyle(.sidebar)
                                .frame(width: 180, height: 200))
                        }
                    }
                    Text("pass: the right list is drawn as the platform's sidebar; fail: both alike.")
                }
                .padding(20)
                .onAppear {
                    P83Log.write("RENDER COMPLETE -- P83 ready")
                    // Both lists still hold the same rows and no selection. / 此時兩個清單的列相同，且都沒有選取。
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        MainActor.assumeIsolated { P83Log.look = Self.difference() }
                    }
                }
                .onChange(of: left) { selected() }
                .onChange(of: right) { selected() }
            }
        }
        .defaultSize(width: 480, height: 400)
    }
}
