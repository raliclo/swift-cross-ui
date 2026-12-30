import DefaultBackend
import Foundation
import Observation
import SwiftCrossUI

#if os(Windows)
    import WinSDK
#endif

// P162: documents. Every check reads the bytes on the disk, not what the app was told.
//
//   1. "Write first" types a line and saves an untitled document: the system's save dialog, then Untitled.txt holds it.
//   2. "Write again" types and saves: no dialog, and the file holds both lines.
//   3. "Write half" saves with a writer that puts half of the document on the disk and then fails. The user is told;
//      the file must hold what it held, and nothing else may be left in the folder.
//   4. "Export" saves a copy with fileExporter: another dialog, then Copy.txt holds the same bytes.
//   5. "Open other" opens other.txt in a window of its own, which changes it. Closing that window asks: Cancel keeps it
//      ("Still here" can be pressed), Save writes the file and closes it. That ends the run with the verdict.
//   "Import" asks for a file with fileImporter and opens it as 5 does: for a driver that chooses one named other.txt.
// `-p162 nodialog`: the document starts with a place in the app's folder, so 1 shows no dialog and 4 is left out.
// `-p162 naive`: as nodialog, but 3 writes straight onto the user's file, as an app without this framework might. Half a
// document is then all there is, and "Done" must say FAIL.
// `-p162 quit`: as nodialog; after 3 the app is quit with the third line unsaved. Cancel keeps it running, Save writes the
// file, and the verdict is logged as the process ends. / 與 nodialog 相同；第 3 項之後，在第三行尚未儲存時結束 app。Cancel 讓它繼續執行，Save 寫入
// 檔案，行程結束時記下結果。
//
// P162:文件。每項檢查讀的都是磁碟上的位元組，而不是 app 得到的回答。1.「Write first」輸入一行並儲存未命名文件：出現系統的存檔對話框，之後
// Untitled.txt 有那一行。2.「Write again」輸入並儲存：沒有對話框，檔案有兩行。3.「Write half」用一個把半份文件寫到磁碟就失敗的 writer 儲存。
// 使用者會得到通知；檔案必須維持原有內容，資料夾裡不能多出任何東西。4.「Export」以 fileExporter 存一份副本：再一個對話框，之後 Copy.txt 有相同的
// 位元組。5.「Open other」在自己的視窗開啟 other.txt 並修改它。關閉該視窗時會詢問:Cancel 保留它(按得到「Still here」),Save 寫入檔案並關閉，隨即
// 得出結果。「Import」以 fileImporter 要一個檔案，並如 5 一樣開啟它，供會選擇 other.txt 的 driver 使用。`-p162 nodialog`:文件一開始就在 app 的資料夾
// 有位置，因此 1 沒有對話框，並略過 4。`-p162 naive`:與 nodialog 相同，但 3 直接寫進使用者的檔案，如同沒有這個框架的 app 可能做的事。那時只剩下
// 半份文件，「Done」必須回報 FAIL。
//
// Build this file as a standalone app target.

@MainActor
@Observable
final class P162 {
    static let shared = P162()
    static let isNaive = CommandLine.arguments.contains("naive")
    static let isQuitting = CommandLine.arguments.contains("quit")
    static let hasDialogs = !isNaive && !isQuitting && !CommandLine.arguments.contains("nodialog")

    var status = "Press the buttons from the top"
    @ObservationIgnored var passed: [String] = []
    @ObservationIgnored var failures: [String] = []
    /// The next write stops half way. 下一次寫入會在一半停下。
    @ObservationIgnored var breaksWrites = false
    @ObservationIgnored var isJudged = false
    @ObservationIgnored var hasShownVerdict = false

    /// The folder the documents go to: p162, emptied at the start, in the temporary folder. On iOS Documents itself, where the
    /// export browser opens; with `-p162 subfolder` a new folder in it. / 文件存放的資料夾：暫存資料夾中的 p162,啟動時清空。iOS 上是匯出
    /// 瀏覽器會開啟的 Documents 本身；加上 `-p162 subfolder` 時是其中的新資料夾。
    let folder: URL
    /// What was in it before. 原本就在裡面的東西。
    @ObservationIgnored var otherFiles: Set<String> = []
    let expected = P162.isQuitting
        ? ["saved", "a failed save kept the file", "Cancel kept the window", "saved on quit"]
        : ["saved", "saved again", "a failed save kept the file"]
            + (P162.hasDialogs ? ["exported"] : []) + ["Cancel kept the window", "saved on close"]

