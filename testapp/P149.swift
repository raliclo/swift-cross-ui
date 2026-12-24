import DefaultBackend
import Foundation
import SwiftCrossUI
import SwiftCrossUIPhotos

// P149: the operating system's photo picker opens, closes without a choice, and hands over exactly the
// photos that were chosen.
//
// Without an argument the action file taps the PhotosPicker, and the app closes the picker as soon as the
// backend says it is up -- from an answer of the system, not from having asked. Then the app opens one from
// code for a single photo and one for several photos and videos, and closes each. No photo is chosen, the
// selection must stay empty, and closing must be an empty result, not an error.
//
// `-p149 STEP,STEP,...` is for a script that chooses in the system's picker (test_support/*p149*). It must
// use photos it made itself, never a person's:
//   one=640x480             the picker for one photo; what comes back must be one image of that size
//   several=640x480+800x600 the picker without a limit; these sizes, in any order
//   two=...                 the picker for at most two
//   cancelled               the picker is closed by hand: an empty result
// "P149 ASKING <n> <step>" is logged when the picker is up. Every photo is read from its file, and its size
// from the PNG header, so a preview or a converted copy is noticed.
//
// `-p149 hold` keeps the picker up for two minutes, for a screenshot. "P149 PASS (...)" or "P149 FAIL (...)".
//
// P149:作業系統的照片選擇器會開啟、可以不選就關閉，並且交出的正是被選中的照片。沒有引數時，動作檔點按 PhotosPicker,backend 一說選擇器已出現
// (依系統的回答，而不是因為提出了要求),app 就關閉它；接著從程式碼開啟單張照片、多張照片與影片的選擇器並逐一關閉。不會選擇任何照片，selection 必須
// 保持為空，而且關閉必須是空的結果而不是錯誤。`-p149 STEP,...` 供在系統選擇器中操作的腳本使用，只能使用腳本自己產生的照片，絕不使用某個人的
// 照片；步驟見上方英文。每張照片都從檔案讀取，尺寸取自 PNG 標頭，所以預覽圖或轉換過的複本會被發現。`-p149 hold` 讓選擇器停留兩分鐘供擷圖。
//
// Build this file as a standalone app target.

enum P149 {
    static let title = "P149 Photo picker"
    static let button = "Choose a photo"

    /// What the evidence of a picker names, on this system: the activity, the window class or the controller.
    /// Something else that covers the window -- on Android a chooser that says no app can do this -- names
    /// another. "portal" is the exception: that dialog is another process's, and only its taking the focus is seen.
    /// 在這個系統上，選擇器的證據會指名什麼:activity、視窗類別或 controller。其他蓋住視窗的東西(在 Android 上，例如表示沒有 app 能做這件事的選單)
    /// 名稱不同。「portal」是例外：那個對話框屬於另一個行程，只看得到它取走了焦點。
    #if os(Android)
        static let marks = ["photopicker", "documentsui"]
    #elseif os(Windows)
        static let marks = ["#32770"]
    #elseif os(Linux)
        static let marks = ["GtkFileChooserDialog", "portal"]
    #elseif os(macOS)
        static let marks = ["a sheet of"]
    #else
        static let marks = ["presented at"]
    #endif

    /// Why `picker` is not the photo picker; empty when it is. `picker` 不是該選擇器的原因；是的話為空。
    @MainActor
    static func problem(_ picker: SystemPickerPresentation) -> [String] {
        marks.contains { picker.evidence.range(of: $0, options: .caseInsensitive) != nil }
            ? [] : ["what came up is not the photo picker: \(picker.evidence)"]
    }

