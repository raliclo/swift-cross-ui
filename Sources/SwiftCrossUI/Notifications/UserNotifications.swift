import Foundation

// The part of notifications that local notifications (``Notifications``, this
// branch) and remote push (`RemoteNotifications`, ajni-push) share: one
// permission, one way a notification looks, one way a tap comes back. A push
// that the OS shows is presented and answered exactly like a local one, so the
// backend protocol below is the one both refine.
//
// 本機通知(``Notifications``,本分支)與遠端推播(`RemoteNotifications`,ajni-push)共用的部分:
// 一個權限、一種通知外觀、一種點擊回傳方式。作業系統顯示的推播與本機通知的呈現與回應完全相同，
// 所以下面的 backend 協定由兩者共同延伸。

/// Whether the user lets this app show notifications.
///
/// Mirrors `UNAuthorizationStatus`. One value for every OS: Android's
/// `POST_NOTIFICATIONS`, Windows' per-app notification setting and the
/// freedesktop notification service all map onto it.
///
/// 使用者是否允許本 app 顯示通知。對應 `UNAuthorizationStatus`。所有 OS 共用一個值:Android 的
/// `POST_NOTIFICATIONS`、Windows 的每個 app 通知設定與 freedesktop 通知服務都對應到它。
public enum NotificationAuthorizationStatus: Sendable, Hashable, CustomStringConvertible {
    /// The user has not been asked yet. / 尚未詢問使用者。
    case notDetermined
    /// The user (or a policy) turned notifications off for this app. / 使用者(或政策)關閉了本 app 的通知。
    case denied
    /// Notifications are shown. / 會顯示通知。
    case authorized
    /// Shown quietly, without having asked (Apple's provisional authorization).
    /// 未詢問即安靜地顯示(Apple 的 provisional 授權)。
    case provisional
    /// The OS service that shows notifications is not there at run time -- for
    /// example no notification server on the D-Bus session bus. `reason` says
    /// what was looked for and not found; it is shown, never assumed.
    /// 執行期找不到顯示通知的系統服務，例如 D-Bus session bus 上沒有通知伺服器。`reason` 說明找了什麼、
    /// 沒找到;它是被觀察到的，不是假設的。
    case unavailable(reason: String)

    /// Whether a scheduled notification will be shown. / 排程的通知是否會被顯示。
    public var allowsNotifications: Bool {
        switch self {
            case .authorized, .provisional: true
            case .notDetermined, .denied, .unavailable: false
        }
    }

    public var description: String {
        switch self {
            case .notDetermined: "notDetermined"
            case .denied: "denied"
            case .authorized: "authorized"
            case .provisional: "provisional"
            case .unavailable(let reason): "unavailable(\(reason))"
        }
    }
}

/// What a notification may do when it is shown. Mirrors `UNAuthorizationOptions`.
/// Platforms without a separate switch for one of these ignore it.
///
/// 通知顯示時可以做什麼。對應 `UNAuthorizationOptions`。沒有對應開關的平台會忽略它。
public struct NotificationAuthorizationOptions: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let alert = NotificationAuthorizationOptions(rawValue: 1 << 0)
    public static let sound = NotificationAuthorizationOptions(rawValue: 1 << 1)
    public static let badge = NotificationAuthorizationOptions(rawValue: 1 << 2)
    /// Apple's provisional authorization: shown quietly without a prompt.
    /// Apple 的 provisional 授權：不詢問、安靜地顯示。
    public static let provisional = NotificationAuthorizationOptions(rawValue: 1 << 3)

    /// `[.alert, .sound, .badge]`.
    public static let `default`: NotificationAuthorizationOptions = [.alert, .sound, .badge]
}

/// What a notification shows. Mirrors the parts of `UNNotificationContent`
/// every OS can display.
///
/// 通知顯示的內容。對應 `UNNotificationContent` 中每個 OS 都能顯示的部分。
public struct NotificationContent: Sendable, Hashable {
    /// The first line. / 第一行。
    public var title: String
    /// Below the title, where the platform has a place for it (Apple's
    /// subtitle, Android's sub text); elsewhere put before the body.
    /// 標題下方(Apple 的 subtitle、Android 的 sub text);沒有位置的平台放在本文前面。
    public var subtitle: String?
    /// The text. / 本文。
    public var body: String
    /// Strings handed back unchanged in ``NotificationResponse/userInfo``.
    /// 原封不動地在 ``NotificationResponse/userInfo`` 交回的字串。
    public var userInfo: [String: String]
    /// Whether the platform's default notification sound plays.
    /// 是否播放平台預設的通知音效。
    public var playsSound: Bool

