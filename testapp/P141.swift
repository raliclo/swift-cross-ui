import DefaultBackend
import Foundation
import SwiftCrossUI

// P141: does `.searchable(text:prompt:)` filter a List as the user types, keep
// the keyboard focus between keystrokes, submit, and take a text set by the app?
//
// The number was checked: `ls testapp` and every origin branch give P0..P140.
//
// The action file clicks the search field, types "an" and Return, waits while
// the app empties the field itself, types "ch" and Return. Logs "P141 PASS" when
//   - the text went "a", "an", "", "c", "ch": every key reached a focused field,
//     and the emptied field really was empty ("anch" otherwise);
//   - after each Return the List had asked for exactly the matching rows;
//   - each Return ran `onSubmit` once.
// Otherwise it logs "P141 FAIL (...)", also when 120 s pass without the second Return.
//
// P141:`.searchable(text:prompt:)` 是否在使用者輸入時過濾 List、在按鍵之間保有鍵盤焦點、能送出，並接受 app 設定的文字?
//
// 編號查過:`ls testapp` 與所有 origin 分支是 P0..P140。
//
// 動作檔點搜尋欄位、輸入「an」與 Return,等 app 自己清空欄位，再輸入「ch」與 Return。記下「P141 PASS」的條件:文字依序為
// "a"、"an"、""、"c"、"ch"(每個按鍵都到達有焦點的欄位，而且被清空的欄位真的是空的，否則會是 "anch");每次 Return 之後
// List 索取的列恰好是符合的那些；每次 Return 只執行一次 `onSubmit`。否則記下「P141 FAIL (...)」,120 秒內沒有第二次
// Return 也算失敗。
//
// Build this file as a standalone app target.

enum P141 {
    static let title = "P141 Searchable list"
    static let fruits = [
        "Apple", "Banana", "Cherry", "Grape", "Lemon", "Mango", "Orange", "Peach",
    ]

    /// The rows the List asked for since the text last changed.
    /// 文字上次改變以來 List 索取過的列。
    nonisolated(unsafe) static var rowsShown: Set<String> = []
    nonisolated(unsafe) static var rowsShownFor = ""

    static func matches(_ query: String) -> [String] {
        query.isEmpty ? fruits : fruits.filter { $0.lowercased().contains(query.lowercased()) }
    }

    static func rows(for query: String) -> [String] {
        if query != rowsShownFor {
            rowsShownFor = query
            rowsShown = []
        }
        return matches(query)
    }

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p141-debug-events.log")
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
struct P141App: App {
    var body: some Scene {
        WindowGroup(P141.title) {
            P141View()
        }
        // Test builds honour defaultSize in actualView, and 440 points do not fit a phone.
        // 測試建置的 actualView 會採用 defaultSize,而手機放不下 440 點。
        #if !os(iOS) && !os(Android)
        .defaultSize(width: 440, height: 480)
        #endif
    }
}

struct P141View: View {
    @State var query = ""
    @State var selection: String?
    @State var history: [String] = []
    @State var submits = 0
    @State var failures: [String] = []
    @State var verdict = "Type an, Return, then ch, Return"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verdict)
            List(P141.rows(for: query), id: \.self, selection: $selection) { fruit in
                P141.rowsShown.insert(fruit)
                return Text(fruit)
            }
            .searchable(text: $query, prompt: "Search fruit")
            .onSubmit { submitted() }
        }
        .padding(12)
        .onChange(of: query) {
            history.append(query)
            P141.log("P141 text \"\(query)\"")
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 120) {
                if submits < 2 {
                    failures.append("timed out after \(submits) submits, text \(history)")
                    finish()
                }
            }
        }
    }

    func submitted() {
        submits += 1
        let submit = submits
        P141.log("P141 submit \(submit) of \"\(query)\"")
        // Long enough for the filtered list to be shown. / 足夠讓過濾後的清單顯示。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            check(submit == 1 ? ["Banana", "Mango", "Orange"] : ["Cherry", "Peach"])
            if submit == 1 {
                query = ""
            } else {
                finish()
            }
        }
    }

    func check(_ expected: [String]) {
        let shown = P141.rowsShown.sorted()
        P141.log("P141 rows shown \(shown)")
        if shown != expected {
            failures.append("rows \(shown) instead of \(expected)")
        }
    }

    func finish() {
        guard !verdict.hasPrefix("P141") else { return }
        if history.map({ $0.lowercased() }) != ["a", "an", "", "c", "ch"] {
            failures.append("text went \(history)")
        }
        if submits != 2 {
            failures.append("\(submits) submits")
        }
        verdict = failures.isEmpty ? "P141 PASS" : "P141 FAIL (\(failures.joined(separator: "; ")))"
        P141.log(verdict)
    }
}
