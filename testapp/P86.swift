// P86: translucent meshes in a Mesh3DView -- `Mesh3D.opacity` (2026-10-10).
//
// Written for SoftPCB, whose 3D view draws the air around a board as a very
// light, highly transparent grey: the user asked for it, and an opaque air box
// hides the board it surrounds. The scene is flat, unlit and orthographic, so
// each claim is read off the screenshot as a colour:
//
//   1. BEHIND   the left RED square stays pure red. A white veil at 50% lies
//               BEHIND it: around the square the dark background turns grey,
//               and the square itself is untouched (the veil is depth-tested).
//   2. IN FRONT the right BLUE square is seen through a white veil at 50% in
//               front of it: a light blue, about (128, 128, 255) -- not pure
//               blue (the veil was not drawn) and not white (it was opaque).
//   3. NO DEPTH WRITE  a YELLOW strip at 50% lies behind that same veil, at the
//               top right. It must show as a yellowish band; if the veil wrote
//               depth the strip would be hidden and the band would be the
//               veil's plain grey.
//
// The two veils and the strip are listed FIRST in the scene, before the opaque
// squares: translucent meshes are drawn after every opaque one whatever their
// position, so claim 2 also checks that. Were they drawn in array order, the
// veil would blend over the background, and the blue square drawn afterwards
// would cover it -- pure blue.
//
// P86:Mesh3DView 裡的半透明 mesh——`Mesh3D.opacity`(2026-10-10)。為 SoftPCB 而寫：它的三維檢視把
// 電路板周圍的空氣畫成非常淺、高度透明的灰——使用者這樣要求，而且不透明的空氣盒會擋住它包住的電路板。
// 場景是平面、不打光、正交投影的，每一條判準都從截圖上讀成一個顏色：
//
//   1. 後方    左邊的**紅色**方塊保持純紅。一層 50% 的白色面紗在它**後方**:方塊周圍的深色背景變灰，
//              方塊本身不受影響(面紗有做深度測試)。
//   2. 前方    右邊的**藍色**方塊透過前方一層 50% 的白色面紗看見：淺藍，約 (128, 128, 255)——不是純藍
//              (面紗沒畫出來),也不是白(面紗不透明)。
//   3. 不寫深度 右上方有一條 50% 的**黃色**帶，位在同一層面紗之後。它必須呈現為帶黃的一條；若面紗寫入了
//              深度，黃帶會被擋住，那一條就只是面紗本身的灰。
//
// 兩層面紗與黃帶在場景中**排在最前面**、在不透明方塊之前：半透明 mesh 不論位置都在所有不透明 mesh 之後
// 才畫，因此第 2 條同時檢查這件事。若依陣列順序畫，面紗會與背景混合，之後畫的藍色方塊會蓋過它——純藍。

import DefaultBackend
import Foundation
@_spi(Backends) import SwiftCrossUI

enum P86Log {
    /// Appends a line to p86-debug-events.log (SCUI_DEBUG_EVENTS_DIR) and stdout. / 在 p86-debug-events.log 與 stdout 加一行。
    static func write(_ message: String) {
        FileHandle.standardOutput.write(Data(("[P86] \(message)\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p86-debug-events.log")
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
        write("RENDER COMPLETE -- P86 ready")
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
            MainActor.assumeIsolated {
                if !framed { finish(["no frame was drawn in 30 s"]) }
            }
        }
    }

    static func finish(_ failures: [String]) {
        write(failures.isEmpty ? "P86 PASS" : "P86 FAIL (\(failures.joined(separator: "; ")))")
    }
}

/// The mesh view's own pixels, read back through Mesh3DSnapshotter, so the verdict is about what was drawn and is
/// the same on every backend. / 經由 Mesh3DSnapshotter 讀回的 mesh view 像素，判定看的是畫出的東西，每個 backend 相同。
enum P86Probe {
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

enum P86Scene {
    /// One flat rectangle facing the camera. / 一個面向相機的平面矩形。
    static func quad(
        x: ClosedRange<Float>, y: ClosedRange<Float>, z: Float, colour: SIMD3<Float>,
        opacity: Float = 1
    ) -> Mesh3D {
        let corners: [SIMD3<Float>] = [
            SIMD3(x.lowerBound, y.lowerBound, z), SIMD3(x.upperBound, y.lowerBound, z),
            SIMD3(x.upperBound, y.upperBound, z), SIMD3(x.lowerBound, y.upperBound, z),
        ]
        return Mesh3D(
            vertices: corners.map {
                Mesh3DVertex(position: $0, normal: SIMD3(0, 0, 1), colour: colour)
            },
            indices: [0, 1, 2, 0, 2, 3],
            lit: false,
            opacity: opacity
        )
    }

