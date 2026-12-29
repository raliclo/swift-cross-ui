import DefaultBackend
import Foundation
import SwiftCrossUI
#if os(macOS)
    import AppKit
#elseif os(iOS)
    import UIKit
#endif

// P155: what the user is doing goes to the system, and comes back into the app.
//
// The app shows a page of a book and advertises it (.userActivity). It checks, in one run:
//   1. The system took the activity, or this machine says what it lacks: what it was asked and what it answered.
//   2. Turning to page 7 changes what is advertised, with every type of value intact.
//   3. From outside, an activity goes on in the app (.onContinueUserActivity): the view of its type hears it, once, and
//      no other view does. By the activity's link, which is how a link sent from another device or found in Windows'
//      history opens the app, and on Apple's systems also as the NSUserActivity the system hands over.
//   4. Taking the book off the screen withdraws the activity.
// No other device takes part: a CI machine has none. Two real KDE Connect services on one machine do, in
// test_support/ci_p155_linux.zsh, and each driver there and in p155_*.zsh starts the app with an activity.
//
//   -p155 wrong     delivers page 8 where page 7 is expected: must FAIL, so a pass means the content was compared
//   -p155 listen    waits for an activity from outside: page 7 is a PASS, anything else a FAIL
//   -p155 share     opens the share sheet with page 7's link and keeps it up, for a device to be chosen
//   -p155 hold      keeps page 7 advertised for a minute, for the system to ask
//
// Logs "P155 PASS (...)" or "P155 FAIL (...)".
//
// P155:使用者正在做的事交給系統，再回到 app。app 顯示一本書的某一頁並公布它(.userActivity),一次執行檢查:1. 系統收下了活動，或這台機器說出它缺少什麼：問了什麼、
// 答了什麼。2. 翻到第 7 頁會改變所公布的內容，每種型別的值都完好。3. 來自外部的活動在 app 中繼續(.onContinueUserActivity):該類型的 view 收到一次，其他 view 沒有收到。
// 途徑是活動的連結(從另一台裝置送來的連結、或在 Windows 歷史紀錄中找到的連結，都是這樣開啟 app);在 Apple 系統上另有系統交來的 NSUserActivity。4. 書離開畫面後活動被撤回。
// 沒有其他裝置參與:CI 機器沒有。test_support/ci_p155_linux.zsh 中有同一台機器上的兩個真正的 KDE Connect 服務，那裡與 p155_*.zsh 的每個 driver 都以活動啟動 app。
// `-p155 wrong`:在預期第 7 頁時送出第 8 頁，必須 FAIL。`-p155 listen`:等待來自外部的活動，第 7 頁為 PASS,其他為 FAIL。`-p155 share`:以第 7 頁的連結開啟分享表單並保持。
//
// Build this file as a standalone app target.

enum P155 {
    static let title = "P155 Handoff"
    static let reading = "dev.swiftcrossui.testapp.p155.reading"
    static let other = "dev.swiftcrossui.testapp.p155.other"
    /// Starts the app without an activity (p155_ios.zsh). / 不帶活動啟動 app(p155_ios.zsh)。
    static let start = URL(string: "scui-testapp://start")!
    /// Whole seconds: a page was opened then. / 整秒：當時開啟了這一頁。
    static let opened = Date(timeIntervalSince1970: 1_798_000_000)

