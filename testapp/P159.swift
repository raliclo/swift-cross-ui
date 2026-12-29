import DefaultBackend
import Foundation
import SwiftCrossUI
#if canImport(UIKit)
    import UIKit
#endif

// P159: can items be dragged into a new order with `reorderable()`, `reorderContainer(for:in:isEnabled:move:)` and `onMove(perform:)`?
//
// Each action file starts one scene, drags with real input, and ends with a click on "Check":
//   (no argument)  two columns in one container: an item moves within its column, one goes to the other column, and a third drag
//                  is cancelled with Escape, or on a phone is a swipe that was not held first. That one may change nothing.
//   lists          a List with onMove, where an item is also held at the lower edge until the list has scrolled to its end, and a
//                  List with reorderable() in a container, where a click must still select a row.
//   scroll         a ScrollView around a reorderable stack, with an item held at the lower edge until it has scrolled to the end.
//   off            the control: the first scene with `isEnabled: false`. The same drags must give P159 FAIL.
//   held, lists-held   the first two scenes for a file that never lets go. The screenshot must show the others making room, with the
//                  gap empty and the item at the pointer. On iOS, where an action cannot be left half done, the app reads its own
//                  window meanwhile and logs "P159 midway shown ... data ..." when the two differ.
// Logs "P159 PASS" when the moves reported and the data left are exactly the expected ones, otherwise "P159 FAIL (...)".
//
// P159:`reorderable()`、`reorderContainer(for:in:isEnabled:move:)` 與 `onMove(perform:)` 能否把項目拖成新的順序?
//
// 每個動作檔啟動一個場景，以真實輸入拖動，最後點「Check」:
//   (無參數)  一個容器中的兩欄：一個項目在自己的欄中移動，一個移到另一欄，第三次拖動以 Escape 取消，在手機上則是沒有先按住的滑動。這一次什麼都不可以改變。
//   lists     一個有 onMove 的 List,其中一個項目還會停在下緣，直到清單捲到底;以及一個在容器中有 reorderable() 的 List,點擊仍必須選取列。
//   scroll    包著可重新排序 stack 的 ScrollView,一個項目停在下緣直到捲到底。
//   off       對照組：第一個場景，但 `isEnabled: false`。同樣的拖動必須得到 P159 FAIL。
//   held、lists-held  前兩個場景，供從不放開的動作檔使用。截圖必須顯示其他項目讓出空間、空位是空的、項目位於指標處。iOS 上動作無法停在一半，所以由 app
//             在期間讀取自己的視窗，兩者不同時記下「P159 midway shown ... data ...」。
// 回報的移動與剩下的資料恰好是預期時記下「P159 PASS」,否則「P159 FAIL (...)」。
//
// Build this file as a standalone app target.

struct Piece: Identifiable, Hashable {
    var id: String

    /// Flat colours that the action files look for in the screenshot. / 動作檔在截圖中尋找的純色。
    static let palette: [(Int, Int, Int)] = [
        (200, 40, 40), (30, 130, 50), (40, 80, 200), (190, 120, 0), (130, 50, 160), (0, 130, 140),
    ]

    var rgb: (Int, Int, Int) {
        let number = Int(id.dropFirst()) ?? 1
        return Self.palette[((id.hasPrefix("B") ? 4 : 0) + number - 1) % Self.palette.count]
    }

    var color: Color {
        Color(red: Double(rgb.0) / 255, green: Double(rgb.1) / 255, blue: Double(rgb.2) / 255)
    }
}

enum P159 {
    static let title = "P159 Reorder"
    static let scene = CommandLine.arguments.last { ["lists", "scroll", "off", "held", "lists-held"].contains($0) } ?? "columns"
    static var isHeld: Bool { scene.hasSuffix("held") }

    static func pieces(_ letter: String, _ count: Int) -> [Piece] {
        (1...count).map { Piece(id: "\(letter)\($0)") }
    }

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p159-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }
}

@main
struct P159App: App {
    var body: some Scene {
        WindowGroup(P159.title) {
            P159View()
        }
        // Test builds honour defaultSize in actualView; a phone lays the scenes out in its own width.
        // 測試建置的 actualView 會採用 defaultSize;手機以自己的寬度排版各場景。
        #if !os(iOS) && !os(Android)
        .defaultSize(width: 340, height: 440)
        #endif
    }
}

struct P159View: View {
    @State var columns: [String: [Piece]] = ["a": P159.pieces("A", 4), "b": P159.pieces("B", 1)]
    @State var moved = P159.pieces("L", 12)
    @State var rows = P159.pieces("R", 3)
    @State var tiles = P159.pieces("S", 14)
    @State var selection: String?
    @State var events: [String] = []
    @State var verdict = "Check"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch P159.scene {
                case "lists", "lists-held": lists
                case "scroll": scroll
                default: twoColumns
            }
            Text(verdict)
                .foregroundColor(.white)
                .frame(width: 320, height: 44)
                .background(Color(red: 0.2, green: 0.2, blue: 0.25))
                .onTapGesture {
                    // After anything the last drag could still set off. / 在最後一次拖動仍可能引發的任何事之後。
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { finish() }
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: selection) {
            record("select \(selection ?? "nothing")")
        }
        .onAppear {
            P159.log("P159 scene \(P159.scene)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 120) { finish() }
            #if canImport(UIKit)
                if P159.isHeld { watchWindow() }
            #endif
        }
    }

    func tile(_ piece: Piece, width: Int) -> some View {
        Text(piece.id)
            .foregroundColor(.white)
            .frame(width: width, height: 56)
            .background(piece.color)
    }