    public init(
        title: String,
        subtitle: String? = nil,
        body: String,
        userInfo: [String: String] = [:],
        playsSound: Bool = true
    ) {
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.userInfo = userInfo
        self.playsSound = playsSound
    }
}

/// The user's answer to a notification: which one, and what they did.
/// Mirrors `UNNotificationResponse`. Delivered to
/// ``View/onNotificationResponse(perform:)``.
///
/// 使用者對一則通知的回應：哪一則、做了什麼。對應 `UNNotificationResponse`,送到
/// ``View/onNotificationResponse(perform:)``。
public struct NotificationResponse: Sendable, Hashable {
    /// What the user did. / 使用者做了什麼。
    public enum Action: Sendable, Hashable {
        /// Tapped or clicked the notification (`UNNotificationDefaultActionIdentifier`).
        /// 點了通知本身。
        case open
        /// Dismissed it, where the OS reports that (`UNNotificationDismissActionIdentifier`).
        /// 關掉了它(OS 有回報時)。
        case dismiss
    }

    /// The identifier the notification was scheduled (or pushed) with.
    /// 排程(或推播)時給的識別字。
    public var notificationID: String
    /// The notification's ``NotificationContent/userInfo``.
    public var userInfo: [String: String]
    /// What the user did. / 使用者做了什麼。
    public var action: Action
    /// Whether this response launched the app (it was not running when the
    /// user tapped). / 這次回應是否啟動了 app(使用者點擊時 app 未在執行)。
    public var launchedApp: Bool

    public init(
        notificationID: String,
        userInfo: [String: String],
        action: Action = .open,
        launchedApp: Bool = false
    ) {
        self.notificationID = notificationID
        self.userInfo = userInfo
        self.action = action
        self.launchedApp = launchedApp
    }
}

/// Why a notification call failed. / 通知呼叫失敗的原因。
public struct NotificationError: Error, Sendable, Hashable, CustomStringConvertible {
    public enum Kind: Sendable, Hashable {
        /// The user has not allowed notifications. / 使用者未允許通知。
        case notAuthorized
        /// The fire date is not in the future. / 觸發時間不在未來。
        case invalidTrigger
        /// The OS refused; ``message`` holds its words. / OS 拒絕;``message`` 是它的原話。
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
    /// The notification permission and the route a tapped notification takes
    /// back into the app. Shared by ``BackendFeatures/LocalNotifications`` and
    /// remote push; a backend implements it once.
    ///
    /// Device services follow the OS, not the UI toolkit
    /// (testapp/plan/plan-android-jni.md section 6): both backends on one OS
    /// forward these to the same per-OS provider.
    ///
    /// 通知權限，以及被點擊的通知回到 app 的路徑。由 ``BackendFeatures/LocalNotifications`` 與遠端推播
    /// 共用;backend 只實作一次。裝置服務跟著 OS 而非 UI toolkit:同一 OS 上的兩個 backend 都轉給同一個
    /// per-OS provider。
    @MainActor
    public protocol UserNotifications: Core {
        /// Reports the current permission without asking.
        /// 回報目前的權限，不詢問使用者。
        func notificationAuthorizationStatus(
            completion: @escaping @MainActor (NotificationAuthorizationStatus) -> Void
        )

        /// Asks the user, where the OS asks (iOS, macOS, Android 13+), and
        /// reports the result; elsewhere reports the current permission.
        /// 在會詢問的 OS(iOS、macOS、Android 13+)上詢問使用者並回報結果；其他平台回報目前權限。
        func requestNotificationAuthorization(
            options: NotificationAuthorizationOptions,
            completion: @escaping @MainActor (NotificationAuthorizationStatus) -> Void
        )