    init() {
        #if os(iOS)
            let parent = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        #else
            let parent = FileManager.default.temporaryDirectory
        #endif
        #if os(iOS)
            let isOwn = CommandLine.arguments.contains("subfolder")
        #else
            let isOwn = true
        #endif
        folder = isOwn ? parent.appendingPathComponent("p162", isDirectory: true) : parent
        for old in isOwn ? [folder] : ["Untitled.txt", "Copy.txt"].map({ folder.appendingPathComponent($0) }) {
            try? FileManager.default.removeItem(at: old)
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        otherFiles = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        try? Data("other\n".utf8).write(to: other)
        guard P162.isQuitting else { return }
        // As the process ends, after the question. 在詢問之後、行程結束時。
        atexit {
            MainActor.assumeIsolated {
                let run = P162.shared
                let text = run.text(run.folder.appendingPathComponent("Untitled.txt"))
                run.check(
                    "saved on quit",
                    text == "first line\nthird line, lost half way\n" ? nil : "the app ended with \(text ?? "nothing")"
                )
                run.judge()
            }
        }
    }

    var other: URL { folder.appendingPathComponent("other.txt") }

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p162-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    func text(_ url: URL?) -> String? {
        url.flatMap { try? Data(contentsOf: $0) }.map { String(decoding: $0, as: UTF8.self) }
    }

    func check(_ name: String, _ failure: String?) {
        if let failure {
            failures.append(failure)
            Self.log("P162 step failed: \(failure)")
        } else {
            passed.append(name)
            Self.log("P162 step: \(name)")
        }
        status = failure ?? name
    }

    /// Whether a window shows the verdict; logged the first time. 視窗是否顯示了結果；第一次時記錄下來。
    func hasVerdict(in status: String) -> Bool {
        guard status.hasPrefix("P162 ") else { return false }
        if !hasShownVerdict { Self.log("P162 a window reads the verdict") }
        hasShownVerdict = true
        return true
    }

    func judge() {
        guard !isJudged else { return }
        isJudged = true
        let missing = expected.filter { !passed.contains($0) }
        let verdict = failures.isEmpty && missing.isEmpty
            ? "P162 PASS (\(passed.joined(separator: ", ")))"
            : "P162 FAIL (\((failures + missing.map { "not seen: \($0)" }).joined(separator: "; ")))"
        Self.log(verdict)
        status = verdict
    }
}

struct P162Failure: Error, LocalizedError {
    var errorDescription: String? { "The disk of this test is full." }
}

struct P162Reader: DocumentReader {
    @concurrent func read(
        from source: sending URL, progress: consuming Subprogress
    ) async throws -> sending String {
        String(decoding: try Data(contentsOf: source), as: UTF8.self)
    }
}

struct P162Writer: DocumentWriter {
    var breaks: Bool

    @concurrent func write(
        snapshot: sending String, to destination: sending URL, previous: sending String?,
        progress: consuming Subprogress
    ) async throws {
        let data = Data(snapshot.utf8)
        guard !breaks else {
            try data.prefix(data.count / 2).write(to: destination)
            throw P162Failure()
        }
        try data.write(to: destination)
    }
}

@Observable
final class P162Note: Document {
    static let readableContentTypes = [ContentType.plainText]

    var text = ""
    let configuration: URLDocumentConfiguration

    init(_ configuration: URLDocumentConfiguration) {
        self.configuration = configuration
    }

    func reader(configuration: sending ReadConfiguration) -> sending P162Reader { P162Reader() }

    func apply(snapshot: sending String, previous: sending String?) async throws { text = snapshot }

    func writer(configuration: sending WriteConfiguration) -> sending P162Writer {
        P162Writer(breaks: MainActor.assumeIsolated { P162.shared.breaksWrites })
    }

    func snapshot(contentType: ContentType) async throws -> sending String { text }
}

@main
struct P162App: App {
    var body: some Scene {
        DocumentGroup { note in
            P162Editor(note: note)
        } makeDocument: { configuration, _ in
            let isFirst = configuration.fileURL == nil
            if isFirst, !P162.hasDialogs {
                configuration.fileURL = P162.shared.folder.appendingPathComponent("Untitled.txt")
            }
            return P162Note(configuration)
        }
        .defaultSize(width: 460, height: 560)
    }
}

struct P162Editor: View {
    var note: P162Note

    var body: some View {
        if note.text.hasPrefix("other") {
            P162Other(note: note)
        } else {
            P162First(note: note)
        }
    }
}

/// The untitled document's window. 未命名文件的視窗。
struct P162First: View {
    @Environment(\.saveDocument) var saveDocument
    @Environment(\.openDocument) var openDocument
    @State var isExporting = false
    @State var isImporting = false

