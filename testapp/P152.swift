import DefaultBackend
import Foundation
import ImageFormats
@_spi(Backends) import SwiftCrossUI
import SwiftCrossUICamera

// P152: taking a photo, `@Environment(\.captureMedia)`.
//
// `-p152 take`: something outside the app is the camera, and shows it a picture whose four corners differ --
// red, green, blue, yellow -- with a block in the middle (test_support/p152_pattern.py: v4l2loopback and PipeWire on
// Linux, the emulator's camera on Android; p152_virtual_camera.cpp on Windows). The photo is taken with the app's
// own button (an action file) or the camera app's (p152_android.zsh). Then:
//   1. there is a file, of the type it says it is, and it can be decoded.
//   2. its corners have those colours in those places, so a black, mirrored or turned photo cannot pass.
//   3. the camera is off again.
// `-p152 cancel`: the user closes it. nil, no error, and the camera is off.
// `-p152 unavailable`: a machine without a camera. .unavailable, naming what was asked and answered, and no sheet.
// `-p152 refused`: there is a camera and the app may not use it: .notAuthorized, not .unavailable.
// Without an argument: a button that takes a photo and shows it, for a person.
//
// Logs "P152 PASS (...)" or "P152 FAIL (...)".
//
// P152:拍照，`@Environment(\.captureMedia)`。`-p152 take`:由 app 之外的東西充當相機，給它看一張四個角落顏色都不同(紅、綠、藍、黃)、中央有方塊的圖(test_support/p152_pattern.py:
// Linux 上經由 v4l2loopback 與 PipeWire,Android 上是模擬器的相機;Windows 上是 p152_virtual_camera.cpp)。以 app 自己的按鈕(動作檔)或相機 app 的按鈕(p152_android.zsh)拍照。
// 接著檢查上列 1 到 3:檔案存在、類型相符且能解碼；四個角落的顏色都在正確的位置，所以全黑、鏡像或旋轉的照片不可能通過；相機已關閉。`-p152 cancel`:使用者關閉它，得到 nil 而不是錯誤，相機已
// 關閉。`-p152 unavailable`:沒有相機的機器，得到 .unavailable 並說出問了什麼、回答是什麼，而且沒有 sheet。`-p152 refused`:有相機但 app 不可使用:.notAuthorized,而不是 .unavailable。
// 沒有引數時是拍照並顯示照片的按鈕，給人用。
//
// Build this file as a standalone app target.

enum P152 {
    static let title = "P152 Take a photo"

    static var mode: String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "-p152"), index + 1 < arguments.count else {
            return nil
        }
        return arguments[index + 1]
    }

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p152-debug-events.log")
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

    /// The turn that the file asks for, from its EXIF: 1 none, 3 half, 6 and 8 a quarter to the right and left.
    /// 檔案的 EXIF 所要求的旋轉:1 為無，3 為半圈，6 與 8 為向右與向左四分之一圈。
    static func orientation(ofJPEG data: [UInt8]) -> Int {
        guard let start = data.indices.dropLast(20).first(where: { Array(data[$0..<$0 + 6]) == [69, 120, 105, 102, 0, 0] })
        else { return 1 }
        let tiff = start + 6
        let isLittle = data[tiff] == 0x49
        func number(_ at: Int, _ count: Int) -> Int {
            guard at + count <= data.count else { return 0 }
            let bytes = data[at..<at + count]
            return (isLittle ? Array(bytes.reversed()) : Array(bytes)).reduce(0) { $0 << 8 | Int($1) }
        }
        let directory = tiff + number(tiff + 4, 4)
        for entry in 0..<number(directory, 2) where number(directory + 2 + entry * 12, 2) == 0x0112 {
            return number(directory + 2 + entry * 12 + 8, 2)
        }
        return 1
    }
}

@main
struct P152App: App {
    var body: some Scene {
        WindowGroup(P152.title) {
            P152View()
        }
        .defaultSize(width: 620, height: 560)
    }
}