        /// Sets where a tapped notification is delivered. Called once, when the
        /// app starts; a backend that saw a tap before this (the app was launched
        /// by one) delivers it as soon as the handler is set.
        /// 設定被點擊的通知送往何處。app 啟動時呼叫一次；若在此之前已有點擊(app 由點擊啟動),
        /// backend 在 handler 設好後立刻送出。
        func setNotificationResponseHandler(
            to action: @escaping @MainActor (NotificationResponse) -> Void
        )
    }
}

/// Where backends deliver notification responses and where
/// ``View/onNotificationResponse(perform:)`` listens. Responses that arrive
/// before any view listens -- the tap that launched the app -- are held and
/// handed to the first listener, so a cold-start tap is not lost.
///
/// Remote push delivers its taps here too.
///
/// backend 送出通知回應、``View/onNotificationResponse(perform:)`` 聆聽的地方。在任何 view 聆聽之前
/// 抵達的回應(啟動 app 的那次點擊)會被保留並交給第一個聆聽者，所以冷啟動的點擊不會遺失。遠端推播的點擊也送到這裡。
@MainActor
public enum NotificationResponses {
    private static var listeners: [UInt64: @MainActor (NotificationResponse) -> Void] = [:]
    private static var nextToken: UInt64 = 0
    private static var held: [NotificationResponse] = []
    private static var installedBackend: ObjectIdentifier?

    /// Delivers `response` to every listener, or holds it until one exists.
    /// 把 `response` 送給每個聆聽者；沒有聆聽者時先保留。
    public static func deliver(_ response: NotificationResponse) {
        guard !listeners.isEmpty else {
            held.append(response)
            return
        }
        for token in listeners.keys.sorted() {
            listeners[token]?(response)
        }
    }

    static func addListener(_ action: @escaping @MainActor (NotificationResponse) -> Void) -> UInt64 {
        nextToken += 1
        listeners[nextToken] = action
        let pending = held
        held = []
        for response in pending { action(response) }
        return nextToken
    }

    static func removeListener(_ token: UInt64) {
        listeners[token] = nil
    }

    /// Every response from the moment of the call, as an `AsyncStream`. For an
    /// app that has to finish work before it can act on a tap -- restore a login
    /// in `.task` -- when the tap is what launched it: start iterating after that
    /// work, and the tap held since launch is the first element.
    ///
    ///     .task {
    ///         await session.restore()
    ///         for await response in Notifications.responses { open(response) }
    ///     }
    ///
    /// Held responses go to the first listener, stream or
    /// ``View/onNotificationResponse(perform:)``, whichever starts first; an app
    /// that needs this ordering should not also put `.onNotificationResponse` on
    /// a view that appears before its `.task` finishes. The stream ends, and stops
    /// listening, when the task iterating it is cancelled.
    ///
    /// 從呼叫那一刻起的每個回應，以 `AsyncStream` 提供。給「必須先做完某件事(例如在 `.task` 裡恢復登入)才能處理點擊」
    /// 且該點擊正是啟動 app 的那一次的情況：在那件事之後才開始迭代，自啟動以來保留的點擊就是第一個元素。保留的回應交給
    /// 最先開始的聆聽者(stream 或 ``View/onNotificationResponse(perform:)``);需要這個順序的 app 不應同時在
    /// `.task` 完成前就出現的 view 上放 `.onNotificationResponse`。迭代它的 task 被取消時 stream 結束並停止聆聽。
    public static func stream() -> AsyncStream<NotificationResponse> {
        let (stream, continuation) = AsyncStream<NotificationResponse>.makeStream()
        let token = addListener { continuation.yield($0) }
        continuation.onTermination = { _ in
            Task { @MainActor in NotificationResponses.removeListener(token) }
        }
        return stream
    }

    /// Points `backend`'s response handler here. Called by the app at start;
    /// a second call with the same backend does nothing.
    /// 把 `backend` 的回應 handler 指到這裡。app 啟動時呼叫；同一 backend 再呼叫不做事。
    @_spi(Backends)
    public static func install(_ backend: some BaseAppBackend) {
        guard let notifying = backend as? any BackendFeatures.UserNotifications else { return }
        let id = ObjectIdentifier(notifying as AnyObject)
        guard installedBackend != id else { return }
        installedBackend = id
        notifying.setNotificationResponseHandler { response in
            NotificationResponses.deliver(response)
        }
    }
}
