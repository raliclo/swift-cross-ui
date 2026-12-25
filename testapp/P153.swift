import DefaultBackend
import Foundation
@_spi(Backends) import SwiftCrossUI
import SwiftCrossUICamera

#if canImport(UIKit)
    import UIKit
#endif

// P153: the live picture of the camera, `CameraPreview`.
//
// `-p153 pattern`: something outside the app is the camera, and shows it a picture whose four corners differ --
// red, green, blue, yellow -- with a block in the middle that is white for half a second and black for the next
// (test_support/p152_pattern.py on Linux and Android, p152_virtual_camera.cpp on Windows). What the backend drew is
// read back from the view itself (BackendFeatures.WidgetSnapshots). Then:
//   1. .fit: the corners have those colours in those places, and the block is seen white and black: a live picture,
//      not black, not mirrored, not turned and not frozen. Beside it, the bars that .fit leaves are not picture.
//   2. mirrored: left and right are exchanged, and nothing else.
//   3. .fill in a square: no bars, the corners still in their places.
//   4. the view goes away: the camera is off, and sends nothing more.
//   5. the view comes back: the picture is there again.
//   `-camera front` uses the front camera; the emulator's sees the picture turned by 180 degrees, which must fail.
// `-p153 unavailable`: a device without a camera. .failed(.unavailable), naming what was asked and answered.
// `-p153 refused`: there is a camera and the app may not use it: .failed(.notAuthorized), not .unavailable.
// `-p153 hold`: shows the camera for as long as the app runs and logs the block's colour every second, for a check
//   from outside of what happens in the background.
// Without an argument: buttons, for a person.
//
// Logs "P153 PASS (...)" or "P153 FAIL (...)".
//
// P153:相機的即時畫面，`CameraPreview`。`-p153 pattern`:由 app 之外的東西充當相機，給它看一張四個角落顏色都不同(紅、綠、藍、黃)、中央方塊每半秒在白與黑之間切換的圖(Linux 與 Android 用
// test_support/p152_pattern.py,Windows 用 p152_virtual_camera.cpp)。backend 畫出的內容由 view 本身讀回(BackendFeatures.WidgetSnapshots)。接著檢查上列 1 到 5:.fit 時角落顏色與位置正確、
// 方塊看得到白與黑，所以是即時畫面，不是全黑、鏡像、旋轉或凍結;鏡像時只有左右對調;正方形中的 .fill 沒有黑邊;view 消失後相機關閉、不再送出任何東西;view 回來後畫面再次出現。`-camera front` 使用前相機；模擬器的前相機看到的是旋轉 180 度的圖，必須失敗。`-p153 unavailable`:
// 沒有相機的裝置。`-p153 refused`:有相機但 app 不可使用:.notAuthorized,而不是 .unavailable。`-p153 hold`:app 執行期間一直顯示相機，每秒記錄方塊的顏色，供外部檢查背景中的行為。沒有引數時是給人用的按鈕。
//
// Build this file as a standalone app target.

enum P153 {
    static let title = "P153 Camera preview"

    static let mode = argument("-p153")
    static let position: CameraPosition = argument("-camera") == "front" ? .front : .back

    static func argument(_ name: String) -> String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else {
            return nil
        }
        return arguments[index + 1]
    }

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p153-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    /// The nearest of the pattern's colours, or the numbers when none is near.
    /// 最接近的圖案顏色；都不接近時為其數值。
    static func name(_ colour: [Int]) -> String {
        let colours = [
            "red": [230, 20, 20], "green": [20, 200, 20], "blue": [20, 20, 230], "yellow": [230, 220, 20],
            "white": [255, 255, 255], "black": [0, 0, 0],
        ]
        let off = colours.mapValues { zip($0, colour).map { abs($0 - $1) }.max()! }
        let best = off.min { $0.value < $1.value }!
        return best.value <= 60 ? best.key : "\(colour)"
    }
}

/// Reads back what the preview's view drew. 讀回預覽的 view 所畫的內容。
@MainActor
enum P153Probe {
    static var take: (@MainActor () -> WidgetSnapshot?)?

    /// The colour's name at (u, v) of the view, 0 to 1. view 中 (u, v) 處的顏色名稱,0 到 1。
    static func colour(_ shot: WidgetSnapshot, _ u: Double, _ v: Double) -> String {
        let x = min(Int(u * Double(shot.width)), shot.width - 1)
        let y = min(Int(v * Double(shot.height)), shot.height - 1)
        guard let pixel = shot.pixel(x: x, y: y) else { return "nothing" }
        return pixel.a < 128 ? "clear" : P153.name([Int(pixel.r), Int(pixel.g), Int(pixel.b)])
    }
}

