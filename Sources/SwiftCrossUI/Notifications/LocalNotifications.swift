import Foundation

/// A notification the OS shows at a time, whether or not the app is in front.
/// Mirrors `UNNotificationRequest` with a calendar-free trigger.
///
/// 作業系統在某個時間顯示的通知，不論 app 是否在前景。對應 `UNNotificationRequest`,觸發條件不含行事曆。
public struct LocalNotification: Sendable, Hashable, Identifiable {
    /// When the notification is shown. / 通知何時顯示。
    public enum Trigger: Sendable, Hashable {
        /// At this moment. / 在這個時刻。
        case date(Date)
        /// This many seconds after it is scheduled. / 排程後經過這麼多秒。
        case timeInterval(TimeInterval)
    }

    /// Scheduling again with the same id replaces the earlier one, as on every
    /// OS here. / 以相同 id 再次排程會取代先前那則，各 OS 皆然。
    public var id: String
    public var content: NotificationContent
    public var trigger: Trigger

    public init(id: String, content: NotificationContent, trigger: Trigger) {
        self.id = id
        self.content = content
        self.trigger = trigger
    }

    public init(
        id: String,
        title: String,
        subtitle: String? = nil,
        body: String,
        userInfo: [String: String] = [:],
        trigger: Trigger
    ) {
        self.init(
            id: id,
            content: NotificationContent(
                title: title, subtitle: subtitle, body: body, userInfo: userInfo
            ),
            trigger: trigger
        )
    }

    /// The moment the notification fires, counting a time interval from `now`.
    /// 通知觸發的時刻;時間間隔由 `now` 起算。
    public func fireDate(from now: Date = Date()) -> Date {
        switch trigger {
            case .date(let date): date
            case .timeInterval(let interval): now.addingTimeInterval(interval)
        }
    }
}

extension BackendFeatures {
    /// Backend methods for local notifications, used by ``Notifications``.
    ///
    /// Every shipped backend implements it (CLAUDE.md); both backends on one OS
    /// forward to the same per-OS provider.
    ///
    /// 本機通知的 backend 方法，由 ``Notifications`` 使用。每個已發布的 backend 都實作它(CLAUDE.md);
    /// 同一 OS 上的兩個 backend 轉給同一個 per-OS provider。
    @MainActor
    public protocol LocalNotifications: UserNotifications {
        /// Schedules `notification` to fire at `fireDate`, replacing a pending
        /// one with the same id. Completes with `nil` once the OS has it.
        /// 排程 `notification` 於 `fireDate` 觸發，取代相同 id 的待發通知。OS 收下後以 `nil` 完成。
        func scheduleLocalNotification(
            _ notification: LocalNotification,
            fireDate: Date,
            completion: @escaping @MainActor ((any Error)?) -> Void
        )

        /// Removes pending and shown notifications with these ids.
        /// 移除這些 id 的待發與已顯示通知。
        func cancelLocalNotifications(ids: [String])

        /// The notifications scheduled and not yet fired, each with its
        /// trigger as a date. / 已排程尚未觸發的通知，trigger 皆以日期表示。
        func pendingLocalNotifications(
            completion: @escaping @MainActor ([LocalNotification]) -> Void
        )

        /// The ids of this app's notifications the OS has shown and still
        /// lists. / OS 已顯示且仍列出的本 app 通知 id。
        func deliveredLocalNotifications(
            completion: @escaping @MainActor ([String]) -> Void
        )
    }
}

/// Local notifications: ask permission, schedule, cancel, list.
/// Mirrors `UNUserNotificationCenter`. Taps arrive through
/// ``View/onNotificationResponse(perform:)``.
///
///     if await Notifications.requestAuthorization() {
///         try await Notifications.schedule(LocalNotification(
///             id: "appt-42", title: "Appointment", body: "In 30 minutes",
///             userInfo: ["appointment": "42"], trigger: .timeInterval(30 * 60)))
///     }
///
/// 本機通知：要求權限、排程、取消、列出。對應 `UNUserNotificationCenter`。點擊經由
/// ``View/onNotificationResponse(perform:)`` 送達。
@MainActor
public enum Notifications {
    nonisolated(unsafe) private static var backend: (any BackendFeatures.LocalNotifications)?
    private static var backendName = "no backend"