    static let mode: String = {
        let arguments = CommandLine.arguments
        return arguments.firstIndex(of: "-p155").flatMap { arguments.dropFirst($0 + 1).first } ?? ""
    }()

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        // An iOS app that a URL launched gets no environment; its log is in Documents. / 由 URL 啟動的 iOS app 沒有環境變數；紀錄放在 Documents。
        var folder = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath)
        #if os(iOS)
            folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        #endif
        let path = folder.appendingPathComponent("p155-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    @MainActor static func fill(_ activity: UserActivity, page: Int) {
        activity.title = "P155 page \(page) 第 \(page) 頁"
        activity.userInfo = [
            "page": page, "zoom": 1.5, "isNight": true, "mark": "a/b & c?=%+", "opened": opened, "notes": [1, 2, 3],
        ]
        activity.webpageURL = URL(string: "https://example.com/p155/\(page)")
        activity.targetContentIdentifier = "p155-book"
    }

    /// What is not as `page`'s activity should be. / 與 `page` 的活動不符之處。
    @MainActor static func problems(_ activity: UserActivity, page: Int) -> [String] {
        let info = activity.userInfo ?? [:]
        var problems: [String] = []
        func check(_ what: String, _ isRight: Bool, _ got: Any?) {
            if !isRight { problems.append("\(what) is \(got.map { "\($0)" } ?? "nil")") }
        }
        check("type", activity.activityType == reading, activity.activityType)
        check("title", activity.title == "P155 page \(page) 第 \(page) 頁", activity.title)
        check("page", info["page"] as? Int == page, info["page"])
        check("zoom", info["zoom"] as? Double == 1.5, info["zoom"])
        check("isNight", info["isNight"] as? Bool == true, info["isNight"])
        check("mark", info["mark"] as? String == "a/b & c?=%+", info["mark"])
        check("opened", info["opened"] as? Date == opened, info["opened"])
        check("notes", info["notes"] as? [Int] == [1, 2, 3], info["notes"])
        check(
            "webpageURL", activity.webpageURL?.absoluteString == "https://example.com/p155/\(page)", activity.webpageURL)
        check(
            "targetContentIdentifier", activity.targetContentIdentifier == "p155-book", activity.targetContentIdentifier)
        return problems
    }

    @MainActor static func link(page: Int) -> URL? {
        let activity = UserActivity(activityType: reading)
        fill(activity, page: page)
        return activity.link
    }
}

@main
struct P155App: App {
    init() {
        // The scheme every test app is registered for. / 每支測試 app 所登記的 scheme。
        UserActivities.linkScheme = "scui-testapp"
    }

    var body: some Scene {
        WindowGroup(P155.title) {
            P155View()
        }
        .defaultSize(width: 560, height: 420)
    }
}

@MainActor
final class P155Heard: SwiftCrossUI.ObservableObject {  // qualified: AppKit brings Combine's too
    var activities: [UserActivity] = []
    var byOther = 0
    var urls: [URL] = []
    var sheet: SharePresentation?
    var shared: Result<ShareResult, ShareError>?
    nonisolated init() {}
}

struct P155View: View {
    // How the app reaches the share sheet, for `-p155 share`. / app 如何開啟分享表單，供 `-p155 share` 使用。
    @Environment(\.share) var share

