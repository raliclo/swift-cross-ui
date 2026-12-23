// P112: RadialGradient radii are points, as in SwiftUI, in a shape fill and in text.
//
// Until 2026-10-20 a RadialGradient used as a shape style (`.fill(RadialGradient(...))`,
// `.foregroundStyle` on Text) took its radii as units of the shape's shorter side on
// every backend, so `endRadius: 40` covered 3200 pt of an 80 pt square. SwiftUI reads
// them as points -- the same value it uses for a RadialGradient view.
//
// Three shapes of different sizes, each filled with the same gradient: solid red to
// 20 pt from the centre, then red to blue by 40 pt, blue beyond. Under the text, the
// same gradient on a 48 pt word.
//
// Pass: in every shape the solid red disc is 40 pt across (2 x 20) and centred, and
// blue starts 40 pt from the centre, whatever the shape's size. Radii read as units
// of the shorter side paint each shape entirely red.
//
// Second row (2026-10-20, AngularGradient as a shape style, new that day): red,
// green, blue, red round a full turn from three o'clock, clockwise, in a 160x80
// rectangle and a 100x100 circle; the same circle with startAngle 90 (the red starts
// at six o'clock); and red to blue over startAngle 0 ... endAngle 180 in a 100x100
// square, blue from nine o'clock round to three. Pass: 25 pt from each centre the
// colour at the angle is the stop there -- red at 0, green at 120, blue at 240 degrees
// (each turned by 90 in the third) -- and the partial one is purple at 90, blue at 270.
//
// P112:RadialGradient 的半徑以點為單位(同 SwiftUI),用在形狀填色與文字上皆然。2026-10-20 之前，作為形狀樣式
// 的 RadialGradient 在每個 backend 上都把半徑當成「形狀較短邊」的倍數，`endRadius: 40` 在 80 pt 的方塊上等於
// 3200 pt。三個大小不同的形狀填同一個漸層：距中心 20 pt 內純紅，40 pt 處漸變為藍，之外是藍。通過：每個形狀中的
// 純紅圓盤直徑都是 40 pt 且置中，藍色從距中心 40 pt 開始，與形狀大小無關。以較短邊為單位時，每個形狀會全紅。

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

