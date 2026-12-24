import DefaultBackend
import Foundation
import SwiftCrossUI
import SwiftCrossUIContacts

// P150: the contact picker opens, closes without a choice, and hands over exactly the contacts that were
// chosen, with their numbers and addresses.
//
// Without an argument the action file taps the button, and the app closes the picker as soon as the backend
// says it is up -- from an answer of the system, not from having asked. Then the app opens one from code for
// a single contact and one for several, and closes each. No contact is chosen, and closing must be an empty
// result, not an error.
//
// `-p150 STEP,STEP,...` is for a script that chooses in the picker (test_support/*p150*). It must use
// contacts it invented and put there itself, never a person's:
//   one=CONTACT              the picker for one contact
//   several=CONTACT+CONTACT  the picker for several, in any order
//   phones=CONTACT, emails=CONTACT   one contact, asked for its numbers or its addresses only
//   cancelled                the picker is closed by hand: an empty result
//   failed                   the picker must report a failure (a file without a contact)
// CONTACT is Given_Family/DIGITS/ADDRESS with `_` for a space and nothing where nothing may come back.
// "P150 ASKING <n> <step>" is logged when the picker is up.
//
// `-p150 hold` keeps the picker up for two minutes, for a screenshot. "P150 PASS (...)" or "P150 FAIL (...)".
//
// P150:聯絡人選擇器會開啟、可以不選就關閉，並且交出的正是被選中的聯絡人，帶著他們的號碼與地址。沒有引數時，動作檔點按按鈕,backend 一說選擇器已
// 出現(依系統的回答，而不是因為提出了要求),app 就關閉它；接著從程式碼開啟單選與多選的選擇器並逐一關閉。不會選擇任何聯絡人，而且關閉必須是空的
// 結果而不是錯誤。`-p150 STEP,...` 供在選擇器中操作的腳本使用，只能使用腳本自己虛構並放入的聯絡人，絕不使用某個人的；步驟見上方英文。`-p150 hold`
// 讓選擇器停留兩分鐘供擷圖。
//
// Build this file as a standalone app target.

enum P150 {
    static let title = "P150 Contact picker"
    static let button = "Choose contacts"

    /// What the evidence of a picker names, on this system: the activity, the window class or the controller.
    /// Something else that covers the window -- on Android a chooser that says no app can do this -- names
    /// another. "portal" is the exception: that dialog is another process's, and only its taking the focus is seen.
    /// 在這個系統上，選擇器的證據會指名什麼:activity、視窗類別或 controller。其他蓋住視窗的東西(在 Android 上，例如表示沒有 app 能做這件事的選單)
    /// 名稱不同。「portal」是例外：那個對話框屬於另一個行程，只看得到它取走了焦點。
    #if os(Android)
        static let marks = ["ContactsPicker", "ContactPicker", "ContactSelection", ".contacts/"]
    #elseif os(Windows)
        static let marks = ["#32770"]
    #elseif os(Linux)
        static let marks = ["GtkFileChooserDialog", "the list's GtkWindow", "portal"]
    #elseif os(macOS)
        static let marks = ["_NSPopoverWindow"]
    #else
        static let marks = ["presented at"]
    #endif

    /// Why `picker` is not the contact picker; empty when it is. `picker` 不是該選擇器的原因；是的話為空。
    @MainActor
    static func problem(_ picker: SystemPickerPresentation) -> [String] {
        marks.contains { picker.evidence.range(of: $0, options: .caseInsensitive) != nil }
            ? [] : ["what came up is not the contact picker: \(picker.evidence)"]
    }

    static func argument() -> [String]? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "-p150"), index + 1 < arguments.count else {
            return nil
        }
        return arguments[index + 1].split(separator: ",").map(String.init)
    }

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p150-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    /// The form steps are written in. / 步驟所用的寫法。
    static func text(_ contact: Contact) -> String {
        let phones = contact.phoneNumbers.map { $0.value.filter(\.isNumber) }.sorted()
        let emails = contact.emailAddresses.map(\.value).sorted()
        return [
            contact.name.replacingOccurrences(of: " ", with: "_"), phones.joined(separator: "&"),
            emails.joined(separator: "&"),
        ].joined(separator: "/")
    }
}

@main
struct P150App: App {
    var body: some Scene {
        WindowGroup(P150.title) {
            P150View()
        }
        .defaultSize(width: 560, height: 420)
    }
}

@MainActor
final class P150Events: SwiftCrossUI.ObservableObject {  // qualified: AppKit brings Combine's too
    var picker: SystemPickerPresentation?
    var result: Result<[Contact], SystemPickerError>?
    nonisolated init() {}
}