    /// Called by the app at start. / app 啟動時呼叫。
    @_spi(Backends)
    public static func install(_ backend: some BaseAppBackend) {
        backendName = "\(type(of: backend))"
        self.backend = backend as? any BackendFeatures.LocalNotifications
        NotificationResponses.install(backend)
    }

    private static func requireBackend() throws -> any BackendFeatures.LocalNotifications {
        guard let backend else {
            throw NotificationError(
                .platform, "\(backendName) does not implement BackendFeatures.LocalNotifications"
            )
        }
        return backend
    }

    /// The current permission, without asking. / 目前的權限，不詢問。
    public static func authorizationStatus() async -> NotificationAuthorizationStatus {
        guard let backend else {
            return .unavailable(reason: "\(backendName) does not implement local notifications")
        }
        return await withCheckedContinuation { continuation in
            backend.notificationAuthorizationStatus { continuation.resume(returning: $0) }
        }
    }

    /// Asks for permission where the OS asks, and reports the result.
    /// 在會詢問的 OS 上要求權限，並回報結果。
    public static func requestAuthorizationStatus(
        options: NotificationAuthorizationOptions = .default
    ) async -> NotificationAuthorizationStatus {
        guard let backend else {
            return .unavailable(reason: "\(backendName) does not implement local notifications")
        }
        return await withCheckedContinuation { continuation in
            backend.requestNotificationAuthorization(options: options) {
                continuation.resume(returning: $0)
            }
        }
    }

    /// Asks for permission; `true` when notifications will be shown.
    /// Mirrors `UNUserNotificationCenter.requestAuthorization(options:)`.
    /// 要求權限;會顯示通知時為 `true`。
    @discardableResult
    public static func requestAuthorization(
        options: NotificationAuthorizationOptions = .default
    ) async -> Bool {
        await requestAuthorizationStatus(options: options).allowsNotifications
    }

    /// Schedules `notification`; the OS shows it at its trigger even if the
    /// app is in the background (and, where the OS can, not running).
    /// 排程 `notification`;即使 app 在背景(OS 能做到時，甚至未執行),OS 仍會在觸發時間顯示它。
    public static func schedule(_ notification: LocalNotification) async throws {
        let backend = try requireBackend()
        let fireDate = notification.fireDate()
        guard fireDate.timeIntervalSinceNow > 0 else {
            throw NotificationError(.invalidTrigger, "fire date \(fireDate) is not in the future")
        }
        // Not shown without permission on any OS here; said, not dropped silently.
        // 這裡的每個 OS 沒有權限都不會顯示；明說，而不是悄悄丟掉。
        let status: NotificationAuthorizationStatus = await withCheckedContinuation { continuation in
            backend.notificationAuthorizationStatus { continuation.resume(returning: $0) }
        }
        guard status.allowsNotifications else {
            throw NotificationError(.notAuthorized, "notification permission is \(status)")
        }
        let error: (any Error)? = await withCheckedContinuation { continuation in
            backend.scheduleLocalNotification(notification, fireDate: fireDate) {
                continuation.resume(returning: $0)
            }
        }
        if let error { throw error }
    }

    /// Removes the pending or shown notification with this id.
    /// 移除此 id 的待發或已顯示通知。
    public static func cancel(id: String) {
        cancel(ids: [id])
    }

    /// Removes the pending or shown notifications with these ids.
    /// 移除這些 id 的待發或已顯示通知。
    public static func cancel(ids: [String]) {
        backend?.cancelLocalNotifications(ids: ids)
    }

    /// The notifications scheduled and not yet fired.
    /// 已排程、尚未觸發的通知。
    public static func pending() async -> [LocalNotification] {
        guard let backend else { return [] }
        return await withCheckedContinuation { continuation in
            backend.pendingLocalNotifications { continuation.resume(returning: $0) }
        }
    }

    /// The ids of this app's notifications the OS has shown and still lists
    /// (notification centre, status bar, action centre).
    /// OS 已顯示且仍列出的本 app 通知 id(通知中心、狀態列、控制中心)。
    public static func delivered() async -> [String] {
        guard let backend else { return [] }
        return await withCheckedContinuation { continuation in
            backend.deliveredLocalNotifications { continuation.resume(returning: $0) }
        }
    }
}
