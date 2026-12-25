import Foundation

/// Where an activity the app advertises can be taken over from.
/// app 所公布的活動能在哪裡被接手。
public enum UserActivityReach: Equatable, Sendable {
    /// The system itself offers it on the user's other devices.
    /// 系統自己在使用者的其他裝置上提供它。
    case otherDevices
    /// Nothing on the other device offers it; the user sends it there from this
    /// one, with a ``ShareLink`` of ``UserActivity/link``. `devices` are the ones in reach now.
    /// 另一台裝置上沒有東西會提供它；由使用者從這一台送過去，使用 ``UserActivity/link`` 的 ``ShareLink``。`devices` 是目前連得到的裝置。
    case sentByUser(devices: [String])
    /// Only this device's own history, search or assistant has it.
    /// 只有這台裝置自己的歷史紀錄、搜尋或助理有它。
    case thisDevice
}

/// What the system did with an activity. 系統對活動做了什麼。
public enum UserActivityStatus: Equatable, Sendable, CustomStringConvertible {
    /// The app advertises none of this type. app 沒有公布這種類型的活動。
    case inactive
    /// The system took it. `report` is what it was asked and what it answered;
    /// `requests` counts how often it has asked for the activity's content since;
    /// `elsewhere` says, unless the reach is ``UserActivityReach/otherDevices``, what keeps it on this one.
    /// 系統收下了它。`report` 是對它的要求與它的回答;`requests` 是此後它索取活動內容的次數;`elsewhere` 在範圍不是
    /// ``UserActivityReach/otherDevices`` 時說明是什麼讓它留在這台裝置上。
    case advertised(
        reach: UserActivityReach, report: DeviceServiceReport, requests: Int,
        elsewhere: DeviceServiceReport?)
    /// This device has no service for it, and what it answered when asked.
    /// 這台裝置沒有對應的服務，以及詢問時它的回答。
    case unavailable(DeviceServiceReport)
    /// The service refused it, or the app has not declared what it needs.
    /// 服務拒絕了它，或 app 沒有宣告所需的項目。
    case failed(DeviceServiceReport)

    public var description: String {
        switch self {
            case .inactive: return "inactive"
            case .advertised(let reach, let report, let requests, let elsewhere):
                let place =
                    switch reach {
                        case .otherDevices: "offered on the user's other devices"
                        case .sentByUser(let devices): "sent by the user to \(devices.joined(separator: ", "))"
                        case .thisDevice: "on this device only"
                    }
                return "\(place) -- \(report); asked for \(requests) times"
                    + (elsewhere.map { "; other devices: \($0)" } ?? "")
            case .unavailable(let report): return "unavailable -- \(report)"
            case .failed(let report): return "failed -- \(report)"
        }
    }
}

