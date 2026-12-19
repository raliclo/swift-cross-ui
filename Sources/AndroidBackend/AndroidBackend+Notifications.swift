import AndroidKit
import Foundation
@_spi(Backends) import SwiftCrossUI
import SwiftJava

/// `BackendFeatures.LocalNotifications` on Android.
///
/// - **Permission**: `POST_NOTIFICATIONS`, a runtime permission on every API
///   this tree supports (minSdk 36), requested through `SwiftActivityResults`'
///   `REQUEST_PERMISSIONS` contract. The status comes from
///   `NotificationManager.areNotificationsEnabled()`, which also reflects the
///   user turning the app's notifications off in Settings.
/// - **Scheduling**: `AlarmManager.setExactAndAllowWhileIdle` into
///   `SwiftNotificationReceiver`, which posts through `NotificationManager` on
///   the channel `scui-notifications` whether or not the app is running. Why
///   that part is Kotlin, and the exact-alarm permission decision
///   (`USE_EXACT_ALARM`), are in `Kotlin/SwiftNotifications.kt`.
/// - **Tap**: the notification's content intent starts the app's launcher
///   activity with the action `NOTIFICATION_RESPONSE` and the id and userInfo as
///   extras. A cold start reads it from the launch intent; a running app (the
///   activity is `singleTop`) gets `onNewIntent` through an activity listener,
///   as `AndroidBackend+IncomingURLs.swift` does for links.
///
/// An app's manifest needs `POST_NOTIFICATIONS`, `USE_EXACT_ALARM`,
/// `RECEIVE_BOOT_COMPLETED` and the receiver; the test apps get them from
/// `testapp/androidContainer/Bundler.android.toml` and `testapp/package_android.zsh`.
///
/// Android 上的 `BackendFeatures.LocalNotifications`。**權限**:`POST_NOTIFICATIONS`,本樹支援的每個 API(minSdk 36)
/// 都是執行期權限，經 `SwiftActivityResults` 的 `REQUEST_PERMISSIONS` contract 要求；狀態取自
/// `NotificationManager.areNotificationsEnabled()`,它也反映使用者在設定裡關掉本 app 的通知。**排程**:
/// `AlarmManager.setExactAndAllowWhileIdle` 送到 `SwiftNotificationReceiver`,不論 app 是否執行，都經
/// `NotificationManager` 在 channel `scui-notifications` 發出；為何那部分是 Kotlin、精確 alarm 權限的決定見
/// `Kotlin/SwiftNotifications.kt`。**點擊**:通知的 content intent 以 `NOTIFICATION_RESPONSE` 動作與 id、userInfo extra
/// 啟動 app 的 launcher activity;冷啟動從啟動 intent 讀取，執行中的 app(activity 為 `singleTop`)經 activity listener
/// 收到 `onNewIntent`。app 的 manifest 需要 `POST_NOTIFICATIONS`、`USE_EXACT_ALARM`、`RECEIVE_BOOT_COMPLETED` 與 receiver。
extension AndroidBackend: BackendFeatures.LocalNotifications {
    private var notifications: JavaClass<SwiftNotifications> {
        // swiftlint:disable:next force_try
        try! JavaClass<SwiftNotifications>(environment: Self.env)
    }

    public func notificationAuthorizationStatus(
        completion: @escaping @MainActor (NotificationAuthorizationStatus) -> Void
    ) {
        completion(Self.notificationStatus(notifications.authorizationStatus(Self.activity)))
    }

    public func requestNotificationAuthorization(
        options: NotificationAuthorizationOptions,
        completion: @escaping @MainActor (NotificationAuthorizationStatus) -> Void
    ) {
        let current = Self.notificationStatus(notifications.authorizationStatus(Self.activity))
        guard current != .authorized else {
            completion(current)
            return
        }
        let callback = SwiftCallback(environment: Self.env) { event, _ in
            if event == .activityResult {
                MainActor.assumeIsolated {
                    let classObject = try? JavaClass<SwiftNotifications>(environment: AndroidBackend.env)
                    let status = classObject?.authorizationStatus(AndroidBackend.activity) ?? 1
                    completion(AndroidBackend.notificationStatus(status))
                }
            }
            return nil
        }
        if !notifications.requestPostNotifications(Self.activity, callback) {
            log("notifications: REQUEST_PERMISSIONS has no launcher; nothing was asked")
            completion(current)
        }
    }

