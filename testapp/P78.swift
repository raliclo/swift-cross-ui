import DefaultBackend
import Foundation
import SwiftCrossUI
#if canImport(AppKit)
    import AppKit
#endif

// P78: does `.onOpenURL` hear the URL an app is opened with, and the ones sent
// to it while it runs?
//
// The number was checked: `ls testapp` gives P0..P77.
//
// **The screen shows every URL received, with a count, not just the last.** A
// handler that fired twice for one URL, or once for two, would look correct
// with only the last one shown. On Android the two cases come from different
// places -- the launch intent, and `onNewIntent` -- so both must be sent:
//
//     adb shell am force-stop dev.swiftcrossui.testapp.p78
//     adb shell am start -a android.intent.action.VIEW \
//         -d scui-testapp://launch dev.swiftcrossui.testapp.p78
//     (then, with the app in front)
//     adb shell am start -a android.intent.action.VIEW \
//         -d scui-testapp://running dev.swiftcrossui.testapp.p78
//
// `scui-testapp` is the scheme Bundler.android.toml declares for every test app.
//
// Expected: "received 2", launch then running. Written 2026-10-06, when
// AndroidBackend gained `BackendFeatures.IncomingURLs`.
//
// P78:`.onOpenURL` 是否收得到 app 被開啟時帶的 URL,以及執行中送來的 URL?
//
// 編號查過:`ls testapp` 給出 P0..P77。
//
// **畫面顯示收到的每一個 URL 與計數，而不只最後一個。** 一個對同一 URL 觸發兩次、或對兩個 URL 只觸發一次的
// 處理器，只顯示最後一個時看起來都對。在 Android 上兩種情況來自不同地方——啟動 intent 與 `onNewIntent`——
// 所以兩者都要送。預期：「received 2」,先 launch 再 running。2026-10-06 撰寫，當時 AndroidBackend 加入了
// `BackendFeatures.IncomingURLs`。

enum P78Diagnostics {
    static let isEnabled = CommandLine.arguments.contains("--debug") || hasMarker
    /// The app's Documents directory. An iOS app launched by a URL (`simctl openurl`)
    /// gets no arguments, so `--debug` cannot reach it: p78_send_urls_ios.zsh puts a
    /// `p78-debug` file here first, and the log is written here, where simctl can read it.
    /// App 的 Documents 目錄。由 URL 啟動的 iOS app(`simctl openurl`)拿不到任何參數，`--debug` 傳不進去:
    /// p78_send_urls_ios.zsh 先在這裡放一個 `p78-debug` 檔，紀錄也寫在這裡，讓 simctl 讀得到。
    static let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    static let hasMarker = documents.map {
        FileManager.default.fileExists(atPath: $0.appendingPathComponent("p78-debug").path)
    } ?? false
    nonisolated(unsafe) private static var didAnnounceRender = false

    static func write(_ message: String) {
        guard isEnabled else { return }
        FileHandle.standardOutput.write(Data("[P78] \(message)\n".utf8))

        guard let data = "P78 \(Date()) \(message)\n".data(using: .utf8) else { return }
        let url = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? (hasMarker ? documents?.path : nil)
                ?? FileManager.default.currentDirectoryPath
        )
        .appendingPathComponent("p78-debug-events.log")
        if FileManager.default.fileExists(atPath: url.path),
            let handle = try? FileHandle(forWritingTo: url)
        {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }

    static func renderComplete() {
        guard !didAnnounceRender else { return }
        didAnnounceRender = true
        write("RENDER COMPLETE -- P78 ready for incoming URLs")
    }
}

@main
@HotReloadable
struct P78IncomingURLsApp: App {
    var body: some Scene {
        WindowGroup("P78 incoming URLs") {
            #hotReloadable {
                P78RootView()
            }
        }
        .defaultSize(width: 560, height: 360)
    }
}

struct P78RootView: View {
    @State var received: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("P78: incoming URLs")
                .font(.system(size: 18))
            Text("backend -> \(String(describing: DefaultBackend.self))")
            Text("received \(received.count)")
            ForEach(Array(received.enumerated()), id: \.offset) { item in
                Text("\(item.offset + 1). \(item.element)")
            }
            Text("Expected after a launch link and a second link: received 2, in that order.")
            Text("預期：一個啟動連結再加第二個連結之後:received 2,依此順序。")
        }
        .padding(16)
        .onOpenURL { url in
            received.append(url.absoluteString)
            P78Diagnostics.write("received \(received.count): \(url.absoluteString)")
        }
        .onAppear {
            P78Diagnostics.renderComplete()
            #if canImport(AppKit)
                if CommandLine.arguments.contains("--self-urls") { sendURLsToSelf() }
            #endif
        }
    }

    #if canImport(AppKit)
        /// With --self-urls (actions/mac): sends this process the two "get URL" Apple events macOS sends an app whose
        /// scheme is opened, so the whole path from the event to `.onOpenURL` runs with no URL opened, no Launch
        /// Services registration and no permission. What it does not show is that macOS picks this app for the scheme.
        /// 帶 --self-urls 時(actions/mac):向本行程送出兩個「get URL」Apple event——macOS 開啟某個 scheme 時送給 app 的正是它，
        /// 所以從事件到 `.onOpenURL` 的整條路徑都會執行，而不需開啟任何 URL、不需向 Launch Services 登記，也不需權限。
        /// 它沒有證明的是:macOS 會為該 scheme 選中這支 app。
        func sendURLsToSelf() {
            let wanted = ["scui-testapp://launch", "scui-testapp://running"]
            for (index, url) in wanted.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1 + Double(index)) {
                    let event = NSAppleEventDescriptor(
                        eventClass: AEEventClass(kInternetEventClass),
                        eventID: AEEventID(kAEGetURL),
                        targetDescriptor: NSAppleEventDescriptor(processIdentifier: getpid()),
                        returnID: AEReturnID(kAutoGenerateReturnID),
                        transactionID: AETransactionID(kAnyTransactionID)
                    )
                    event.setParam(NSAppleEventDescriptor(string: url), forKeyword: AEKeyword(keyDirectObject))
                    do {
                        _ = try event.sendEvent(options: .noReply, timeout: 5)
                    } catch {
                        P78Diagnostics.write("could not send \(url): \(error)")
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                MainActor.assumeIsolated {
                    P78Diagnostics.write(
                        received == wanted ? "P78 PASS received 2" : "P78 FAIL (received \(received), want \(wanted))"
                    )
                }
            }
        }
    #endif
}
