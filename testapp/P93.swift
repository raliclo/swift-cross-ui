// P93: several window scenes and the menus -- File > New and the Window menu's list (2026-10-14).
//
// Two window groups, "Alpha" and "Beta", and a single window, "Solo". SwiftUI then replaces
// File > New Window by a New submenu naming each group, Command-N on the first, and lists the
// single window in the Window menu (testapp/reference/swiftui-commands/two-groups.txt).
//
// Pass:
//   1 File holds New > "New Alpha Window" (Cmd-N) and "New Beta Window", not "New Window"
//   2 choosing "New Beta Window" opens a window that reads "beta"
//   3 the Window menu lists "Solo" between Minimize/Zoom and Bring All to Front; choosing it
//     opens the window that reads "solo", and choosing it again opens no second one
//   4 at launch only the Alpha window is open: SwiftUI opens the first scene and no other
//     (measured, see SceneLaunch.swift); every WindowGroup used to open one here
// Fail: a plain New Window with two groups, a group missing from the submenu, Solo absent, or
// a Beta window open at launch.
// macOS writes the real menu bar to p93-menu.txt under --debug, in the reference's format.
//
// P93:多個視窗場景與選單——File > New 與 Window 選單的清單(2026-10-14)。兩個 window group(Alpha、Beta)與一個單一視窗
// (Solo)。SwiftUI 此時把 File > New Window 換成逐一列名的 New 子選單(第一項帶 Command-N),並把單一視窗列在 Window 選單。
// 通過:File 有 New > New Alpha Window(Cmd-N)與 New Beta Window,而不是 New Window;選 New Beta Window 會開出寫著
// beta 的視窗;Window 選單在 Minimize/Zoom 與 Bring All to Front 之間列出 Solo,選它會開出寫著 solo 的視窗，再選一次
// 不會開第二個;啟動時只開 Alpha 的視窗(SwiftUI 只開第一個場景)。失敗:兩個 group 卻只有 New Window、子選單少了某個 group、
// 沒有 Solo,或啟動時就開著 Beta 的視窗。

import DefaultBackend
import Foundation
import SwiftCrossUI

#if canImport(AppKit)
    import AppKit
#elseif canImport(UIKitBackend)
    import UIKit
#endif

