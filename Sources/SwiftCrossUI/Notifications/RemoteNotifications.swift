import Foundation

// Remote push: register with the OS's push service, hand the token to the
// app's server, receive pushes. A push the OS shows is presented and tapped
// like a local notification (UserNotifications.swift), so taps come back
// through ``NotificationResponses`` and ``View/onNotificationResponse(perform:)``;
// only registration and foreground delivery are new here.
// testapp/plan/plan-android-jni.md section 6.1, branch ajni-push, P138.
//
// 遠端推播：向作業系統的推播服務註冊、把 token 交給 app 的伺服器、接收推播。OS 顯示的推播與本機通知的
// 呈現與點擊方式相同(UserNotifications.swift),所以點擊經由 ``NotificationResponses`` 與
// ``View/onNotificationResponse(perform:)`` 回來；這裡新增的只有註冊與前景遞送。

/// What the app's server needs to send this device a push: which service, and
/// the address within it. Mirrors the `deviceToken` of
/// `application(_:didRegisterForRemoteNotificationsWithDeviceToken:)`, widened
/// to the other services.
///
/// app 的伺服器要推播給這台裝置所需的資訊：哪個服務，以及在該服務中的位址。對應
/// `didRegisterForRemoteNotificationsWithDeviceToken` 的 `deviceToken`,擴充到其他服務。
public struct PushToken: Sendable, Hashable, CustomStringConvertible {
    /// The push service the token belongs to. / token 所屬的推播服務。
    public enum Kind: String, Sendable, Hashable, CaseIterable {
        /// Apple Push Notification service (iOS, macOS). `value` is the
        /// device token as lowercase hex, the form APNs' HTTP/2 API takes.
        /// Apple 推播服務。`value` 是小寫十六進位的裝置 token,即 APNs HTTP/2 API 所收的形式。
        case apns
        /// Firebase Cloud Messaging (Android with Google Play services).
        /// `value` is the registration token.
        /// Firebase 雲端訊息(具 Google Play 服務的 Android)。`value` 是註冊 token。
        case fcm
        /// Windows Push Notification Services. `value` is the channel URI the
        /// server POSTs to; it expires (``PushToken/expiration``).
        /// Windows 推播服務。`value` 是伺服器 POST 的 channel URI,會過期(``PushToken/expiration``)。
        case wns
        /// UnifiedPush (Android without Play services, Linux). `value` is the
        /// endpoint URL the server POSTs to (RFC 8030); ``PushToken/provider``
        /// names the distributor that holds it.
        /// UnifiedPush(無 Play 服務的 Android、Linux)。`value` 是伺服器 POST 的端點 URL(RFC 8030);
        /// ``PushToken/provider`` 是持有它的 distributor。
        case unifiedPush
    }

    public var kind: Kind
    /// The token or endpoint, exactly as the server must use it.
    /// token 或端點，正是伺服器必須使用的樣子。
    public var value: String
    /// Who issued it within the service where that varies: the UnifiedPush
    /// distributor's package or D-Bus name, the FCM sender id.
    /// 服務內由誰發出(會變動時):UnifiedPush distributor 的套件名或 D-Bus 名稱、FCM sender id。
    public var provider: String?
    /// When the token stops working, where the service says (WNS channels
    /// last 30 days). / token 何時失效(服務有說明時;WNS channel 為 30 天)。
    public var expiration: Date?

    public init(kind: Kind, value: String, provider: String? = nil, expiration: Date? = nil) {
        self.kind = kind
        self.value = value
        self.provider = provider
        self.expiration = expiration
    }

    /// An endpoint URL, for the services whose token is one (WNS, UnifiedPush).
    /// 端點 URL(token 本身就是 URL 的服務:WNS、UnifiedPush)。
    public var endpoint: URL? {
        switch kind {
            case .wns, .unifiedPush: URL(string: value)
            case .apns, .fcm: nil
        }
    }

