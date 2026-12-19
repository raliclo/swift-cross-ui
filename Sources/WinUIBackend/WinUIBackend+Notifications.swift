import Foundation
import NotificationProviders
@_spi(Backends) import SwiftCrossUI

/// `BackendFeatures.LocalNotifications` on Windows: forwarded to
/// `WindowsToastNotificationProvider` in NotificationProviders, which GtkBackend
/// on Windows shares (toasts through Windows.UI.Notifications; see that type for
/// why not the Windows App SDK's `AppNotificationManager`, and how an unpackaged
/// app gets its AUMID).
///
/// Windows 上的 `BackendFeatures.LocalNotifications`:轉給 NotificationProviders 裡的
/// `WindowsToastNotificationProvider`,Windows 上的 GtkBackend 也共用它(經 Windows.UI.Notifications 的 toast;
/// 為何不用 Windows App SDK 的 `AppNotificationManager`、未封裝 app 如何取得 AUMID,見該型別)。
extension WinUIBackend: BackendFeatures.LocalNotifications {
    public func notificationAuthorizationStatus(
        completion: @escaping @MainActor (NotificationAuthorizationStatus) -> Void
    ) {
        WindowsToastNotificationProvider.shared.authorizationStatus(completion: completion)
    }

    public func requestNotificationAuthorization(
        options: NotificationAuthorizationOptions,
        completion: @escaping @MainActor (NotificationAuthorizationStatus) -> Void
    ) {
        WindowsToastNotificationProvider.shared.requestAuthorization(
            options: options, completion: completion
        )
    }

    public func setNotificationResponseHandler(
        to action: @escaping @MainActor (NotificationResponse) -> Void
    ) {
        WindowsToastNotificationProvider.shared.setResponseHandler(action) { [self] work in
            runInMainThread(action: work)
        }
    }

    public func scheduleLocalNotification(
        _ notification: LocalNotification,
        fireDate: Date,
        completion: @escaping @MainActor ((any Swift.Error)?) -> Void
    ) {
        WindowsToastNotificationProvider.shared.schedule(
            notification, fireDate: fireDate, completion: completion
        )
    }

    public func cancelLocalNotifications(ids: [String]) {
        WindowsToastNotificationProvider.shared.cancel(ids: ids)
    }

    public func pendingLocalNotifications(
        completion: @escaping @MainActor ([LocalNotification]) -> Void
    ) {
        WindowsToastNotificationProvider.shared.pending(completion: completion)
    }

    public func deliveredLocalNotifications(
        completion: @escaping @MainActor ([String]) -> Void
    ) {
        WindowsToastNotificationProvider.shared.delivered(completion: completion)
    }
}
