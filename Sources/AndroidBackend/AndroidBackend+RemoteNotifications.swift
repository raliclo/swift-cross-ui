import AndroidKit
import Foundation
@_spi(Backends) import SwiftCrossUI
import SwiftJava

/// Remote push on Android.
///
/// **Two services, chosen per device.** FCM needs Google Play services and the
/// app's own Firebase project (google-services.json), which only the app can
/// supply; UnifiedPush needs a distributor app (ntfy, NextPush, Sunup, ...) and
/// works without Play services. `register(preferring:)` with `nil` takes FCM
/// when the app was built with a Firebase config (AndroidBackend+FirebasePush.swift)
/// and UnifiedPush otherwise; `.unifiedPush` or `.fcm` forces one.
///
/// **UnifiedPush** (spec AND_3) is Swift except the receiver Android
/// instantiates by name, `Kotlin/push/UnifiedPushReceiver.kt`, which says why
/// it is Kotlin. Registration sends REGISTER to the distributor and completes
/// on NEW_ENDPOINT. A MESSAGE that arrives while the activity is resumed goes
/// to `.onRemoteNotification`; otherwise it is shown as a notification (by the
/// receiver itself when the process was started for it alone), and the tap
/// opens the activity with the push's id and data, delivered here as a
/// notification response. With no distributor installed and no Firebase config,
/// registration fails with `.serviceUnavailable` naming what was looked for.
///
/// Android 上的遠端推播。**兩種服務，依裝置選擇。** FCM 需要 Google Play 服務與 app 自己的 Firebase 專案
/// (google-services.json,只有 app 能提供);UnifiedPush 需要 distributor app(ntfy、NextPush、Sunup…),
/// 不需要 Play 服務。`register(preferring: nil)` 在 app 帶 Firebase 設定建置時用 FCM,否則用 UnifiedPush;
/// `.unifiedPush` 或 `.fcm` 強制其一。**UnifiedPush**(spec AND_3)除了 Android 以名稱實例化的 receiver
/// (`Kotlin/push/UnifiedPushReceiver.kt`,該檔說明為何是 Kotlin)之外都是 Swift。註冊時向 distributor 送 REGISTER,
/// 於 NEW_ENDPOINT 完成。activity 在 resumed 狀態時抵達的 MESSAGE 送到 `.onRemoteNotification`;否則顯示為通知
/// (行程只為 receiver 啟動時由 receiver 自己顯示),點擊會帶著推播的 id 與資料開啟 activity,在此以通知回應送出。
/// 沒裝 distributor 也沒有 Firebase 設定時，註冊以 `.serviceUnavailable` 失敗並說明找了什麼。
extension AndroidBackend: BackendFeatures.RemoteNotifications {
    public func registerForRemoteNotifications(
        preferred: PushToken.Kind?,
        completion: @escaping @MainActor (Result<PushToken, PushRegistrationError>) -> Void
    ) {
        AndroidPush.install()
        let useFirebase: Bool
        switch preferred {
            case .fcm: useFirebase = true
            case .unifiedPush: useFirebase = false
            default: useFirebase = AndroidFirebasePush.isConfigured
        }
        if useFirebase {
            AndroidFirebasePush.register(completion: completion)
        } else {
            AndroidPush.registerUnifiedPush(completion: completion)
        }
    }

    public func unregisterForRemoteNotifications() {
        AndroidPush.unregister()
        AndroidFirebasePush.unregister()
    }

    public func setRemoteNotificationHandler(
        to action: @escaping @MainActor (RemoteNotification) -> Void
    ) {
        AndroidPush.handler = action
        AndroidPush.install()
    }
}

/// The Swift side of `UnifiedPushReceiver.kt`. / `UnifiedPushReceiver.kt` 的 Swift 側。
@JavaClass("dev.swiftcrossui.androidbackend.push.UnifiedPushReceiver")
class UnifiedPushReceiver: JavaObject {}

extension JavaClass<UnifiedPushReceiver> {
    @JavaStaticMethod
    func setListener(_ listener: SwiftCallback?)