    /// An APNs device token as the lowercase hex APNs expects.
    /// APNs 裝置 token 轉成 APNs 要的小寫十六進位。
    public static func apns(deviceToken: Data) -> PushToken {
        PushToken(kind: .apns, value: deviceToken.map { String(format: "%02x", $0) }.joined())
    }

    public var description: String {
        var text = "\(kind.rawValue):\(value)"
        if let provider { text += " (\(provider))" }
        return text
    }
}

/// A push that reached the app while it was in front. Mirrors the `userInfo`
/// of `application(_:didReceiveRemoteNotification:fetchCompletionHandler:)`,
/// with the visible part lifted out.
///
/// app 在前景時收到的推播。對應 `didReceiveRemoteNotification` 的 `userInfo`,並把可見的部分取出。
public struct RemoteNotification: Sendable, Hashable {
    /// The service's id for the message where it has one (`apns-id`, the FCM
    /// message id, the UnifiedPush message id), else one made on arrival.
    /// 服務給的訊息 id(`apns-id`、FCM message id、UnifiedPush message id);沒有時於抵達時產生。
    public var id: String
    /// The service that delivered it. / 遞送它的服務。
    public var service: PushToken.Kind
    /// What the OS would show, when the push carries a title or body (APNs
    /// `aps.alert`, FCM `notification`, or top-level `title`/`body`).
    /// OS 會顯示的內容(推播帶有標題或本文時:APNs `aps.alert`、FCM `notification`、或最上層 `title`/`body`)。
    public var content: NotificationContent?
    /// The app's own keys: every top-level string value except the service's
    /// (`aps`, `notification`), and FCM's `data` map.
    /// app 自己的鍵：除了服務自己的(`aps`、`notification`)之外的每個最上層字串值，以及 FCM 的 `data`。
    public var data: [String: String]
    /// The payload as it arrived: JSON text for APNs and FCM, the message
    /// bytes as UTF-8 for UnifiedPush and WNS raw notifications.
    /// 抵達時的原始內容:APNs 與 FCM 是 JSON 文字,UnifiedPush 與 WNS raw 通知是訊息位元組(UTF-8)。
    public var rawPayload: String

    public init(
        id: String,
        service: PushToken.Kind,
        content: NotificationContent?,
        data: [String: String],
        rawPayload: String
    ) {
        self.id = id
        self.service = service
        self.content = content
        self.data = data
        self.rawPayload = rawPayload
    }

    /// Reads a payload in any of the shapes the services use: APNs (`aps`
    /// with `alert`), FCM (`notification` and `data`), or a flat JSON object
    /// with `title` and `body` (the convention for UnifiedPush and WNS raw
    /// messages here). A body that is not a JSON object becomes the content's
    /// body. Shared by every backend so a push looks the same everywhere.
    ///
    /// 讀取各服務所用的任一種形狀:APNs(`aps` 含 `alert`)、FCM(`notification` 與 `data`),或帶
    /// `title` 與 `body` 的扁平 JSON 物件(本專案 UnifiedPush 與 WNS raw 訊息的慣例)。不是 JSON 物件的內容
    /// 成為本文。所有 backend 共用，讓推播在各處看起來一樣。
    public init(payload: String, service: PushToken.Kind, id: String? = nil) {
        var title: String?
        var subtitle: String?
        var body: String?
        var data: [String: String] = [:]
        var messageID = id

        if let bytes = payload.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any]
        {
            for (key, value) in object {
                switch key {
                    case "aps":
                        guard let aps = value as? [String: Any] else { break }
                        if let alert = aps["alert"] as? String {
                            body = alert
                        } else if let alert = aps["alert"] as? [String: Any] {
                            title = alert["title"] as? String
                            subtitle = alert["subtitle"] as? String
                            body = alert["body"] as? String
                        }
                    case "notification":
                        guard let notification = value as? [String: Any] else { break }
                        title = notification["title"] as? String ?? title
                        body = notification["body"] as? String ?? body
                    case "data":
                        if let map = value as? [String: Any] {
                            for (dataKey, dataValue) in map {
                                data[dataKey] = Self.string(dataValue)
                            }
                        } else if let text = Self.string(value) {
                            data[key] = text
                        }
                    case "title":
                        title = Self.string(value)
                    case "subtitle":
                        subtitle = Self.string(value)
                    case "body", "message":
                        body = Self.string(value)
                    case "id", "apns-id", "message_id", "google.message_id":
                        messageID = messageID ?? Self.string(value)
                        data[key] = Self.string(value)
                    default:
                        if let text = Self.string(value) { data[key] = text }
                }
            }
        } else if !payload.isEmpty {
            body = payload
        }

