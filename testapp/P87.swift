// P87: SVG paint servers and effects (2026-10-10).
//
// Everything here is drawn by the core rasteriser, the same on every backend:
// gradients, clipPath, mask, pattern, markers, <image> from a data: URI and the
// filter subset. SVGPaintTests, SVGEffectsTests, SVGPatternTests,
// SVGMarkerTests, SVGImageTests and SVGFilterTests check each by pixel; this
// shows them together so a person can see them.
//
// Pass, per numbered cell:
//   1 a red-to-blue linear gradient       2 a radial gradient, white centre
//   3 a red bar fading left to right (mask)  4 the left half of a blue disc (clipPath)
//   5 a checkerboard (pattern)            6 a line with a dot at each end and
//                                           an arrow in the middle (markers)
//   7 a picture: red left, blue right     8 a blurred blue disc
//   9 a red square with a black shadow
// Fail: magenta boxes or a magenta flag in the top-left corner -- something
// was not drawn and is listed.
//
// P87:SVG 塗料伺服器與效果(2026-10-10)。這裡的一切都由核心點陣化器繪製，在每個 backend 上相同：漸層、
// clipPath、mask、pattern、標記、data: URI 的 <image> 以及濾鏡子集。各項由 SVGPaintTests 等逐像素檢查；
// 這裡把它們放在一起，讓人看得到。通過條件見上方各格；失敗：洋紅色框或左上角的洋紅色旗標——表示有東西
// 沒畫出來並被列出。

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