    static func notificationStatus(_ value: Int32) -> NotificationAuthorizationStatus {
        switch value {
            case 0: .notDetermined
            case 2: .authorized
            default: .denied
        }
    }

    public func setNotificationResponseHandler(
        to action: @escaping @MainActor (NotificationResponse) -> Void
    ) {
        Self.notificationResponseHandler = action
        if !Self.didInstallNotificationListener {
            Self.didInstallNotificationListener = true
            Self.notificationListenerInstalledAt = Date()
            SwiftCallback.installActivityListener(
                on: Self.activity.as(FragmentActivity.self)!,
                delegate: NotificationResponseListener(),
                environment: Self.env
            )
            if let response = Self.notificationResponse(in: Self.activity.getIntent(), launched: true) {
                Self.heldNotificationResponses.append(response)
            }
        }
        let held = Self.heldNotificationResponses
        Self.heldNotificationResponses = []
        runInMainThread {
            for response in held { action(response) }
        }
    }

    nonisolated(unsafe) static var notificationResponseHandler:
        (@MainActor (NotificationResponse) -> Void)?
    nonisolated(unsafe) static var heldNotificationResponses: [NotificationResponse] = []
    nonisolated(unsafe) static var didInstallNotificationListener = false
    nonisolated(unsafe) static var notificationListenerInstalledAt: Date?

    /// The response an intent carries, once: the extras are removed, so a
    /// later read of the same launch intent does not deliver it again.
    /// intent 帶的回應，只讀一次:extra 會被移除，之後再讀同一個啟動 intent 不會重送。
    static func notificationResponse(in intent: Intent?, launched: Bool) -> NotificationResponse? {
        guard let intent,
            intent.getAction() == "dev.swiftcrossui.androidbackend.NOTIFICATION_RESPONSE",
            intent.hasExtra("scui.notification.id")
        else { return nil }
        let id = intent.getStringExtra("scui.notification.id")
        let json =
            intent.hasExtra("scui.notification.userInfo")
            ? intent.getStringExtra("scui.notification.userInfo") : "{}"
        intent.removeExtra("scui.notification.id")
        intent.removeExtra("scui.notification.userInfo")
        let userInfo =
            (try? JSONDecoder().decode([String: String].self, from: Data(json.utf8))) ?? [:]
        log("notification response: \(id)")
        return NotificationResponse(
            notificationID: id, userInfo: userInfo, action: .open, launchedApp: launched
        )
    }

    static func deliverNotificationResponse(_ response: NotificationResponse) {
        if let notificationResponseHandler {
            notificationResponseHandler(response)
        } else {
            heldNotificationResponses.append(response)
        }
    }

    public func scheduleLocalNotification(
        _ notification: LocalNotification,
        fireDate: Date,
        completion: @escaping @MainActor ((any Error)?) -> Void
    ) {
        notifications.ensureChannel(Self.activity)
        let userInfo =
            (try? JSONEncoder().encode(notification.content.userInfo))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        let exact = notifications.schedule(
            Self.activity,
            notification.id,
            notification.content.title,
            notification.content.subtitle ?? "",
            notification.content.body,
            userInfo,
            notification.content.playsSound,
            Int64((fireDate.timeIntervalSince1970 * 1000).rounded())
        )
        if !exact {
            log(
                """
                notifications: no exact-alarm permission (USE_EXACT_ALARM / SCHEDULE_EXACT_ALARM); \
                \(notification.id) is scheduled with setAndAllowWhileIdle and may be late in Doze
                """
            )
        }
        completion(nil)
    }

    public func cancelLocalNotifications(ids: [String]) {
        for id in ids {
            notifications.cancel(Self.activity, id)
        }
    }