        self.id = messageID ?? UUID().uuidString
        self.service = service
        if title != nil || body != nil {
            self.content = NotificationContent(
                title: title ?? "", subtitle: subtitle, body: body ?? "", userInfo: data
            )
        } else {
            self.content = nil
        }
        self.data = data
        self.rawPayload = payload
    }

    /// Reads an APNs `userInfo` dictionary (from the app delegate or a
    /// `UNNotification`). / 讀取 APNs 的 `userInfo` 字典(來自 app delegate 或 `UNNotification`)。
    public init(apnsUserInfo userInfo: [AnyHashable: Any], id: String? = nil) {
        var object: [String: Any] = [:]
        for (key, value) in userInfo {
            if let key = key as? String { object[key] = value }
        }
        let text: String
        if JSONSerialization.isValidJSONObject(object),
            let bytes = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
            let json = String(data: bytes, encoding: .utf8)
        {
            text = json
        } else {
            text = "\(object)"
        }
        self.init(payload: text, service: .apns, id: id)
    }

    private static func string(_ value: Any) -> String? {
        switch value {
            case let text as String: text
            case let number as NSNumber: number.stringValue
            default: nil
        }
    }
}

/// Why registering for push failed. / 推播註冊失敗的原因。
public struct PushRegistrationError: Error, Sendable, Hashable, CustomStringConvertible {
    public enum Kind: Sendable, Hashable {
        /// The device has no push service this app can use -- no Play services
        /// and no UnifiedPush distributor installed, no distributor on the
        /// session bus. ``message`` says what was looked for. Observed, never
        /// assumed (CLAUDE.md).
        /// 裝置上沒有本 app 能用的推播服務——沒有 Play 服務也沒裝 UnifiedPush distributor、session bus 上
        /// 沒有 distributor。``message`` 說明找了什麼。是觀察到的，不是假設的(CLAUDE.md)。
        case serviceUnavailable
        /// The service is there but the app is not set up for it: no
        /// `aps-environment` entitlement, no Firebase config, no WNS
        /// registration (Azure app id) or package identity. ``message`` names
        /// what the app must supply.
        /// 服務存在但 app 沒有為它設定：沒有 `aps-environment` entitlement、沒有 Firebase 設定、沒有 WNS
        /// 註冊(Azure app id)或套件身分。``message`` 指出 app 必須提供什麼。
        case notConfigured
        /// The service or OS refused; ``message`` holds its words.
        /// 服務或 OS 拒絕;``message`` 是它的原話。
        case platform
    }

    public var kind: Kind
    public var message: String

    public init(_ kind: Kind, _ message: String) {
        self.kind = kind
        self.message = message
    }

    public var description: String { "\(kind): \(message)" }
}

