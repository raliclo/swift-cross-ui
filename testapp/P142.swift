import DefaultBackend
import Foundation
import SwiftCrossUI

// P142: does `.swipeActions(edge:allowsFullSwipe:content:)` reveal buttons, run
// them, honour a full swipe -- and leave clicks to the List?
//
// The number was checked: `ls testapp` and every origin branch give P0..P140.
//
// The action file:
//   1. clicks Delta                     -> it is selected, nothing else happens
//   2. swipes Alpha left part-way and clicks Flag, the second trailing button
//   3. swipes Bravo left all the way    -> Delete, the first one, runs by itself
//   4. swipes Charlie right all the way -> the leading side has allowsFullSwipe
//      false, so nothing may run; then clicks Pin
//   5. clicks Alpha, which ends the check, and leaves Delta swiped open so that
//      the last screenshot shows the buttons
// Logs "P142 PASS" when the events were exactly those five in that order and the
// rows left are Alpha, Charlie, Delta. Otherwise "P142 FAIL (...)", also when 120 s
// pass without the last one.
//
// P142:`.swipeActions(edge:allowsFullSwipe:content:)` 是否露出按鈕、執行它們、遵守滑到底的規則，並把點擊留給 List?
//
// 編號查過:`ls testapp` 與所有 origin 分支是 P0..P140。
//
// 動作檔：1. 點 Delta,它被選取，其他什麼都不發生。2. 把 Alpha 向左滑一部分，點第二個尾端按鈕 Flag。3. 把 Bravo 向左滑到底，
// 第一個按鈕 Delete 自己執行。4. 把 Charlie 向右滑到底;leading 側的 allowsFullSwipe 為 false,所以什麼都不可以執行，然後點 Pin。5. 點 Alpha,結束檢查，並讓 Delta 停在滑開的狀態，使最後的截圖看得到按鈕。
// 事件恰好是這五個且順序相同、剩下的列是 Alpha、Charlie、Delta 時記下「P142 PASS」,否則「P142 FAIL (...)」;120 秒內沒有
// 最後一個也算失敗。
//
// Build this file as a standalone app target.

enum P142 {
    static let title = "P142 Swipe actions"
    static let expected = [
        "select Delta", "flag Alpha", "delete Bravo", "pin Charlie", "select Alpha",
    ]

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p142-debug-events.log")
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
struct P142App: App {
    var body: some Scene {
        WindowGroup(P142.title) {
            P142View()
        }
        // Test builds honour defaultSize in actualView, and 440 points do not fit a phone.
        // 測試建置的 actualView 會採用 defaultSize,而手機放不下 440 點。
        #if !os(iOS) && !os(Android)
        .defaultSize(width: 440, height: 420)
        #endif
    }
}

struct P142View: View {
    @State var rows = ["Alpha", "Bravo", "Charlie", "Delta"]
    @State var marks: [String: String] = [:]
    @State var selection: String?
    @State var events: [String] = []
    @State var verdict = "Swipe the rows"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verdict)
            List(rows, id: \.self, selection: $selection) { row in
                HStack {
                    // Solid, so an action file can read from a screenshot that rows are drawn:
                    // on Android they once took clicks and swipes while blank.
                    // 純色，讓動作檔能從截圖讀出列有被畫出來:Android 上的列曾經空白，卻照樣接受點擊與滑動。
                    Color(red: 0, green: 0.5, blue: 0).frame(width: 20, height: 20)
                    Text(row)
                    Spacer()
                    Text(marks[row] ?? "")
                }
                .frame(height: 64)
                .swipeActions {
                    Button("Delete", role: .destructive) {
                        rows.removeAll { $0 == row }
                        record("delete \(row)")
                    }
                    Button("Flag") {
                        marks[row] = "flagged"
                        record("flag \(row)")
                    }
                    .tint(.orange)
                }
                .swipeActions(edge: .leading, allowsFullSwipe: false) {
                    Button("Pin") {
                        marks[row] = "pinned"
                        record("pin \(row)")
                    }
                    .tint(.blue)
                }
            }
        }
        .padding(12)
        .onChange(of: selection) {
            record("select \(selection ?? "nothing")")
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 120) { finish() }
        }
    }

    func record(_ event: String) {
        events.append(event)
        P142.log("P142 \(event)")
        if event == P142.expected.last {
            // The last click comes after everything an earlier swipe could have set off.
            // 最後一次點擊發生在先前任何滑動可能觸發的事件之後。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { finish() }
        }
    }

    func finish() {
        guard !verdict.hasPrefix("P142") else { return }
        var failures: [String] = []
        if events != P142.expected {
            failures.append("events \(events)")
        }
        if rows != ["Alpha", "Charlie", "Delta"] {
            failures.append("rows \(rows)")
        }
        verdict = failures.isEmpty ? "P142 PASS" : "P142 FAIL (\(failures.joined(separator: "; ")))"
        P142.log(verdict)
    }
}
