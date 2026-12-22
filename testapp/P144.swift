import DefaultBackend
import Foundation
import SwiftCrossUI

// P144: the share sheet of the operating system appears with the item, and closes without sending it.
//
// The action file taps the ShareLink. Then the app shares text, a link and a file from code. For each
// it waits until the backend says the sheet is up -- which every backend says from an answer of the
// system, not from having asked: a window that appeared, the items the sheet came for -- checks that
// the item is among what the sheet received, closes the sheet, and checks that it ended as closed or
// cancelled. A missing file and an empty share must fail without a sheet.
//
// NOTHING IS EVER SENT: no target is chosen, and the items are example text.
//
// `-p144 hold` instead opens the sheet with the file and keeps it up for two minutes, for a screenshot.
// Logs "P144 PASS (...)" or "P144 FAIL (...)".
//
// P144:作業系統的分享表單帶著項目出現，並在不送出的情況下關閉。動作檔點按 ShareLink,接著 app 從程式碼分享文字、連結與檔案。每次都
// 等到 backend 說表單已出現——每個 backend 都是依系統的回答而說，不是因為提出了要求：出現了視窗、表單來取走項目——檢查項目在表單收到
// 的東西之中，關閉表單，並檢查結果是 closed 或 cancelled。不存在的檔案與空的分享必須失敗，而且沒有表單。不會送出任何東西：不選擇任何
// 目標，項目也只是範例文字。`-p144 hold` 改為以檔案開啟表單並保持兩分鐘，供擷圖。
//
// Build this file as a standalone app target.

enum P144 {
    static let title = "P144 Share sheet"
    static let link = URL(string: "https://example.com/p144")!
    static let linkLabel = "Share the link"

    static var holds: Bool {
        let arguments = CommandLine.arguments
        return arguments.firstIndex(of: "-p144").map { arguments.dropFirst($0 + 1).first } == "hold"
    }

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p144-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    static func makeFile() throws -> URL {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("p144-note.txt")
        try Data("P144 shares this file.\n".utf8).write(to: file)
        return file
    }
}

@main
struct P144App: App {
    var body: some Scene {
        WindowGroup(P144.title) {
            P144View()
        }
        .defaultSize(width: 520, height: 420)
    }
}

struct P144View: View {
    @Environment(\.share) var share

