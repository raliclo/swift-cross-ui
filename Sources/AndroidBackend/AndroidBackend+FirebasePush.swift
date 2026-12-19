import AndroidKit
import Foundation
@_spi(Backends) import SwiftCrossUI
import SwiftJava

/// The Swift side of `KotlinFirebase/FirebasePush.kt`, which is in the APK only
/// when the app was built with its Firebase config (`SCUI_FIREBASE_CONFIG`).
/// `FirebasePush.kt` 的 Swift 側；該檔只在 app 帶 Firebase 設定(`SCUI_FIREBASE_CONFIG`)建置時才在 APK 裡。
@JavaClass("dev.swiftcrossui.androidbackend.firebase.FirebasePush")
class FirebasePush: JavaObject {}

extension JavaClass<FirebasePush> {
    @JavaStaticMethod
    func setListener(_ listener: SwiftCallback?)

    @JavaStaticMethod
    func unavailableReason(_ context: AndroidKit.Context?) -> String

    @JavaStaticMethod
    func requestToken()

    @JavaStaticMethod
    func deleteToken()

    @JavaStaticMethod
    func tappedMessage(_ intent: Intent?) -> String
}

/// FCM registration and delivery. / FCM 的註冊與遞送。
@MainActor
enum AndroidFirebasePush {
    static let waiters = PushRegistrationWaiters(service: "FCM", timeout: 60)
    private static var callback: SwiftCallback?
    static let event = SwiftCallback.Event(rawValue: 1003)

    /// The class, when the APK carries it. Looked up once: a missing class is
    /// a ClassNotFoundException, which swift-java turns into a thrown error.
    /// 類別(APK 帶有它時)。只查一次：缺少的類別是 ClassNotFoundException,swift-java 會轉成拋出的錯誤。
    static let firebaseClass: JavaClass<FirebasePush>? = try? JavaClass<FirebasePush>(
        environment: AndroidBackend.env
    )

    static var isConfigured: Bool { firebaseClass != nil }

    static func register(
        completion: @escaping @MainActor (Result<PushToken, PushRegistrationError>) -> Void
    ) {
        guard waiters.add(completion) else { return }
        guard let firebaseClass else {
            waiters.finish(
                .failure(
                    PushRegistrationError(
                        .notConfigured,
                        "FCM: the app was built without a Firebase config. Add the app to a Firebase "
                            + "project, download its google-services.json and build with "
                            + "SCUI_FIREBASE_CONFIG=/path/to/google-services.json"
                    )
                )
            )
            return
        }
        installListener(firebaseClass)
        let reason = firebaseClass.unavailableReason(AndroidPush.context)
        guard reason.isEmpty else {
            waiters.finish(.failure(PushRegistrationError(.serviceUnavailable, "FCM: \(reason)")))
            return
        }
        firebaseClass.requestToken()
    }

    static func unregister() {
        firebaseClass?.deleteToken()
    }

    /// The tap on an FCM notification message, if `intent` is one.
    /// `intent` 若是 FCM 通知訊息的點擊，送出它。
    static func openedFromNotification(_ intent: Intent, launchedApp: Bool) {
        guard let firebaseClass else { return }
        let json = firebaseClass.tappedMessage(intent)
        guard !json.isEmpty,
            let object = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
        else { return }
        let id = object["id"] as? String ?? ""
        let data = object["data"] as? [String: String] ?? [:]
        NotificationResponses.deliver(
            NotificationResponse(notificationID: id, userInfo: data, launchedApp: launchedApp)
        )
    }

    private static func installListener(_ firebaseClass: JavaClass<FirebasePush>) {
        guard callback == nil else { return }
        let callback = SwiftCallback(environment: AndroidBackend.env) { event, args in
            guard event == AndroidFirebasePush.event else { return nil }
            let strings = args.map { $0?.toString() ?? "" }
            guard strings.count == 3 else { return nil }
            // Task completions and the messaging service may run off the main
            // thread; the backend's main loop takes them from here.
            // Task 完成回呼與 messaging service 可能不在主執行緒上；由 backend 的主迴圈接手。
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    AndroidFirebasePush.received(kind: strings[0], first: strings[1], second: strings[2])
                }
            }
            return nil
        }
        self.callback = callback
        firebaseClass.setListener(callback)
    }

    static func received(kind: String, first: String, second: String) {
        switch kind {
            case "token":
                waiters.finish(.success(PushToken(kind: .fcm, value: first)))
            case "error":
                waiters.finish(.failure(PushRegistrationError(.platform, "FCM answered: \(second)")))
            case "message":
                AndroidPush.deliverOrShow(RemoteNotification(payload: second, service: .fcm, id: first))
            default:
                break
        }
    }
}
