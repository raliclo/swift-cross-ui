import DefaultBackend
import Foundation
import SwiftCrossUI

// P137: local notifications end to end (BackendFeatures.LocalNotifications,
// testapp/plan/plan-android-jni.md section 6.1).
//
// The number was checked: `ls testapp` gives P0..P136 across the parallel
// branches (P135 webview media, P136 secure storage).
//
// On launch the app asks for permission, schedules "p137-reminder" five seconds
// out (the stand-in for "appointment in 30 minutes") and "p137-cancelled", which
// it cancels at once, then checks what the OS itself reports:
//
//   - pending, right after scheduling: the reminder, with its fire date; not the
//     cancelled one.
//   - delivered, after the fire date: the reminder is in the OS's list of shown
//     notifications (notification centre, status bar, action centre), it is no
//     longer pending, and the cancelled one never appeared.
//
// "P137 PASS" only when all of that holds; "P137 FAIL (...)" names what did not.
// Without permission it fails, by design: a notification the OS will not show is
// not a pass.
//
// The tap: responses are read from `Notifications.responses` in a `.task` that
// first waits a second (the stand-in for an app restoring its login), and each
// is logged as "P137 RESPONSE <id> <userInfo> launched=<bool> afterTask=<bool>".
// A tap that launched the app must arrive with afterTask=true. Real taps are
// driven per platform (test_support/p137_*); `--simulate-notification-response=`
// plays one through the same delivery path. With `--p137-expect-response` the
// verdict also waits for a response to p137-reminder carrying appointment=42.
//
// P137:本機通知端到端。啟動時要求權限、排程五秒後的「p137-reminder」(代表「30 分鐘後看診」)與立刻取消的
// 「p137-cancelled」,再檢查 OS 自己回報的內容：排程後的待發清單有 reminder 與其觸發時間、沒有被取消的那則；觸發時間
// 過後 OS 的已顯示清單(通知中心、狀態列、控制中心)有 reminder、它不再待發、被取消的那則從未出現。全部成立才記
// 「P137 PASS」,否則「P137 FAIL (...)」說出哪裡不成立。沒有權限就失敗，這是刻意的:OS 不會顯示的通知不算通過。
// 點擊：回應從 `.task` 裡的 `Notifications.responses` 讀取，該 task 先等一秒(代表 app 恢復登入),每個回應記為
// 「P137 RESPONSE <id> <userInfo> launched=<bool> afterTask=<bool>」;啟動 app 的點擊必須 afterTask=true。

enum P137 {
    static let title = "P137 Local notifications"
    static let reminderID = "p137-reminder"
    static let cancelledID = "p137-cancelled"
    static let delay: TimeInterval = 5
    /// `--p137-provisional`: ask Apple for provisional authorization, granted without a prompt
    /// and delivered quietly to Notification Center -- the path CI takes on macOS and iOS, where
    /// nobody is there to answer the prompt. Other platforms ignore the option.
    /// `--p137-provisional`:向 Apple 要求 provisional 授權——不詢問即授予、安靜地送到通知中心;CI 在 macOS 與 iOS
    /// 上走這條路，因為沒有人回答詢問。其他平台忽略此選項。
    static let provisional = CommandLine.arguments.contains("--p137-provisional")
    static let expectsResponse =
        CommandLine.arguments.contains("--p137-expect-response")
        || CommandLine.arguments.contains { $0.hasPrefix("--simulate-notification-response=") }

    nonisolated(unsafe) static var restored = false
    nonisolated(unsafe) static var responses: [NotificationResponse] = []

