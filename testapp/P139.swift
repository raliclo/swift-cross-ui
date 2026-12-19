import DefaultBackend
import Foundation
import SwiftCrossUI

// P139: does a launch argument that holds a space, a quote, or nothing at all
// arrive as ONE argument, on every platform?
//
// The number was checked: `ls testapp` and every origin branch give P0..P138.
//
// Android has no command line. Its harness passes one intent extra, `scui_args`,
// and AndroidBackend rebuilt argv by splitting it on every space, so
// `--title "Dr Lin"` arrived as `--title`, `"Dr`, `Lin"` and scripts wrote `+`
// for the space (the healthcare case, 2026-12-19). It now splits with sh quoting
// (LaunchArgumentWords). The desktop and iOS harnesses had the same gap one level
// up: they split the action file's `# launch-args:` line with `${=...}` or
// `${(z)...}`, which keep the quote characters. They now use `${(@Q)${(z)...}}`.
//
// Run with: --title "Dr Lin" --quote "say \"hi\"" --empty ""
// Logs "P139 PASS" when the three values arrive whole, else "P139 FAIL (...)"
// listing what arrived. A run without the quotes fails, and that run is how
// the check was shown to be able to fail.
//
// P139:含空白、含引號、或空的啟動參數，是否在每個平台都以**一個**參數抵達?
//
// 編號查過:`ls testapp` 與所有 origin 分支是 P0..P138。
//
// Android 沒有命令列:harness 只傳一個 intent extra `scui_args`,而 AndroidBackend 以前遇到空白就切，
// 所以 `--title "Dr Lin"` 會變成 `--title`、`"Dr`、`Lin"`,腳本只好用 `+` 代替空白(看診案，2026-12-19)。
// 現在以 sh 引號規則切(LaunchArgumentWords)。桌面與 iOS 的 harness 在上一層有同樣的缺口：它們用
// `${=...}` 或 `${(z)...}` 切動作檔的 `# launch-args:`,引號字元會留下來；現在改用 `${(@Q)${(z)...}}`。
//
// 以 --title "Dr Lin" --quote "say \"hi\"" --empty "" 執行。三個值完整抵達時記下「P139 PASS」,
// 否則記下「P139 FAIL (...)」並列出實際收到的內容。不加引號的執行會失敗，這就是證明檢查會失敗的那一次。
//
// Build this file as a standalone app target.

enum P139 {
    static let title = "P139 Launch arguments"

    static let expected: [(flag: String, value: String)] = [
        ("--title", "Dr Lin"),
        ("--quote", "say \"hi\""),
        ("--empty", ""),
    ]

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p139-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    /// Each argument in brackets, so an empty one and a trailing space are visible.
    /// 每個參數都加上中括號，讓空參數與結尾空白看得見。
    static func shown(_ arguments: [String]) -> String {
        arguments.map { "[\($0)]" }.joined(separator: " ")
    }

    static func verdict(_ arguments: [String]) -> String {
        var failures: [String] = []
        for (flag, value) in expected {
            guard let index = arguments.firstIndex(of: flag) else {
                failures.append("\(flag) missing")
                continue
            }
            let next = arguments.index(after: index)
            guard next < arguments.endIndex else {
                failures.append("\(flag) has no value")
                continue
            }
            if arguments[next] != value {
                failures.append("\(flag) got [\(arguments[next])], want [\(value)]")
            }
        }
        return failures.isEmpty ? "P139 PASS" : "P139 FAIL (\(failures.joined(separator: "; ")))"
    }
}

@main
struct P139App: App {
    var body: some Scene {
        WindowGroup(P139.title) {
            P139View()
        }
        .defaultSize(width: 440, height: 360)
    }
}

struct P139View: View {
    @State var verdict = "Checking"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(P139.title)
            Text(verdict)
            ForEach(Array(CommandLine.arguments.dropFirst().enumerated()), id: \.offset) { item in
                Text("\(item.offset + 1): [\(item.element)]")
            }
        }
        .padding(24)
        .onAppear {
            let arguments = Array(CommandLine.arguments.dropFirst())
            P139.log("P139 arguments \(arguments.count): \(P139.shown(arguments))")
            let result = P139.verdict(arguments)
            P139.log(result)
            verdict = result
        }
    }
}
