import AppKit
import NotificationProviders
@_spi(Backends) import SwiftCrossUI

/// Remote push on macOS through APNs: `NSApplication.registerForRemoteNotifications()`
/// and the delegate callbacks in `NSCustomApplicationDelegate` (AppKitBackend.swift).
///
/// A real token needs the app signed with an `aps-environment` entitlement
/// (`com.apple.developer.aps-environment`) from a provisioning profile with
/// the Push Notifications capability; without one APNs answers
/// `didFailToRegisterForRemoteNotificationsWithError`, reported as
/// ``PushRegistrationError/Kind/notConfigured`` with what to add. macOS has no
/// counterpart of `simctl push`, so only that answer is checked on CI (P138).
///
/// A push that arrives while the app is active goes to `.onRemoteNotification`;
/// otherwise the OS shows it, and the tap comes back through
/// `UNUserNotificationCenterDelegate`, the per-OS provider that
/// `BackendFeatures.UserNotifications` uses, like a local notification's.
///
/// macOS 上經由 APNs 的遠端推播:`registerForRemoteNotifications()` 與 `NSCustomApplicationDelegate`
/// 的回呼。真正的 token 需要以含推播能力的 provisioning profile 簽入 `aps-environment` entitlement;
/// 沒有時 APNs 以 didFailToRegister 回答，回報為 `.notConfigured` 並說明要加什麼。macOS 沒有 `simctl push`
/// 的對應物，所以 CI 只檢查這個回答(P138)。前景時抵達的推播送到 `.onRemoteNotification`;否則由 OS 顯示，
/// 點擊經 `UNUserNotificationCenterDelegate` 回來，與本機通知相同。
extension AppKitBackend: BackendFeatures.RemoteNotifications {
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
        guard NSApplication.shared.isActive else { return }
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
            NSApplication.shared.registerForRemoteNotifications()
        }
    }

    public func unregisterForRemoteNotifications() {
        NSApplication.shared.unregisterForRemoteNotifications()
    }

    public func setRemoteNotificationHandler(
        to action: @escaping @MainActor (RemoteNotification) -> Void
    ) {
        Self.remoteNotificationHandler = action
        // A push in front can reach willPresent instead of the app delegate. / 前景推播可能只到 willPresent。
        AppleUserNotificationProvider.shared.pushInFront = { Self.deliverRemoteNotification($0) }
    }
}