    static let white = SIMD3<Float>(1, 1, 1)

    static let scene = Mesh3DScene(
        meshes: [
            // Translucent first on purpose (see the header). / 刻意把半透明的排在前面(見檔頭)。
            quad(x: 0.0...1.0, y: -0.9...0.9, z: 0.5, colour: white, opacity: 0.5),
            quad(x: 0.2...1.0, y: 0.55...0.85, z: 0.3, colour: SIMD3(1, 1, 0), opacity: 0.5),
            quad(x: -1.0...0.0, y: -0.9...0.9, z: -0.5, colour: white, opacity: 0.5),
            quad(x: -0.9...(-0.1), y: -0.4...0.4, z: 0, colour: SIMD3(1, 0, 0)),
            quad(x: 0.1...0.9, y: -0.4...0.4, z: 0, colour: SIMD3(0, 0, 1)),
        ],
        camera: Mesh3DCamera(
            position: SIMD3(0, 0, 5),
            target: SIMD3(0, 0, 0),
            fieldOfView: 45,
            projection: .orthographic(height: 2.2)
        ),
        background: Color(red: 0.1, green: 0.1, blue: 0.12)
    )
}

@main
struct P86App: App {
    var body: some Scene {
        WindowGroup("P86 translucent meshes") {
            #hotReloadable {
                P86RootView()
            }
        }
        .defaultSize(width: 460, height: 640)
    }
}

struct P86RootView: View {
    @Environment(\.backend) var backend
    static let snapshotter = Mesh3DSnapshotter()

    /// The header's three claims, and the veil over the background, at scene positions (-1...1 is 2 of the 2.2 units
    /// the camera shows in 340 points). / 檔頭的三項主張，加上背景上的面紗，以場景座標讀取(相機以 340 點顯示 2.2 單位)。
    static func judge() -> [String] {
        guard let pixels = snapshotter.snapshot() else { return ["no pixels"] }
        var failures: [String] = []
        for (name, x, y, want) in [
            ("red before the veil", -0.5, 0.0, [255, 0, 0]),
            ("veil round the red square", -0.5, 0.65, [140, 140, 143]),
            ("blue through the veil", 0.5, 0, [128, 128, 255]),
            ("yellow behind the veil", 0.6, 0.7, [197, 197, 72]),
            ("veil over the background", 0.5, -0.65, [140, 140, 143]),
        ] {
            let got = P86Probe.colour(pixels, 170 + x * 340 / 2.2, 170 - y * 340 / 2.2)
            if !P86Probe.close(got, want, within: 16) { failures.append("\(name) is \(got), want \(want)") }
        }
        return failures
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("P86: translucent meshes (Mesh3D.opacity)")
                .font(.system(size: 17))
            Text(
                "mesh view supported: "
                    + "\(backend is any BackendFeatures.Mesh3DViews ? "yes" : "NO")"
            )
            Mesh3DView(
                P86Scene.scene,
                onFrame: { P86Log.frame($0, judge: Self.judge) },
                snapshotter: Self.snapshotter
            )
                .frame(width: 340, height: 340)
            Text("1 left: pure red square, grey veil around it")
            Text("2 right: light blue through a white veil")
            Text("3 top right: a yellowish band behind the veil")
            Text("fail: pure blue, white square, or no yellow band")
        }
        .padding(16)
        .onAppear { P86Log.appeared() }
    }
}