enum P112Log {
    /// Appends a line to p112-debug-events.log (SCUI_DEBUG_EVENTS_DIR) and stdout. / 在 p112-debug-events.log 與 stdout 加一行。
    static func write(_ message: String) {
        FileHandle.standardOutput.write(Data(("[P112] \(message)\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p112-debug-events.log")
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
        write(failures.isEmpty ? "P112 PASS" : "P112 FAIL (\(failures.joined(separator: "; ")))")
    }
}

/// Reads back what a view drew, through the backend's own BackendFeatures.WidgetSnapshots, so the verdict is
/// about pixels and is the same on every backend. / 經由 backend 自己的 WidgetSnapshots 讀回 view 畫出的像素，
/// 所以判定看的是像素，在每個 backend 上都相同。
@MainActor
enum P112Probe {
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

/// Registers its content's widget with P112Probe under a name. / 以名稱向 P112Probe 登記內容的 widget。
struct P112Probed<Content: SwiftCrossUI.View>: SwiftCrossUI.View {
    @SwiftCrossUI.Environment(\.backend) var backend
    let name: String
    let content: Content

    var body: some SwiftCrossUI.View {
        #if !canImport(CGtk) && canImport(UIKitBackend)
            content.inspect(.afterUpdate) { (native: UIView) in
                guard let backend = backend as? DefaultBackend, let widget = native as? DefaultBackend.Widget
                else { return }
                P112Probe.takes[name] = { backend.snapshotWidget(widget) }
            }
        #else
            content.inspect(.afterUpdate) { (widget: DefaultBackend.Widget) in
                guard let backend = backend as? DefaultBackend else { return }
                P112Probe.takes[name] = { backend.snapshotWidget(widget) }
            }
        #endif
    }
}

@MainActor let p112Gradient = RadialGradient(
    colors: [Color(red: 1, green: 0, blue: 0), Color(red: 1, green: 0, blue: 0), Color(red: 0, green: 0, blue: 1)],
    center: .center,
    startRadius: 0,
    endRadius: 40
)

@MainActor let p112Angular = AngularGradient(
    colors: [
        Color(red: 1, green: 0, blue: 0), Color(red: 0, green: 1, blue: 0), Color(red: 0, green: 0, blue: 1),
        Color(red: 1, green: 0, blue: 0),
    ],
    center: .center
)
@main
struct P112App: App {
    var body: some Scene {
        WindowGroup("P112 radial radii") {
            #hotReloadable {
                P112View()
            }
        }
        .defaultSize(width: 700, height: 520)
    }
}

struct P112View: View {
    /// The header's pass conditions, read off each shape's own pixels. / 檔頭的通過條件，讀自每個形狀自己的像素。
    func judge() -> [String] {
        var failures: [String] = []
        /// `radius` points from the centre of a `width` x `height` shape, `degrees` clockwise from three o'clock.
        /// 距 `width` x `height` 形狀中心 `radius` 點、自三點鐘方向順時針 `degrees` 度之處。
        func check(
            _ name: String, _ width: Double, _ height: Double, radius: Double, degrees: Double, _ want: [Int]
        ) {
            guard let shot = P112Probe.shot(name, width: width) else {
                failures.append("\(name): no pixels")
                return
            }
            let angle = degrees * .pi / 180
            let got = shot.colour(width / 2 + radius * cos(angle), height / 2 + radius * sin(angle))
            if !P112Probe.close(got, want) {
                failures.append("\(name) at \(Int(radius)) pt, \(Int(degrees)) degrees: \(got), want \(want)")
            }
        }
        for (name, width, height, outside) in [
            ("small", 80.0, 80.0, 50.0), ("wide", 240, 120, 55), ("circle", 120, 120, 52),
        ] {
            check(name, width, height, radius: 0, degrees: 0, [255, 0, 0])
            check(name, width, height, radius: 15, degrees: 45, [255, 0, 0])
            check(name, width, height, radius: 30, degrees: 45, [128, 0, 128])
            check(name, width, height, radius: outside, degrees: 45, [0, 0, 255])
        }
        for (name, width, height, turn) in [
            ("angular rectangle", 160.0, 80.0, 0.0), ("angular circle", 100, 100, 0), ("turned circle", 100, 100, 90),
        ] {
            for (degrees, want) in [
                (60.0, [128, 128, 0]), (120, [0, 255, 0]), (180, [0, 128, 128]), (240, [0, 0, 255]), (300, [128, 0, 128]),
            ] {
                check(name, width, height, radius: 25, degrees: degrees + turn, want)
            }
        }
        check("half turn", 100, 100, radius: 25, degrees: 90, [128, 0, 128])
        check("half turn", 100, 100, radius: 25, degrees: 270, [0, 0, 255])
        return failures
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("P112: RadialGradient radii in points (red disc 40 pt across in each)")
            HStack(alignment: .top, spacing: 40) {
                P112Probed(name: "small", content: Rectangle()
                    .fill(p112Gradient)
                    .frame(width: 80, height: 80))
                P112Probed(name: "wide", content: Rectangle()
                    .fill(p112Gradient)
                    .frame(width: 240, height: 120))
                P112Probed(name: "circle", content: Circle()
                    .fill(p112Gradient)
                    .frame(width: 120, height: 120))
            }
            HStack(alignment: .top, spacing: 40) {
                P112Probed(name: "angular rectangle", content: Rectangle()
                    .fill(p112Angular)
                    .frame(width: 160, height: 80))
                P112Probed(name: "angular circle", content: Circle()
                    .fill(p112Angular)
                    .frame(width: 100, height: 100))
            }
            HStack(alignment: .top, spacing: 40) {
                P112Probed(name: "turned circle", content: Circle()
                    .fill(AngularGradient(gradient: p112Angular.gradient, center: .center, angle: .degrees(90)))
                    .frame(width: 100, height: 100))
                P112Probed(name: "half turn", content: Rectangle()
                    .fill(
                        AngularGradient(
                            colors: [Color(red: 1, green: 0, blue: 0), Color(red: 0, green: 0, blue: 1)],
                            center: .center, startAngle: .zero, endAngle: .degrees(180)
                        )
                    )
                    .frame(width: 100, height: 100))
            }
            HStack(spacing: 40) {
                Text("RADIAL")
                    .font(.system(size: 48))
                    .foregroundStyle(p112Gradient)
                Text("ANGULAR")
                    .font(.system(size: 48))
                    .foregroundStyle(p112Angular)
            }
        }
        .padding(20)
        .onAppear {
            P112Log.write("RENDER COMPLETE -- P112 ready")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                MainActor.assumeIsolated { P112Log.finish(judge()) }
            }
        }
    }
}