struct P152View: View {
    @Environment(\.captureMedia) var captureMedia
    @State var status = "Ready"
    @State var photo: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(P152.title)
            Text(status)
            if P152.mode == nil {
                Button("Use the camera") {
                    Task { @MainActor in
                        do {
                            photo = try await captureMedia()?.url
                            status = photo.map { $0.path } ?? "No photo"
                        } catch { status = "\(error)" }
                    }
                }
            }
            if let photo {
                SwiftCrossUI.Image(photo).resizable().aspectRatio(contentMode: .fit).frame(width: 480, height: 360)
            }
        }
        .padding(16)
        .onAppear {
            guard let mode = P152.mode else { return }
            status = "Running \(mode)"
            Task { @MainActor in
                P152.log("P152 mode \(mode)")
                var failures: [String] = []
                await run(mode, &failures)
                let verdict =
                    failures.isEmpty
                    ? "P152 PASS (\(mode))" : "P152 FAIL (\(failures.joined(separator: "; ")))"
                P152.log(verdict)
                status = verdict
            }
        }
    }

    @MainActor
    func run(_ mode: String, _ failures: inout [String]) async {
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        P152.log("P152 permission before: \(await DevicePermission.camera.status())")
        let result: Result<CapturedMedia?, CameraError>
        do {
            result = .success(try await captureMedia())
        } catch {
            result = .failure(
                error as? CameraError
                    ?? .failed(DeviceServiceReport(service: "?", call: "captureMedia", answer: "\(error)")))
        }
        P152.log("P152 result: \(result)")
        switch (mode, result) {
            case ("take", .success(let media?)): check(media, &failures)
            case ("cancel", .success(nil)): break
            case ("unavailable", .failure(.unavailable(let report))),
                ("refused", .failure(.notAuthorized(.denied, let report))):
                if report.service.isEmpty || report.call.isEmpty || report.answer.isEmpty {
                    failures.append("the error does not say what was asked and answered")
                }
            default: failures.append("expected \(mode), got \(result)")
        }
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        let activity = CameraServices.activity
        P152.log("P152 cameras: \(activity)")
        if activity.started != activity.stopped { failures.append("the camera is still on: \(activity)") }
    }

    @MainActor
    func check(_ media: CapturedMedia, _ failures: inout [String]) {
        guard let data = try? [UInt8](Data(contentsOf: media.url)) else {
            failures.append("no file at \(media.url.path)")
            return
        }
        P152.log("P152 file: \(media.url.path), \(media.mimeType), \(data.count) bytes")
        let isPNG = data.starts(with: [0x89, 0x50, 0x4E, 0x47])
        let isJPEG = data.starts(with: [0xFF, 0xD8, 0xFF])
        guard media.mimeType == (isPNG ? "image/png" : isJPEG ? "image/jpeg" : "?") else {
            failures.append("\(media.mimeType) is not what the file is: \(data.prefix(4))")
            return
        }
        let image: ImageFormats.Image<RGBA>
        let start = Date()
        do {
            image = try ImageFormats.Image<RGBA>.load(from: data)
        } catch {
            failures.append("the photo cannot be decoded: \(error)")
            return
        }
        let turn = isJPEG ? P152.orientation(ofJPEG: data) : 1
        P152.log(
            "P152 photo: \(image.width)x\(image.height), EXIF orientation \(turn), decoded in \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
        photo = media.url
        // Where a point of the upright photo is in the file. / 正立照片中的一點在檔案裡的位置。
        let corners = [(1, 1), (5, 1), (1, 5), (5, 5)].map { x, y in
            let (u, v) = (Double(x) / 6, Double(y) / 6)
            let (s, t) =
                switch turn {
                    case 3: (1 - u, 1 - v)
                    case 6: (v, 1 - u)
                    case 8: (1 - v, u)
                    default: (u, v)
                }
            let pixel = (Int(t * Double(image.height)) * image.width + Int(s * Double(image.width))) * 4
            return P152.name((0..<3).map { Int(image.bytes[pixel + $0]) })
        }
        P152.log("P152 corners: \(corners.joined(separator: ", "))")
        if corners != ["red", "green", "blue", "yellow"] {
            failures.append("the photo's corners are \(corners.joined(separator: ", "))")
        }
    }
}