extension BackendFeatures {
    /// Backend methods for remote push, used by ``RemoteNotifications``.
    /// Refines ``BackendFeatures/UserNotifications``: a push the OS shows is
    /// permitted, shown and tapped like a local notification, and its taps go
    /// through ``BackendFeatures/UserNotifications/setNotificationResponseHandler(to:)``.
    ///
    /// Every shipped backend implements it (CLAUDE.md). Device services follow
    /// the OS, not the UI toolkit (plan-android-jni.md section 6): APNs on
    /// macOS whether the UI is AppKit or GTK, WNS on Windows whether it is
    /// WinUI or GTK.
    ///
    /// 遠端推播的 backend 方法，由 ``RemoteNotifications`` 使用。延伸 ``BackendFeatures/UserNotifications``:
    /// OS 顯示的推播與本機通知同樣取得權限、顯示、被點擊，點擊經由 `setNotificationResponseHandler(to:)`
    /// 回來。每個已發布的 backend 都實作它(CLAUDE.md)。裝置服務跟著 OS 而非 UI toolkit:macOS 上不論
    /// AppKit 或 GTK 都是 APNs,Windows 上不論 WinUI 或 GTK 都是 WNS。
    @MainActor
    public protocol RemoteNotifications: UserNotifications {
        /// Registers with the push service and completes with the token, or
        /// with a ``PushRegistrationError``. `preferred` picks a service where
        /// the device has more than one (Android: FCM or UnifiedPush); `nil`
        /// lets the backend choose (FCM when the app is configured for it and
        /// Play services is present, else UnifiedPush). A backend whose OS has
        /// one service ignores it.
        ///
        /// 向推播服務註冊，以 token 或 ``PushRegistrationError`` 完成。裝置有多個服務時由 `preferred` 選擇
        /// (Android:FCM 或 UnifiedPush);`nil` 由 backend 決定(app 已設定 FCM 且有 Play 服務時用 FCM,
        /// 否則 UnifiedPush)。只有一種服務的 OS 忽略它。
        func registerForRemoteNotifications(
            preferred: PushToken.Kind?,
            completion: @escaping @MainActor (Result<PushToken, PushRegistrationError>) -> Void
        )

        /// Stops pushes to the current token; the server's copy stops working.
        /// 停止送往目前 token 的推播；伺服器手上的那份隨之失效。
        func unregisterForRemoteNotifications()

        /// Sets where a push that arrives while the app is in front goes.
        /// Called once, when the app starts. While the app is in the
        /// background the OS (or, for UnifiedPush and WNS raw messages, the
        /// backend through its notification provider) shows the push instead.
        /// 設定 app 在前景時抵達的推播送往何處。app 啟動時呼叫一次。app 在背景時改由 OS(UnifiedPush 與
        /// WNS raw 訊息則由 backend 經其通知 provider)顯示推播。
        func setRemoteNotificationHandler(
            to action: @escaping @MainActor (RemoteNotification) -> Void
        )
    }
}

/// What an app supplies to the push services that need more than the OS
/// gives: the parts a developer account or a server registration produces.
/// APNs needs none here (its `aps-environment` entitlement is in the signature);
/// FCM reads the app's Firebase config on Android (google-services.json,
/// testapp/androidContainer); WNS needs this.
///
/// app 提供給推播服務、而 OS 本身不給的設定：開發者帳號或伺服器註冊產生的部分。APNs 這裡不需要(其
/// `aps-environment` entitlement 在簽章裡);FCM 在 Android 上讀 app 的 Firebase 設定(google-services.json);
/// WNS 需要這裡的值。
public struct RemoteNotificationsConfiguration: Sendable, Hashable {
    /// The application (client) id of the Microsoft Entra (Azure AD) app
    /// registered for WNS: `PushNotificationManager.CreateChannelAsync(remoteId)`.
    /// An unpackaged Windows app gets no channel without it. `SCUI_WNS_REMOTE_ID`
    /// in the environment is read when this is `nil`.
    /// 為 WNS 註冊的 Microsoft Entra(Azure AD)app 的 application (client) id。unpackaged Windows app
    /// 沒有它就拿不到 channel。為 `nil` 時讀環境變數 `SCUI_WNS_REMOTE_ID`。
    public var wnsRemoteID: UUID?

    public init(wnsRemoteID: UUID? = nil) {
        self.wnsRemoteID = wnsRemoteID
    }
}

