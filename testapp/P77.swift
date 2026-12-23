// P77: one triangle mesh past 1,000,000 vertices, drawn with 32-bit indices
// (M10 follow-up, Android GLES option B, 2026-10-05).
//
// queue.md's acceptance for the GLES path asks for "a mesh past 1,000,000
// vertices with no missing or crossed triangles". P76's helix is lines, which
// need no indices, so it cannot show this; this does.
//
// A 1001 x 1001 vertex grid (1,002,001 vertices, 2,000,000 triangles, indices
// up to 1,002,000) filling the view under an orthographic camera, unlit, red
// rising left to right and green rising bottom to top, on a BLACK background.
// What the screenshot must show:
//
//   - one smooth gradient filling the square, corner to corner;
//   - NO black hole anywhere in it (a missing triangle shows the background);
//   - NO streak or sliver crossing it (an index narrowed to 16 bits points at a
//     vertex 65,536 places away, which draws a long thin triangle across the
//     grid; everything past row 65 depends on indices above 65,535).
//
// Before 2026-10-05 AndroidBackend refused any scene past 32,767 vertices, so
// on Android the view stayed empty with a render warning in the log -- that is
// the failure this distinguishes.
//
// P77:一個超過 1,000,000 個頂點的三角形 mesh,以 32 位元索引繪製(M10 後續,Android GLES 做法 B,
// 2026-10-05)。
//
// queue.md 對 GLES 路徑的驗收要求「一個超過 1,000,000 個頂點的 mesh,沒有缺漏或交錯的三角形」。P76 的
// 螺旋是線段,不需要索引,因此證明不了這件事;這支可以。
//
// 1001 x 1001 的頂點網格(1,002,001 個頂點、2,000,000 個三角形、索引最大 1,002,000),在正交相機下填滿
// 視圖,不打光,紅色由左往右漸增、綠色由下往上漸增,背景為**黑色**。截圖必須顯示:
//
//   - 一片平滑的漸層,從角落到角落填滿正方形;
//   - 其中**沒有**任何黑洞(缺一個三角形就會露出背景);
//   - **沒有**任何橫越它的條紋或細片(被收窄成 16 位元的索引會指向 65,536 格外的頂點,於是畫出一個
//     橫跨網格的細長三角形;第 65 列之後的一切都依賴大於 65,535 的索引)。
//
// 2026-10-05 之前,AndroidBackend 會拒絕任何超過 32,767 個頂點的場景,因此在 Android 上這個視圖會是空的,
// log 裡有一則 render warning——那正是這支要區分出來的失敗。

import DefaultBackend
import Foundation
@_spi(Backends) import SwiftCrossUI

