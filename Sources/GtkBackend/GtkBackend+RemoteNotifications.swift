import CGtk
import Foundation
import Gtk
import GtkCHelpers
@_spi(Backends) import SwiftCrossUI

#if os(macOS)
    import AppKit
    import ObjectiveC
    import NotificationProviders
#endif
#if os(Windows)
    import WindowsPush
#endif

/// Remote push for GtkBackend. Device services follow the OS, not the UI
/// toolkit (testapp/plan/plan-android-jni.md section 6), so the service is the
/// one each OS has:
///
/// - **Linux**: UnifiedPush over D-Bus (gtk_unifiedpush.c). Linux has no push
///   service of its own; a distributor such as KUnifiedPush owns a name
///   beginning `org.unifiedpush.Distributor.` on the session bus and keeps the
///   connection to a push server (ntfy, Gotify, NextPush, autopush). The app
///   exports org.unifiedpush.Connector2/1 under its GApplication id and calls
///   Register; the endpoint arrives through NewEndpoint. With no distributor
///   on the bus, registration fails with `.serviceUnavailable` naming what was
///   looked for. A message that arrives while no window of the app is active
///   is shown with GNotification; its default action comes back as a
///   notification response.
/// - **macOS**: APNs, as AppKitBackend. GTK installs its own NSApplication
///   delegate, so the three `application(_:...RemoteNotifications...)`
///   methods are added to that delegate's class at run time.
/// - **Windows**: WNS through the Windows App SDK `PushNotificationManager`,
///   the provider WinUIBackend uses too (WindowsPush).
///
/// GtkBackend 的遠端推播。裝置服務跟著 OS 而非 UI toolkit,所以用各 OS 自己的服務:
/// - **Linux**:經 D-Bus 的 UnifiedPush。Linux 沒有自己的推播服務;KUnifiedPush 之類的 distributor 在
///   session bus 上擁有 `org.unifiedpush.Distributor.` 開頭的名稱，並維持與推播伺服器的連線。app 以
///   GApplication id 匯出 Connector2/1 並呼叫 Register,端點經 NewEndpoint 送來。bus 上沒有 distributor 時，
///   註冊以 `.serviceUnavailable` 失敗並說明找了什麼。app 沒有任何視窗在前景時抵達的訊息以 GNotification 顯示，
///   其預設動作以通知回應的形式回來。
/// - **macOS**:APNs,與 AppKitBackend 相同。GTK 裝了自己的 NSApplication delegate,所以三個推播方法在執行期
///   加到該 delegate 的類別上。
/// - **Windows**:經 Windows App SDK `PushNotificationManager` 的 WNS,與 WinUIBackend 共用 provider。
extension GtkBackend: BackendFeatures.RemoteNotifications {
    public func registerForRemoteNotifications(
        preferred: PushToken.Kind?,
        completion: @escaping @MainActor (Result<PushToken, PushRegistrationError>) -> Void
    ) {
        #if os(macOS)
            GtkApplePush.register(completion: completion)
        #elseif os(Windows)
            WindowsPushNotifications.shared.register(completion: completion)
        #else
            GtkUnifiedPush.shared.register(
                application: gApplication, completion: completion
            )
        #endif
    }

    public func unregisterForRemoteNotifications() {
        #if os(macOS)
            NSApplication.shared.unregisterForRemoteNotifications()
        #elseif os(Windows)
            WindowsPushNotifications.shared.unregister()
        #else
            GtkUnifiedPush.shared.unregister(application: gApplication)
        #endif
    }

    public func setRemoteNotificationHandler(
        to action: @escaping @MainActor (RemoteNotification) -> Void
    ) {
        #if os(macOS)
            GtkApplePush.handler = action
            AppleUserNotificationProvider.shared.pushInFront = { notification in
                guard !GtkApplePush.isRepeat(notification) else { return }
                action(notification)
            }
        #elseif os(Windows)
            // runInMainThread is nonisolated: the push arrives on a thread-pool thread.
            // runInMainThread 是 nonisolated 的：推播在 thread pool 執行緒上抵達。
            nonisolated(unsafe) let backend = self
            WindowsPushNotifications.shared.setHandler(action) { work in
                backend.runInMainThread(action: work)
            }
        #else
            GtkUnifiedPush.shared.handler = action
            GtkUnifiedPush.shared.application = gApplication
        #endif
    }

