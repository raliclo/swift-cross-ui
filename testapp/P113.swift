import DefaultBackend
import Foundation
import SwiftCrossUI
#if canImport(AppKit)
    import AppKit
#elseif canImport(UIKitBackend)
    import UIKit
#endif

// P113: window behaviours -- windowDismissBehavior, windowResizeBehavior and
// preferredWindowMinimizeBehavior (BackendFeatures.WindowBehaviors).
//
// Both windows start not closable and not resizable, and minimizable. Each
// behaviour is a toggle in the window it applies to, and every change is
// printed, so a log shows what the backend was told and when.
//
// Pass, per platform: with "closable" off, the platform's close gesture does
// not close the window -- the close button on a desktop, Back (key or gesture)
// on Android; with "resizable" off, the user cannot resize the window; with
// "minimizable" off, the window cannot be minimized (on Android the system
// asks to pin the app). Turning a toggle back on restores the platform's
// behaviour. On Android, actions/android/P113-back.actions presses Back (`key
// back`); testapp/test_support/p113_back_android.zsh adds the back gesture.
//
// P113:視窗行為——windowDismissBehavior、windowResizeBehavior 與 preferredWindowMinimizeBehavior
// (BackendFeatures.WindowBehaviors)。
//
// 兩個視窗一開始都不可關閉、不可縮放，但可最小化。每項行為是其所屬視窗中的一個開關，每次改變都會印出，
// 所以 log 顯示 backend 被告知了什麼、在何時。
//
// 各平台的通過條件:「closable」關閉時，平台的關閉手勢不會關閉視窗——桌面上的關閉鈕、Android 上的返回(按鍵或手勢);
//「resizable」關閉時，使用者無法縮放視窗;「minimizable」關閉時，視窗無法最小化(Android 上系統會詢問是否固定 app)。
// 把開關打開即恢復平台原本的行為。Android 上由 actions/android/P113-back.actions 按返回(`key back`),
// testapp/test_support/p113_back_android.zsh 再加上返回手勢。

enum P113Log {
    /// Appends a line to p113-debug-events.log (SCUI_DEBUG_EVENTS_DIR) and stdout. / 在 p113-debug-events.log 與 stdout 加一行。
    static func write(_ message: String) {
        FileHandle.standardOutput.write(Data(("[P113] \(message)\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p113-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    nonisolated(unsafe) static var closable: [String: Bool] = [:]
    nonisolated(unsafe) static var resizable: [String: Bool] = [:]
    nonisolated(unsafe) static var sizes: [String: [String]] = [:]
    nonisolated(unsafe) static var failures: [String] = []

    /// A size the window had. The first two seconds are its layout; after that only a resizable window may change.
    /// 視窗的某個尺寸。最初兩秒是它的排版；之後只有可縮放的視窗才可以改變。
    static func sized(_ name: String, _ size: String) {
        write("\(name) window is \(size)")
        if let first = opened[name], ProcessInfo.processInfo.systemUptime - first > 2 {
            if resizable[name] == true {
                sizes[name, default: []].append(size)
            } else {
                failures.append("\(name) was resized to \(size) while not resizable")
            }
        } else if opened[name] == nil {
            opened[name] = ProcessInfo.processInfo.systemUptime
        }
    }

    nonisolated(unsafe) private static var opened: [String: Double] = [:]

    /// The verdict, when the action files' last gesture closes the second window. / 動作檔的最後一個手勢關閉第二個視窗時的判定。
    static func closed(_ name: String) {
        guard !gone.contains(name) else { return }
        gone.insert(name)
        write("\(name) window closed, closable=\(closable[name] ?? false)")
        guard name == "second" else { return }
        if closable[name] != true { failures.append("the window closed while not closable") }
        let resized = !(sizes[name] ?? []).isEmpty
        write(
            failures.isEmpty
                ? "P113 PASS closed only once closable, \(resized ? "resized only once resizable" : "never resized")"
                : "P113 FAIL (\(failures.joined(separator: "; ")))"
        )
    }

    nonisolated(unsafe) private static var gone: Set<String> = []

    #if canImport(AppKit)
        /// macOS says when a window closes. `.onDisappear` waits for the window's views to be freed, which on AppKit
        /// had not happened 2.5 seconds after the close button was pressed (CI run 51330176908).
        /// macOS 會通知視窗關閉。`.onDisappear` 要等視窗的 view 被釋放，而在 AppKit 上，按下關閉鈕 2.5 秒之後仍未發生
        /// (CI run 51330176908)。
        @MainActor
        static func watchClosing() {
            NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: nil, queue: .main
            ) { notification in
                guard (notification.object as? NSWindow)?.title == "P113 second window" else { return }
                closed("second")
            }
        }
    #endif

    #if canImport(UIKitBackend)
        /// What the window scene holds. It has been nil wherever this ran -- an iPhone, and an iPad with full-screen apps
        /// (CI runs 51330176908 and 51368264227) -- so actions/ios only checks that this stays so: there is no gesture to
        /// try and nothing to read back. / window scene 持有的值。到目前為止執行過的地方都是 nil(iPhone,以及 app 全螢幕的 iPad),
        /// 所以 actions/ios 的檔案只檢查這一點沒有改變：沒有手勢可以嘗試，也沒有東西可以讀回。
        @MainActor
        static func readBack(_ name: String, closable: Bool, minimizable: Bool) {
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            guard let behaviors = scene?.windowingBehaviors else {
                write("P113 scene has no windowing behaviors")
                return
            }
            let right = behaviors.isClosable == closable && behaviors.isMiniaturizable == minimizable
            write(
                "P113 \(right ? "PASS" : "FAIL") scene closable=\(behaviors.isClosable) "
                    + "minimizable=\(behaviors.isMiniaturizable), asked for \(closable) and \(minimizable)"
            )
        }
    #endif
}

@main
@HotReloadable
struct P113WindowBehaviorsApp: App {
    var body: some Scene {
        WindowGroup("P113 window behaviors") {
            #hotReloadable {
                P113BehaviorPanel(name: "main")
            }
        }
        // Narrower than a phone (411 pt on the api36b AVD): a wider default size is laid out
        // as asked and scrolls sideways on Android, which put the switches off screen.
        // 比手機窄(api36b AVD 為 411 pt):較寬的預設尺寸在 Android 上會照要求排版並可橫向捲動，開關因此跑到畫面外。
        .defaultSize(width: 360, height: 420)

        Window("P113 second window", id: "p113-second") {
            #hotReloadable {
                P113BehaviorPanel(name: "second")
            }
        }
        .defaultSize(width: 360, height: 360)
        .defaultLaunchBehavior(.suppressed)
    }
}

struct P113BehaviorPanel: View {
    let name: String

