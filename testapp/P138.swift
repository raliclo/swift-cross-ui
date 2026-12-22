import DefaultBackend
import Foundation
import SwiftCrossUI

// P138: remote push. Does `RemoteNotifications.register()` reach the OS's push
// service and come back with a token or with that service's own answer, does
// a push that arrives while the app is in front reach `.onRemoteNotification`,
// and does a tap on a shown one reach `.onNotificationResponse`?
// testapp/plan/plan-android-jni.md section 6.1, branch ajni-push.
//
// The number was checked: `ls testapp` gives P0..P134, P135-P137 are taken by
// the other section-6.1 branches.
//
// **What this app judges by itself** (the action files' `# expect: log-contains
// P138 PASS`): registration answered -- a token, or an error that comes from
// the service: `.notConfigured` (no aps-environment entitlement, no Firebase
// config, no Azure app id), `.serviceUnavailable` (no distributor on the bus or
// the device), or `.platform` with the service's words. FAIL when the backend
// does not implement BackendFeatures.RemoteNotifications, or nothing answered.
//
// **What it cannot judge alone: a push arriving.** That needs someone to send
// one, so each platform has a script that does (testapp/test_support/p138_push_*.zsh):
//
// - iOS simulator: `xcrun simctl push` (no token needed).
// - Android: the ntfy app as UnifiedPush distributor, the push POSTed to the
//   endpoint P138 logs, through ntfy.sh.
// - Linux: KUnifiedPush as D-Bus distributor, the same way through ntfy.sh.
//
// Each script first waits WITHOUT sending and requires "received 0" -- the
// check seen to fail -- then sends and requires "received 1: P138 title|P138 body".
//
// P138:遠端推播。`RemoteNotifications.register()` 是否到達 OS 的推播服務，並帶回 token 或該服務自己的回答；
// app 在前景時抵達的推播是否送到 `.onRemoteNotification`;點擊已顯示的推播是否送到 `.onNotificationResponse`?
// **本 app 自己判定的部分**(動作檔的 `# expect: log-contains P138 PASS`):註冊有回答——token,或來自服務的錯誤:
// `.notConfigured`(沒有 aps-environment entitlement、沒有 Firebase 設定、沒有 Azure app id)、`.serviceUnavailable`
// (bus 或裝置上沒有 distributor),或帶著服務原話的 `.platform`。backend 沒有實作 RemoteNotifications、或沒有任何回答時為 FAIL。
// **它無法單獨判定的：推播抵達。** 那需要有人送，所以每個平台有一支送推播的腳本(p138_push_*.zsh)。每支腳本先「不送」並要求
// 「received 0」——讓檢查被看到失敗——再送出並要求「received 1: P138 title|P138 body」。

enum P138 {
    static func log(_ message: String) {
        try? FileHandle.standardOutput.write(contentsOf: Data(("[P138] " + message + "\n").utf8))
        let data = Data("\(Date()) \(message)\n".utf8)
        for path in paths() {
            if let handle = try? FileHandle(forWritingTo: path) {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
                try? handle.close()
            } else {
                try? data.write(to: path)
            }
        }
    }

