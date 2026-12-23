// P85: SVG <text> drawn by each platform's own text engine (2026-10-09).
//
// The user chose this over a bundled font, for size: no font file ships in the
// library, and every script the platform has fonts for draws, Chinese included.
// The core rasterises the shapes; for each text run it asks the backend for a
// coverage mask (BackendFeatures.SVGText) and composites it with the SVG's own
// colour, opacity and paint order. Text therefore looks a little different from
// platform to platform -- each uses its own fonts -- and that is expected.
//
// Pass, per numbered line under the picture:
//   1 black text, top left
//   2 centred on the blue line           3 right edge on the blue line
//   4 serif, mono, bold and italic each look different
//   5 a blue outline with no fill        6 red Chinese, no empty boxes
//   7 green, tilted up to the right      8 grey: black at 40% opacity
//   9 the orange box covers part of 'under', the text visible through it
// Fail: magenta boxes where text should be (no text renderer), text off its
// line, or anything drawn over the orange box.
//
// P85:SVG <text> 由各平台自己的文字引擎繪製(2026-10-09)。使用者為了大小而選了這種做法，而不是打包字型：
// 程式庫裡不放字型檔，平台有字型的每一種文字都畫得出來，包括中文。核心點陣化形狀；每一段文字向 backend 要
// 一張覆蓋率遮罩(BackendFeatures.SVGText),再以 SVG 自己的顏色、不透明度與繪製順序合成。因此文字在各平台
// 之間略有差異——每個平台都用自己的字型——這是預期的。通過條件見上方各行；失敗：該有文字的地方出現洋紅色框
// (沒有文字繪製器)、文字偏離參考線，或有東西畫在橘色方塊之上。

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