enum P93Log {
    /// Appends a line to p93-debug-events.log (SCUI_DEBUG_EVENTS_DIR) and stdout. / 在 p93-debug-events.log 與 stdout 加一行。
    static func write(_ message: String) {
        FileHandle.standardOutput.write(Data(("[P93] \(message)\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p93-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    static func finish(_ failures: [String]) {
        write(failures.isEmpty ? "P93 PASS" : "P93 FAIL (\(failures.joined(separator: "; ")))")
    }
}

/// The header's four pass lines, checked by the app: it reads the menus the platform holds and chooses their items, as
/// a pointer in the menu bar would. / 檔頭的四項通過條件，由 app 自己檢查：讀取平台持有的選單並選取其中項目，如同指標在
/// 選單列上所做的。
@MainActor
enum P93Check {
    #if canImport(AppKit)
        static func submenu(_ title: String, of menu: NSMenu?) -> NSMenu? {
            menu?.items.first { $0.title == title }?.submenu
        }

        /// Visible windows with a title of this app's scenes. / 標題屬於本 app 場景的可見視窗。
        static func windows(_ title: String) -> Int {
            NSApplication.shared.windows.filter { $0.isVisible && $0.title == title }.count
        }

        static func choose(_ title: String, in menu: NSMenu?) -> Bool {
            guard let menu, let index = menu.items.firstIndex(where: { $0.title == title }) else { return false }
            menu.performActionForItem(at: index)
            return true
        }

        static func macMenus() {
            var failures: [String] = []
            func after(_ seconds: Double, _ step: @escaping @MainActor () -> Void) {
                DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated { step() } }
            }
            let bar = NSApplication.shared.mainMenu
            let file = submenu("File", of: bar)
            let new = submenu("New", of: file)
            let window = submenu("Window", of: bar)
            let news = new?.items.map(\.title) ?? []
            if news != ["New Alpha Window", "New Beta Window"] { failures.append("1 File > New holds \(news)") }
            if new?.items.first?.keyEquivalent != "n" { failures.append("1 New Alpha Window has no Command-N") }
            if file?.items.contains(where: { $0.title == "New Window" }) == true { failures.append("1 a plain New Window") }
            let titles = window?.items.map(\.title) ?? []
            if let solo = titles.firstIndex(of: "Solo") {
                let zoom = titles.firstIndex(of: "Zoom") ?? titles.firstIndex(of: "Minimize") ?? Int.max
                let front = titles.firstIndex(of: "Bring All to Front") ?? -1
                if !(zoom < solo && solo < front) { failures.append("3 Solo is out of place in \(titles)") }
            } else {
                failures.append("3 no Solo in \(titles)")
            }
            let open = ["Alpha", "Beta", "Solo"].map { windows($0) }
            if open != [1, 0, 0] { failures.append("4 at launch Alpha, Beta and Solo had \(open) windows, want 1, 0, 0") }
            P93Log.write("New: \(news); Window: \(titles); windows at launch \(open)")

            if !choose("New Beta Window", in: new) { failures.append("2 New Beta Window could not be chosen") }
            after(1.5) {
                if windows("Beta") != 1 { failures.append("2 \(windows("Beta")) Beta windows after New Beta Window") }
                // The menus are rebuilt when a window opens, so they are looked up again. / 開窗時選單會重建，所以重新查找。
                _ = choose("Solo", in: submenu("Window", of: NSApplication.shared.mainMenu))
                after(1.5) {
                    if windows("Solo") != 1 { failures.append("3 \(windows("Solo")) Solo windows after choosing it") }
                    _ = choose("Solo", in: submenu("Window", of: NSApplication.shared.mainMenu))
                    after(1.5) {
                        if windows("Solo") != 1 { failures.append("3 \(windows("Solo")) Solo windows after a second choice") }
                        P93Log.finish(failures)
                    }
                }
            }
        }
    #elseif canImport(UIKitBackend)
        /// An iPhone has one window, so the menus `.enableMenu` puts behind its button must be there and must offer no
        /// window that could not open: no New submenu, no Solo. The same menus on an iPad have both.
        /// iPhone 只有一個視窗，所以 `.enableMenu` 放在按鈕後面的選單必須存在，且不可以提供打不開的視窗：沒有 New 子選單，
        /// 也沒有 Solo。同樣的選單在 iPad 上兩者都有。
        static func phoneMenus() {
            var failures: [String] = []
            let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            var menus: [UIMenu] = []
            func walk(_ view: UIView) {
                if let menu = (view as? UIButton)?.menu { menus.append(menu) }
                view.subviews.forEach(walk)
            }
            windows.forEach(walk)
            func titles(_ menu: UIMenu) -> [String] {
                menu.children.flatMap { child in
                    [child.title] + ((child as? UIMenu).map(titles) ?? [])
                }.filter { !$0.isEmpty }
            }
            let all = menus.flatMap(titles)
            P93Log.write("menus: \(all)")
            for name in ["Edit", "Copy"] where !all.contains(name) {
                failures.append("no \(name) behind the menu button")
            }
            let several = UIApplication.shared.supportsMultipleScenes
            for name in ["New", "New Alpha Window", "New Beta Window", "Solo"] where all.contains(name) != several {
                failures.append("\(name) is \(several ? "missing" : "offered on a one-window device")")
            }
            let shown = windows.compactMap(\.rootViewController?.title)
            if shown.filter({ $0 == "Alpha" }).count != 1 || shown.contains("Beta") || shown.contains("Solo") {
                failures.append("windows at launch \(shown), want Alpha alone")
            }
            P93Log.finish(failures)
        }
    #endif
}

@main
struct P93App: App {
    var body: some Scene {
        WindowGroup("Alpha", id: "alpha") {
            #hotReloadable {
                P93View()
            }
        }
        .defaultSize(width: 420, height: 260)
        // From the environment, or from the arguments where a launch carries no environment
        // (Android): `--p93-menu`, as P92 does. / 取自環境變數;啟動時帶不了環境變數的平台(Android)則取自參數:`--p93-menu`,與 P92 相同。
        .enableMenu(
            ProcessInfo.processInfo.environment["SCUI_P93_MENU"] == "1"
                || CommandLine.arguments.contains("--p93-menu")
        )

        WindowGroup("Beta", id: "beta") {
            Text("beta").padding(30)
        }
        .defaultSize(width: 260, height: 160)

        Window("Solo", id: "solo") {
            Text("solo").padding(30)
        }
        .defaultSize(width: 260, height: 160)
    }
}

struct P93View: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("P93: window scenes in the menus")
            Text("alpha -- this is the Alpha group's window")
            Text("File > New lists Alpha and Beta")
            Text("Window lists Solo")
        }
        .padding(16)
        .onAppear {
            P93Log.write("RENDER COMPLETE -- P93 ready")
            #if canImport(AppKit)
                if CommandLine.arguments.contains("--debug") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { P93View.dumpMenuBar() }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    MainActor.assumeIsolated { P93Check.macMenus() }
                }
            #elseif canImport(UIKitBackend)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    MainActor.assumeIsolated { P93Check.phoneMenus() }
                }
            #endif
        }
    }

    #if canImport(AppKit)
        static func dumpMenuBar() {
            var lines: [String] = []
            func dump(_ menu: NSMenu, _ depth: Int) {
                for item in menu.items {
                    let pad = String(repeating: "  ", count: depth)
                    if item.isSeparatorItem {
                        lines.append("\(pad)---")
                        continue
                    }
                    if item.action == #selector(NSWindow.makeKeyAndOrderFront(_:)) { continue }
                    var mods = ""
                    let mask = item.keyEquivalentModifierMask
                    if mask.contains(.control) { mods += "^" }
                    if mask.contains(.option) { mods += "~" }
                    if mask.contains(.shift) { mods += "$" }
                    if mask.contains(.command) { mods += "@" }
                    let key = item.keyEquivalent.isEmpty ? "" : "  [\(mods)\(item.keyEquivalent)]"
                    lines.append("\(pad)\(item.title)\(key)\(item.isHidden ? "  (hidden)" : "")")
                    if let submenu = item.submenu { dump(submenu, depth + 1) }
                }
            }
            if let menu = NSApp.mainMenu { dump(menu, 0) }
            let directory =
                ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                    ?? FileManager.default.currentDirectoryPath
            let url = URL(fileURLWithPath: directory).appendingPathComponent("p93-menu.txt")
            try? (lines.joined(separator: "\n") + "\n").write(
                to: url,
                atomically: true,
                encoding: .utf8
            )
        }
    #endif
}
