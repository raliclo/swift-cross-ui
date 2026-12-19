import UIKit
import NotificationProviders
@_spi(Backends) import SwiftCrossUI

/// Remote push on iOS through APNs: `UIApplication.registerForRemoteNotifications()`
/// and the app-delegate callbacks in ``ApplicationDelegate`` (UIKitBackend.swift).
///
/// A real token needs the app signed with an `aps-environment` entitlement
/// from a provisioning profile with the Push Notifications capability; without
/// one APNs answers `didFailToRegisterForRemoteNotificationsWithError` ("no
/// valid aps-environment entitlement string found"), reported as
/// ``PushRegistrationError/Kind/notConfigured``. The simulator delivers
/// `xcrun simctl push <device> <bundle id> payload.apns` without any token,
/// which is how P138 is checked on CI.
///
/// A push that arrives while the app is active reaches
/// `application(_:didReceiveRemoteNotification:fetchCompletionHandler:)` and
/// goes to `.onRemoteNotification`. In the background the OS shows it; the tap
/// comes back through `UNUserNotificationCenterDelegate`, the per-OS provider
/// that `BackendFeatures.UserNotifications` uses, like a local notification's.
///
/// iOS 上經由 APNs 的遠端推播:`registerForRemoteNotifications()` 與 ``ApplicationDelegate`` 的回呼。
/// 真正的 token 需要以含推播能力的 provisioning profile 簽入 `aps-environment` entitlement;沒有時 APNs
/// 以 didFailToRegister 回答，回報為 `.notConfigured`。模擬器不需要 token 就能經 `xcrun simctl push`
/// 送達，CI 以此檢查 P138。app 在前景時抵達的推播經 `didReceiveRemoteNotification` 送到
/// `.onRemoteNotification`;背景時由 OS 顯示，點擊經 `UNUserNotificationCenterDelegate` 回來，與本機通知相同。
extension UIKitBackend: BackendFeatures.RemoteNotifications {
    static let pushRegistration = PushRegistrationWaiters(service: "APNs")
    nonisolated(unsafe) static var remoteNotificationHandler: (@MainActor (RemoteNotification) -> Void)?

    /// The last push delivered and when: a push in front reaches both the app delegate
    /// (didReceiveRemoteNotification) and the notification center delegate (willPresent),
    /// and which of them iOS / macOS calls varies, so both deliver and the second is dropped.
    /// 最後送出的推播與時間：前景推播會同時到達 app delegate 與通知中心 delegate,而系統呼叫哪一個不一定，
    /// 所以兩者都送，第二次丟棄。
    nonisolated(unsafe) static var lastDelivered: (payload: String, at: Date)?

    static func deliverRemoteNotification(_ notification: RemoteNotification) {
        if let last = lastDelivered, last.payload == notification.rawPayload,
            Date().timeIntervalSince(last.at) < 5
        {
            return
        }
        lastDelivered = (notification.rawPayload, Date())
        if let remoteNotificationHandler {
            remoteNotificationHandler(notification)
        } else {
            RemoteNotifications.deliver(notification)
        }
    }

    public func registerForRemoteNotifications(
        preferred: PushToken.Kind?,
        completion: @escaping @MainActor (Result<PushToken, PushRegistrationError>) -> Void
    ) {
        if Self.pushRegistration.add(completion) {
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    public func unregisterForRemoteNotifications() {
        UIApplication.shared.unregisterForRemoteNotifications()
    }

    public func setRemoteNotificationHandler(
        to action: @escaping @MainActor (RemoteNotification) -> Void
    ) {
        Self.remoteNotificationHandler = action
        // A push in front can reach willPresent instead of the app delegate. / 前景推播可能只到 willPresent。
        AppleUserNotificationProvider.shared.pushInFront = { Self.deliverRemoteNotification($0) }
    }
}