enum P85Log {
    /// Appends a line to p85-debug-events.log (SCUI_DEBUG_EVENTS_DIR) and stdout. / 在 p85-debug-events.log 與 stdout 加一行。
    static func write(_ message: String) {
        FileHandle.standardOutput.write(Data(("[P85] \(message)\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p85-debug-events.log")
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
        write(failures.isEmpty ? "P85 PASS" : "P85 FAIL (\(failures.joined(separator: "; ")))")
    }
}

/// Reads back what a view drew, through the backend's own BackendFeatures.WidgetSnapshots, so the verdict is
/// about pixels and is the same on every backend. / 經由 backend 自己的 WidgetSnapshots 讀回 view 畫出的像素，
/// 所以判定看的是像素，在每個 backend 上都相同。
@MainActor
enum P85Probe {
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

/// Registers its content's widget with P85Probe under a name. / 以名稱向 P85Probe 登記內容的 widget。
struct P85Probed<Content: SwiftCrossUI.View>: SwiftCrossUI.View {
    @SwiftCrossUI.Environment(\.backend) var backend
    let name: String
    let content: Content

    var body: some SwiftCrossUI.View {
        #if !canImport(CGtk) && canImport(UIKitBackend)
            content.inspect(.afterUpdate) { (native: UIView) in
                guard let backend = backend as? DefaultBackend, let widget = native as? DefaultBackend.Widget
                else { return }
                P85Probe.takes[name] = { backend.snapshotWidget(widget) }
            }
        #else
            content.inspect(.afterUpdate) { (widget: DefaultBackend.Widget) in
                guard let backend = backend as? DefaultBackend else { return }
                P85Probe.takes[name] = { backend.snapshotWidget(widget) }
            }
        #endif
    }
}

enum P85Fixture {
    static let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" width="360" height="300" viewBox="0 0 360 300">
          <rect width="360" height="300" fill="#fffbe6"/>
          <text x="10" y="30" font-size="22" fill="black">1 Hello SVG</text>
          <line x1="180" y1="40" x2="180" y2="66" stroke="#0088cc" stroke-width="1"/>
          <text x="180" y="60" font-size="18" text-anchor="middle" fill="black">2 centred</text>
          <line x1="350" y1="68" x2="350" y2="92" stroke="#0088cc" stroke-width="1"/>
          <text x="350" y="86" font-size="18" text-anchor="end" fill="black">3 end</text>
          <text x="10" y="118" font-family="serif" font-size="18" fill="black">4 serif</text>
          <text x="96" y="118" font-family="monospace" font-size="18" fill="black">mono</text>
          <text x="170" y="118" font-weight="bold" font-size="18" fill="black">Bold</text>
          <text x="232" y="118" font-style="italic" font-size="18" fill="black">Italic</text>
          <text x="10" y="152" font-size="26" fill="none" stroke="#0057d9" stroke-width="1">5 Outline</text>
          <text x="10" y="190" font-size="24" fill="#c00000">6 電路板 測試</text>
          <g transform="translate(220 196) rotate(-15)">
            <text x="0" y="0" font-size="18" fill="#007a3d">7 rotated</text>
          </g>
          <text x="10" y="228" font-size="22" fill="black" fill-opacity="0.4">8 faint 40%</text>
          <text x="10" y="270" font-size="26" fill="black">9 under</text>
          <rect x="60" y="244" width="70" height="34" fill="#ff8800" fill-opacity="0.75"/>
          <text x="250" y="292" font-size="11" fill="#666666">SwiftCrossUI P85</text>
        </svg>
        """

    // swiftlint:disable:next force_try
    static let document = try! SVGDocument(string: svg)
}

@main
struct P85SVGTextApp: App {
    var body: some Scene {
        WindowGroup("P85 SVG text") {
            #hotReloadable {
                P85View()
            }
        }
        .defaultSize(width: 420, height: 720)
    }
}

struct P85View: View {
    @Environment(\.backend) var backend

    /// The nine numbered lines, read from the drawn picture. Fonts differ by platform, so a line is judged by where
    /// its ink is and what colour it has, never by its shape. / 從畫出的圖讀取九行。各平台字型不同，所以只看墨跡的
    /// 位置與顏色，不看形狀。
    static func judge() -> [String] {
        guard let shot = P85Probe.shot("picture", width: 360) else { return ["no pixels"] }
        var failures: [String] = []
        func dark(_ c: [Int]) -> Bool { c.allSatisfy { $0 < 110 } }
        func ink(
            _ line: String, x: ClosedRange<Double>, y: ClosedRange<Double>, _ passes: ([Int]) -> Bool = dark
        ) -> [SIMD2<Double>] {
            let found = shot.points(x: x, y: y, where: passes)
            if Double(found.count) / (shot.scale * shot.scale) < 12 { failures.append("\(line): no ink") }
            return found
        }
        func span(_ points: [SIMD2<Double>]) -> (from: Double, to: Double) {
            (points.map(\.x).min() ?? .nan, points.map(\.x).max() ?? .nan)
        }
        // An undrawn run is outlined in magenta. / 沒畫出的文字會以洋紅色框出。
        if !shot.points(x: 0...359, y: 0...299, where: { $0[0] > 200 && $0[1] < 90 && $0[2] > 200 }).isEmpty {
            failures.append("magenta: a run was not drawn")
        }
        _ = ink("1 Hello SVG", x: 8...170, y: 10...36)
        let centred = span(ink("2 centred", x: 100...260, y: 44...66))
        if !(abs((centred.from + centred.to) / 2 - 180) <= 4) { failures.append("2 spans \(centred), not centred on 180") }
        let end = span(ink("3 end", x: 270...358, y: 70...92))
        if !(abs(end.to - 350) <= 4) { failures.append("3 ends at \(end.to), not 350") }
        for (name, x) in [("serif", 10.0...80.0), ("mono", 96...160), ("Bold", 170...225), ("Italic", 232...290)] {
            _ = ink("4 \(name)", x: x, y: 100...124)
        }
        _ = ink("5 outline", x: 8...160, y: 128...160) { $0[2] > 150 && $0[0] < 130 }
        if !shot.points(x: 8...160, y: 128...160, where: dark).isEmpty { failures.append("5 is filled") }
        _ = ink("6 Chinese", x: 8...200, y: 166...198) { $0[0] > 150 && $0[1] < 90 && $0[2] < 90 }
        let tilted = ink("7 rotated", x: 215...330, y: 150...206) { $0[1] > 90 && $0[0] < 90 }
        let left = tilted.filter { $0.x < 245 }.map(\.y).max() ?? .nan
        let right = tilted.filter { $0.x > 265 }.map(\.y).max() ?? .nan
        if !(left - right >= 5) { failures.append("7 is not tilted up: \(left) at the left, \(right) at the right") }
        let faint = shot.points(x: 8...150, y: 208...236) { $0.allSatisfy { $0 < 190 } }
        if faint.isEmpty { failures.append("8: no ink") }
        if !shot.points(x: 8...150, y: 208...236, where: dark).isEmpty { failures.append("8 is not faint") }
        _ = ink("9 under", x: 8...58, y: 246...276)
        let box = shot.colour(127, 247)
        if !P85Probe.close(box, [255, 164, 57]) { failures.append("9: the box is \(box), want [255, 164, 57]") }
        if !shot.points(x: 62...100, y: 248...274, where: dark).isEmpty { failures.append("9: text over the box") }
        return failures
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("P85: SVG <text> by the platform's text engine")
            Text(
                "text renderer: \(backend is any BackendFeatures.SVGText ? "yes" : "NO (magenta boxes expected)")"
            )
            P85Probed(name: "picture", content: SwiftCrossUI.Image(P85Fixture.document)
                .frame(width: 360, height: 300))
            Text("1 black text, top left")
            Text("2 centred on the blue line  3 right edge on the line")
            Text("4 serif, mono, bold, italic look different")
            Text("5 blue outline, no fill  6 red Chinese, no boxes")
            Text("7 green, tilted up  8 grey (40% black)")
            Text("9 orange box over 'under', text seen through it")
        }
        .padding(12)
        .onAppear {
            P85Log.write("RENDER COMPLETE -- P85 ready")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                MainActor.assumeIsolated { P85Log.finish(Self.judge()) }
            }
        }
    }
}
