import CGtk
import Foundation
import Gtk
import NotificationProviders
@_spi(Backends) import SwiftCrossUI

/// `BackendFeatures.LocalNotifications` for GtkBackend. Device services follow
/// the OS, not the UI toolkit (testapp/plan/plan-android-jni.md section 6), so
/// on macOS this is `AppleUserNotificationProvider` (as AppKitBackend), on
/// Windows `WindowsToastNotificationProvider` (as WinUIBackend), and on Linux,
/// where GTK is the only backend, `LinuxNotificationProvider` below.
///
/// GtkBackend 的 `BackendFeatures.LocalNotifications`。裝置服務跟著 OS,不跟 UI toolkit:macOS 上是
/// `AppleUserNotificationProvider`(與 AppKitBackend 相同),Windows 上是 `WindowsToastNotificationProvider`
/// (與 WinUIBackend 相同),Linux 上 GTK 是唯一的 backend,用下方的 `LinuxNotificationProvider`。
extension GtkBackend: BackendFeatures.LocalNotifications {
    public func notificationAuthorizationStatus(
        completion: @escaping @MainActor (NotificationAuthorizationStatus) -> Void
    ) {
        #if canImport(UserNotifications)
            AppleUserNotificationProvider.shared.authorizationStatus(completion: completion)
        #elseif os(Windows)
            WindowsToastNotificationProvider.shared.authorizationStatus(completion: completion)
        #else
            linuxNotifications.authorizationStatus(completion: completion)
        #endif
    }

    public func requestNotificationAuthorization(
        options: NotificationAuthorizationOptions,
        completion: @escaping @MainActor (NotificationAuthorizationStatus) -> Void
    ) {
        #if canImport(UserNotifications)
            AppleUserNotificationProvider.shared.requestAuthorization(
                options: options, completion: completion
            )
        #elseif os(Windows)
            WindowsToastNotificationProvider.shared.requestAuthorization(
                options: options, completion: completion
            )
        #else
            linuxNotifications.authorizationStatus(completion: completion)
        #endif
    }

    public func setNotificationResponseHandler(
        to action: @escaping @MainActor (NotificationResponse) -> Void
    ) {
        #if canImport(UserNotifications)
            AppleUserNotificationProvider.shared.setResponseHandler(action)
        #elseif os(Windows)
            WindowsToastNotificationProvider.shared.setResponseHandler(action) { [self] work in
                runInMainThread(action: work)
            }
        #else
            linuxNotifications.setResponseHandler(action)
        #endif
    }

    public func scheduleLocalNotification(
        _ notification: LocalNotification,
        fireDate: Date,
        completion: @escaping @MainActor ((any Swift.Error)?) -> Void
    ) {
        #if canImport(UserNotifications)
            AppleUserNotificationProvider.shared.schedule(
                notification, fireDate: fireDate, completion: completion
            )
        #elseif os(Windows)
            WindowsToastNotificationProvider.shared.schedule(
                notification, fireDate: fireDate, completion: completion
            )
        #else
            linuxNotifications.schedule(notification, fireDate: fireDate, completion: completion)
        #endif
    }

    public func cancelLocalNotifications(ids: [String]) {
        #if canImport(UserNotifications)
            AppleUserNotificationProvider.shared.cancel(ids: ids)
        #elseif os(Windows)
            WindowsToastNotificationProvider.shared.cancel(ids: ids)
        #else
            linuxNotifications.cancel(ids: ids)
        #endif
    }

    public func pendingLocalNotifications(
        completion: @escaping @MainActor ([LocalNotification]) -> Void
    ) {
        #if canImport(UserNotifications)
            AppleUserNotificationProvider.shared.pending(completion: completion)
        #elseif os(Windows)
            WindowsToastNotificationProvider.shared.pending(completion: completion)
        #else
            completion(linuxNotifications.pending())
        #endif
    }

    public func deliveredLocalNotifications(
        completion: @escaping @MainActor ([String]) -> Void
    ) {
        #if canImport(UserNotifications)
            AppleUserNotificationProvider.shared.delivered(completion: completion)
        #elseif os(Windows)
            WindowsToastNotificationProvider.shared.delivered(completion: completion)
        #else
            completion(linuxNotifications.delivered)
        #endif
    }

    #if !canImport(UserNotifications) && !os(Windows)
        var linuxNotifications: LinuxNotificationProvider {
            LinuxNotificationProvider.shared(for: gtkApp)
        }
    #endif