    @State var page = 1
    @State var isReading = true
    @State var status = "Running"
    @State var lines: [String] = []
    @State var heard = P155Heard()
    let started = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(P155.title)
            Text(status)
            if isReading {
                Text("Page \(page)")
                    .userActivity(P155.reading) { activity in
                        P155.fill(activity, page: page)
                    }
            }
            Button("Next page") { page += 1 }
            if let link = P155.link(page: page) {
                ShareLink("Continue on another device", item: link)
            }
            ForEach(Array(lines.enumerated()), id: \.offset) { line in
                Text(line.element).font(.system(size: 10))
            }
        }
        .padding(16)
        .onContinueUserActivity(P155.reading) { activity in
            heard.activities.append(activity)
            page = activity.userInfo?["page"] as? Int ?? -1
        }
        .onContinueUserActivity(P155.other) { _ in heard.byOther += 1 }
        .onOpenURL { heard.urls.append($0) }
        .onAppear {
            Task { @MainActor in
                let verdict =
                    switch P155.mode {
                        case "listen": await listen(seconds: 60)
                        case "share": await shareLink()
                        case "hold": await hold()
                        default: await run()
                    }
                P155.log(verdict)
                status = verdict
            }
        }
    }

    @MainActor
    func note(_ line: String) {
        P155.log("P155 \(line)")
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

    // MARK: 1 and 2 / 1 與 2

    /// What is wrong with what the system said. / 系統的說法有什麼不對。
    @MainActor
    func problems(with status: UserActivityStatus) -> [String] {
        switch status {
            case .advertised(let reach, let report, _, let elsewhere):
                if reach != .otherDevices, reach == .thisDevice, elsewhere == nil {
                    return ["on this device only, without saying why"]
                }
                #if os(macOS) || os(iOS)
                    if reach != .otherDevices { return ["NSUserActivity was not eligible for Handoff: \(status)"] }
                #elseif os(Windows)
                    if !report.answer.contains("S_OK") || !report.answer.contains("CreateSessionForWindow 0x00000000") {
                        return ["Windows took no session: \(report)"]
                    }
                #endif
                return []
            case .unavailable(let report):
                // Only Linux may lack it: a session without KDE Connect. / 只有 Linux 可以缺少：沒有 KDE Connect 的工作階段。
                #if os(Linux)
                    return report.service.contains("KDE Connect") && !report.answer.isEmpty ? [] : ["\(status)"]
                #else
                    return ["\(status)"]
                #endif
            case .inactive, .failed: return ["\(status)"]
        }
    }

    // MARK: 3

    /// The ways this system brings an activity into the app, each with what it is called.
    /// 這個系統把活動帶進 app 的途徑，以及各自的名稱。
    @MainActor
    func ways(link: URL, page: Int) -> [(name: String, bring: @MainActor () throws -> Void)] {
        #if os(macOS)
            let native = NSUserActivity(activityType: P155.reading)
            native.title = "P155 page \(page) 第 \(page) 頁"
            let activity = UserActivity(activityType: P155.reading)
            P155.fill(activity, page: page)
            native.userInfo = activity.userInfo
            native.webpageURL = activity.webpageURL
            native.targetContentIdentifier = activity.targetContentIdentifier
            return [
                (
                    "a get-URL Apple event with the link",
                    {
                        let event = NSAppleEventDescriptor(
                            eventClass: AEEventClass(kInternetEventClass), eventID: AEEventID(kAEGetURL),
                            targetDescriptor: NSAppleEventDescriptor(processIdentifier: getpid()),
                            returnID: AEReturnID(kAutoGenerateReturnID),
                            transactionID: AETransactionID(kAnyTransactionID))
                        event.setParam(
                            NSAppleEventDescriptor(string: link.absoluteString), forKeyword: AEKeyword(keyDirectObject))
                        _ = try event.sendEvent(options: .noReply, timeout: 5)
                    }
                ),
                (
                    "NSApplicationDelegate.application(_:continue:restorationHandler:)",
                    {
                        let taken = NSApplication.shared.delegate?.application?(
                            NSApplication.shared, continue: native, restorationHandler: { _ in })
                        if taken != true { throw P155Error("the delegate answered \(String(describing: taken))") }
                    }
                ),
            ]
        #elseif os(iOS)
            let native = NSUserActivity(activityType: P155.reading)
            native.title = "P155 page \(page) 第 \(page) 頁"
            let activity = UserActivity(activityType: P155.reading)
            P155.fill(activity, page: page)
            native.userInfo = activity.userInfo
            native.webpageURL = activity.webpageURL
            native.targetContentIdentifier = activity.targetContentIdentifier
            return [
                // Only when a URL started the app (p155_ios.zsh), which then opens the link too: iOS asks the user before an app may
                // open its own link, and a phone activates no second scene. / 只在 app 由 URL 啟動時(p155_ios.zsh);連結也由它開啟:app 開啟自己的連結之前,iOS 會先詢問使用者，而手機不會啟用第二個 scene。
                ("the link, opened from outside while the app runs", {}),
                (
                    "UISceneDelegate.scene(_:continue:), as iOS calls it",
                    {
                        guard let scene = UIApplication.shared.connectedScenes.first, let delegate = scene.delegate,
                            delegate.responds(to: #selector(UISceneDelegate.scene(_:continue:)))
                        else { throw P155Error("no scene delegate that continues an activity") }
                        delegate.scene?(scene, continue: native)
                    }
                ),
            ].filter { heard.urls.contains(P155.start) || !$0.name.hasPrefix("the link") }

        #elseif os(Android)
            // Several test apps have this scheme here; p155_android.zsh sends intents to this one.
            // 這裡有好幾支測試 app 使用這個 scheme;p155_android.zsh 會把 intent 送給這一支。
            // It is read here only to check that it can be; Android itself brings it there.
            // 這裡只讀取它以確認讀得到；由 Android 自己帶來的情況在那裡檢查。
            return [
                (
                    "the link, read by the app itself",
                    {
                        guard let activity = UserActivity(link: link) else { throw P155Error("not a link: \(link)") }
                        UserActivities.continueActivity(activity)
                    }
                )
            ]
        #else
            return [
                (
                    "a second launch with the link, as the system does for a registered scheme",
                    {
                        let process = Process()
                        process.executableURL = Bundle.main.executableURL
                        process.arguments = [link.absoluteString]
                        try process.run()
                    }
                )
            ]
        #endif
    }

    @MainActor
    func run() async -> String {
        var failures: [String] = []

        // Launched by an activity, on a phone, where a launch by a URL has no arguments.
        // 由活動啟動；手機上由 URL 啟動時沒有參數。
        if await wait(2, { !heard.activities.isEmpty }) { return await listen(seconds: 0) }

        // 1. / 1。
        _ = await wait(20) { UserActivities.status(of: P155.reading) != .inactive }
        let first = UserActivities.status(of: P155.reading)
        note("page 1: \(first)")
        failures += problems(with: first).map { "page 1: \($0)" }

        // 2. / 2。
        page = 7
        _ = await wait(5) { UserActivities.advertised(P155.reading)?.userInfo?["page"] as? Int == 7 }
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        guard let advertised = UserActivities.advertised(P155.reading), let link = advertised.link else {
            return "P155 FAIL (nothing is advertised after turning the page)"
        }
        failures += P155.problems(advertised, page: 7).map { "advertised \($0)" }
        #if os(macOS) || os(iOS)
            // The system asks for the content before it hands an activity over, and once after it was accepted.
            // 系統在交接活動之前會索取內容，收下之後也會索取一次。
            func requests() -> Int {
                if case .advertised(_, _, let requests, _) = UserActivities.status(of: P155.reading) { requests } else { 0 }
            }
            if await !wait(10, { requests() > 0 }) { failures.append("the system never asked for the content") }
        #endif
        let second = UserActivities.status(of: P155.reading)
        note("page 7: \(second)")
        failures += problems(with: second).map { "page 7: \($0)" }
        note("link: \(link.absoluteString)")

        // 3. / 3。
        let page = P155.mode == "wrong" ? 8 : 7
        for way in ways(link: page == 7 ? link : P155.link(page: page) ?? link, page: page) {
            self.page = 1
            heard.activities = []
            do { try way.bring() } catch { failures.append("\(way.name): \(error)") }
            guard await wait(60, { !heard.activities.isEmpty }) else {
                failures.append("\(way.name): no activity in 60 s")
                continue
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            note("\(way.name): \(heard.activities.map { "\($0.title ?? "-")" })")
            if heard.activities.count != 1 { failures.append("\(way.name): \(heard.activities.count) activities") }
            failures += P155.problems(heard.activities[0], page: 7).map { "\(way.name): \($0)" }
            if self.page != 7, P155.mode != "wrong" { failures.append("\(way.name): the view shows page \(self.page)") }
        }
        if heard.byOther != 0 { failures.append("the view of another type heard \(heard.byOther)") }
        let urls = heard.urls.filter { $0 != P155.start }
        if !urls.isEmpty { failures.append("onOpenURL got \(urls)") }

        // 4. / 4。
        isReading = false
        if await !wait(5, { UserActivities.status(of: P155.reading) == .inactive }) {
            failures.append("still advertised after the view went")
        }
        return failures.isEmpty
            ? "P155 PASS (advertised, updated, continued and withdrawn; \(second))"
            : "P155 FAIL (\(failures.joined(separator: "; ")))"
    }

    /// An activity from outside, page 7. / 來自外部的活動，第 7 頁。
    @MainActor
    func listen(seconds: Double) async -> String {
        P155.log("P155 LISTENING")
        guard await wait(seconds, { !heard.activities.isEmpty }) else {
            return "P155 FAIL (no activity in \(seconds) s)"
        }
        let time = String(format: "%.1f", Date().timeIntervalSince(started))
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        var failures = P155.problems(heard.activities[0], page: 7)
        if heard.activities.count != 1 { failures.append("\(heard.activities.count) activities") }
        return failures.isEmpty
            ? "P155 PASS (continued from outside \(time) s after the start)"
            : "P155 FAIL (from outside: \(failures.joined(separator: "; ")))"
    }

    /// Page 7 stays advertised, for the system to ask for it. / 第 7 頁持續公布，供系統索取。
    @MainActor
    func hold() async -> String {
        page = 7
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        P155.log("P155 HOLDING \(UserActivities.status(of: P155.reading))")
        try? await Task.sleep(nanoseconds: 60_000_000_000)
        return "P155 HELD \(UserActivities.status(of: P155.reading))"
    }

    /// The share sheet with page 7's link, up until a target is chosen. / 帶著第 7 頁連結的分享表單，保持到選了目標為止。
    @MainActor
    func shareLink() async -> String {
        page = 7
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        guard let link = UserActivities.advertised(P155.reading)?.link else { return "P155 FAIL (no link)" }
        note("page 7: \(UserActivities.status(of: P155.reading))")
        do {
            let result = try await share(link) { note("sheet up: \($0.targets)") }
            return "P155 SHARED \(result)"
        } catch {
            return "P155 FAIL (\(error))"
        }
    }
}

struct P155Error: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}
