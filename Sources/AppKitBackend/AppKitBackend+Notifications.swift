import Foundation
import NotificationProviders
import SwiftCrossUI

/// `BackendFeatures.LocalNotifications` on macOS: forwarded to
/// `AppleUserNotificationProvider`, the per-OS provider in NotificationProviders
/// (`UNUserNotificationCenter`), which every backend on this OS shares.
///
/// macOS 上的 `BackendFeatures.LocalNotifications`:轉給 NotificationProviders 裡的 per-OS provider
/// `AppleUserNotificationProvider`(`UNUserNotificationCenter`),本 OS 上每個 backend 共用。
extension AppKitBackend: BackendFeatures.LocalNotifications {
    public func notificationAuthorizationStatus(
        completion: @escaping @MainActor (NotificationAuthorizationStatus) -> Void
    ) {
        AppleUserNotificationProvider.shared.authorizationStatus(completion: completion)
    }

    public func requestNotificationAuthorization(
        options: NotificationAuthorizationOptions,
        completion: @escaping @MainActor (NotificationAuthorizationStatus) -> Void
    ) {
        AppleUserNotificationProvider.shared.requestAuthorization(
            options: options, completion: completion
        )
    }

    public func setNotificationResponseHandler(
        to action: @escaping @MainActor (NotificationResponse) -> Void
    ) {
        AppleUserNotificationProvider.shared.setResponseHandler(action)
    }

    public func scheduleLocalNotification(
        _ notification: LocalNotification,
        fireDate: Date,
        completion: @escaping @MainActor ((any Error)?) -> Void
    ) {
        AppleUserNotificationProvider.shared.schedule(
            notification, fireDate: fireDate, completion: completion
        )
    }

    public func cancelLocalNotifications(ids: [String]) {
        AppleUserNotificationProvider.shared.cancel(ids: ids)
    }

    public func pendingLocalNotifications(
        completion: @escaping @MainActor ([LocalNotification]) -> Void
    ) {
        AppleUserNotificationProvider.shared.pending(completion: completion)
    }

    public func deliveredLocalNotifications(
        completion: @escaping @MainActor ([String]) -> Void
    ) {
        AppleUserNotificationProvider.shared.delivered(completion: completion)
    }
}