    /// SCUI_DEBUG_EVENTS_DIR when set (desktop runs); on iOS also the app's
    /// Documents, which the iOS script reads back with `simctl get_app_container`.
    /// 設定時用 SCUI_DEBUG_EVENTS_DIR(桌面);iOS 上另寫到 app 的 Documents,由 iOS 腳本以 `simctl get_app_container` 讀回。
    static func paths() -> [URL] {
        var paths: [URL] = []
        if let dir = ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"] {
            paths.append(URL(fileURLWithPath: dir).appendingPathComponent("p138-debug-events.log"))
        }
        #if os(iOS)
            if let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                paths.append(documents.appendingPathComponent("p138-debug-events.log"))
            }
        #endif
        if paths.isEmpty {
            paths.append(
                URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                    .appendingPathComponent("p138-debug-events.log")
            )
        }
        return paths
    }

    /// `--push-service unifiedPush|fcm` (or SCUI_P138_SERVICE) picks the service
    /// where the device has more than one. / 裝置有多個服務時以此選擇。
    static var preferred: PushToken.Kind? {
        let arguments = CommandLine.arguments
        let value =
            arguments.firstIndex(of: "--push-service").flatMap {
                arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil
            } ?? ProcessInfo.processInfo.environment["SCUI_P138_SERVICE"]
        return value.flatMap(PushToken.Kind.init(rawValue:))
    }

    /// The verdict on a registration's outcome. / 對註冊結果的判定。
    static func verdict(_ result: Result<PushToken, any Error>) -> String {
        switch result {
            case .success(let token):
                return "P138 PASS (token \(token.kind.rawValue))"
            case .failure(let error as PushRegistrationError):
                switch error.kind {
                    case .notConfigured, .serviceUnavailable:
                        return "P138 PASS (the service answered: \(error.kind))"
                    case .platform:
                        // Only an answer from the service itself: every backend words those
                        // "<service> answered ..."; a step of our own that failed is a FAIL.
                        // 只接受服務本身的回答(各 backend 寫成「<服務> answered ...」);自己的步驟失敗是 FAIL。
                        guard error.message.contains(" answered") else {
                            return "P138 FAIL (\(error.message))"
                        }
                        return "P138 PASS (the service answered: platform)"
                }
            case .failure(let error):
                return "P138 FAIL (unexpected error \(error))"
        }
    }
}

@main
@HotReloadable
struct P138RemotePushApp: App {
    var body: some Scene {
        WindowGroup("P138 remote push") {
            #hotReloadable {
                P138RootView()
            }
        }
        .defaultSize(width: 640, height: 480)
    }
}

struct P138RootView: View {
    @State var registration = "registering..."
    @State var verdict = ""
    @State var received: [String] = []
    @State var opened: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("P138: remote push")
                .font(.system(size: 18))
            Text("backend -> \(String(describing: DefaultBackend.self))")
            Text(registration)
            Text(verdict)
            Text("received \(received.count)")
            ForEach(Array(received.enumerated()), id: \.offset) { item in
                Text("\(item.offset + 1). \(item.element)")
            }
            Text("opened \(opened.count)")
            ForEach(Array(opened.enumerated()), id: \.offset) { item in
                Text("\(item.offset + 1). \(item.element)")
            }
            Text("Expected: a token or the service's answer, then P138 PASS; a push sent to it appears above.")
            Text("預期：token 或服務的回答，然後 P138 PASS;送來的推播會出現在上方。")
        }
        .padding(16)
        .onRemoteNotification { notification in
            let content = notification.content
            let line = "\(content?.title ?? "")|\(content?.body ?? "")|\(notification.data.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ","))"
            received.append(line)
            P138.log("received \(received.count): \(line) (\(notification.service.rawValue))")
        }
        .onNotificationResponse { response in
            opened.append(response.notificationID)
            P138.log("opened \(opened.count): \(response.notificationID) \(response.userInfo.sorted { $0.key < $1.key })")
        }
        .onAppear {
            P138.log("RENDER COMPLETE -- P138 ready")
            Task { await register() }
        }
    }

    func register() async {
        let result: Result<PushToken, any Error>
        do {
            let token = try await RemoteNotifications.register(preferring: P138.preferred)
            result = .success(token)
            registration = "token \(token.kind.rawValue)"
            // One line the scripts read the endpoint from. / 腳本從這一行讀出端點。
            P138.log("token \(token.kind.rawValue) \(token.value) provider=\(token.provider ?? "-")")
        } catch {
            result = .failure(error)
            registration = "register failed: \(error)"
            P138.log("register failed: \(error)")
        }
        verdict = P138.verdict(result)
        P138.log(verdict)
    }
}