/// The app's activities: the scheme their links use, what became of the ones it
/// advertises, and the way in for the ones it is to continue.
/// app 的活動：連結所用的 scheme、所公布之活動的狀況，以及要繼續之活動的入口。
@MainActor
public enum UserActivities {
    /// The URL scheme the app is registered for, used by ``UserActivity/link``.
    /// Set it once, in the app's `init`. Apple's systems and Android 37 hand activities
    /// over without it; Windows needs it, and every system needs it for a link.
    ///
    /// On Apple's systems it starts as the first scheme in the Info.plist.
    ///
    /// app 所登記的 URL scheme,供 ``UserActivity/link`` 使用。在 app 的 `init` 設定一次。Apple 系統與 Android 37 不需要它就能交接活動；
    /// Windows 需要它，而連結在每個系統上都需要它。在 Apple 系統上，初始值為 Info.plist 中的第一個 scheme。
    public static var linkScheme: String? = {
        #if canImport(ObjectiveC)
            let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]]
            return types?.lazy.compactMap { ($0["CFBundleURLSchemes"] as? [String])?.first }.first
        #else
            return nil
        #endif
    }()

    /// What the system did with the app's activity of `activityType`.
    /// 系統對 app 中 `activityType` 類型的活動做了什麼。
    public static func status(of activityType: String) -> UserActivityStatus {
        statuses[activityType] ?? .inactive
    }

    /// The activity of `activityType` the app advertises now, as it would be handed over.
    /// app 目前公布的 `activityType` 活動，內容與交接時相同。
    public static func advertised(_ activityType: String) -> UserActivity? {
        guard let activity = current[activityType] else { return nil }
        activity.refresh?()
        return activity
    }

    /// Continues `activity` in this app, as if it had come from outside. For an app
    /// that has a way of its own to bring one, such as its server.
    /// 在這個 app 中繼續 `activity`,如同它來自外部。供自有管道(例如自己的伺服器)送來活動的 app 使用。
    public static func continueActivity(_ activity: UserActivity) {
        receive(activity)
    }

    // MARK: Advertising / 公布

    private static var statuses: [String: UserActivityStatus] = [:]
    private static var current: [String: UserActivity] = [:]

    static func setAdvertised(_ activity: UserActivity) {
        current[activity.activityType] = activity
    }

    static func setWithdrawn(_ activity: UserActivity) {
        guard current[activity.activityType] === activity else { return }
        current[activity.activityType] = nil
        statuses[activity.activityType] = nil
    }

    /// Called by a backend with what the system said. An answer for an activity already
    /// withdrawn is dropped. 由 backend 以系統的說法呼叫。已撤回之活動的回答會被丟棄。
    @_spi(Backends) public static func report(_ status: UserActivityStatus, for activity: UserActivity) {
        guard current[activity.activityType] === activity else { return }
        guard statuses[activity.activityType] != status else { return }
        statuses[activity.activityType] = status
        logger.info("user activity \(activity.activityType): \(status)")
    }

    /// Called by a backend when the system asks for the activity's content: brings the
    /// content up to date and counts the request. `call` replaces the report's call.
    /// 系統索取活動內容時由 backend 呼叫：更新內容並計數。
    @_spi(Backends) public static func requested(_ activity: UserActivity, by call: String) {
        activity.refresh?()
        guard case .advertised(let reach, let report, let requests, let elsewhere) = statuses[activity.activityType]
        else { return }
        self.report(
            .advertised(reach: reach, report: report, requests: requests + 1, elsewhere: elsewhere), for: activity)
        logger.info("user activity \(activity.activityType): the system asked for it, \(call)")
    }

    // MARK: Continuing / 繼續

    private static var listeners: [UInt64: (type: String, action: @MainActor (UserActivity) -> Void)] = [:]
    private static var nextToken: UInt64 = 0
    private static var held: [UserActivity] = []

    static func addListener(
        for type: String, _ action: @escaping @MainActor (UserActivity) -> Void
    ) -> UInt64 {
        installContinuation?()
        installContinuation = nil
        nextToken += 1
        listeners[nextToken] = (type, action)
        let waiting = held.filter { $0.activityType == type }
        held.removeAll { $0.activityType == type }
        for activity in waiting { deliver(activity) }
        return nextToken
    }

    static func removeListener(_ token: UInt64) {
        listeners[token] = nil
    }

    private static func deliver(_ activity: UserActivity) {
        if let expirationDate = activity.expirationDate, expirationDate < Date() {
            logger.warning("user activity \(activity.activityType) expired at \(expirationDate); not continued")
            return
        }
        for token in listeners.keys.sorted() {
            guard let listener = listeners[token], listener.type == activity.activityType else { continue }
            listener.action(activity)
        }
    }

    private static func hasListener(for type: String) -> Bool {
        listeners.values.contains { $0.type == type }
    }

    /// Called by a backend with an activity from the system. One that no view waits for yet
    /// is held until one does: the activity that launched the app comes before its views.
    ///
    /// - Parameter openURL: Where a web page goes when no view continues it, which is
    ///   what an app without ``View/onContinueUserActivity(_:perform:)`` expects of a universal link.
    ///
    /// backend 以來自系統的活動呼叫。還沒有 view 等待的活動會保留到有為止：啟動 app 的活動比它的 view 更早到達。`openURL` 是沒有 view 繼續網頁時的
    /// 去處，沒有使用 ``View/onContinueUserActivity(_:perform:)`` 的 app 對 universal link 的預期正是如此。
    @_spi(Backends) public static func receive(
        _ activity: UserActivity, openURL: (@MainActor (URL) -> Void)? = nil
    ) {
        if hasListener(for: activity.activityType) {
            deliver(activity)
        } else if let openURL, let url = activity.webpageURL,
            activity.activityType == UserActivity.browsingWebType || listeners.isEmpty
        {
            openURL(url)
        } else {
            logger.info("user activity \(activity.activityType) waits for a view that continues it")
            // The newest of a type: the last thing the user asked for. / 每種類型只留最新的一個：使用者最後一次的要求。
            held.removeAll { $0.activityType == activity.activityType }
            held.append(activity)
        }
    }

    /// The way in for every URL the app is opened with. Returns whether it was an activity;
    /// otherwise it is ``View/onOpenURL(perform:)``'s.
    /// app 被開啟時所帶的每個 URL 的入口。回傳它是否為活動；否則交給 ``View/onOpenURL(perform:)``。
    @_spi(Backends) public static func receive(url: URL) -> Bool {
        if UserActivityContent.isLink(url) {
            guard let activity = UserActivity(link: url) else {
                logger.warning("not a readable user activity: \(url.absoluteString)")
                return true
            }
            receive(activity)
            return true
        }
        guard url.scheme == "https" || url.scheme == "http", hasListener(for: UserActivity.browsingWebType)
        else { return false }
        let activity = UserActivity(activityType: UserActivity.browsingWebType)
        activity.webpageURL = url
        deliver(activity)
        return true
    }

    /// Called with the first view that continues something, so an app without one asks the
    /// system nothing. 隨第一個會繼續活動的 view 呼叫，所以沒有這種 view 的 app 不會對系統提出任何要求。
    private static var installContinuation: (@MainActor () -> Void)?

    static func install(_ backend: some BaseAppBackend) {
        guard let backend = backend as? any BackendFeatures.UserActivities else { return }
        installContinuation = {
            backend.installUserActivityContinuation()
        }
    }
}