    @JavaStaticMethod
    func distributors(_ context: AndroidKit.Context?) -> [String]

    @JavaStaticMethod
    func register(_ context: AndroidKit.Context?, _ distributor: String, _ description: String)

    @JavaStaticMethod
    func unregister(_ context: AndroidKit.Context?, _ distributor: String)

    @JavaStaticMethod
    func show(_ context: AndroidKit.Context?, _ id: String, _ payload: String)
}

/// Push state shared by UnifiedPush and FCM: the foreground handler, whether
/// the activity is resumed, and taps. / UnifiedPush 與 FCM 共用的狀態。
@MainActor
enum AndroidPush {
    static var handler: (@MainActor (RemoteNotification) -> Void)?
    static let unifiedPushWaiters = PushRegistrationWaiters(
        service: "the UnifiedPush distributor", timeout: 90
    )
    static var distributor: String?
    static var isResumed = false
    private static var installed = false
    /// Kept so the Kotlin side's static reference stays valid. / 保存，讓 Kotlin 側的 static 參照保持有效。
    private static var callback: SwiftCallback?

    static let openedIDExtra = "dev.swiftcrossui.push.id"
    static let openedDataExtra = "dev.swiftcrossui.push.data"
    static let pushEvent = SwiftCallback.Event(rawValue: 1002)

    static var context: AndroidKit.Context? {
        AndroidBackend.activity.as(AndroidKit.Context.self)
    }

    static var receiverClass: JavaClass<UnifiedPushReceiver>? {
        try? JavaClass<UnifiedPushReceiver>(environment: AndroidBackend.env)
    }

    /// Once: the receiver's listener, the activity listener (resumed state and
    /// taps through onNewIntent), and a tap that launched the app.
    /// 一次：receiver 的 listener、activity listener(resumed 狀態與經 onNewIntent 的點擊),以及啟動 app 的點擊。
    static func install() {
        guard !installed else { return }
        installed = true
        let callback = SwiftCallback(environment: AndroidBackend.env) { event, args in
            guard event == AndroidPush.pushEvent else { return nil }
            let strings = args.map { $0?.toString() ?? "" }
            guard strings.count == 4 else { return nil }
            MainActor.assumeIsolated {
                AndroidPush.received(
                    action: strings[0], token: strings[1], text: strings[2], payload: strings[3]
                )
            }
            return nil
        }
        self.callback = callback
        receiverClass?.setListener(callback)
        if let activity = AndroidBackend.activity.as(FragmentActivity.self) {
            SwiftCallback.installActivityListener(
                on: activity, delegate: PushActivityListener(), environment: AndroidBackend.env
            )
        }
        // The activity is already resumed when an app registers from its first
        // view; the listener only sees later changes.
        // app 由第一個 view 註冊時 activity 已在 resumed 狀態;listener 只看得到之後的變化。
        isResumed = AndroidBackend.activity.hasWindowFocus()
        if let intent = AndroidBackend.activity.getIntent() {
            openedFromNotification(intent, launchedApp: true)
        }
    }

    static func registerUnifiedPush(
        completion: @escaping @MainActor (Result<PushToken, PushRegistrationError>) -> Void
    ) {
        guard unifiedPushWaiters.add(completion) else { return }
        guard let receiverClass, let context else {
            unifiedPushWaiters.finish(
                .failure(PushRegistrationError(.platform, "UnifiedPush: the receiver class is missing from the APK"))
            )
            return
        }
        let found = receiverClass.distributors(context)
        print("[UnifiedPush] distributors: \(found)")
        guard !found.isEmpty else {
            unifiedPushWaiters.finish(
                .failure(
                    PushRegistrationError(
                        .serviceUnavailable,
                        "UnifiedPush: no distributor installed (no package has a receiver for "
                            + "org.unifiedpush.android.distributor.REGISTER); install one, for "
                            + "example ntfy, or build the app with a Firebase config for FCM"
                    )
                )
            )
            return
        }
        let preferred = ProcessInfo.processInfo.environment["UNIFIEDPUSH_DISTRIBUTOR"]
        let chosen = found.first { $0 == preferred } ?? found.first { $0 == distributor } ?? found[0]
        distributor = chosen
        let label = AndroidBackend.activity.getPackageName()
        print("[UnifiedPush] REGISTER to \(chosen)")
        receiverClass.register(context, chosen, "\(label) notifications")
    }