    @State var status = "Running"
    @State var lines: [String] = []
    @State var linkEvents = P144LinkEvents()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(P144.title)
            Text(status)
            ShareLink(P144.linkLabel, item: P144.link, subject: Text("P144"))
                .onShareEvent { event in
                    switch event {
                        case .presented(let sheet): linkEvents.sheet = sheet
                        case .finished(let result): linkEvents.result = result
                    }
                }
            ForEach(Array(lines.enumerated()), id: \.offset) { line in
                Text(line.element).font(.system(size: 10))
            }
        }
        .padding(16)
        .onAppear {
            Task { @MainActor in
                let verdict = await P144.holds ? hold() : run()
                P144.log(verdict)
                status = verdict
            }
        }
    }

    @MainActor
    func note(_ line: String) {
        P144.log("P144 \(line)")
        lines.append(line)
    }

    /// Waits up to `seconds` for `condition`. / 最多等 `condition` `seconds` 秒。
    @MainActor
    func wait(_ seconds: Double, _ condition: @MainActor () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds * 20) {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return condition()
    }

    /// What is wrong with a sheet that should have carried `item`. / 一個應帶著 `item` 的表單有什麼不對。
    @MainActor
    func problems(_ name: String, _ sheet: SharePresentation, item: String) -> [String] {
        note("\(name) up: \(sheet.service); \(sheet.evidence); items \(sheet.items); targets \(sheet.targets)")
        var problems: [String] = []
        if !sheet.items.contains(where: { $0.contains(item) }) {
            problems.append("\(name): \(item) is not among \(sheet.items)")
        }
        if sheet.evidence.isEmpty { problems.append("\(name): no evidence that the sheet is up") }
        if sheet.evidence.contains("denied") {
            problems.append("\(name): the sheet may not read the file: \(sheet.evidence)")
        }
        return problems
    }

    @MainActor
    func problems(_ name: String, ended result: Result<ShareResult, any Error>) -> [String] {
        note("\(name) ended: \(result)")
        switch result {
            case .success(.cancelled), .success(.closed): return []
            default: return ["\(name) ended as \(result)"]
        }
    }

    /// Shares `items` from code, closes the sheet, and says what went wrong.
    /// 從程式碼分享 `items`,關閉表單，並說明哪裡不對。
    @MainActor
    func check(_ name: String, _ items: [any Shareable], item: String) async -> [String] {
        let events = P144LinkEvents()
        let task = Task { @MainActor in
            do {
                let result = try await share(
                    items: items, subject: "P144", onPresented: { events.sheet = $0 })
                events.result = .success(result)
            } catch let error as ShareError {
                events.result = .failure(error)
            } catch {}
        }
        _ = await wait(20) { events.sheet != nil || events.result != nil }
        guard let sheet = events.sheet else {
            task.cancel()
            return ["\(name): no sheet, \(events.result.map { "\($0)" } ?? "and no answer in 20 s")"]
        }
        var found = problems(name, sheet, item: item)
        // Long enough to be seen, and for a system that animates. / 夠久，看得到，也讓會做動畫的系統完成。
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        task.cancel()  // closes the sheet / 關閉表單
        guard await wait(10, { events.result != nil }), let result = events.result else {
            return found + ["\(name): the sheet did not close in 10 s"]
        }
        found += problems(name, ended: result.mapError { $0 })
        try? await Task.sleep(nanoseconds: 700_000_000)
        return found
    }

    @MainActor
    func run() async -> String {
        var failures: [String] = []

        // The link, which the action file taps. / 連結，由動作檔點按。
        if await wait(40, { linkEvents.sheet != nil || linkEvents.result != nil }) {
            if let sheet = linkEvents.sheet {
                failures += problems("ShareLink", sheet, item: P144.link.absoluteString)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                sheet.dismiss()
                if await wait(10, { linkEvents.result != nil }), let result = linkEvents.result {
                    failures += problems("ShareLink", ended: result.mapError { $0 })
                } else {
                    failures.append("ShareLink: the sheet did not close in 10 s")
                }
            } else if let result = linkEvents.result {
                // The one honest way out: the system has no share service and says so. Every
                // share after it would say the same. / 唯一誠實的例外：系統沒有分享服務並如此回答。
                if case .failure(.unavailable(let service, let answer)) = result {
                    #if os(Windows)
                        return "P144 PASS (no share service on this Windows -- \(service): \(answer))"
                    #else
                        _ = (service, answer)
                    #endif
                }
                failures.append("ShareLink: no sheet, \(result)")
            }
        } else {
            failures.append("ShareLink: nothing happened in 40 s; was it tapped?")
        }
        try? await Task.sleep(nanoseconds: 700_000_000)

        failures += await check("text", ["P144 shared text"], item: "P144 shared text")
        failures += await check("link", [P144.link], item: P144.link.absoluteString)
        do {
            let file = try P144.makeFile()
            failures += await check("file", [file], item: file.lastPathComponent)
        } catch {
            failures.append("could not write the file to share: \(error)")
        }

        let missing = P144.makeMissing()
        for (name, items, expected) in [
            ("missing file", [missing], ShareError.unreadableFile(missing)),
            ("nothing", [], ShareError.nothingToShare),
        ] {
            do {
                let result = try await share(items: items) { sheet in
                    failures.append("\(name) opened a sheet")
                    sheet.dismiss()
                }
                failures.append("\(name) ended as \(result)")
            } catch {
                note("\(name): \(error)")
                if error as? ShareError != expected { failures.append("\(name): \(error)") }
            }
        }
        return failures.isEmpty
            ? "P144 PASS (ShareLink, text, link and file)"
            : "P144 FAIL (\(failures.joined(separator: "; ")))"
    }

    /// Keeps the sheet up for a screenshot. / 讓表單留在畫面上供擷圖。
    @MainActor
    func hold() async -> String {
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        guard let file = try? P144.makeFile() else { return "P144 FAIL (could not write the file)" }
        let events = P144LinkEvents()
        let task = Task { @MainActor in
            do {
                events.result = .success(
                    try await share(file, onPresented: { events.sheet = $0 }))
            } catch let error as ShareError {
                events.result = .failure(error)
            } catch {}
        }
        _ = await wait(20) { events.sheet != nil || events.result != nil }
        guard let sheet = events.sheet else {
            #if os(Windows)
                if case .failure(.unavailable(let service, let answer)) = events.result {
                    return "P144 PASS (no share service on this Windows -- \(service): \(answer))"
                }
            #endif
            return "P144 FAIL (no sheet: \(events.result.map { "\($0)" } ?? "no answer in 20 s"))"
        }
        let failures = problems("held file", sheet, item: file.lastPathComponent)
        Task { @MainActor in
            while events.result == nil { try? await Task.sleep(nanoseconds: 100_000_000) }
            note("held file ended: \(events.result!)")
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120_000_000_000)
            task.cancel()
        }
        return failures.isEmpty
            ? "P144 PASS (held)" : "P144 FAIL (\(failures.joined(separator: "; ")))"
    }
}

extension P144 {
    static func makeMissing() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("p144-missing.txt")
    }
}

@MainActor
final class P144LinkEvents: SwiftCrossUI.ObservableObject {  // qualified: AppKit brings Combine's too
    var sheet: SharePresentation?
    var result: Result<ShareResult, ShareError>?
    nonisolated init() {}
}