    static func argument() -> [String]? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "-p149"), index + 1 < arguments.count else {
            return nil
        }
        return arguments[index + 1].split(separator: ",").map(String.init)
    }

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p149-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    /// "640x480" from a PNG's header, else what the file starts with.
    /// PNG 標頭中的「640x480」,否則為檔案開頭的內容。
    static func size(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let head = [UInt8](try handle.read(upToCount: 24) ?? Data())
        guard head.count == 24, head[1...3].elementsEqual("PNG".utf8) else {
            return "not a PNG: \(head.prefix(12).map { String($0, radix: 16) }.joined(separator: " "))"
        }
        func number(_ at: Int) -> Int { head[at..<(at + 4)].reduce(0) { $0 << 8 | Int($1) } }
        return "\(number(16))x\(number(20))"
    }
}

@main
struct P149App: App {
    var body: some Scene {
        WindowGroup(P149.title) {
            P149View()
        }
        .defaultSize(width: 560, height: 420)
    }
}

@MainActor
final class P149Events: SwiftCrossUI.ObservableObject {  // qualified: AppKit brings Combine's too
    var picker: SystemPickerPresentation?
    var result: Result<[PhotosPickerItem], SystemPickerError>?
    nonisolated init() {}
}

struct P149View: View {
    @Environment(\.choosePhotos) var choosePhotos