    /// Whether `url` is a notification activation (`scui-notification://`),
    /// which the not-running path below launches the app with; such a URL is a
    /// notification response, not an `onOpenURL` URL.
    /// `url` 是否為通知啟動(`scui-notification://`);下方「app 未執行」的路徑以它啟動 app。這種 URL 是通知回應，
    /// 不是 `onOpenURL` 的 URL。
    func handleNotificationURL(_ url: URL) -> Bool {
        #if !canImport(UserNotifications) && !os(Windows)
            return linuxNotifications.handleActivationURL(url)
        #else
            return false
        #endif
    }
}

#if !canImport(UserNotifications) && !os(Windows)
    /// Local notifications on Linux.
    ///
    /// **Shown through `GNotification`** (`g_application_send_notification`),
    /// which GLib routes to whichever service the session has: the
    /// notification portal inside a sandbox, `org.gtk.Notifications` (GNOME
    /// Shell), or `org.freedesktop.Notifications` (every other desktop's
    /// notification server). A click comes back as the GApplication action
    /// `app.scui-notification-response` with the notification's payload. GLib
    /// needs the application id the app registered on the bus; GtkBackend
    /// always has one (`SCUI_GTK_APP_ID`, the app's identifier, or the default).
    ///
    /// **Scheduling.** No Linux notification interface takes a time: the
    /// freedesktop specification, `org.gtk.Notifications` and the portal all
    /// show at once. So:
    ///
    /// - While the app runs, its own GLib timer posts the notification on time.
    /// - For when it is not running, a transient systemd user timer
    ///   (`systemd-run --user --on-active=`) is armed as well. When it fires it
    ///   asks the bus whether the app's id has an owner; if it has, the app's
    ///   own timer is the one that shows it and the unit exits. If not, the unit
    ///   shows the notification with `notify-send --wait` and, when the user
    ///   clicks it, starts the app with `scui-notification://open?p=<payload>`,
    ///   which arrives as a response with `launchedApp == true`. Without
    ///   `notify-send --wait` (libnotify before 0.7.10) it shows the notification
    ///   with `gdbus` and the click cannot start the app. Transient timers do not
    ///   survive a reboot; that is the limit of what a desktop session offers
    ///   without a resident daemon, and it is logged once when no systemd user
    ///   manager is reachable.
    ///
    /// Pending notifications are kept in `$XDG_DATA_HOME/<app id>/scui-notifications.json`
    /// so `pending()` and the in-app timers survive a restart.
    ///
    /// Linux 上的本機通知。**經由 `GNotification` 顯示**,GLib 會送到 session 現有的服務：沙箱內的通知 portal、
    /// `org.gtk.Notifications`(GNOME Shell)或 `org.freedesktop.Notifications`(其他桌面的通知伺服器)。點擊以
    /// GApplication 動作 `app.scui-notification-response` 帶著 payload 回來。**排程**:Linux 沒有任何通知介面接受時間，
    /// 所以 app 執行時由它自己的 GLib 計時器準時送出；為了 app 未執行的情況，另外設一個 systemd user 的暫時計時器。
    /// 計時器觸發時先問 bus app 的 id 是否有擁有者：有，就由 app 自己的計時器顯示，unit 直接結束；沒有，unit 以
    /// `notify-send --wait` 顯示，使用者點擊時以 `scui-notification://open?p=<payload>` 啟動 app,成為
    /// `launchedApp == true` 的回應。沒有 `notify-send --wait` 時改用 `gdbus` 顯示，點擊無法啟動 app。暫時計時器
    /// 不會跨重開機——這是桌面 session 在沒有常駐 daemon 時能提供的極限；找不到 systemd user manager 時記錄一次。
    @MainActor
    final class LinuxNotificationProvider {
        private static var instance: LinuxNotificationProvider?

        static func shared(for app: Application) -> LinuxNotificationProvider {
            if let instance { return instance }
            let provider = LinuxNotificationProvider(app: app)
            instance = provider
            return provider
        }

        private let app: Application
        private var handler: (@MainActor (NotificationResponse) -> Void)?
        private var held: [NotificationResponse] = []
        private var store: [Stored] = []
        private var timers: [String: guint] = [:]
        private(set) var delivered: [String] = []
        private var actionInstalled = false
        private var loaded = false
        private var systemdWarningShown = false

        struct Stored: Codable {
            var id: String
            var title: String
            var subtitle: String?
            var body: String
            var userInfo: [String: String]
            var playsSound: Bool
            var fireDate: Date
            var systemdUnit: String?
        }

        struct Payload: Codable {
            var id: String
            var userInfo: [String: String]
        }

        private init(app: Application) {
            self.app = app
        }

        private var applicationPointer: UnsafeMutablePointer<GApplication> {
            UnsafeMutablePointer<GApplication>(OpaquePointer(app.gobjectPointer))
        }

        var applicationID: String {
            g_application_get_application_id(applicationPointer).map { String(cString: $0) }
                ?? "com.example.SwiftCrossUIApp"
        }

        private var storeURL: URL {
            let environment = ProcessInfo.processInfo.environment
            let base =
                environment["XDG_DATA_HOME"].map { URL(fileURLWithPath: $0) }
                ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".local/share")
            return base.appendingPathComponent(applicationID)
                .appendingPathComponent("scui-notifications.json")
        }

        // MARK: Responses / 回應

        func setResponseHandler(_ action: @escaping @MainActor (NotificationResponse) -> Void) {
            handler = action
            // The action and the timers need the registered application, so
            // they wait for the main loop. / 動作與計時器需要已註冊的 application,所以等主迴圈開始。
            GtkBackend.runInMainThread(afterMilliseconds: 0) { [self] in
                installAction()
                loadStore()
            }
            let pending = held
            held = []
            for response in pending { action(response) }
        }

        private func deliver(_ response: NotificationResponse) {
            if let handler {
                handler(response)
            } else {
                held.append(response)
            }
        }

        private final class ActionBox {
            let action: @MainActor (String) -> Void
            init(_ action: @escaping @MainActor (String) -> Void) { self.action = action }
        }

        private func installAction() {
            guard !actionInstalled else { return }
            actionInstalled = true
            let type = g_variant_type_new("s")
            let action = g_simple_action_new("scui-notification-response", type)
            g_variant_type_free(type)
            let box = ActionBox { [weak self] json in self?.activated(json: json, launched: false) }
            let callback:
                @convention(c) (
                    UnsafeMutableRawPointer?, OpaquePointer?, UnsafeMutableRawPointer?
                ) -> Void = { _, parameter, data in
                    guard let data, let parameter else { return }
                    let json = String(cString: g_variant_get_string(parameter, nil))
                    let box = Unmanaged<ActionBox>.fromOpaque(data).takeUnretainedValue()
                    MainActor.assumeIsolated { box.action(json) }
                }
            g_signal_connect_data(
                UnsafeMutableRawPointer(action), "activate",
                unsafeBitCast(callback, to: GCallback.self),
                Unmanaged.passRetained(box).toOpaque(), nil, GConnectFlags(rawValue: 0)
            )
            g_action_map_add_action(OpaquePointer(applicationPointer), action)
        }

        private func activated(json: String, launched: Bool) {
            guard let payload = try? JSONDecoder().decode(Payload.self, from: Data(json.utf8))
            else { return }
            delivered.removeAll { $0 == payload.id }
            deliver(
                NotificationResponse(
                    notificationID: payload.id, userInfo: payload.userInfo, action: .open,
                    launchedApp: launched
                )
            )
        }

        func handleActivationURL(_ url: URL) -> Bool {
            guard url.scheme == "scui-notification" else { return false }
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            if let json = components?.queryItems?.first(where: { $0.name == "p" })?.value {
                activated(json: json, launched: true)
            }
            return true
        }

        // MARK: Permission / 權限

        /// Authorized when a notification service is on the session bus (or
        /// can be started there by D-Bus activation); there is no per-app
        /// prompt on Linux. `.unavailable` names what was looked for.
        /// session bus 上有通知服務(或能經 D-Bus activation 啟動)時為 authorized;Linux 沒有逐 app 的詢問。
        /// `.unavailable` 會說出找了什麼。
        func authorizationStatus(
            completion: @escaping @MainActor (NotificationAuthorizationStatus) -> Void
        ) {
            let names =
                FileManager.default.fileExists(atPath: "/.flatpak-info")
                ? ["org.freedesktop.portal.Desktop"]
                : ["org.freedesktop.Notifications", "org.gtk.Notifications"]
            guard let connection = g_bus_get_sync(G_BUS_TYPE_SESSION, nil, nil) else {
                completion(.unavailable(reason: "no D-Bus session bus (DBUS_SESSION_BUS_ADDRESS)"))
                return
            }
            defer { g_object_unref(UnsafeMutableRawPointer(connection)) }
            let owned = names.filter { Self.nameHasOwner(connection, $0) }
            let activatable = Self.activatableNames(connection)
            if !owned.isEmpty || names.contains(where: activatable.contains) {
                completion(.authorized)
            } else {
                completion(
                    .unavailable(
                        reason:
                            "no notification service on the session bus (\(names.joined(separator: ", ")) neither owned nor activatable)"
                    )
                )
            }
        }

        private static func call(
            _ connection: OpaquePointer, _ method: String, _ argument: OpaquePointer?
        ) -> OpaquePointer? {
            g_dbus_connection_call_sync(
                connection, "org.freedesktop.DBus", "/org/freedesktop/DBus",
                "org.freedesktop.DBus", method, argument, nil, GDBusCallFlags(rawValue: 0), 2000, nil,
                nil
            )
        }

        private static func nameHasOwner(_ connection: OpaquePointer, _ name: String) -> Bool {
            let argument = g_variant_new_tuple(
                [g_variant_new_string(name)].map { Optional($0) }, 1
            )
            guard let reply = call(connection, "NameHasOwner", argument) else { return false }
            defer { g_variant_unref(reply) }
            let child = g_variant_get_child_value(reply, 0)
            defer { g_variant_unref(child) }
            return g_variant_get_boolean(child) != 0
        }

        private static func activatableNames(_ connection: OpaquePointer) -> Set<String> {
            guard let reply = call(connection, "ListActivatableNames", nil) else { return [] }
            defer { g_variant_unref(reply) }
            let array = g_variant_get_child_value(reply, 0)
            defer { g_variant_unref(array) }
            var names: Set<String> = []
            for index in 0..<g_variant_n_children(array) {
                let item = g_variant_get_child_value(array, index)
                names.insert(String(cString: g_variant_get_string(item, nil)))
                g_variant_unref(item)
            }
            return names
        }

        // MARK: Scheduling / 排程

        func schedule(
            _ notification: LocalNotification,
            fireDate: Date,
            completion: @escaping @MainActor ((any Error)?) -> Void
        ) {
            installAction()
            loadStore()
            cancel(ids: [notification.id])
            var stored = Stored(
                id: notification.id, title: notification.content.title,
                subtitle: notification.content.subtitle, body: notification.content.body,
                userInfo: notification.content.userInfo,
                playsSound: notification.content.playsSound, fireDate: fireDate, systemdUnit: nil
            )
            stored.systemdUnit = armSystemdTimer(for: stored)
            store.append(stored)
            arm(stored)
            saveStore()
            completion(nil)
        }

        func cancel(ids: [String]) {
            loadStore()
            for id in ids {
                if let timer = timers.removeValue(forKey: id) { g_source_remove(timer) }
                for entry in store where entry.id == id {
                    if let unit = entry.systemdUnit {
                        Self.run(["systemctl", "--user", "stop", "\(unit).timer"])
                    }
                }
                store.removeAll { $0.id == id }
                if delivered.contains(id) {
                    g_application_withdraw_notification(applicationPointer, id)
                    delivered.removeAll { $0 == id }
                }
            }
            saveStore()
        }

        func pending() -> [LocalNotification] {
            loadStore()
            return store.map { entry in
                LocalNotification(
                    id: entry.id,
                    content: NotificationContent(
                        title: entry.title, subtitle: entry.subtitle, body: entry.body,
                        userInfo: entry.userInfo, playsSound: entry.playsSound
                    ),
                    trigger: .date(entry.fireDate)
                )
            }
        }

        private func arm(_ entry: Stored) {
            let milliseconds = max(0, Int(entry.fireDate.timeIntervalSinceNow * 1000))
            let id = entry.id
            let box = TimerBox { [weak self] in self?.fire(id: id) }
            let timer = g_timeout_add_full(
                0, guint(min(milliseconds, Int(UInt32.max))),
                { data in
                    guard let data else { return 0 }
                    let box = Unmanaged<TimerBox>.fromOpaque(data).takeUnretainedValue()
                    MainActor.assumeIsolated { box.action() }
                    return 0
                },
                Unmanaged.passRetained(box).toOpaque(),
                { data in
                    guard let data else { return }
                    Unmanaged<TimerBox>.fromOpaque(data).release()
                }
            )
            timers[id] = timer
        }

        private final class TimerBox {
            let action: @MainActor () -> Void
            init(_ action: @escaping @MainActor () -> Void) { self.action = action }
        }

        private func fire(id: String) {
            timers[id] = nil
            guard let entry = store.first(where: { $0.id == id }) else { return }
            store.removeAll { $0.id == id }
            saveStore()
            post(entry)
        }

        private func post(_ entry: Stored) {
            let notification = g_notification_new(entry.title)
            let body = [entry.subtitle, entry.body].compactMap { $0 }.joined(separator: "\n")
            g_notification_set_body(notification, body)
            g_notification_set_priority(notification, G_NOTIFICATION_PRIORITY_HIGH)
            let payload = Payload(id: entry.id, userInfo: entry.userInfo)
            let json =
                (try? JSONEncoder().encode(payload)).flatMap { String(data: $0, encoding: .utf8) }
                ?? "{}"
            g_notification_set_default_action_and_target_value(
                notification, "app.scui-notification-response", g_variant_new_string(json)
            )
            g_application_send_notification(applicationPointer, entry.id, notification)
            g_object_unref(UnsafeMutableRawPointer(notification))
            delivered.removeAll { $0 == entry.id }
            delivered.append(entry.id)
            logger.notice(
                "notification posted",
                metadata: ["id": "\(entry.id)", "app": "\(applicationID)"]
            )
        }

        // MARK: Store / 儲存

        private func loadStore() {
            guard !loaded else { return }
            loaded = true
            guard let data = try? Data(contentsOf: storeURL),
                let entries = try? JSONDecoder().decode([Stored].self, from: data)
            else { return }
            let now = Date()
            for entry in entries {
                if entry.fireDate > now {
                    store.append(entry)
                    arm(entry)
                } else if entry.systemdUnit == nil {
                    // Due while the app was not running and nothing else could
                    // show it: shown now, late, rather than never.
                    // app 未執行時到期，且沒有別的東西能顯示它：現在顯示(遲到),而不是永遠不顯示。
                    post(entry)
                }
            }
            saveStore()
        }

        private func saveStore() {
            do {
                try FileManager.default.createDirectory(
                    at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true
                )
                try JSONEncoder().encode(store).write(to: storeURL, options: .atomic)
            } catch {
                logger.warning(
                    "could not save pending notifications",
                    metadata: ["path": "\(storeURL.path)", "error": "\(error)"]
                )
            }
        }

        // MARK: systemd (not running) / systemd(未執行時)

        /// The script a timer runs. Data arrives as positional arguments, never
        /// inside the script text. / 計時器執行的腳本。資料以位置參數傳入，從不嵌進腳本文字。
        static let timerScript = """
            app_id="$1" name="$2" title="$3" body="$4" exe="$5" url="$6"
            if gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
                --method org.freedesktop.DBus.NameHasOwner "$app_id" 2>/dev/null | grep -q true; then
                exit 0
            fi
            if notify-send --help 2>&1 | grep -q -- --wait; then
                answer="$(notify-send --app-name="$name" --wait --action=default=Open -- "$title" "$body")"
                [ "$answer" = default ] && exec "$exe" "$url"
                exit 0
            fi
            exec gdbus call --session --dest org.freedesktop.Notifications \
                --object-path /org/freedesktop/Notifications \
                --method org.freedesktop.Notifications.Notify "$name" 0 "" "$title" "$body" "[]" "{}" -1
            """

        private func armSystemdTimer(for entry: Stored) -> String? {
            guard Self.run(["systemctl", "--user", "show-environment"]) == 0 else {
                if !systemdWarningShown {
                    systemdWarningShown = true
                    logger.notice(
                        """
                        no systemd user manager reachable: notifications are shown on time \
                        only while the app runs
                        """
                    )
                }
                return nil
            }
            let unit = "scui-notify-\(Self.hash(applicationID))-\(Self.hash(entry.id))"
            let payload = Payload(id: entry.id, userInfo: entry.userInfo)
            let json =
                (try? JSONEncoder().encode(payload)).flatMap { String(data: $0, encoding: .utf8) }
                ?? "{}"
            var components = URLComponents()
            components.scheme = "scui-notification"
            components.host = "open"
            components.queryItems = [URLQueryItem(name: "p", value: json)]
            let seconds = max(1, Int(entry.fireDate.timeIntervalSinceNow.rounded(.up)))
            let executable = URL(fileURLWithPath: "/proc/self/exe").resolvingSymlinksInPath().path
            let body = [entry.subtitle, entry.body].compactMap { $0 }.joined(separator: "\n")
            let status = Self.run([
                "systemd-run", "--user", "--quiet", "--collect", "--unit=\(unit)",
                "--on-active=\(seconds)s", "--timer-property=AccuracySec=1s",
                "/bin/sh", "-c", Self.timerScript, "scui-notify", applicationID,
                ProcessInfo.processInfo.processName, entry.title, body, executable,
                components.url?.absoluteString ?? "",
            ])
            return status == 0 ? unit : nil
        }

        @discardableResult
        static func run(_ arguments: [String]) -> Int32 {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
                process.waitUntilExit()
                return process.terminationStatus
            } catch {
                return -1
            }
        }

        static func hash(_ text: String) -> String {
            var hash: UInt64 = 0xcbf2_9ce4_8422_2325
            for byte in text.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 0x0000_0100_0000_01b3
            }
            return String(hash, radix: 16)
        }
    }
#endif