    var gApplication: UnsafeMutablePointer<GApplication> {
        UnsafeMutablePointer(OpaquePointer(gtkApp.gobjectPointer))
    }
}

#if os(macOS)
    /// APNs under GTK on macOS. / macOS 上 GTK 的 APNs。
    @MainActor
    enum GtkApplePush {
        static let waiters = PushRegistrationWaiters(service: "APNs")
        static var handler: (@MainActor (RemoteNotification) -> Void)?
        /// The last push delivered: a push in front can reach both the app delegate and willPresent.
        /// 最後送出的推播：前景推播可能同時到達 app delegate 與 willPresent。
        private static var lastDelivered: (payload: String, at: Date)?

        /// Whether this push was just delivered; records it otherwise. / 是否剛送過；否則記下。
        static func isRepeat(_ notification: RemoteNotification) -> Bool {
            if let last = lastDelivered, last.payload == notification.rawPayload,
                Date().timeIntervalSince(last.at) < 5
            {
                return true
            }
            lastDelivered = (notification.rawPayload, Date())
            return false
        }

        private static var installed = false
        /// Holds the delegate made here when GTK had none. / GTK 沒有 delegate 時，保存這裡建立的那個。
        private static var fallbackDelegate: NSObject?

        static func register(
            completion: @escaping @MainActor (Result<PushToken, PushRegistrationError>) -> Void
        ) {
            installDelegateMethods()
            if waiters.add(completion) {
                NSApplication.shared.registerForRemoteNotifications()
            }
        }

        /// Adds the APNs callbacks to the class of GTK's NSApplication delegate
        /// (GdkMacosApplicationDelegate or gtkapplication-quartz's), and sets
        /// the delegate again so AppKit asks it afresh what it responds to.
        /// 把 APNs 回呼加到 GTK 的 NSApplication delegate 類別上，並重新設定 delegate,讓 AppKit 重新詢問它回應哪些方法。
        private static func installDelegateMethods() {
            guard !installed else { return }
            installed = true
            let delegate: NSObject
            if let existing = NSApplication.shared.delegate as? NSObject {
                delegate = existing
            } else {
                let made = NSObject()
                fallbackDelegate = made
                delegate = made
            }
            guard let delegateClass = object_getClass(delegate) else { return }

            let didRegister: @convention(block) (AnyObject, NSApplication, NSData) -> Void = {
                _, _, token in
                MainActor.assumeIsolated {
                    GtkApplePush.waiters.finish(.success(.apns(deviceToken: token as Data)))
                }
            }
            let didFail: @convention(block) (AnyObject, NSApplication, NSError) -> Void = {
                _, _, error in
                MainActor.assumeIsolated {
                    GtkApplePush.waiters.finish(
                        .failure(PushRegistrationWaiters.appleRegistrationError(error))
                    )
                }
            }
            let didReceive: @convention(block) (AnyObject, NSApplication, NSDictionary) -> Void = {
                _, _, userInfo in
                MainActor.assumeIsolated {
                    guard NSApplication.shared.isActive else { return }
                    let notification = RemoteNotification(
                        apnsUserInfo: userInfo as? [AnyHashable: Any] ?? [:]
                    )
                    guard !GtkApplePush.isRepeat(notification) else { return }
                    if let handler = GtkApplePush.handler {
                        handler(notification)
                    } else {
                        RemoteNotifications.deliver(notification)
                    }
                }
            }
            let methods: [(String, AnyObject)] = [
                ("application:didRegisterForRemoteNotificationsWithDeviceToken:", didRegister as AnyObject),
                ("application:didFailToRegisterForRemoteNotificationsWithError:", didFail as AnyObject),
                ("application:didReceiveRemoteNotification:", didReceive as AnyObject),
            ]
            for (selector, block) in methods {
                let implementation = imp_implementationWithBlock(block)
                let name = NSSelectorFromString(selector)
                if !class_addMethod(delegateClass, name, implementation, "v@:@@") {
                    class_replaceMethod(delegateClass, name, implementation, "v@:@@")
                }
            }
            NSApplication.shared.delegate = nil
            NSApplication.shared.delegate = delegate as? NSApplicationDelegate
        }
    }
#endif