    @State var closable = false
    // `--p113-resizable` starts resizable, so a window can be put in a free-form window first
    // and then made non-resizable while it is there.
    // `--p113-resizable` 讓視窗一開始可縮放，才能先放進自由視窗，再在那裡改成不可縮放。
    @State var resizable = CommandLine.arguments.contains("--p113-resizable")
    @State var minimizable = true

    @Environment(\.openWindow) var openWindow
    @Environment(\.supportsMultipleWindows) var supportsMultipleWindows

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("P113: \(name) window behaviors")
                .font(.system(size: 18))

            Toggle("closable", isOn: $closable)
            Toggle("resizable", isOn: $resizable)
            Toggle("minimizable", isOn: $minimizable)

            // Short lines: a Toggle spans the widest line, and a long one pushed the
            // switches off a phone screen.
            // 短行:Toggle 會撐滿最寬的那一行，太長的一行曾把開關推出手機螢幕外。
            Text("closable -> \(closable)")
            Text("resizable -> \(resizable)")
            Text("minimizable -> \(minimizable)")

            if name == "main" && supportsMultipleWindows {
                Button("open second window") {
                    openWindow(id: "p113-second")
                    P113Log.write("asked to open p113-second")
                }
            }

            Text("Expected: closable off, closing (Back on Android) leaves it open.")
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            // The size the window gives its content, to see a resize. / 視窗給內容的尺寸，用來看出縮放。
            GeometryReader { geometry in
                let size = "\(Int(geometry.size.width))x\(Int(geometry.size.height))"
                Color.clear.onChange(of: size, initial: true) { P113Log.sized(name, size) }
            }
        )
        .onDisappear {
            P113Log.write("\(name) window's view disappeared")
            P113Log.closed(name)
        }
        .windowDismissBehavior(closable ? .enabled : .disabled)
        .windowResizeBehavior(resizable ? .enabled : .disabled)
        .preferredWindowMinimizeBehavior(minimizable ? .enabled : .disabled)
        .onAppear {
            if name == "main" {
                P113Log.write("RENDER COMPLETE -- P113 ready")
                #if canImport(AppKit)
                    P113Log.watchClosing()
                #endif
            }
            report()
        }
        .onChange(of: closable) { report() }
        .onChange(of: resizable) { report() }
        .onChange(of: minimizable) { report() }
    }

    func report() {
        P113Log.write(
            "\(name) closable=\(closable) resizable=\(resizable) minimizable=\(minimizable)"
        )
        P113Log.closable[name] = closable
        P113Log.resizable[name] = resizable
        #if canImport(UIKitBackend)
            // After the backend has applied the change. / 在 backend 套用變更之後。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                MainActor.assumeIsolated { P113Log.readBack(name, closable: closable, minimizable: minimizable) }
            }
        #endif
    }
}