struct P150View: View {
    @Environment(\.chooseContacts) var chooseContacts

    @State var status = "Ready"
    @State var lines: [String] = []
    @State var events = P150Events()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(P150.title)
            Text(status)
            Button(P150.button) {
                Task { @MainActor in
                    await ask(true, [.phoneNumbers, .emailAddresses], events).value
                    if case .success(let contacts)? = events.result {
                        for contact in contacts { note("\(contact)") }
                    }
                }
            }
            ForEach(Array(lines.enumerated()), id: \.offset) { line in
                Text(line.element).font(.system(size: 10))
            }
        }
        .padding(16)
        .onAppear {
            Task { @MainActor in
                let steps = P150.argument()
                let verdict =
                    switch steps {
                        case nil: await openAndClose()
                        case ["hold"]?: await hold()
                        case let steps?: await run(steps)
                    }
                P150.log(verdict)
                status = verdict
            }
        }
    }

    @MainActor
    func note(_ line: String) {
        P150.log("P150 \(line)")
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

    @MainActor
    func ask(_ several: Bool, _ fields: ContactFields, _ events: P150Events) -> Task<Void, Never> {
        Task { @MainActor in
            do {
                events.result = .success(
                    try await chooseContacts(allowsMultipleSelection: several, requesting: fields) {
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
    func close(_ name: String, _ events: P150Events, by dismiss: @MainActor () -> Void) async -> [String] {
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
            case .success(let contacts) where contacts.isEmpty: return P150.problem(picker).map { "\(name): \($0)" }
            default: return ["\(name): closing it gave \(result)"]
        }
    }

    @MainActor
    func openAndClose() async -> String {
        var failures: [String] = []
        if await wait(40, { events.picker != nil || events.result != nil }) {
            failures += await close("button", events) { events.picker?.dismiss() }
        } else {
            failures.append("button: nothing happened in 40 s; was it tapped?")
        }
        for (name, several, fields) in [
            ("one contact", false, ContactFields.phoneNumbers), ("several contacts", true, .emailAddresses),
        ] {
            let events = P150Events()
            let task = ask(several, fields, events)
            _ = await wait(20) { events.picker != nil || events.result != nil }
            failures += await close(name, events) { task.cancel() }
        }
        return failures.isEmpty
            ? "P150 PASS (three pickers opened and closed without a choice)"
            : "P150 FAIL (\(failures.joined(separator: "; ")))"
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
            let fields: ContactFields
            switch parts[0] {
                case "phones": fields = .phoneNumbers
                case "emails": fields = .emailAddresses
                case "one", "several", "cancelled", "failed": fields = [.phoneNumbers, .emailAddresses]
                default:
                    failures.append("no step \(step)")
                    continue
            }
            let events = P150Events()
            _ = ask(parts[0] == "several", fields, events)
            _ = await wait(20) { events.picker != nil || events.result != nil }
            if let picker = events.picker {
                P150.log("P150 ASKING \(index + 1) \(step) -- \(picker.service); \(picker.evidence)")
                failures += P150.problem(picker)
            }
            guard await wait(120, { events.result != nil }), let result = events.result else {
                failures.append("\(step): no answer in 120 s")
                break
            }
            P150.log("P150 ANSWER \(index + 1) \(step): \(result)")
            switch result {
                case .failure(let error):
                    if parts[0] != "failed" { failures.append("\(step): \(error)") }
                case .success(let contacts):
                    let found = contacts.map(P150.text).sorted()
                    if parts[0] == "failed" || found != wanted {
                        failures.append("\(step) gave \(found)")
                    }
            }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
        }
        return failures.isEmpty
            ? "P150 PASS (\(steps.joined(separator: ", ")))"
            : "P150 FAIL (\(failures.joined(separator: "; ")))"
    }

    /// Keeps the picker up for a screenshot. / 讓選擇器留在畫面上供擷圖。
    @MainActor
    func hold() async -> String {
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        let events = P150Events()
        let task = ask(true, [.phoneNumbers, .emailAddresses], events)
        _ = await wait(20) { events.picker != nil || events.result != nil }
        guard let picker = events.picker else {
            return "P150 FAIL (no picker: \(events.result.map { "\($0)" } ?? "no answer in 20 s"))"
        }
        note("held: \(picker.service); \(picker.evidence)")
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120_000_000_000)
            task.cancel()
        }
        let problems = P150.problem(picker)
        return problems.isEmpty ? "P150 PASS (held)" : "P150 FAIL (\(problems[0]))"
    }
}