enum P77Log {
    /// Appends a line to p77-debug-events.log (SCUI_DEBUG_EVENTS_DIR) and stdout. / 在 p77-debug-events.log 與 stdout 加一行。
    static func write(_ message: String) {
        FileHandle.standardOutput.write(Data(("[P77] \(message)\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p77-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    nonisolated(unsafe) private static var framed = false

    /// Judges the first frame a second after it was drawn. A backend that refuses the scene draws none, and
    /// that is a FAIL after 30 s. / 第一幀畫出一秒後判定。拒絕該場景的 backend 一幀都不畫,30 秒後判為 FAIL。
    @MainActor
    static func frame(_ info: Mesh3DFrameInfo, judge: @escaping @MainActor () -> [String]) {
        guard !framed else { return }
        framed = true
        write("frame \(info.drawableSize.x)x\(info.drawableSize.y) by \(info.renderer)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            MainActor.assumeIsolated { finish(judge()) }
        }
    }

    @MainActor
    static func appeared() {
        write("RENDER COMPLETE -- P77 ready")
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
            MainActor.assumeIsolated {
                if !framed { finish(["no frame was drawn in 30 s"]) }
            }
        }
    }

    static func finish(_ failures: [String]) {
        write(failures.isEmpty ? "P77 PASS" : "P77 FAIL (\(failures.joined(separator: "; ")))")
    }
}

/// The mesh view's own pixels, read back through Mesh3DSnapshotter, so the verdict is about what was drawn and is
/// the same on every backend. / 經由 Mesh3DSnapshotter 讀回的 mesh view 像素，判定看的是畫出的東西，每個 backend 相同。
enum P77Probe {
    /// Red, green and blue at a point of the 340 pt view, 0-255. / 340 點 view 中某一點的紅綠藍。
    static func colour(_ pixels: WidgetSnapshot, _ x: Double, _ y: Double) -> [Int] {
        let scale = Double(pixels.width) / 340
        let column = min(max(Int(x * scale), 0), pixels.width - 1)
        let row = min(max(Int(y * scale), 0), pixels.height - 1)
        let start = (row * pixels.width + column) * 4
        return (0..<3).map { Int(pixels.rgbaData[start + $0]) }
    }

    static func close(_ got: [Int], _ want: [Int], within tolerance: Int) -> Bool {
        zip(got, want).allSatisfy { abs($0 - $1) <= tolerance }
    }
}

enum P77Scene {
    static let side = 1001

    /// Built once and kept, so a re-render compares shared storage instead of rebuilding
    /// two million triangles (see `Mesh3D`'s note on keeping the arrays).
    /// 只建一次並保留,好讓重新繪製時比對的是共用的儲存空間,而不是重建兩百萬個三角形
    /// (見 `Mesh3D` 關於保留陣列的說明)。
    static let grid: Mesh3D = {
        let n = side
        var vertices: [Mesh3DVertex] = []
        vertices.reserveCapacity(n * n)
        let step = 2 / Float(n - 1)
        for row in 0..<n {
            for column in 0..<n {
                let u = Float(column) / Float(n - 1)
                let v = Float(row) / Float(n - 1)
                vertices.append(
                    Mesh3DVertex(
                        position: SIMD3(-1 + Float(column) * step, -1 + Float(row) * step, 0),
                        normal: SIMD3(0, 0, 1),
                        colour: SIMD3(0.25 + 0.75 * u, 0.25 + 0.75 * v, 0.3)
                    )
                )
            }
        }
        var indices: [UInt32] = []
        indices.reserveCapacity((n - 1) * (n - 1) * 6)
        for row in 0..<(n - 1) {
            for column in 0..<(n - 1) {
                let a = UInt32(row * n + column)
                let b = a + 1
                let c = a + UInt32(n)
                let d = c + 1
                indices += [a, b, d, a, d, c]
            }
        }
        return Mesh3D(vertices: vertices, indices: indices, lit: false)
    }()

    static let scene = Mesh3DScene(
        meshes: [grid],
        camera: Mesh3DCamera(
            position: SIMD3(0, 0, 5),
            target: SIMD3(0, 0, 0),
            fieldOfView: 45,
            projection: .orthographic(height: 2.2)
        ),
        background: Color(red: 0, green: 0, blue: 0)
    )
}

/// The render-time button's label, and the guard that keeps showing it from redrawing forever.
/// A measured frame updates the label once; that update redraws the view, and the frame it draws
/// is not shown, so the loop stops there. Off by default (`Mesh3DScene.measuresRenderTime`).
/// 算繪時間按鈕的標籤,以及讓「顯示它」不會無止盡重繪的防護。量到一幀就更新標籤一次;那次更新會讓
/// view 重畫,而它畫出的那一幀不再顯示,迴圈到此為止。預設關閉(`Mesh3DScene.measuresRenderTime`)。
final class P77RenderTime: SwiftCrossUI.ObservableObject {
    static let shared = P77RenderTime()
    @SwiftCrossUI.Published var on = false
    @SwiftCrossUI.Published var label = "Render: off"
    private var ownRedraw = false

    func record(_ info: Mesh3DFrameInfo) {
        guard let micros = info.renderMicros else { return }
        if ownRedraw {
            ownRedraw = false
            return
        }
        ownRedraw = true
        label = "\(micros) µs"
    }

    func toggle() {
        on.toggle()
        ownRedraw = false
        label = on ? "… µs" : "Render: off"
    }
}

@main
struct P77App: App {
    var body: some Scene {
        WindowGroup("P77 one million vertices") {
            #hotReloadable {
                P77RootView()
            }
        }
        .defaultSize(width: 520, height: 720)
    }
}

struct P77RootView: View {
    @Environment(\.backend) var backend
    @ObservedObject var renderTime = P77RenderTime.shared
    static let snapshotter = Mesh3DSnapshotter()

    /// The gradient at 21 x 21 places of the grid, read from the drawn pixels. A hole shows the black background, and
    /// an index narrowed to 16 bits draws slivers of another row's colour across the square.
    /// 從畫出的像素讀取網格上 21 x 21 處的漸層。破洞會露出黑色背景，被收窄成 16 位元的索引會畫出別列顏色的細片。
    static func judge() -> [String] {
        guard let pixels = snapshotter.snapshot() else { return ["no pixels"] }
        var wrong = 0
        var first = ""
        for row in 0...20 {
            for column in 0...20 {
                let (u, v) = (0.01 + 0.049 * Double(column), 0.01 + 0.049 * Double(row))
                // The orthographic camera shows 2.2 units in 340 points; the grid is 2 units wide.
                // 正交相機以 340 點顯示 2.2 單位；網格寬 2 單位。
                let got = P77Probe.colour(pixels, 170 + (u * 2 - 1) * 340 / 2.2, 170 - (v * 2 - 1) * 340 / 2.2)
                let want = [Int(255 * (0.25 + 0.75 * u)), Int(255 * (0.25 + 0.75 * v)), 77]
                if !P77Probe.close(got, want, within: 20) {
                    wrong += 1
                    if first.isEmpty { first = "first at \(u), \(v): \(got), want \(want)" }
                }
            }
        }
        return wrong == 0 ? [] : ["\(wrong) of 441 places off the gradient, \(first)"]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("P77: one mesh past 1,000,000 vertices")
                .font(.system(size: 17))
            Text(
                "mesh view supported: "
                    + "\(backend is any BackendFeatures.Mesh3DViews ? "yes" : "NO")"
            )
            Text(
                "grid: \(P77Scene.side * P77Scene.side) vertices, "
                    + "\((P77Scene.side - 1) * (P77Scene.side - 1) * 2) triangles"
            )
            Text("largest index: \(P77Scene.side * P77Scene.side - 1) (16-bit limit 65,535)")
            Mesh3DView(
                {
                    var scene = P77Scene.scene
                    scene.measuresRenderTime = renderTime.on
                    return scene
                }(),
                onFrame: { info in
                    P77Log.frame(info, judge: P77RootView.judge)
                    P77RenderTime.shared.record(info)
                },
                snapshotter: Self.snapshotter
            )
                .frame(width: 340, height: 340)
            Text("pass: one smooth red-green gradient, no black hole, no streak")
            Text("fail: empty view, holes, or slivers crossing the square")
            Button(renderTime.label) { P77RenderTime.shared.toggle() }
                .frame(width: 130, alignment: .leading)
        }
        .padding(16)
        .onAppear { P77Log.appeared() }
    }
}