    static func log(_ message: String) {
        // try?: Windows starts the app for a tap on a toast with no usable stdout, and the
        // non-throwing write traps there (W11, 2026-12-22). For the same start the log falls back to
        // the temporary directory, not to a working directory nobody chose.
        // try?:Windows 因點擊 toast 而啟動 app 時沒有可用的 stdout,不拋錯的 write 會在那裡中止行程(W11,2026-12-22)。
        // 同樣的啟動下，紀錄改寫到暫存目錄，而不是沒人指定的工作目錄。
        try? FileHandle.standardOutput.write(contentsOf: Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.temporaryDirectory.path
        ).appendingPathComponent("p137-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    static func describe(_ userInfo: [String: String]) -> String {
        userInfo.keys.sorted().map { "\($0)=\(userInfo[$0] ?? "")" }.joined(separator: ",")
    }

    /// Runs the check and returns the verdict line. 執行檢查並回傳結果行。
    @MainActor static func run() async -> String {
        var failures: [String] = []
        let before = await Notifications.authorizationStatus()
        log("P137 status before asking: \(before)")
        let status = await Notifications.requestAuthorizationStatus(
            options: provisional ? [.provisional, .alert, .sound] : .default
        )
        log("P137 authorization: \(status)")
        guard status.allowsNotifications else {
            return "P137 FAIL (notification permission is \(status))"
        }
        // `--p137-schedule-only`: schedule the reminder 15 s out and stop, so a driver can kill the
        // process before it fires: the OS then shows it with no app running, and its tap starts the app
        // (test_support/p137_tap_android.zsh). / 排程 15 秒後的提醒就停止，讓驅動程式在觸發前殺掉行程:OS 在 app 未執行時
        // 顯示它，點擊會啟動 app。
        if CommandLine.arguments.contains("--p137-schedule-only") {
            do {
                try await Notifications.schedule(
                    LocalNotification(
                        id: reminderID, title: "P137 appointment", body: "P137 while the app is not running",
                        userInfo: ["appointment": "42"], trigger: .timeInterval(15)
                    )
                )
                return "P137 SCHEDULED ONLY (15 s)"
            } catch {
                return "P137 FAIL (schedule threw \(error))"
            }
        }


        let scheduledAt = Date()
        do {
            try await Notifications.schedule(
                LocalNotification(
                    id: reminderID,
                    title: "P137 appointment",
                    body: "P137 in 30 minutes (here: \(Int(delay)) seconds)",
                    userInfo: ["appointment": "42"],
                    trigger: .timeInterval(delay)
                )
            )
            try await Notifications.schedule(
                LocalNotification(
                    id: cancelledID, title: "P137 cancelled", body: "P137 must never show",
                    trigger: .timeInterval(delay + 1)
                )
            )
        } catch {
            return "P137 FAIL (schedule threw \(error))"
        }
        Notifications.cancel(id: cancelledID)
        log("P137 scheduled \(reminderID) for \(scheduledAt.addingTimeInterval(delay))")

        let pending = await Notifications.pending()
        log("P137 pending: \(pending.map { "\($0.id)@\($0.fireDate())" }.joined(separator: " "))")
        if let reminder = pending.first(where: { $0.id == reminderID }) {
            let offset = reminder.fireDate().timeIntervalSince(scheduledAt) - delay
            if abs(offset) > 2 {
                failures.append("pending fire date off by \(offset) s")
            }
            if reminder.content.userInfo["appointment"] != "42" {
                failures.append("pending userInfo is \(describe(reminder.content.userInfo))")
            }
        } else {
            failures.append("\(reminderID) not pending after scheduling")
        }
        if pending.contains(where: { $0.id == cancelledID }) {
            failures.append("\(cancelledID) still pending after cancel")
        }

        // Up to 15 s after the fire date. / 觸發時間之後最多 15 秒。
        var delivered: [String] = []
        var stillPending = true
        let deadline = scheduledAt.addingTimeInterval(delay + 15)
        while Date() < deadline {
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard Date() > scheduledAt.addingTimeInterval(delay) else { continue }
            delivered = await Notifications.delivered()
            stillPending = await Notifications.pending().contains { $0.id == reminderID }
            if delivered.contains(reminderID) && !stillPending { break }
        }
        log("P137 delivered: \(delivered.joined(separator: " "))")
        if !delivered.contains(reminderID) {
            failures.append("\(reminderID) not in the OS's delivered list")
        }
        if stillPending {
            failures.append("\(reminderID) still pending after its fire date")
        }
        if delivered.contains(cancelledID) {
            failures.append("\(cancelledID) was shown although cancelled")
        }

        if expectsResponse {
            let responseDeadline = Date().addingTimeInterval(20)
            while Date() < responseDeadline,
                !responses.contains(where: { $0.notificationID == reminderID })
            {
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            if let response = responses.first(where: { $0.notificationID == reminderID }) {
                if response.userInfo["appointment"] != "42" {
                    failures.append("response userInfo is \(describe(response.userInfo))")
                }
            } else {
                failures.append("no response to \(reminderID)")
            }
        }

        return failures.isEmpty
            ? "P137 PASS (authorized, scheduled, pending, delivered, cancelled stayed away\(expectsResponse ? ", response" : ""))"
            : "P137 FAIL (\(failures.joined(separator: "; ")))"
    }
}

@main
struct P137App: App {
    var body: some Scene {
        WindowGroup(P137.title) {
            P137View()
        }
        .defaultSize(width: 480, height: 360)
    }
}

struct P137View: View {
    @State var verdict = "Checking"
    @State var lastResponse = "none"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(P137.title)
            Text(verdict)
            Text("Last tap: \(lastResponse)")
            Text("Expected: a notification \"P137 appointment\" about \(Int(P137.delay)) s after launch, then P137 PASS.")
            Text("預期：啟動約 \(Int(P137.delay)) 秒後出現通知「P137 appointment」,接著 P137 PASS。")
        }
        .padding(24)
        .task {
            let result = await P137.run()
            P137.log(result)
            verdict = result
        }
        .task {
            // The stand-in for an app restoring its login before it can act on
            // the tap that launched it. / 代表 app 在處理啟動它的點擊之前先恢復登入。
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            P137.restored = true
            for await response in Notifications.responses {
                P137.responses.append(response)
                let line =
                    "P137 RESPONSE \(response.notificationID) \(P137.describe(response.userInfo)) launched=\(response.launchedApp) afterTask=\(P137.restored)"
                P137.log(line)
                lastResponse = "\(response.notificationID) (\(P137.describe(response.userInfo)))"
            }
        }
    }
}
