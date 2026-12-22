#if canImport(UserNotifications)
    import Foundation
    @_spi(Backends) import SwiftCrossUI
    import UserNotifications

    /// Local notifications on iOS and macOS through `UNUserNotificationCenter`,
    /// shared by UIKitBackend, AppKitBackend and GtkBackend on macOS: device
    /// services follow the OS, not the UI toolkit
    /// (testapp/plan/plan-android-jni.md section 6).
    ///
    /// `UNUserNotificationCenter.current()` needs a bundle with an identifier;
    /// a bare executable has none and the call raises
    /// `bundleProxyForCurrentProcess is nil`. Every test app runs from one
    /// (testapp/macContainer, testapp/iosContainer), and an app without one is
    /// reported as `.unavailable` with that reason instead of crashing.
    ///
    /// 在 iOS 與 macOS 上經由 `UNUserNotificationCenter` 的本機通知，由 UIKitBackend、AppKitBackend 與
    /// macOS 上的 GtkBackend 共用：裝置服務跟著 OS,不跟 UI toolkit。`UNUserNotificationCenter.current()`
    /// 需要帶 identifier 的 bundle;裸執行檔沒有，呼叫會丟出 `bundleProxyForCurrentProcess is nil`。每支測試
    /// app 都從 bundle 執行；沒有 bundle 的 app 回報 `.unavailable` 與原因，而不是當掉。
    @MainActor
    public final class AppleUserNotificationProvider: NSObject {
        public static let shared = AppleUserNotificationProvider()

        private var handler: (@MainActor (NotificationResponse) -> Void)?
        private var held: [NotificationResponse] = []
        private var activatedAt: Date?

        /// A remote push that arrives while the app is in front (BackendFeatures.RemoteNotifications):
        /// the backend delivers it to `.onRemoteNotification` and it is not shown as a banner.
        /// 前景抵達的遠端推播：由 backend 送到 `.onRemoteNotification`,不顯示橫幅。
        public var pushInFront: (@MainActor (RemoteNotification) -> Void)?

        /// The reason `UNUserNotificationCenter` cannot be used, or `nil`.
        /// 不能使用 `UNUserNotificationCenter` 的原因，或 `nil`。
        private var unavailableReason: String? {
            guard let identifier = Bundle.main.bundleIdentifier, !identifier.isEmpty else {
                return "the app has no bundle identifier (UNUserNotificationCenter needs an app bundle)"
            }
            guard Bundle.main.bundleURL.pathExtension == "app"
                || Bundle.main.bundleURL.pathExtension == "appex"
            else {
                return "the app is not running from an .app bundle (\(Bundle.main.bundleURL.path))"
            }
            return nil
        }

        private var center: UNUserNotificationCenter? {
            unavailableReason == nil ? UNUserNotificationCenter.current() : nil
        }

        /// Becomes the center's delegate. Called as the app starts, before
        /// launch finishes, so the tap that launched the app reaches
        /// `didReceive` (Apple requires the delegate by then).
        /// 成為 center 的 delegate。app 啟動時、啟動完成前呼叫，讓啟動 app 的那次點擊能到達 `didReceive`
        /// (Apple 要求屆時已設好 delegate)。
        public func setResponseHandler(_ action: @escaping @MainActor (NotificationResponse) -> Void) {
            handler = action
            if activatedAt == nil {
                activatedAt = Date()
                center?.delegate = self
            }
            let pending = held
            held = []
            for response in pending { action(response) }
        }

        public func authorizationStatus(
            completion: @escaping @MainActor (NotificationAuthorizationStatus) -> Void
        ) {
            if let reason = unavailableReason {
                completion(.unavailable(reason: reason))
                return
            }
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                let status = Self.status(settings.authorizationStatus)
                Task { @MainActor in completion(status) }
            }
        }

        public func requestAuthorization(
            options: NotificationAuthorizationOptions,
            completion: @escaping @MainActor (NotificationAuthorizationStatus) -> Void
        ) {
            guard let center else {
                authorizationStatus(completion: completion)
                return
            }
            var unOptions: UNAuthorizationOptions = []
            if options.contains(.alert) { unOptions.insert(.alert) }
            if options.contains(.sound) { unOptions.insert(.sound) }
            if options.contains(.badge) { unOptions.insert(.badge) }
            if options.contains(.provisional) { unOptions.insert(.provisional) }
            center.requestAuthorization(options: unOptions) { _, error in
                // The OS's refusal is said, not swallowed: an unsigned or misplaced bundle
                // answers with an error here, and the status alone reads like "not asked yet".
                // OS 的拒絕要說出來而不是吞掉：未簽章或位置不對的 bundle 在這裡回錯誤，只看狀態會讀成「尚未詢問」。
                let message = error.map { "\($0)" }
                if let message {
                    try? FileHandle.standardError.write(contentsOf:
                        Data("UNUserNotificationCenter.requestAuthorization failed: \(message)\n".utf8)
                    )
                }
                Task { @MainActor in
                    AppleUserNotificationProvider.shared.authorizationStatus { status in
                        // Still "not determined" after an error means the OS would not ask at all:
                        // say so, rather than let the app wait for an answer that never comes.
                        // 出錯後仍是「未決定」表示 OS 根本不會詢問：說出來，而不是讓 app 等一個不會來的答案。
                        if let message, status == .notDetermined {
                            completion(.unavailable(reason: "UNUserNotificationCenter refused: \(message)"))
                        } else {
                            completion(status)
                        }
                    }
                }
            }
        }

        public func schedule(
            _ notification: LocalNotification,
            fireDate: Date,
            completion: @escaping @MainActor ((any Error)?) -> Void
        ) {
            guard let center else {
                completion(
                    NotificationError(.platform, unavailableReason ?? "no notification center")
                )
                return
            }
            let content = UNMutableNotificationContent()
            content.title = notification.content.title
            if let subtitle = notification.content.subtitle { content.subtitle = subtitle }
            content.body = notification.content.body
            content.userInfo = notification.content.userInfo
            if notification.content.playsSound { content.sound = .default }
            // A time interval, not a calendar trigger: calendar components drop
            // sub-second precision and a date seconds away could round into the past.
            // 用時間間隔而非行事曆 trigger:行事曆元件會丟掉秒以下的精度，幾秒後的日期可能被捨入到過去。
            let interval = max(fireDate.timeIntervalSinceNow, 0.1)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            let request = UNNotificationRequest(
                identifier: notification.id, content: content, trigger: trigger
            )
            center.add(request) { error in
                let message = error.map { "\($0)" }
                Task { @MainActor in
                    completion(message.map { NotificationError(.platform, $0) })
                }
            }
        }

        public func cancel(ids: [String]) {
            center?.removePendingNotificationRequests(withIdentifiers: ids)
            center?.removeDeliveredNotifications(withIdentifiers: ids)
        }

        public func pending(completion: @escaping @MainActor ([LocalNotification]) -> Void) {
            guard let center else {
                completion([])
                return
            }
            center.getPendingNotificationRequests { requests in
                let notifications = requests.map(Self.localNotification)
                Task { @MainActor in completion(notifications) }
            }
        }

        public func delivered(completion: @escaping @MainActor ([String]) -> Void) {
            guard let center else {
                completion([])
                return
            }
            center.getDeliveredNotifications { notifications in
                let ids = notifications.map(\.request.identifier)
                Task { @MainActor in completion(ids) }
            }
        }

        private func deliver(_ response: NotificationResponse) {
            if let handler {
                handler(response)
            } else {
                held.append(response)
            }
        }

        nonisolated static func status(
            _ status: UNAuthorizationStatus
        ) -> NotificationAuthorizationStatus {
            switch status {
                case .notDetermined: .notDetermined
                case .denied: .denied
                case .authorized: .authorized
                case .provisional: .provisional
                #if os(iOS)
                    case .ephemeral: .authorized
                #endif
                @unknown default: .authorized
            }
        }

        nonisolated static func strings(_ userInfo: [AnyHashable: Any]) -> [String: String] {
            var result: [String: String] = [:]
            for (key, value) in userInfo {
                if let key = key as? String, let value = value as? String {
                    result[key] = value
                }
            }
            return result
        }

        nonisolated static func localNotification(_ request: UNNotificationRequest) -> LocalNotification {
            let date: Date
            switch request.trigger {
                case let trigger as UNTimeIntervalNotificationTrigger:
                    date = trigger.nextTriggerDate() ?? Date()
                case let trigger as UNCalendarNotificationTrigger:
                    date = trigger.nextTriggerDate() ?? Date()
                default:
                    date = Date()
            }
            return LocalNotification(
                id: request.identifier,
                content: NotificationContent(
                    title: request.content.title,
                    subtitle: request.content.subtitle.isEmpty ? nil : request.content.subtitle,
                    body: request.content.body,
                    userInfo: strings(request.content.userInfo),
                    playsSound: request.content.sound != nil
                ),
                trigger: .date(date)
            )
        }
    }

    extension AppleUserNotificationProvider: UNUserNotificationCenterDelegate {
        /// Shown while the app is in front too, as a banner -- by default iOS and
        /// macOS show nothing for a foreground app, and a reminder that only
        /// appears once the user leaves the app is not one.
        /// app 在前景時也以橫幅顯示——iOS 與 macOS 預設對前景 app 什麼都不顯示，而只在使用者離開 app 後
        /// 才出現的提醒不算提醒。
        public nonisolated func userNotificationCenter(
            _ center: UNUserNotificationCenter,
            willPresent notification: UNNotification,
            withCompletionHandler completionHandler:
                @escaping @Sendable (UNNotificationPresentationOptions) -> Void
        ) {
            // A push in front goes to .onRemoteNotification through the backend, not to a banner.
            // 前景推播經 backend 送到 .onRemoteNotification,不顯示橫幅。
            guard notification.request.trigger is UNPushNotificationTrigger else {
                completionHandler([.banner, .list, .sound])
                return
            }
            let push = RemoteNotification(
                apnsUserInfo: notification.request.content.userInfo, id: notification.request.identifier
            )
            Task { @MainActor in
                if let pushInFront = AppleUserNotificationProvider.shared.pushInFront {
                    pushInFront(push)
                    completionHandler([])
                } else {
                    completionHandler([.banner, .list, .sound])
                }
            }
        }

        public nonisolated func userNotificationCenter(
            _ center: UNUserNotificationCenter,
            didReceive response: UNNotificationResponse,
            withCompletionHandler completionHandler: @escaping @Sendable () -> Void
        ) {
            let id = response.notification.request.identifier
            let userInfo = Self.strings(response.notification.request.content.userInfo)
            let action: NotificationResponse.Action =
                response.actionIdentifier == UNNotificationDismissActionIdentifier
                ? .dismiss : .open
            Task { @MainActor in
                let provider = AppleUserNotificationProvider.shared
                // A tap within the first seconds after start, before the
                // response handler had anything to deliver, launched the app.
                // 啟動後頭幾秒內的點擊，代表是它啟動了 app。
                let launched = (provider.activatedAt.map { Date().timeIntervalSince($0) < 5 }) ?? true
                provider.deliver(
                    NotificationResponse(
                        notificationID: id, userInfo: userInfo, action: action,
                        launchedApp: launched
                    )
                )
                completionHandler()
            }
        }
    }
#endif