#if !os(macOS) && !os(Windows)
    /// The UnifiedPush connector state for this process: the connection token
    /// (kept across launches, as the spec asks, so the distributor returns the
    /// same endpoint), the distributor in use, and the registration waiting
    /// for NewEndpoint.
    ///
    /// 本行程的 UnifiedPush 連接端狀態：連線 token(依規格跨啟動保留，讓 distributor 回傳同一個端點)、使用中的
    /// distributor,以及等待 NewEndpoint 的註冊。
    @MainActor
    final class GtkUnifiedPush {
        static let shared = GtkUnifiedPush()

        let waiters = PushRegistrationWaiters(service: "the UnifiedPush distributor", timeout: 90)
        var handler: (@MainActor (RemoteNotification) -> Void)?
        var application: UnsafeMutablePointer<GApplication>?
        private var distributor: String?
        private let defaults = UserDefaults.standard

        private func key(_ name: String, _ appID: String) -> String {
            "scui.unifiedpush.\(appID).\(name)"
        }

        func register(
            application: UnsafeMutablePointer<GApplication>,
            completion: @escaping @MainActor (Result<PushToken, PushRegistrationError>) -> Void
        ) {
            self.application = application
            guard waiters.add(completion) else { return }

            guard let connection = g_application_get_dbus_connection(application) else {
                waiters.finish(
                    .failure(
                        PushRegistrationError(
                            .serviceUnavailable,
                            "UnifiedPush: the app is not on a D-Bus session bus "
                                + "(g_application_get_dbus_connection returned NULL; "
                                + "DBUS_SESSION_BUS_ADDRESS=\(ProcessInfo.processInfo.environment["DBUS_SESSION_BUS_ADDRESS"] ?? "unset"))"
                        )
                    )
                )
                return
            }
            guard let idPointer = g_application_get_application_id(application) else {
                waiters.finish(
                    .failure(PushRegistrationError(.notConfigured, "UnifiedPush: the app has no application id"))
                )
                return
            }
            let appID = String(cString: idPointer)

            var message: UnsafeMutablePointer<gchar>?
            guard scui_unifiedpush_export_connector(connection, gtkUnifiedPushHandler, &message) != 0
            else {
                waiters.finish(.failure(PushRegistrationError(.platform, "UnifiedPush: \(Self.take(message))")))
                return
            }
            scui_unifiedpush_install_open_action(application, gtkUnifiedPushOpened)

            let preferred =
                ProcessInfo.processInfo.environment["UNIFIEDPUSH_DISTRIBUTOR"]
                ?? defaults.string(forKey: key("distributor", appID))
            guard let found = scui_unifiedpush_find_distributor(connection, preferred, &message) else {
                waiters.finish(
                    .failure(PushRegistrationError(.serviceUnavailable, "UnifiedPush: \(Self.take(message))"))
                )
                return
            }
            let distributor = String(cString: found)
            g_free(found)
            self.distributor = distributor
            defaults.set(distributor, forKey: key("distributor", appID))

            let token = defaults.string(forKey: key("token", appID)) ?? UUID().uuidString
            defaults.set(token, forKey: key("token", appID))
            print("[UnifiedPush] Register with \(distributor) as \(appID)")
            scui_unifiedpush_register(
                connection, distributor, appID, token, "\(appID) notifications",
                gtkUnifiedPushRegistered
            )
        }

        func unregister(application: UnsafeMutablePointer<GApplication>) {
            guard let connection = g_application_get_dbus_connection(application),
                let idPointer = g_application_get_application_id(application)
            else { return }
            let appID = String(cString: idPointer)
            guard let distributor = distributor ?? defaults.string(forKey: key("distributor", appID)),
                let token = defaults.string(forKey: key("token", appID))
            else { return }
            scui_unifiedpush_unregister(connection, distributor, token)
            defaults.removeObject(forKey: key("token", appID))
        }

        /// The token this app registered with, to ignore calls for others.
        /// 本 app 註冊用的 token,用來忽略其他 token 的呼叫。
        private var currentToken: String? {
            guard let application, let idPointer = g_application_get_application_id(application)
            else { return nil }
            return defaults.string(forKey: key("token", String(cString: idPointer)))
        }

        func registered(succeeded: Bool, reason: String, version: Int32) {
            print("[UnifiedPush] Register answered (Distributor\(version)): \(reason)")
            guard !succeeded else { return }  // The endpoint follows in NewEndpoint. / 端點隨後經 NewEndpoint 送來。
            let kind: PushRegistrationError.Kind =
                reason == "ACTION_REQUIRED" || reason == "VAPID_REQUIRED" || reason == "UNAUTHORIZED"
                ? .notConfigured : .platform
            waiters.finish(
                .failure(PushRegistrationError(kind, "UnifiedPush: \(distributor ?? "the distributor") answered \(reason)"))
            )
        }

        func received(event: Int32, token: String, text: String, bytes: Data) {
            guard token == currentToken else {
                print("[UnifiedPush] ignored a call for another token")
                return
            }
            switch Int(event) {
                case SCUI_UP_NEW_ENDPOINT:
                    waiters.finish(
                        .success(PushToken(kind: .unifiedPush, value: text, provider: distributor))
                    )
                case SCUI_UP_MESSAGE:
                    let payload = String(decoding: bytes, as: UTF8.self)
                    let notification = RemoteNotification(
                        payload: payload, service: .unifiedPush, id: text.isEmpty ? nil : text
                    )
                    deliverOrShow(notification)
                case SCUI_UP_UNREGISTERED:
                    print("[UnifiedPush] unregistered by the distributor")
                default:
                    break
            }
        }

        /// In front: to `.onRemoteNotification`. Otherwise shown, as the OS
        /// shows an APNs or FCM push. / 在前景：送到 `.onRemoteNotification`。否則顯示，如同 OS 顯示 APNs 或 FCM 推播。
        private func deliverOrShow(_ notification: RemoteNotification) {
            if let application, Self.isInFront(application) {
                if let handler {
                    handler(notification)
                } else {
                    RemoteNotifications.deliver(notification)
                }
                return
            }
            guard let application else { return }
            let content = notification.content
            let target = Self.encodeTarget(notification)
            scui_unifiedpush_show_notification(
                application, notification.id, content?.title ?? "", content?.body ?? notification.rawPayload,
                target
            )
        }

        static func isInFront(_ application: UnsafeMutablePointer<GApplication>) -> Bool {
            let gtkApplication = UnsafeMutablePointer<GtkApplication>(OpaquePointer(application))
            guard let window = gtk_application_get_active_window(gtkApplication) else { return false }
            return gtk_window_is_active(window) != 0
        }

        /// The tapped notification's id and data, carried in the action's parameter.
        /// 被點擊通知的 id 與資料，放在動作參數裡。
        static func encodeTarget(_ notification: RemoteNotification) -> String {
            var object = notification.data
            object["scui.push.id"] = notification.id
            guard let bytes = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
            else { return "{}" }
            return String(decoding: bytes, as: UTF8.self)
        }

        static func opened(target: String) {
            var data = (try? JSONSerialization.jsonObject(with: Data(target.utf8))) as? [String: String] ?? [:]
            let id = data.removeValue(forKey: "scui.push.id") ?? ""
            NotificationResponses.deliver(NotificationResponse(notificationID: id, userInfo: data))
        }

        static func take(_ message: UnsafeMutablePointer<gchar>?) -> String {
            guard let message else { return "unknown error" }
            defer { g_free(message) }
            return String(cString: message)
        }
    }

    private let gtkUnifiedPushHandler: ScuiUnifiedPushHandler = { event, token, text, bytes, length in
        let token = token.map { String(cString: $0) } ?? ""
        let text = text.map { String(cString: $0) } ?? ""
        let data = bytes.map { Data(bytes: $0, count: Int(length)) } ?? Data()
        MainActor.assumeIsolated {
            GtkUnifiedPush.shared.received(event: event, token: token, text: text, bytes: data)
        }
    }

    private let gtkUnifiedPushRegistered: ScuiUnifiedPushRegistered = { succeeded, reason, version in
        let reason = reason.map { String(cString: $0) } ?? ""
        MainActor.assumeIsolated {
            GtkUnifiedPush.shared.registered(succeeded: succeeded != 0, reason: reason, version: version)
        }
    }

    private let gtkUnifiedPushOpened: ScuiUnifiedPushOpened = { target in
        let target = target.map { String(cString: $0) } ?? "{}"
        MainActor.assumeIsolated {
            GtkUnifiedPush.opened(target: target)
        }
    }
#endif