extension BackendFeatures {
    /// The operating system's service for what the user is doing, used by
    /// ``View/userActivity(_:isActive:_:)`` and ``View/onContinueUserActivity(_:perform:)``.
    /// The service follows the operating system, not the UI toolkit; all five shipped backends
    /// implement it (CLAUDE.md).
    /// 作業系統對於「使用者正在做什麼」的服務，由 ``View/userActivity(_:isActive:_:)`` 與 ``View/onContinueUserActivity(_:perform:)`` 使用。服務跟著
    /// 作業系統，不跟 UI toolkit;已發布的五個 backend 全部實作(CLAUDE.md)。
    @MainActor
    public protocol UserActivities: Core {
        /// Gives `activity` to the system, or gives it again after its content changed.
        /// The outcome goes to ``SwiftCrossUI/UserActivities/report(_:for:)``.
        /// 把 `activity` 交給系統，或在內容改變後再交一次。結果送到 ``SwiftCrossUI/UserActivities/report(_:for:)``。
        func advertiseUserActivity(_ activity: UserActivity, window: Window?)

        /// Takes it back: the user left it. 收回它：使用者已離開。
        func withdrawUserActivity(_ activity: UserActivity, window: Window?)

        /// Called once, with the first view that continues an activity: sends what the system asks the app to continue to
        /// ``SwiftCrossUI/UserActivities/receive(_:openURL:)``. Links need nothing here; they are URLs.
        /// 隨第一個會繼續活動的 view 呼叫一次：把系統要求 app 繼續的活動送到 ``SwiftCrossUI/UserActivities/receive(_:openURL:)``。連結不需要處理，它們是 URL。
        func installUserActivityContinuation()
    }
}