/// Remote push: register for a token, unregister. Pushes that arrive while the
/// app is in front go to ``View/onRemoteNotification(perform:)``; taps on
/// pushes the OS showed go to ``View/onNotificationResponse(perform:)``.
/// Mirrors `UIApplication.registerForRemoteNotifications()` and its delegate
/// callbacks.
///
///     let token = try await RemoteNotifications.register()
///     try await myServer.store(token.kind.rawValue, token.value)
///
/// 遠端推播：註冊取得 token、取消註冊。app 在前景時抵達的推播送到 ``View/onRemoteNotification(perform:)``;
/// OS 顯示的推播被點擊時送到 ``View/onNotificationResponse(perform:)``。對應
/// `UIApplication.registerForRemoteNotifications()` 及其 delegate 回呼。
@MainActor
public enum RemoteNotifications {
    nonisolated(unsafe) private static var backend: (any BackendFeatures.RemoteNotifications)?
    private static var backendName = "no backend"
    private static var listeners: [UInt64: @MainActor (RemoteNotification) -> Void] = [:]
    private static var nextToken: UInt64 = 0
    private static var held: [RemoteNotification] = []

    /// The last token registration produced, if any. / 最近一次註冊得到的 token(若有)。
    public private(set) static var currentToken: PushToken?

    /// What the app supplies for services that need it. Set before
    /// ``register(preferring:)``. / app 為需要的服務提供的設定。在 ``register(preferring:)`` 之前設定。
    public static var configuration = RemoteNotificationsConfiguration()

    /// Called by the app at start. / app 啟動時呼叫。
    @_spi(Backends)
    public static func install(_ backend: some BaseAppBackend) {
        backendName = "\(type(of: backend))"
        guard let pushing = backend as? any BackendFeatures.RemoteNotifications else { return }
        self.backend = pushing
        pushing.setRemoteNotificationHandler { notification in
            RemoteNotifications.deliver(notification)
        }
    }

    /// Registers with the OS's push service and returns the token to send to
    /// the app's server. Call it at every launch: services rotate tokens, and
    /// the server should keep the newest. Throws ``PushRegistrationError``.
    ///
    /// Asking for notification permission is separate
    /// (``Notifications/requestAuthorization(options:)``): a token arrives
    /// without it, but the OS will not show pushes until the user allows them.
    ///
    /// 向 OS 的推播服務註冊，回傳要交給 app 伺服器的 token。每次啟動都呼叫：服務會輪替 token,伺服器應保留最新的。
    /// 拋出 ``PushRegistrationError``。通知權限另外要求(``Notifications/requestAuthorization(options:)``):
    /// 沒有權限也拿得到 token,但使用者允許前 OS 不會顯示推播。
    public static func register(preferring preferred: PushToken.Kind? = nil) async throws -> PushToken {
        guard let backend else {
            throw PushRegistrationError(
                .platform, "\(backendName) does not implement BackendFeatures.RemoteNotifications"
            )
        }
        let result: Result<PushToken, PushRegistrationError> = await withCheckedContinuation {
            continuation in
            backend.registerForRemoteNotifications(preferred: preferred) {
                continuation.resume(returning: $0)
            }
        }
        let token = try result.get()
        currentToken = token
        return token
    }

    /// Stops pushes to the current token. / 停止送往目前 token 的推播。
    public static func unregister() {
        backend?.unregisterForRemoteNotifications()
        currentToken = nil
    }

    /// Delivers a foreground push to every listener, or holds it until one
    /// exists. Backends call this through the handler they were given.
    /// 把前景推播送給每個聆聽者；沒有聆聽者時先保留。backend 經由收到的 handler 呼叫它。
    public static func deliver(_ notification: RemoteNotification) {
        guard !listeners.isEmpty else {
            held.append(notification)
            return
        }
        for token in listeners.keys.sorted() {
            listeners[token]?(notification)
        }
    }

    static func addListener(_ action: @escaping @MainActor (RemoteNotification) -> Void) -> UInt64 {
        nextToken += 1
        listeners[nextToken] = action
        let pending = held
        held = []
        for notification in pending { action(notification) }
        return nextToken
    }

    static func removeListener(_ token: UInt64) {
        listeners[token] = nil
    }
}