    var twoColumns: some View {
        HStack(alignment: .top, spacing: 20) {
            ForEach(["a", "b"], id: \.self) { name in
                VStack(spacing: 0) {
                    ForEach(columns[name]!) { piece in
                        tile(piece, width: 150)
                    }
                    .reorderable(collectionID: name)
                }
                .frame(width: 150)
            }
        }
        .frame(width: 320, height: 340, alignment: .topLeading)
        .reorderContainer(for: Piece.self, in: String.self, isEnabled: P159.scene != "off") { difference in
            guard let id = difference.sources.first else { return }
            let destination = difference.destination
            var changed = columns.mapValues { $0.filter { $0.id != id } }
            changed[destination.collectionID]!.insert(Piece(id: id), at: destination.position, "\(id) to \(destination.collectionID)", record)
            columns = changed
        }
    }

    var lists: some View {
        VStack(alignment: .leading, spacing: 0) {
            List {
                ForEach(moved) { row($0) }
                    .onMove { offsets, destination in
                        record("onMove \(offsets.map(String.init).joined(separator: ",")) to \(destination)")
                        moved.move(fromOffsets: offsets, toOffset: destination)
                    }
            }
            .frame(width: 320, height: 200)
            List(selection: $selection) {
                ForEach(rows) { row($0) }.reorderable()
            }
            .frame(width: 320, height: 180)
            .reorderContainer(for: Piece.self) { difference in
                guard let id = difference.sources.first else { return }
                var changed = rows.filter { $0.id != id }
                changed.insert(Piece(id: id), at: difference.destination.position, id, record)
                rows = changed
            }
        }
    }

    func row(_ piece: Piece) -> some View {
        HStack {
            piece.color.frame(width: 28, height: 28)
            Text(piece.id)
            Spacer()
        }
        .frame(height: 40)
    }

    var scroll: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(tiles) { tile($0, width: 300) }.reorderable()
            }
            .reorderContainer(for: Piece.self) { difference in
                guard let id = difference.sources.first else { return }
                var changed = tiles.filter { $0.id != id }
                changed.insert(Piece(id: id), at: difference.destination.position, id, record)
                tiles = changed
            }
        }
        .frame(width: 320, height: 280)
    }

    func record(_ event: String) {
        events.append(event)
        P159.log("P159 \(event)")
    }

    func finish() {
        guard verdict == "Check" else { return }
        func names(_ pieces: [Piece]) -> String { pieces.map(\.id).joined(separator: " ") }
        let expected: (events: [String], data: String)
        let data: String
        switch P159.scene {
            case "lists":
                expected = (
                    ["onMove 0 to 2", "onMove 0 to 12", "move R1 before R3", "select R3"],
                    "L1 L3 L4 L5 L6 L7 L8 L9 L10 L11 L12 L2 | R2 R1 R3"
                )
                data = "\(names(moved)) | \(names(rows))"
            case "scroll":
                expected = (["move S1 end"], "S2 S3 S4 S5 S6 S7 S8 S9 S10 S11 S12 S13 S14 S1")
                data = names(tiles)
            default:
                expected = (["move A1 to a before A4", "move A2 to b end"], "A3 A1 A4 | B1 A2")
                data = "\(names(columns["a"]!)) | \(names(columns["b"]!))"
        }
        var failures: [String] = []
        if events != expected.events { failures.append("events \(events)") }
        if data != expected.data { failures.append("data \(data)") }
        verdict = failures.isEmpty ? "P159 PASS" : "P159 FAIL"
        P159.log(failures.isEmpty ? "P159 PASS" : "P159 FAIL (\(failures.joined(separator: "; ")))")
    }

    #if canImport(UIKit)
        /// The colours down the left column of the window, as the pieces they belong to.
        /// 視窗左欄由上到下的顏色，以它們所屬的項目表示。
        func watchWindow() {
            var last = ""
            Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
                MainActor.assumeIsolated {
                    let pieces = P159.scene == "held" ? columns["a"]! : Array(moved.prefix(4))
                    let shown = shownPieces(among: pieces)
                    let data = pieces.map(\.id).joined(separator: " ")
                    guard shown != last else { return }
                    last = shown
                    if shown != data { P159.log("P159 midway shown \(shown) data \(data)") }
                }
            }
        }

        func shownPieces(among pieces: [Piece]) -> String {
            guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                let window = scene.windows.first
            else { return "" }
            let width = Int(window.bounds.width)
            let height = Int(window.bounds.height)
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
            }
            guard let picture = image.cgImage,
                let context = CGContext(
                    data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )
            else { return "" }
            context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
            var found: [String] = []
            for y in stride(from: 0, to: height, by: 3) {
                let offset = (y * width + 24) * 4
                let match = pieces.first { piece in
                    abs(Int(pixels[offset]) - piece.rgb.0) < 24 && abs(Int(pixels[offset + 1]) - piece.rgb.1) < 24
                        && abs(Int(pixels[offset + 2]) - piece.rgb.2) < 24
                }
                // Once each: the rows of the second list have the same colours. / 各算一次：第二個清單的列有相同的顏色。
                if let match, !found.contains(match.id) { found.append(match.id) }
            }
            return found.joined(separator: " ")
        }
    #endif
}

extension [Piece] {
    /// Puts `piece` where the drop says, and reports that. / 把 `piece` 放到放下時所說的位置，並回報它。
    mutating func insert<CollectionID>(
        _ piece: Piece,
        at position: ReorderDifference<String, CollectionID>.Destination.Position,
        _ name: String,
        _ record: (String) -> Void
    ) {
        switch position {
            case .before(let id):
                record("move \(name) before \(id)")
                insert(piece, at: firstIndex { $0.id == id } ?? count)
            case .end:
                record("move \(name) end")
                append(piece)
        }
    }
}
