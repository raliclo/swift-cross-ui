import DefaultBackend
import Foundation
@_spi(Backends) import SwiftCrossUI

#if canImport(UIKit)
    import UIKit
#endif

// P157: alert and confirmationDialog driven by an item, and ConcentricRectangle.
//
//   1. "Delete a file" sets an item: the alert's buttons and message name it. One second later the app sets another
//      item; the alert must stay about the first, as SwiftUI's does. Pressing "Delete notes.txt" runs with notes.txt.
//   2. "Move a photo" opens a dialog with three choices and Cancel -- four buttons, one more than WinUI's dialog has.
//      "Copy photo.png" runs with photo.png; the second time "Cancel" runs nothing. Both leave the item nil.
//   3. "Close by code" sets an item and takes it back 1.5 s later: the alert goes, so "Done" can be pressed.
//   4. The card is a container of radius 30 with a ConcentricRectangle 10 inside it, whose corners must then be 20. Its
//      pixels are compared with those of the same card with a RoundedRectangle(cornerRadius: 20) inside.
// `-p157 square`: the card has no containerShape, so its inner corners are square and 4 must FAIL.
//
// "Done" logs "P157 PASS (...)" or "P157 FAIL (...)".
//
// P157:由項目驅動的 alert 與 confirmationDialog,以及 ConcentricRectangle。1.「Delete a file」設定一個項目:alert 的按鈕與訊息都指名它。
// 一秒後 app 換成另一個項目;alert 必須仍是關於第一個，與 SwiftUI 相同。按下「Delete notes.txt」時得到 notes.txt。2.「Move a photo」打開有三個
// 選項加 Cancel 的對話框，共四顆按鈕，比 WinUI 對話框本身的多一顆。「Copy photo.png」得到 photo.png;第二次按「Cancel」什麼都不執行。兩者都讓項目變回
// nil。3.「Close by code」設定項目,1.5 秒後收回:alert 關閉，「Done」才按得到。4. 卡片是半徑 30 的容器，內縮 10 處有一個 ConcentricRectangle,
// 其圓角必須是 20。它的像素與內部改用 RoundedRectangle(cornerRadius: 20) 的同一張卡片比對。`-p157 square`:卡片沒有 containerShape,內部是直角，
// 第 4 項必須 FAIL。
//
// Build this file as a standalone app target.

enum P157 {
    static let title = "P157 Item dialogs"
    static let isSquare = CommandLine.arguments.contains("square")

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p157-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    struct File {
        var name: String
    }
}

/// Reads back what the cards drew. 讀回卡片所畫的內容。
@MainActor
enum P157Probe {
    static var takes: [String: @MainActor () -> WidgetSnapshot?] = [:]
}

struct P157Probed<Content: SwiftCrossUI.View>: SwiftCrossUI.View {
    @SwiftCrossUI.Environment(\.backend) var backend
    let name: String
    let content: Content

    var body: some SwiftCrossUI.View {
        #if !canImport(CGtk) && canImport(UIKitBackend)
            content.inspect(.afterUpdate) { (native: UIView) in
                guard let backend = backend as? DefaultBackend, let widget = native as? DefaultBackend.Widget
                else { return }
                P157Probe.takes[name] = { backend.snapshotWidget(widget) }
            }
        #else
            content.inspect(.afterUpdate) { (widget: DefaultBackend.Widget) in
                guard let backend = backend as? DefaultBackend else { return }
                P157Probe.takes[name] = { backend.snapshotWidget(widget) }
            }
        #endif
    }
}

@main
struct P157App: App {
    var body: some Scene {
        WindowGroup(P157.title) {
            P157View()
        }
        .defaultSize(width: 420, height: 440)
    }
}

struct P157View: SwiftCrossUI.View {
    @State var file: P157.File?
    @State var photo: P157.File?
    @State var notice: P157.File?
    @State var deleted: [String] = []
    @State var copied: [String] = []
    @State var status = "Press the buttons from the top"