    @State var status = "Ready"
    @State var lines: [String] = []
    @State var selection: [PhotosPickerItem] = []
    @State var events = P149Events()
    @State var preview: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(P149.title)
            Text(status)
            PhotosPicker(P149.button, selection: $selection, maxSelectionCount: 5, matching: .images)
                .onPhotosPickerEvent { event in
                    switch event {
                        case .presented(let picker): events.picker = picker
                        case .finished(let result):
                            events.result = result
                            if case .success(let items) = result { show(items) }
                    }
                }
            Text("\(selection.count) selected")
            if let preview {
                Image(preview).resizable().aspectRatio(contentMode: .fit).frame(height: 120)
            }
            ForEach(Array(lines.enumerated()), id: \.offset) { line in
                Text(line.element).font(.system(size: 10))
            }
        }
        .padding(16)
        .onAppear {
            Task { @MainActor in
                let steps = P149.argument()
                let verdict =
                    switch steps {
                        case nil: await openAndClose()
                        case ["hold"]?: await hold()
                        case let steps?: await run(steps)
                    }
                P149.log(verdict)
                status = verdict
            }
        }
    }

    @MainActor
    func note(_ line: String) {
        P149.log("P149 \(line)")
        lines.append(line)
    }

    /// For a person: the first photo, when it is small enough to decode at once.
    /// 給人看的：第一張照片，小到能立刻解碼時才顯示。
    @MainActor
    func show(_ items: [PhotosPickerItem]) {
        Task { @MainActor in
            for item in items {
                guard let file = try? await item.loadFile() else { continue }
                let bytes = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
                note("\(item): \(bytes) bytes")
                if preview == nil, bytes < 2_000_000 { preview = file }
            }
        }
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

    @MainActor
    func ask(_ maximum: Int?, _ filter: PhotosPickerFilter, _ events: P149Events) -> Task<Void, Never> {
        Task { @MainActor in
            do {
                events.result = .success(
                    try await choosePhotos(maxSelectionCount: maximum, matching: filter) {
                        events.picker = $0
                    })
            } catch let error as SystemPickerError {
                events.result = .failure(error)
            } catch {}
        }
    }

    /// What is wrong with a picker that was opened and is to be closed from code.
    /// 一個已開啟、要由程式碼關閉的選擇器有什麼不對。
    @MainActor
    func close(_ name: String, _ events: P149Events, by dismiss: @MainActor () -> Void) async -> [String] {
        guard let picker = events.picker else {
            return ["\(name): no picker, \(events.result.map { "\($0)" } ?? "and no answer")"]
        }
        note("\(name) up: \(picker.service); \(picker.evidence)")
        // Long enough to be seen, and for a system that animates. / 夠久，看得到，也讓會做動畫的系統完成。
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        dismiss()
        guard await wait(10, { events.result != nil }), let result = events.result else {
            return ["\(name): the picker did not close in 10 s"]
        }
        note("\(name) ended: \(result)")
        try? await Task.sleep(nanoseconds: 700_000_000)
        switch result {
            case .success(let items) where items.isEmpty: return P149.problem(picker).map { "\(name): \($0)" }
            default: return ["\(name): closing it gave \(result)"]
        }
    }

    @MainActor
    func openAndClose() async -> String {
        var failures: [String] = []
        if await wait(40, { events.picker != nil || events.result != nil }) {
            failures += await close("PhotosPicker", events) { events.picker?.dismiss() }
        } else {
            failures.append("PhotosPicker: nothing happened in 40 s; was it tapped?")
        }
        for (name, maximum, filter) in [
            ("one photo", 1, PhotosPickerFilter.images), ("photos and videos", nil, [.images, .videos]),
        ] as [(String, Int?, PhotosPickerFilter)] {
            let events = P149Events()
            let task = ask(maximum, filter, events)
            _ = await wait(20) { events.picker != nil || events.result != nil }
            failures += await close(name, events) { task.cancel() }
        }
        if !selection.isEmpty { failures.append("the selection has \(selection.count) items") }
        return failures.isEmpty
            ? "P149 PASS (three pickers opened and closed without a choice)"
            : "P149 FAIL (\(failures.joined(separator: "; ")))"
    }

    @MainActor
    func run(_ steps: [String]) async -> String {
        // The window has to be in front before a system picker can belong to it.
        // 視窗必須先在前景，系統選擇器才能屬於它。
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        var failures: [String] = []
        for (index, step) in steps.enumerated() {
            let parts = step.split(separator: "=", maxSplits: 1).map(String.init)
            let wanted = parts.count > 1 ? parts[1].split(separator: "+").map(String.init).sorted() : []
            let maximums: [String: Int?] = ["one": 1, "two": 2, "several": nil, "cancelled": nil]
            guard let maximum = maximums[parts[0]] else {
                failures.append("no step \(step)")
                continue
            }
            let events = P149Events()
            _ = ask(maximum, .images, events)
            _ = await wait(20) { events.picker != nil || events.result != nil }
            if let picker = events.picker {
                P149.log("P149 ASKING \(index + 1) \(step) -- \(picker.service); \(picker.evidence)")
                failures += P149.problem(picker)
            }
            guard await wait(120, { events.result != nil }), let result = events.result else {
                failures.append("\(step): no answer in 120 s")
                break
            }
            var found: [String] = []
            switch result {
                case .failure(let error): found = ["\(error)"]
                case .success(let items):
                    for item in items {
                        do {
                            let file = try await item.loadFile()
                            let bytes = try FileManager.default.attributesOfItem(atPath: file.path)[.size]
                            let size = try P149.size(of: file)
                            note("item \(item): \(size), \(bytes ?? "?") bytes")
                            found.append(size)
                        } catch {
                            found.append("\(error)")
                        }
                    }
            }
            P149.log("P149 ANSWER \(index + 1) \(step): \(found)")
            if found.sorted() != wanted { failures.append("\(step) gave \(found)") }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
        }
        return failures.isEmpty
            ? "P149 PASS (\(steps.joined(separator: ", ")))"
            : "P149 FAIL (\(failures.joined(separator: "; ")))"
    }

    /// Keeps the picker up for a screenshot. / 讓選擇器留在畫面上供擷圖。
    @MainActor
    func hold() async -> String {
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        let events = P149Events()
        let task = ask(nil, .images, events)
        _ = await wait(20) { events.picker != nil || events.result != nil }
        guard let picker = events.picker else {
            return "P149 FAIL (no picker: \(events.result.map { "\($0)" } ?? "no answer in 20 s"))"
        }
        note("held: \(picker.service); \(picker.evidence)")
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120_000_000_000)
            task.cancel()
        }
        let problems = P149.problem(picker)
        return problems.isEmpty ? "P149 PASS (held)" : "P149 FAIL (\(problems[0]))"
    }
}
