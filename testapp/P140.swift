import DefaultBackend
import Foundation
import SwiftCrossUI

// P140: is a child's `@State` initial value evaluated once, however often its
// parent's body runs? (plan-android-jni.md section 7, A6)
//
// The number was checked: `ls testapp` and every origin branch give P0..P139.
//
// `@State var model = P140Model()` used to run `P140Model.init` every time the
// parent rebuilt the child, because `State.init(wrappedValue:)` took its value
// eagerly; the new State then adopted the old storage and the fresh object was
// thrown away -- but its init had run, side effects included. The healthcare
// case saw its app model built three times at launch. iOS 27's `@State` builds
// it once, and so does this one since 2026-12-19 (an @autoclosure, evaluated
// on first read).
//
// The parent bumps its own state three times, 0.4 s apart; each bump rebuilds
// the child. Logs "P140 PASS" when the model was made once and the child kept
// the same instance, else "P140 FAIL (...)". Before the fix it was made again on every rebuild.
//
// P140:不論父 view 的 body 跑幾次，子 view 的 `@State` 初始值是否只求值一次?(計畫第 7 節 A6)
//
// 編號查過:`ls testapp` 與所有 origin 分支是 P0..P139。
//
// 以前 `State.init(wrappedValue:)` 立即取值，所以父 view 每次重建子 view,`P140Model.init` 都會執行；新的 State
// 接手舊 storage,新物件被丟掉——但它的 init(連同副作用)已經跑過。看診案的 app model 在啟動時被建了三次。
// iOS 27 的 `@State` 只建一次，本框架自 2026-12-19 起也是(@autoclosure,第一次讀取時求值)。
//
// 父 view 每隔 0.4 秒改自己的 state 三次，每次都重建子 view。model 只建一次且子 view 沿用同一個實例時記下
// 「P140 PASS」,否則記下「P140 FAIL (...)」。修正前每次重建都會再建一次。
//
// Build this file as a standalone app target.

final class P140Model: SwiftCrossUI.ObservableObject {  // qualified: AppKit brings Combine's too (CI run 50429778096)
    nonisolated(unsafe) static var made = 0
    let serial: Int

    init() {
        Self.made += 1
        serial = Self.made
        P140.log("P140 model made \(serial)")
    }
}

enum P140 {
    static let title = "P140 State made once"
    nonisolated(unsafe) static var serialsSeen: Set<Int> = []

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p140-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    static func verdict(rebuilds: Int) -> String {
        var failures: [String] = []
        if P140Model.made != 1 {
            failures.append("model made \(P140Model.made) times over \(rebuilds) rebuilds")
        }
        if serialsSeen.count != 1 {
            failures.append("child saw instances \(serialsSeen.sorted())")
        }
        return failures.isEmpty ? "P140 PASS" : "P140 FAIL (\(failures.joined(separator: "; ")))"
    }
}

@main
struct P140App: App {
    var body: some Scene {
        WindowGroup(P140.title) {
            P140Parent()
        }
        .defaultSize(width: 440, height: 320)
    }
}

struct P140Child: View {
    @State var model = P140Model()
    var rebuild: Int

    var body: some View {
        P140.serialsSeen.insert(model.serial)
        return Text("Child rebuild \(rebuild), model \(model.serial)")
    }
}

struct P140Parent: View {
    @State var rebuild = 0
    @State var verdict = "Rebuilding"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(P140.title)
            Text(verdict)
            P140Child(rebuild: rebuild)
        }
        .padding(24)
        .onAppear { bump() }
    }

    func bump() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            if rebuild < 3 {
                rebuild += 1
                bump()
            } else {
                let result = P140.verdict(rebuilds: rebuild)
                P140.log(result)
                verdict = result
            }
        }
    }
}