    var body: some SwiftCrossUI.View {
        VStack(alignment: .leading, spacing: 12) {
            Text(P157.title)
            Text(status)
            Button("Delete a file") {
                file = P157.File(name: "notes.txt")
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    file = P157.File(name: "other.txt")
                }
            }
            Button("Move a photo") {
                photo = P157.File(name: "photo.png")
            }
            Button("Close by code") {
                notice = P157.File(name: "a notice")
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    notice = nil
                }
            }
            Button("Done") { judge() }
            HStack(spacing: 20) {
                P157Probed(name: "concentric", content: concentricCard)
                P157Probed(
                    name: "reference",
                    content: card { RoundedRectangle(cornerRadius: 20).fill(SwiftCrossUI.Color.white) }
                )
            }
        }
        .padding(16)
        .alert("Delete the file?", item: $file) { file in
            Button("Delete \(file.name)") { deleted.append(file.name) }
            Button("Keep it") {}
        } message: { file in
            Text("\(file.name) cannot be restored.")
        }
        .confirmationDialog("Where does the photo go?", item: $photo) { photo in
            Button("Move \(photo.name)") { copied.append("moved \(photo.name)") }
            Button("Copy \(photo.name)") { copied.append(photo.name) }
            Button("Share \(photo.name)") { copied.append("shared \(photo.name)") }
        }
        .alert(Text("This closes by itself"), item: $notice) { _ in
            Button("Too early") { deleted.append("notice") }
        }
    }

    @ViewBuilder
    var concentricCard: some SwiftCrossUI.View {
        let content = card { ConcentricRectangle().fill(SwiftCrossUI.Color.white) }
        if P157.isSquare {
            content
        } else {
            content.containerShape(RoundedRectangle(cornerRadius: 30))
        }
    }

    // SwiftUI's newer name for the builder. builder 在 SwiftUI 中較新的名稱。
    func card<Inner: SwiftCrossUI.View>(@ContentBuilder _ inner: () -> Inner) -> some SwiftCrossUI.View {
        ZStack {
            RoundedRectangle(cornerRadius: 30).fill(SwiftCrossUI.Color.blue)
            inner().padding(10)
        }
        .frame(width: 160, height: 100)
    }

    /// The share of pixels in which the two cards differ, or `nil` without pixels.
    /// 兩張卡片不同像素的比例；沒有像素時為 `nil`。
    func difference() -> Double? {
        guard let first = P157Probe.takes["concentric"]?(), let second = P157Probe.takes["reference"]?(),
            first.width > 100, first.width == second.width, first.height == second.height
        else { return nil }
        var different = 0
        for y in 0..<first.height {
            for x in 0..<first.width {
                guard let a = first.pixel(x: x, y: y), let b = second.pixel(x: x, y: y) else { continue }
                if abs(Int(a.r) - Int(b.r)) > 60 { different += 1 }
            }
        }
        return Double(different) / Double(first.width * first.height)
    }

    func judge() {
        var failures: [String] = []
        if deleted != ["notes.txt"] { failures.append("alert ran with \(deleted)") }
        if copied != ["photo.png"] { failures.append("dialog ran with \(copied)") }
        if file != nil || photo != nil || notice != nil { failures.append("an item is left") }
        if let difference = difference() {
            P157.log("P157 cards differ in \((difference * 10000).rounded() / 100)% of their pixels")
            // Square corners differ in 2 %. 直角會相差 2 %。
            if difference > 0.004 { failures.append("corners are not 20") }
        } else {
            failures.append("no pixels")
        }
        let verdict = failures.isEmpty
            ? "P157 PASS (alert notes.txt, dialog photo.png, Cancel and nil close, corners 20)"
            : "P157 FAIL (\(failures.joined(separator: "; ")))"
        P157.log(verdict)
        status = verdict
    }
}
