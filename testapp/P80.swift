import DefaultBackend
import Foundation
import SwiftCrossUI

// P80: cursors, a context menu, key events and scroll gestures, on one screen.
//
// The number was checked: `ls testapp` gives P0..P79.
//
// Written 2026-10-06, when GtkBackend gained `Cursors`, `ContextMenus`,
// `KeyEvents` and `ScrollGestures` -- AppKit, UIKit and Android had them, and
// the only app exercising them, P72, is built around a Mesh3DView that GTK
// does not have yet. Every readout is on screen, so one capture after an
// action says whether it arrived:
//
//   - hover each cursor row: the pointer changes (seen, not captured);
//   - right-click (or long-press) the menu box: "menu picked: Second" after
//     choosing Second;
//   - type: "last key" shows the key, its phase and the modifiers;
//   - scroll over the scroll box: "scroll" shows the translation, and "ended"
//     counts the gestures.
//
// P80:游標、內容選單、按鍵事件與捲動手勢，放在同一個畫面。編號查過:`ls testapp` 給出 P0..P79。
// 2026-10-06 撰寫，當時 GtkBackend 加入了 `Cursors`、`ContextMenus`、`KeyEvents` 與 `ScrollGestures`——
// AppKit、UIKit 與 Android 都已經有了，而唯一測它們的 P72 是以 GTK 尚未支援的 Mesh3DView 為中心。每個
// 讀數都在畫面上，所以每個動作後擷一張圖，就看得出它有沒有送到。

enum P80Log {
    /// Appends a line to p80-debug-events.log (SCUI_DEBUG_EVENTS_DIR) and stdout. / 在 p80-debug-events.log 與 stdout 加一行。
    static func write(_ message: String) {
        FileHandle.standardOutput.write(Data(("[P80] \(message)\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p80-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    /// The verdict of the files that press a key, scroll the box and then choose Second, in that order: the choice is
    /// last, so all three must have arrived by then. / 依序按鍵、捲動方框、再選 Second 的動作檔的判定：選取在最後，所以那時
    /// 三者都必須已經送達。
    static func judge(picked: String, lastKey: String, scrolled: SIMD2<Double>, ended: Int) {
        var failures: [String] = []
        if picked != "Second" { failures.append("menu picked \(picked), want Second") }
        if !lastKey.hasPrefix("a ") { failures.append("last key \(lastKey), want a") }
        if scrolled.y == 0 || ended == 0 { failures.append("scroll \(scrolled.y) points, \(ended) ended") }
        write(failures.isEmpty ? "P80 PASS" : "P80 FAIL (\(failures.joined(separator: "; ")))")
    }
}

@main
@HotReloadable
struct P80InputTargetsApp: App {
    var body: some Scene {
        WindowGroup("P80 input targets") {
            #hotReloadable {
                P80RootView()
            }
        }
        .defaultSize(width: 560, height: 520)
    }
}

struct P80RootView: View {
    @State var picked = "nothing"
    @State var lastKey = "none"
    @State var keyCount = 0
    @State var translation = SIMD2<Double>(0, 0)
    @State var scrollEnds = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("P80: input targets")
                .font(.system(size: 18))
            Text("backend -> \(String(describing: DefaultBackend.self))")

            Text("cursors -- hover each:")
            HStack(spacing: 6) {
                Text(" hand ").border(.gray).cursor(.pointingHand)
                Text(" cross ").border(.gray).cursor(.crosshair)
                Text(" text ").border(.gray).cursor(.text)
                Text(" ↔ ").border(.gray).cursor(.resizeHorizontal)
                Text(" ↕ ").border(.gray).cursor(.resizeVertical)
                Text(" no ").border(.gray).cursor(.notAllowed)
            }

            Text("menu picked: \(picked)")
            Text("  right-click or long-press here for a menu  ")
                .padding(8)
                .border(.gray)
                .contextMenu {
                    Button("First") { picked = "First" }
                    Button("Second") { picked = "Second" }
                }

            Text("last key: \(lastKey)  (\(keyCount) events)")
            Text("scroll: \(Int(translation.x)), \(Int(translation.y))   ended: \(scrollEnds)")
            Text("  scroll over this box  ")
                .frame(width: 260, height: 80)
                .border(.gray)
                .onScrollGesture(
                    onChanged: { value in translation = value.translation },
                    onEnded: { _ in
                        scrollEnds += 1
                        P80Log.write("scroll \(translation.x), \(translation.y) ended \(scrollEnds)")
                    }
                )
        }
        .padding(16)
        .onAppear { P80Log.write("RENDER COMPLETE -- P80 ready") }
        .onChange(of: picked) {
            P80Log.write("menu picked: \(picked)")
            P80Log.judge(picked: picked, lastKey: lastKey, scrolled: translation, ended: scrollEnds)
        }
        .onKeyPress { press in
            keyCount += 1
            let key = press.key.map { String($0.character.unicodeScalars.map { String(format: "U+%04X", $0.value) }.joined()) } ?? "modifier"
            lastKey = "\(press.characters.isEmpty ? key : press.characters) \(press.phase) mods=\(press.modifiers.rawValue)"
            P80Log.write("key \(lastKey)")
        }
    }
}