    private struct StoredNotification: Decodable {
        var id: String
        var title: String
        var subtitle: String?
        var body: String
        var userInfo: [String: String]
        var sound: Bool
        var fireAt: Int64
    }

    public func pendingLocalNotifications(
        completion: @escaping @MainActor ([LocalNotification]) -> Void
    ) {
        let json = notifications.pendingJson(Self.activity)
        let stored =
            (try? JSONDecoder().decode([StoredNotification].self, from: Data(json.utf8))) ?? []
        completion(
            stored.map { entry in
                LocalNotification(
                    id: entry.id,
                    content: NotificationContent(
                        title: entry.title,
                        subtitle: (entry.subtitle?.isEmpty ?? true) ? nil : entry.subtitle,
                        body: entry.body, userInfo: entry.userInfo, playsSound: entry.sound
                    ),
                    trigger: .date(Date(timeIntervalSince1970: Double(entry.fireAt) / 1000))
                )
            }
        )
    }

    public func deliveredLocalNotifications(
        completion: @escaping @MainActor ([String]) -> Void
    ) {
        let json = notifications.activeIdsJson(Self.activity)
        completion((try? JSONDecoder().decode([String].self, from: Data(json.utf8))) ?? [])
    }
}

/// Hands a tap that arrives while the app runs (`onNewIntent`) to the backend.
/// 把 app 執行中抵達的點擊(`onNewIntent`)交給 backend。
/// `@unchecked Sendable` as `IncomingURLListener`: called only on the main thread.
final class NotificationResponseListener: ActivityDelegate, @unchecked Sendable {
    func onNewIntent(for activity: FragmentActivity, intent: Intent, env: JNIEnvironment?) {
        MainActor.assumeIsolated {
            // A tap on a task still in Recents whose process was killed recreates the activity
            // from its saved launch intent and hands the tap over here, not in getIntent()
            // (CI run 50432324922, android 4/4). That tap still started the app, so a tap within
            // five seconds of the listener's installation counts as launching, as on Apple.
            // 點擊仍在「最近」裡、但行程已被殺掉的 task 時，activity 以存下的啟動 intent 重建，點擊經由這裡而不是
            // getIntent() 抵達(CI run 50432324922)。那次點擊仍啟動了 app,因此監聽器安裝後五秒內的點擊算作啟動，同 Apple。
            let launched = AndroidBackend.notificationListenerInstalledAt.map { Date().timeIntervalSince($0) < 5 } ?? false
            if let response = AndroidBackend.notificationResponse(in: intent, launched: launched) {
                AndroidBackend.deliverNotificationResponse(response)
            }
        }
    }
}

/// The Swift side of `Kotlin/SwiftNotifications.kt`, which carries the notes.
/// `Kotlin/SwiftNotifications.kt` 的 Swift 側；說明在那個檔案裡。
@JavaClass("dev.swiftcrossui.androidbackend.SwiftNotifications")
class SwiftNotifications: JavaObject {}

extension JavaClass<SwiftNotifications> {
    /// 0 not determined, 1 denied, 2 authorized. / 0 未決定、1 拒絕、2 允許。
    @JavaStaticMethod
    func authorizationStatus(_ context: AndroidKit.Context?) -> Int32

    @JavaStaticMethod
    func requestPostNotifications(_ activity: AndroidKit.Activity?, _ callback: SwiftCallback?) -> Bool

    @JavaStaticMethod
    func ensureChannel(_ context: AndroidKit.Context?)

    @JavaStaticMethod
    func schedule(
        _ context: AndroidKit.Context?,
        _ id: String,
        _ title: String,
        _ subtitle: String,
        _ body: String,
        _ userInfoJson: String,
        _ playsSound: Bool,
        _ fireAtMillis: Int64
    ) -> Bool

    @JavaStaticMethod
    func cancel(_ context: AndroidKit.Context?, _ id: String)

    @JavaStaticMethod
    func pendingJson(_ context: AndroidKit.Context?) -> String

    @JavaStaticMethod
    func activeIdsJson(_ context: AndroidKit.Context?) -> String
}