    var note: P162Note
    var run: P162 { P162.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("P162 Documents")
            Text(note.text.isEmpty ? "(empty)" : note.text)
            Button("Write first") {
                note.text += "first line\n"
                Task { await save("saved") }
            }
            Button("Write again") {
                note.text += "second line\n"
                Task { await save("saved again") }
            }
            Button("Write half") { Task { await writeHalf() } }
            Button("Export") { isExporting = true }
            Button("Open other") { openDocument(run.other) }
            Button("Import") { isImporting = true }
            Button("Done") { run.judge() }
            if P162.isQuitting {
                Button("Still here") { run.check("Cancel kept the window", nil) }
            }
            Text(run.status)
            // Tapped by the replay once the other window is closed: this window must go on updating.
            // 另一個視窗關閉之後由重放點擊：此視窗必須繼續更新。
            if run.hasVerdict(in: run.status) { Text("Judged") }
        }
        .padding(16)
        .fileExporter(isPresented: $isExporting, document: note, defaultFilename: "Copy") { result in
            switch result {
                case .success(let url):
                    run.check("exported", run.text(url) == note.text ? nil : "Copy.txt holds \(describe(url))")
                case .failure(let error):
                    run.check("exported", "the export failed: \(error)")
            }
        } onCancellation: {
            run.check("exported", "the export was cancelled")
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.plainText]) { result in
            guard let url = try? result.get(), let text = run.text(url) else {
                P162.log("P162 IMPORT FAILED")
                return
            }
            P162.log("P162 IMPORTED \(url.lastPathComponent) \(text.split(separator: "\n").joined(separator: "|"))")
            openDocument(url)
        }
        .fileDialogDefaultDirectory(run.folder)
        .onAppear { P162.log("P162 ready") }
    }

    func describe(_ url: URL?) -> String {
        run.text(url).map { "\($0.utf8.count) of \(note.text.utf8.count) bytes" } ?? "nothing"
    }

    func save(_ name: String) async {
        let saved = await saveDocument(initialDirectory: run.folder)
        let url = note.configuration.fileURL
        guard saved, run.text(url) == note.text else {
            run.check(name, "\(name): answered \(saved), the file holds \(describe(url))")
            return
        }
        run.check(name, leftovers(beside: url).map { "\(name): the folder also holds \($0)" })
    }

    /// Files in the document's folder that nobody asked for. 文件所在資料夾中沒有人要求過的檔案。
    func leftovers(beside url: URL?) -> [String]? {
        guard let url else { return nil }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)) ?? []
        let known = run.otherFiles.union([url.lastPathComponent, "other.txt", "Copy.txt"])
        let extra = names.filter { !known.contains($0) }.sorted()
        return extra.isEmpty ? nil : extra
    }

    func writeHalf() async {
        let url = note.configuration.fileURL
        let before = run.text(url)
        note.text += "third line, lost half way\n"
        run.breaksWrites = true
        let saved: Bool
        if P162.isNaive, let url {
            let writer = P162Writer(breaks: true)
            let progress = ProgressManager(totalCount: 1)
            saved = (try? await writer.write(
                snapshot: note.text, to: url, previous: nil, progress: progress.subprogress(assigningCount: 1)
            )) != nil
        } else {
            saved = await saveDocument()
        }
        run.breaksWrites = false
        var failure: String?
        if saved { failure = "a failed save answered true" }
        if before == nil || run.text(url) != before { failure = "the failed save left \(describe(url))" }
        if let extra = leftovers(beside: url) { failure = "the failed save left \(extra)" }
        run.check("a failed save kept the file", failure)
    }
}

/// The window of other.txt. other.txt 的視窗。
struct P162Other: View {
    @Environment(\.dismissWindow) var dismissWindow
    @State var isEdited = false

    var note: P162Note
    var run: P162 { P162.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("P162 other.txt")
            Text(note.text)
            Button("Close me") { dismissWindow() }
            Button("Still here") { run.check("Cancel kept the window", nil) }
        }
        .padding(16)
        .onAppear {
            guard !isEdited else { return }
            isEdited = true
            note.text += "edited\n"
            P162.log("P162 other.txt is open")
        }
        .onDisappear {
            let text = run.text(note.configuration.fileURL)
            run.check(
                "saved on close",
                text == "other\nedited\n" ? nil : "other.txt closed with \(text ?? "nothing")"
            )
            run.judge()
        }
    }
}