    static func unregister() {
        guard let distributor, let receiverClass else { return }
        receiverClass.unregister(context, distributor)
    }

    static func received(action: String, token: String, text: String, payload: String) {
        switch action {
            case "org.unifiedpush.android.connector.NEW_ENDPOINT":
                print("[UnifiedPush] NEW_ENDPOINT \(text)")
                unifiedPushWaiters.finish(
                    .success(PushToken(kind: .unifiedPush, value: text, provider: distributor))
                )
            case "org.unifiedpush.android.connector.REGISTRATION_FAILED":
                print("[UnifiedPush] REGISTRATION_FAILED \(text)")
                let kind: PushRegistrationError.Kind =
                    text == "ACTION_REQUIRED" || text == "VAPID_REQUIRED" ? .notConfigured : .platform
                unifiedPushWaiters.finish(
                    .failure(PushRegistrationError(kind, "UnifiedPush: \(distributor ?? "the distributor") answered \(text)"))
                )
            case "org.unifiedpush.android.connector.MESSAGE":
                deliverOrShow(
                    RemoteNotification(payload: payload, service: .unifiedPush, id: text.isEmpty ? nil : text)
                )
            case "org.unifiedpush.android.connector.UNREGISTERED":
                print("[UnifiedPush] UNREGISTERED")
            default:
                break
        }
    }

    /// Resumed: to `.onRemoteNotification`. Otherwise shown, as the OS shows
    /// an FCM notification message. / resumed:送到 `.onRemoteNotification`。否則顯示，如同 OS 顯示 FCM 通知訊息。
    static func deliverOrShow(_ notification: RemoteNotification) {
        if isResumed {
            if let handler {
                handler(notification)
            } else {
                RemoteNotifications.deliver(notification)
            }
        } else {
            receiverClass?.show(context, notification.id, notification.rawPayload)
        }
    }

    /// The intent a tapped push opened, from UnifiedPushReceiver.show or FCM.
    /// 被點擊的推播所開啟的 intent(來自 UnifiedPushReceiver.show 或 FCM)。
    static func openedFromNotification(_ intent: Intent, launchedApp: Bool) {
        AndroidFirebasePush.openedFromNotification(intent, launchedApp: launchedApp)
        guard intent.hasExtra(openedIDExtra) else { return }
        let id = intent.getStringExtra(openedIDExtra)
        let json = intent.hasExtra(openedDataExtra) ? intent.getStringExtra(openedDataExtra) : "{}"
        intent.removeExtra(openedIDExtra)
        intent.removeExtra(openedDataExtra)
        let data = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: String] ?? [:]
        print("[UnifiedPush] opened from notification \(id)")
        NotificationResponses.deliver(
            NotificationResponse(notificationID: id, userInfo: data, launchedApp: launchedApp)
        )
    }
}

/// Resumed state and taps that arrive through onNewIntent. `@unchecked Sendable`
/// as IncomingURLListener: only called on the main thread.
/// resumed 狀態與經 onNewIntent 抵達的點擊。`@unchecked Sendable`,與 IncomingURLListener 相同：只在主執行緒上被呼叫。
final class PushActivityListener: ActivityDelegate, @unchecked Sendable {
    func onResume(of activity: FragmentActivity, env: JNIEnvironment?) {
        MainActor.assumeIsolated { AndroidPush.isResumed = true }
    }

    func onPause(of activity: FragmentActivity, env: JNIEnvironment?) {
        MainActor.assumeIsolated { AndroidPush.isResumed = false }
    }

    func onNewIntent(for activity: FragmentActivity, intent: Intent, env: JNIEnvironment?) {
        MainActor.assumeIsolated {
            AndroidPush.openedFromNotification(intent, launchedApp: false)
        }
    }
}