enum P87Log {
    /// Appends a line to p87-debug-events.log (SCUI_DEBUG_EVENTS_DIR) and stdout. / 在 p87-debug-events.log 與 stdout 加一行。
    static func write(_ message: String) {
        FileHandle.standardOutput.write(Data(("[P87] \(message)\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p87-debug-events.log")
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
        write(failures.isEmpty ? "P87 PASS" : "P87 FAIL (\(failures.joined(separator: "; ")))")
    }
}

/// Reads back what a view drew, through the backend's own BackendFeatures.WidgetSnapshots, so the verdict is
/// about pixels and is the same on every backend. / 經由 backend 自己的 WidgetSnapshots 讀回 view 畫出的像素，
/// 所以判定看的是像素，在每個 backend 上都相同。
@MainActor
enum P87Probe {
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

/// Registers its content's widget with P87Probe under a name. / 以名稱向 P87Probe 登記內容的 widget。
struct P87Probed<Content: SwiftCrossUI.View>: SwiftCrossUI.View {
    @SwiftCrossUI.Environment(\.backend) var backend
    let name: String
    let content: Content

    var body: some SwiftCrossUI.View {
        #if !canImport(CGtk) && canImport(UIKitBackend)
            content.inspect(.afterUpdate) { (native: UIView) in
                guard let backend = backend as? DefaultBackend, let widget = native as? DefaultBackend.Widget
                else { return }
                P87Probe.takes[name] = { backend.snapshotWidget(widget) }
            }
        #else
            content.inspect(.afterUpdate) { (widget: DefaultBackend.Widget) in
                guard let backend = backend as? DefaultBackend else { return }
                P87Probe.takes[name] = { backend.snapshotWidget(widget) }
            }
        #endif
    }
}

enum P87Fixture {
    static let picture =
        "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAYAAAD0In+KAAAADklEQVR4nGP4z8AAQv8BD/kD/YURmXYAAAAASUVORK5CYII="

    static let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" width="360" height="360" viewBox="0 0 360 360">
          <defs>
            <linearGradient id="lin"><stop offset="0" stop-color="red"/><stop offset="1" stop-color="blue"/></linearGradient>
            <radialGradient id="rad"><stop offset="0" stop-color="white"/><stop offset="1" stop-color="#0057d9"/></radialGradient>
            <clipPath id="half"><rect x="0" y="130" width="60" height="100"/></clipPath>
            <linearGradient id="fade"><stop offset="0" stop-color="white"/><stop offset="1" stop-color="black"/></linearGradient>
            <mask id="m"><rect x="250" y="40" width="90" height="40" fill="url(#fade)"/></mask>
            <pattern id="checks" patternUnits="userSpaceOnUse" width="20" height="20">
              <rect width="10" height="10" fill="#333"/><rect x="10" y="10" width="10" height="10" fill="#333"/>
            </pattern>
            <marker id="dot" markerWidth="4" markerHeight="4" refX="2" refY="2"><circle cx="2" cy="2" r="2" fill="#c00000"/></marker>
            <marker id="arrow" markerWidth="6" markerHeight="6" refX="3" refY="3" orient="auto"><path d="M0 0 L6 3 L0 6 Z" fill="#007a3d"/></marker>
            <filter id="soft"><feGaussianBlur stdDeviation="4"/></filter>
            <filter id="shadow"><feDropShadow dx="6" dy="6" stdDeviation="2" flood-color="black" flood-opacity="0.6"/></filter>
          </defs>
          <rect width="360" height="360" fill="#fffbe6"/>
          <rect x="10" y="40" width="100" height="40" fill="url(#lin)"/>
          <circle cx="180" cy="60" r="30" fill="url(#rad)"/>
          <rect x="250" y="40" width="90" height="40" fill="#c00000" mask="url(#m)"/>
          <circle cx="60" cy="180" r="40" fill="#0057d9" clip-path="url(#half)"/>
          <rect x="130" y="150" width="100" height="60" fill="url(#checks)" stroke="#333"/>
          <polyline points="250,210 295,150 340,210" fill="none" stroke="#333" stroke-width="2"
            marker-start="url(#dot)" marker-mid="url(#arrow)" marker-end="url(#dot)"/>
          <image x="10" y="270" width="100" height="60" preserveAspectRatio="none" href="\(picture)"/>
          <circle cx="180" cy="300" r="30" fill="#0057d9" filter="url(#soft)"/>
          <rect x="275" y="275" width="50" height="50" fill="#c00000" filter="url(#shadow)"/>
        </svg>
        """

    // swiftlint:disable:next force_try
    static let document = try! SVGDocument(string: svg)
}

@main
struct P87SVGEffectsApp: App {
    var body: some Scene {
        WindowGroup("P87 SVG paint and effects") {
            #hotReloadable {
                P87View()
            }
        }
        .defaultSize(width: 420, height: 640)
    }
}

struct P87View: View {
    /// One or two places in each numbered cell, read from the drawn picture. / 從畫出的圖讀取每一格的一到兩處。
    static func judge() -> [String] {
        var failures: [String] = []
        let count = P87Fixture.document.diagnostics.count
        if count != 0 { failures.append("\(count) diagnostics") }
        guard let shot = P87Probe.shot("picture", width: 360) else { return failures + ["no pixels"] }
        let paper = [255, 251, 230]
        for (cell, x, y, want) in [
            ("1 gradient, left", 13.0, 60.0, [247, 0, 8]), ("1 gradient, right", 107, 60, [8, 0, 247]),
            ("2 radial, centre", 180, 60, [250, 252, 254]), ("2 radial, edge", 207, 60, [26, 104, 221]),
            ("3 mask, left", 253, 60, [196, 8, 8]), ("3 mask, right", 337, 60, paper),
            ("4 clip, kept", 40, 180, [0, 87, 217]), ("4 clip, removed", 80, 180, paper),
            ("5 pattern, dark", 145, 165, [51, 51, 51]), ("5 pattern, light", 155, 165, paper),
            ("6 marker, start", 250, 210, [192, 0, 0]), ("6 marker, middle", 295, 150, [0, 122, 61]),
            ("7 image, left", 20, 300, [255, 0, 0]), ("7 image, right", 100, 300, [0, 0, 255]),
            ("8 blur, centre", 180, 300, [0, 87, 217]), ("8 blur, edge", 180, 270, [128, 170, 224]),
            ("9 square", 300, 300, [192, 0, 0]),
        ] {
            let got = shot.colour(x, y)
            if !P87Probe.close(got, want, within: 36) { failures.append("\(cell) is \(got), want \(want)") }
        }
        let shadow = shot.colour(327.5, 310)
        if !shadow.allSatisfy({ $0 < 190 }) { failures.append("9 shadow is \(shadow), want it dark") }
        return failures
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("P87: SVG gradients, clip, mask, pattern, markers, image, filters")
            Text("diagnostics: \(P87Fixture.document.diagnostics.count) (pass: 0)")
            P87Probed(name: "picture", content: SwiftCrossUI.Image(P87Fixture.document)
                .frame(width: 360, height: 360))
            Text("1 red-to-blue gradient  2 radial, white centre")
            Text("3 red bar fading to the right (mask)  4 left half of a disc (clip)")
            Text("5 checkerboard  6 dots at the ends, green arrow mid")
            Text("7 picture: red left, blue right  8 blurred blue disc")
            Text("9 red square with a soft black shadow")
        }
        .padding(12)
        .onAppear {
            P87Log.write("RENDER COMPLETE -- P87 ready")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                MainActor.assumeIsolated { P87Log.finish(Self.judge()) }
            }
        }
    }
}
