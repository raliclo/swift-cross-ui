import Foundation
@_spi(Backends) import SwiftCrossUI

/// `BackendFeatures.LocalNotifications` for tests: notifications are recorded,
/// not shown. `authorizationStatus` is what a request answers; a test can set
/// it to `.denied` and see `Notifications.schedule` refuse, and call
/// `simulateResponse` to play a tap.
///
/// 給測試用的 `BackendFeatures.LocalNotifications`:通知被記錄而不顯示。`authorizationStatus` 是請求時的回答；
/// 測試可設為 `.denied` 並看到 `Notifications.schedule` 拒絕，也可呼叫 `simulateResponse` 模擬一次點擊。
extension DummyBackend: BackendFeatures.LocalNotifications {
    public func notificationAuthorizationStatus(
        completion: @escaping @MainActor (NotificationAuthorizationStatus) -> Void
    ) {
        completion(notificationState.authorizationStatus)
    }

    public func requestNotificationAuthorization(
        options: NotificationAuthorizationOptions,
        completion: @escaping @MainActor (NotificationAuthorizationStatus) -> Void
    ) {
        notificationState.authorizationRequests += 1
        if notificationState.authorizationStatus == .notDetermined {
            notificationState.authorizationStatus = notificationState.answerToRequest
        }
        completion(notificationState.authorizationStatus)
    }

    public func setNotificationResponseHandler(
        to action: @escaping @MainActor (NotificationResponse) -> Void
    ) {
        notificationState.responseHandler = action
    }

    public func scheduleLocalNotification(
        _ notification: LocalNotification,
        fireDate: Date,
        completion: @escaping @MainActor ((any Error)?) -> Void
    ) {
        notificationState.scheduled.removeAll { $0.id == notification.id }
        var stored = notification
        stored.trigger = .date(fireDate)
        notificationState.scheduled.append(stored)
        completion(nil)
    }

    public func cancelLocalNotifications(ids: [String]) {
        notificationState.scheduled.removeAll { ids.contains($0.id) }
        notificationState.delivered.removeAll { ids.contains($0) }
    }

    public func pendingLocalNotifications(
        completion: @escaping @MainActor ([LocalNotification]) -> Void
    ) {
        completion(notificationState.scheduled)
    }

    public func deliveredLocalNotifications(
        completion: @escaping @MainActor ([String]) -> Void
    ) {
        completion(notificationState.delivered)
    }

    /// Moves every notification due by `now` from pending to delivered, as the
    /// OS would. / 把到 `now` 為止到期的通知由待發移到已送達，如同 OS 所做。
    public func fireDueNotifications(now: Date = Date()) {
        let due = notificationState.scheduled.filter { $0.fireDate(from: now) <= now }
        notificationState.scheduled.removeAll { $0.fireDate(from: now) <= now }
        notificationState.delivered += due.map(\.id)
    }

    /// Plays the user tapping a notification. / 模擬使用者點擊一則通知。
    public func simulateResponse(_ response: NotificationResponse) {
        notificationState.responseHandler?(response)
    }
}

/// What DummyBackend records about notifications. / DummyBackend 記錄的通知狀態。
@MainActor
public final class DummyNotificationState {
    public var authorizationStatus: NotificationAuthorizationStatus = .notDetermined
    /// What a request turns `.notDetermined` into. / 請求把 `.notDetermined` 變成什麼。
    public var answerToRequest: NotificationAuthorizationStatus = .authorized
    public var authorizationRequests = 0
    public var scheduled: [LocalNotification] = []
    public var delivered: [String] = []
    public var responseHandler: (@MainActor (NotificationResponse) -> Void)?

    public init() {}
}
