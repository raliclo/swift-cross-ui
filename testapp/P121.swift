import DefaultBackend
import Foundation
import SwiftCrossUI

// P121 @Observable dependencies follow the latest body.
//
// The body shows `model.a` until "Use B" (an @State flag) switches it to `model.b`.
// "Bump B" then changes only the model. The body must run again and show the new
// value: that proves the property read after the branch switch is tracked. When the
// body sees b above 0 with the flag set it logs "P121 PASS" to p121-debug-events.log
// (SCUI_DEBUG_EVENTS_DIR) and stdout, and the window shows it too. "Bump A" changes
// a, which the body no longer reads.
//
// P121 @Observable 的相依性跟著最新的 body。
//
// body 顯示 `model.a`,直到「Use B」(一個 @State 旗標)把它切換為 `model.b`。接著「Bump B」只改變模型。body
// 必須重新執行並顯示新值：這證明分支切換後讀到的屬性受到追蹤。當 body 在旗標開啟時看到 b 大於 0,就在
// p121-debug-events.log(SCUI_DEBUG_EVENTS_DIR)與 stdout 記下「P121 PASS」,視窗也會顯示。「Bump A」改變 body
// 已不再讀取的 a。
//
// Build this file as a standalone app target.

@Observable final class P121Model {
    var a = 0
    var b = 0
}

enum P121 {
    static let title = "P121 Observation"

    @MainActor static var logged = false

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p121-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    /// Called from the body: logs the verdict once the body has seen b change.
    /// 由 body 呼叫：body 看到 b 改變後記下結果一次。
    @MainActor static func record(useB: Bool, b: Int) {
        guard useB, b > 0, !logged else { return }
        logged = true
        log("P121 PASS")
    }
}

@main
struct P121App: App {
    @State var model = P121Model()

    var body: some Scene {
        WindowGroup(P121.title) {
            P121View(model: model)
        }
        .defaultSize(width: 420, height: 360)
    }
}

struct P121View: View {
    var model: P121Model
    @State var useB = false

    var body: some View {
        let shown = useB ? model.b : model.a
        P121.record(useB: useB, b: useB ? shown : 0)
        return VStack(alignment: .leading, spacing: 16) {
            Text(P121.title)
            Text(useB && shown > 0 ? "P121 PASS" : "Tap Use B, then Bump B")
            Text("Shown: \(useB ? "b" : "a") = \(shown)")
            Button("Use B") { useB = true }
            Button("Bump B") { model.b += 1 }
            Button("Bump A") { model.a += 1 }
        }
        .padding(24)
    }
}
