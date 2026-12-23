// P89: .offset on text inside an overlay, static, changed later, and appearing later (2026-10-10).
//
// Found in SoftPCB's tab 9: a label given .offset inside an .overlay was drawn at the overlay's corner
// while a ring (a shape) beside it, also given .offset, was drawn where asked. Everything here should
// start on the red line (x = 100): a ring, a text, a text with a background, a text whose offset is 0 at
// first and becomes 100 after two seconds, and a text that only appears after two seconds.
//
// Pass: after two seconds all five start on the red line, at y 20, 50, 80, 120, 160.
// Fail: anything starts at the panel's left edge instead.
//
// P89：overlay 裡文字的 .offset——固定的、之後才改的、之後才出現的(2026-10-10)。在 SoftPCB 的分頁 9 發現：
// overlay 裡加了 .offset 的標籤畫在 overlay 的角落，而旁邊同樣加了 .offset 的圓圈(形狀)畫在指定的位置。這裡
// 每一樣都應該從紅線(x = 100)開始。通過：兩秒後五樣都從紅線開始；失敗：有任何一樣貼在面板左緣。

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

enum P89Log {
    /// Appends a line to p89-debug-events.log (SCUI_DEBUG_EVENTS_DIR) and stdout. / 在 p89-debug-events.log 與 stdout 加一行。
    static func write(_ message: String) {
        FileHandle.standardOutput.write(Data(("[P89] \(message)\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p89-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    static func finish(_ failures: [String]) {
        write(failures.isEmpty ? "P89 PASS" : "P89 FAIL (\(failures.joined(separator: "; ")))")
    }
}

/// Reads back what a view drew, through the backend's own BackendFeatures.WidgetSnapshots, so the verdict is
/// about pixels and is the same on every backend. / 經由 backend 自己的 WidgetSnapshots 讀回 view 畫出的像素，
/// 所以判定看的是像素，在每個 backend 上都相同。
@MainActor
enum P89Probe {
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

/// Registers its content's widget with P89Probe under a name. / 以名稱向 P89Probe 登記內容的 widget。
struct P89Probed<Content: SwiftCrossUI.View>: SwiftCrossUI.View {
    @SwiftCrossUI.Environment(\.backend) var backend
    let name: String
    let content: Content

    var body: some SwiftCrossUI.View {
        #if !canImport(CGtk) && canImport(UIKitBackend)
            content.inspect(.afterUpdate) { (native: UIView) in
                guard let backend = backend as? DefaultBackend, let widget = native as? DefaultBackend.Widget
                else { return }
                P89Probe.takes[name] = { backend.snapshotWidget(widget) }
            }
        #else
            content.inspect(.afterUpdate) { (widget: DefaultBackend.Widget) in
                guard let backend = backend as? DefaultBackend else { return }
                P89Probe.takes[name] = { backend.snapshotWidget(widget) }
            }
        #endif
    }
}

final class P89Model: SwiftCrossUI.ObservableObject {
    static let shared = P89Model()
    @SwiftCrossUI.Published var x = 0.0
    @SwiftCrossUI.Published var late = false
    @SwiftCrossUI.Published var state = "state: before (C at 0, D absent)"
    private var armed = false

    func arm() {
        guard !armed else { return }
        armed = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            self.x = 100
            self.late = true
            self.state = "state: after (C moved to 100, D appeared)"
        }
    }
}

@main
struct P89App: App {
    var body: some Scene {
        WindowGroup("P89 offset in overlay") {
            #hotReloadable {
                P89View()
            }
        }
        .defaultSize(width: 440, height: 380)
    }
}

struct P89View: View {
    @ObservedObject var model = P89Model.shared

    /// Where each of the five starts, read from the drawn panel four seconds after launch: the first ink right of the
    /// panel's edge must be at x = 100, and none may be left of the red line. / 啟動四秒後從畫出的面板讀取五樣各自的起點：
    /// 墨跡必須從 x = 100 開始，紅線左邊不可以有任何墨跡。
    static func judge() -> [String] {
        guard let shot = P89Probe.shot("panel", width: 360) else { return ["no pixels"] }
        let ground = shot.colour(5, 5)
        // Not the grey, and not the red line. / 不是灰底，也不是紅線。
        func ink(_ c: [Int]) -> Bool { !P89Probe.close(c, ground, within: 45) && !(c[0] > 180 && c[1] < 100) }
        var failures: [String] = []
        for (name, top, bottom) in [
            ("ring", 19.0, 35.0), ("A", 50, 70), ("B", 80, 106), ("C", 120, 140), ("D", 160, 180),
        ] {
            let xs = shot.points(x: 2...300, y: top...bottom, where: ink).map(\.x)
            guard let first = xs.min() else {
                failures.append("\(name) is not drawn")
                continue
            }
            if !(first >= 98 && first <= 104) {
                let colour = shot.colour(first, (top + bottom) / 2)
                failures.append("\(name) starts at \(first), want 100 (\(colour) there, the panel \(ground))")
            }
        }
        return failures
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("P89: .offset on text inside an overlay")
            P89Probed(name: "panel", content: Color.gray
                .frame(width: 360, height: 240)
                .overlay(alignment: .topLeading) {
                    ZStack(alignment: .topLeading) {
                        Color.red.frame(width: 1, height: 240).padding(.leading, 100)
                        Circle()
                            .stroke(Color.white, style: StrokeStyle(width: 2))
                            .frame(width: 14, height: 14)
                            .offset(x: 100, y: 20)
                        Text("A static text").foregroundColor(.white).offset(x: 100, y: 50)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("B with background").foregroundColor(.white)
                        }
                        .padding(4)
                        .background(Color.black)
                        .offset(x: 100, y: 80)
                        Text("C offset changes").foregroundColor(.white).offset(x: model.x, y: 120)
                        if model.late {
                            Text("D appears later").foregroundColor(.white).offset(x: 100, y: 160)
                        }
                    }
                })
            Text(model.state)
            Text("all five start on the red line after two seconds")
        }
        .padding(16)
        .onAppear {
            P89Model.shared.arm()
            P89Log.write("RENDER COMPLETE -- P89 ready")
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                MainActor.assumeIsolated {
                    // Every platform judges its own pixels. Until 2026-12-24 Android did not: its snapshotWidget draws into a
                    // software canvas, which leaves out the animation matrix that carries .offset, so all five came back at the
                    // left edge while the screen showed them right. AndroidBackend's GeometricEffectHooks.dispatchDraw now
                    // applies the matrix on such a canvas.
                    // 每個平台都由 app 判定自己的像素。2026-12-24 之前 Android 不是：它的 snapshotWidget 畫進軟體 canvas,而那不套用
                    // 承載 .offset 的 animation matrix,所以讀回的五樣都在左緣，畫面上卻是正確的。現在 AndroidBackend 的
                    // GeometricEffectHooks.dispatchDraw 會在這種 canvas 上套用矩陣。
                    let failures = Self.judge()
                    if failures.contains("no pixels") {
                        P89Log.write("the backend gave no snapshot of \(P89Probe.takes.keys.sorted())")
                    }
                    P89Log.finish(failures)
                }
            }
        }
    }
}