struct P153Probed<Content: SwiftCrossUI.View>: SwiftCrossUI.View {
    @SwiftCrossUI.Environment(\.backend) var backend
    let content: Content

    var body: some SwiftCrossUI.View {
        #if !canImport(CGtk) && canImport(UIKitBackend)
            content.inspect(.afterUpdate) { (native: UIView) in
                guard let backend = backend as? DefaultBackend, let widget = native as? DefaultBackend.Widget
                else { return }
                P153Probe.take = { backend.snapshotWidget(widget) }
            }
        #else
            content.inspect(.afterUpdate) { (widget: DefaultBackend.Widget) in
                guard let backend = backend as? DefaultBackend else { return }
                P153Probe.take = { backend.snapshotWidget(widget) }
            }
        #endif
    }
}

@main
struct P153App: App {
    var body: some Scene {
        WindowGroup(P153.title) {
            P153View()
        }
        .defaultSize(width: 620, height: 480)
    }
}

struct P153View: View {
    @State var status = "Ready"
    @State var isShown = false
    @State var session = CameraSession(position: P153.position, isMirrored: false)
    @State var contentMode = ContentMode.fit
    /// Not of the shape of any camera, so that .fit leaves bars. 與任何相機的形狀都不同，所以 .fit 會留下黑邊。
    @State var size = SIMD2(440, 200)
    @State var phase = CameraPhase.starting

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(P153.title)
            Text(status)
            if P153.mode == nil {
                HStack(spacing: 10) {
                    Button(isShown ? "Stop" : "Start") {
                        Task { @MainActor in
                            _ = await DevicePermission.camera.request()
                            isShown.toggle()
                        }
                    }
                    Button("Other camera") {
                        session = CameraSession(position: session.position == .back ? .front : .back)
                    }
                    Button("Fit or fill") { contentMode = contentMode == .fit ? .fill : .fit }
                }
                Text("\(phase)")
            }
            if isShown {
                P153Probed(
                    content: CameraPreview(session: session, contentMode: contentMode) { now in
                        P153.log("P153 phase: \(now)")
                        phase = now
                    }
                    .frame(width: size.x, height: size.y)
                )
            }
        }
        .padding(16)
        .onAppear {
            guard let mode = P153.mode else { return }
            status = "Running \(mode)"
            Task { @MainActor in
                P153.log("P153 mode \(mode), permission \(await DevicePermission.camera.status())")
                var failures: [String] = []
                switch mode {
                    case "pattern": await pattern(&failures)
                    case "unavailable", "refused": await failure(mode, &failures)
                    case "hold": await hold()
                    default: failures.append("no mode \(mode)")
                }
                let verdict =
                    failures.isEmpty
                    ? "P153 PASS (\(mode))" : "P153 FAIL (\(failures.joined(separator: "; ")))"
                P153.log(verdict)
                status = verdict
            }
        }
    }

    func sleep(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    /// Waits until the camera runs; nil when it failed or never came. 等到相機開始執行；失敗或一直沒有出現時為 nil。
    @MainActor
    func running(_ name: String, _ failures: inout [String]) async -> CameraInfo? {
        for _ in 0..<200 {
            if case .running(let info) = phase { return info }
            if case .failed(let error) = phase {
                failures.append("\(name): \(error)")
                return nil
            }
            await sleep(0.1)
        }
        failures.append("\(name): no picture after 20 s")
        return nil
    }

    /// The corners of the picture and the colours its middle had, as they are on the view.
    /// 畫面的角落以及中央出現過的顏色，取自 view 上的樣子。
    @MainActor
    func look(_ name: String, _ info: CameraInfo, expect: [String], _ failures: inout [String]) async {
        await sleep(0.6)  // laid out and drawn / 已排版並畫出
        let (width, height) = (Double(size.x), Double(size.y))
        let ratios = (width / Double(info.width), height / Double(info.height))
        let scale = contentMode == .fit ? min(ratios.0, ratios.1) : max(ratios.0, ratios.1)
        // The visible part of the picture, in parts of the view. / 畫面可見的部分，以 view 的比例表示。
        let (w, h) = (min(Double(info.width) * scale / width, 1), min(Double(info.height) * scale / height, 1))
        var corners: Set<[String]> = []
        var middles: Set<String> = []
        var bars: Set<String> = []
        var shots = 0
        for _ in 0..<12 {
            guard let shot = P153Probe.take?() else {
                await sleep(0.17)
                continue
            }
            shots += 1
            corners.insert(
                [(-1, -1), (1, -1), (-1, 1), (1, 1)].map { x, y in
                    P153Probe.colour(shot, 0.5 + Double(x) * w * 0.4, 0.5 + Double(y) * h * 0.4)
                })
            middles.insert(P153Probe.colour(shot, 0.5, 0.5))
            if w < 0.9 { bars.insert(P153Probe.colour(shot, (1 - w) / 4, 0.5)) }
            if h < 0.9 { bars.insert(P153Probe.colour(shot, 0.5, (1 - h) / 4)) }
            await sleep(0.17)
        }
        guard shots >= 6 else {
            failures.append("\(name): the backend gave pixels only \(shots) times of 12")
            return
        }
        P153.log(
            "P153 \(name): \(info), picture \(String(format: "%.2f x %.2f", w, h)) of the view, corners \(corners.map { $0.joined(separator: " ") }), middle \(middles.sorted()), bars \(bars.sorted())")
        if corners != [expect] {
            failures.append("\(name): corners \(corners.map { $0.joined(separator: " ") }.joined(separator: " and "))")
        }
        if !middles.isSuperset(of: ["white", "black"]) {
            failures.append("\(name): the middle was only \(middles.sorted().joined(separator: ", "))")
        }
        if !bars.isDisjoint(with: ["red", "green", "blue", "yellow"]) {
            failures.append("\(name): the picture is stretched into the bars")
        }
    }

    @MainActor
    func pattern(_ failures: inout [String]) async {
        let (upright, mirrored) = (["red", "green", "blue", "yellow"], ["green", "red", "yellow", "blue"])
        isShown = true
        guard let first = await running("fit", &failures) else { return }
        await look("fit", first, expect: upright, &failures)

        phase = .starting
        session = CameraSession(position: P153.position, isMirrored: true)
        guard let second = await running("mirrored", &failures) else { return }
        await look("mirrored", second, expect: mirrored, &failures)
        if !second.isMirrored { failures.append("mirrored: the camera says it is not") }

        phase = .starting
        session = CameraSession(position: P153.position, isMirrored: false)
        contentMode = .fill
        size = SIMD2(240, 240)
        guard let third = await running("fill", &failures) else { return }
        await look("fill", third, expect: upright, &failures)

        isShown = false
        await sleep(2)
        let still = CameraServices.activity
        await sleep(3)
        let after = CameraServices.activity
        P153.log("P153 after the view went: \(still), then \(after)")
        if after.started != 3 || after.stopped != 3 { failures.append("not three cameras stopped: \(after)") }
        if after.eventsAfterStop != still.eventsAfterStop {
            failures.append("a stopped camera still sends: \(still.eventsAfterStop), \(after.eventsAfterStop)")
        }
        // Time for a script to ask the system who has the camera. / 讓腳本有時間詢問系統誰持有相機。
        P153.log("P153 the camera is off")
        await sleep(4)

        phase = .starting
        contentMode = .fit
        size = SIMD2(440, 200)
        isShown = true
        guard let fourth = await running("again", &failures) else { return }
        await look("again", fourth, expect: upright, &failures)
    }

    @MainActor
    func failure(_ mode: String, _ failures: inout [String]) async {
        isShown = true
        for _ in 0..<100 {
            if case .failed = phase { break }
            await sleep(0.1)
        }
        guard case .failed(let error) = phase else {
            failures.append("\(phase), expected .failed")
            return
        }
        switch (mode, error) {
            case ("unavailable", .unavailable(let report)), ("refused", .notAuthorized(_, let report)):
                if report.service.isEmpty || report.call.isEmpty || report.answer.isEmpty {
                    failures.append("the error does not say what was asked and answered")
                }
            default: failures.append("expected \(mode), got \(error)")
        }
        let activity = CameraServices.activity
        if activity.started != 1 || activity.stopped != 1 { failures.append("\(activity)") }
    }

    @MainActor
    func hold() async {
        isShown = true
        for second in 1...300 {
            await sleep(1)
            let middle = P153Probe.take?().map { P153Probe.colour($0, 0.5, 0.5) } ?? "no pixels"
            P153.log("P153 hold \(second) s: middle \(middle)")
        }
    }
}
