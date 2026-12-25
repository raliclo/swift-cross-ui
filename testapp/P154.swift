import DefaultBackend
import Foundation
@_spi(Backends) import SwiftCrossUI

#if canImport(UIKit)
    import UIKit
#endif

// P154: a JPEG is shown the way its EXIF orientation says.
//
// A phone stores a photo as its sensor saw it and says in the file how it was held, in one of eight ways. The eight
// photos here are one upright picture -- red and green over blue and yellow, 48x32 -- each stored in one of those
// ways, by ImageIO and not by this library (test_support/make_p154_photos.swift). Each is shown by an Image and by an
// AsyncImage at its natural size, and what the backend drew is read back from the view:
//   1. the four corners have the right colours in the right places, so none is turned, mirrored, or turned twice.
//   2. the view is wider than it is high, so the size was turned as well.
// `-p154 stored`: the same photos with the tag set to 1, "upright". They are then shown as they are stored, and seven
//   of the eight must FAIL: the check sees what it says it sees.
//
// Logs "P154 PASS (...)" or "P154 FAIL (...)".
//
// P154:JPEG 依其 EXIF 方向顯示。手機把照片存成感光元件看到的樣子，並在檔案裡以八種方式之一說明當時如何拿著。這裡的八張照片是同一張正立的圖(紅、綠在上，藍、黃在下,48x32),各以其中一種方式
// 儲存，由 ImageIO 而不是本函式庫製作(test_support/make_p154_photos.swift)。每張都以 Image 與 AsyncImage 依原始尺寸顯示，並由 view 讀回 backend 畫出的內容:1. 四個角落的顏色都在正確位置，
// 所以沒有任何一張被旋轉、鏡像或轉了兩次。2. view 的寬大於高，所以尺寸也轉了。`-p154 stored`:同樣的照片，但標籤設為 1「正立」。此時會照儲存的樣子顯示，八張中有七張必須 FAIL:證明這個檢查確實看得到它所說的。
//
// Build this file as a standalone app target.

enum P154 {
    static let title = "P154 Photo orientation"
    static let isStored = CommandLine.arguments.contains("stored")

    static let photos = [
        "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",
    ].map { Data(base64Encoded: $0)! }

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p154-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    /// The photos as files, 1 to 8. / 存成檔案的照片,1 到 8。
    static let files: [URL] = photos.enumerated().map { index, photo in
        var photo = photo
        if isStored {
            // The tag is a SHORT, 0x0112, count 1, in ImageIO's big-endian Exif. / 標籤是 ImageIO 的 big-endian Exif 中的 SHORT 0x0112。
            let tag = photo.range(of: Data([0x01, 0x12, 0x00, 0x03, 0x00, 0x00, 0x00, 0x01]))!
            photo.replaceSubrange(tag.upperBound..<tag.upperBound + 2, with: [0, 1])
        }
        let name = "p154-\(isStored ? "stored" : "photo")-\(index + 1).jpg"
        // Android has no temporary folder that every app may write to. / Android 沒有每個 app 都能寫入的暫存資料夾。
        for folder in [FileManager.default.temporaryDirectory]
            + FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
            + FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
        {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent(name)
            if (try? photo.write(to: file)) != nil { return file }
        }
        log("P154 no folder to write \(name) to")
        return URL(fileURLWithPath: name)
    }
}

/// Reads back what the views drew. 讀回各 view 所畫的內容。
@MainActor
enum P154Probe {
    static var takes: [String: @MainActor () -> WidgetSnapshot?] = [:]
}

struct P154Probed<Content: SwiftCrossUI.View>: SwiftCrossUI.View {
    @SwiftCrossUI.Environment(\.backend) var backend
    let name: String
    let content: Content

    var body: some SwiftCrossUI.View {
        #if !canImport(CGtk) && canImport(UIKitBackend)
            content.inspect(.afterUpdate) { (native: UIView) in
                guard let backend = backend as? DefaultBackend, let widget = native as? DefaultBackend.Widget
                else { return }
                P154Probe.takes[name] = { backend.snapshotWidget(widget) }
            }
        #else
            content.inspect(.afterUpdate) { (widget: DefaultBackend.Widget) in
                guard let backend = backend as? DefaultBackend else { return }
                P154Probe.takes[name] = { backend.snapshotWidget(widget) }
            }
        #endif
    }
}

@main
struct P154App: App {
    var body: some Scene {
        WindowGroup(P154.title) {
            P154View()
        }
        .defaultSize(width: 380, height: 420)
    }
}

struct P154View: View {
    @State var status = "Reading the pixels back"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(P154.title)
            Text(status)
            HStack(spacing: 24) {
                column("Image", 1...4) { P154Probed(name: "Image \($0)", content: SwiftCrossUI.Image($1)) }
                column("Image", 5...8) { P154Probed(name: "Image \($0)", content: SwiftCrossUI.Image($1)) }
                column("Async", 1...4) { number, file in
                    P154Probed(
                        name: "AsyncImage \(number)",
                        content: AsyncImage(url: file) { $0 } placeholder: { Text("...") })
                }
                column("Async", 5...8) { number, file in
                    P154Probed(
                        name: "AsyncImage \(number)",
                        content: AsyncImage(url: file) { $0 } placeholder: { Text("...") })
                }
            }
        }
        .padding(16)
        .task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            judge()
        }
    }

    func column<Photo: View>(
        _ title: String, _ numbers: ClosedRange<Int>, @ViewBuilder _ photo: @escaping (Int, URL) -> Photo
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
            ForEach(Array(numbers), id: \.self) { number in
                photo(number, P154.files[number - 1])
            }
        }
    }

    @MainActor
    func judge() {
        var failures: [String] = []
        for kind in ["Image", "AsyncImage"] {
            for number in 1...8 {
                let name = "\(kind) \(number)"
                guard let shot = P154Probe.takes[name]?(), shot.width > 0 else {
                    failures.append("\(name): no pixels")
                    continue
                }
                let corners = [(1, 1), (3, 1), (1, 3), (3, 3)].map { x, y in
                    let pixel = shot.pixel(x: x * shot.width / 4, y: y * shot.height / 4)!
                    return switch (pixel.r > 128, pixel.g > 128, pixel.b > 128) {
                        case (true, false, false): "red"
                        case (false, true, false): "green"
                        case (false, false, true): "blue"
                        case (true, true, false): "yellow"
                        default: "\(pixel)"
                    }
                }
                P154.log("P154 \(name): \(shot.width)x\(shot.height), \(corners.joined(separator: " "))")
                if corners != ["red", "green", "blue", "yellow"] || shot.width <= shot.height {
                    failures.append("\(name): \(corners.joined(separator: " "))")
                }
            }
        }
        let verdict = failures.isEmpty ? "P154 PASS (16 photos upright)" : "P154 FAIL (\(failures.count) of 16: \(failures.joined(separator: "; ")))"
        P154.log(verdict)
        status = failures.isEmpty ? verdict : "P154 FAIL (\(failures.count) of 16)"
    }
}
