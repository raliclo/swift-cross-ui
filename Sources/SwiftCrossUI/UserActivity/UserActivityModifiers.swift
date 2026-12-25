extension View {
    /// Advertises what the user is doing here, so that they can go on with it on another
    /// device or later on this one, as SwiftUI's modifier does.
    ///
    /// ```swift
    /// ReaderView(page: page)
    ///     .userActivity("com.example.reading") { activity in
    ///         activity.title = "Page \(page)"
    ///         activity.userInfo = ["page": page]
    ///     }
    /// ```
    ///
    /// `update` runs whenever this view updates, and when the system asks for the activity.
    /// It is advertised while the view is on screen and `isActive`.
    ///
    /// | OS | Service |
    /// | --- | --- |
    /// | iOS, macOS (AppKit and GTK) | `NSUserActivity`: Handoff to the user's other Apple devices, Spotlight, Siri |
    /// | Android 37 and later | `Activity.setHandoffEnabled`: Continue On, to the user's other Android devices |
    /// | Android before 37 | `Activity.onProvideAssistContent`: the assistant, and the link in Recents |
    /// | Windows (WinUI and GTK) | `UserActivityChannel`: this PC's history (Recall) |
    /// | Linux (GTK) | KDE Connect, when the user sends the activity's link from a ``ShareLink`` |
    ///
    /// ``UserActivities/status(of:)`` says what became of it. The app declares its types where the
    /// system asks: `NSUserActivityTypes` in the Info.plist, and ``UserActivities/linkScheme``.
    ///
    /// 公布使用者在此處所做的事，讓他們能在另一台裝置上、或稍後在這一台上繼續，與 SwiftUI 的 modifier 相同。每次這個 view 更新時、以及系統索取活動時都會執行
    /// `update`。view 在畫面上且 `isActive` 時公布。各系統的服務見上表;``UserActivities/status(of:)`` 會說明結果。app 在系統要求之處宣告活動類型:
    /// Info.plist 的 `NSUserActivityTypes`,以及 ``UserActivities/linkScheme``。
    public func userActivity(
        _ activityType: String,
        isActive: Bool = true,
        _ update: @escaping @MainActor (UserActivity) -> Void
    ) -> some View {
        UserActivityView(content: self, type: activityType, update: isActive ? update : nil)
    }

    /// Advertises the activity while `element` is not `nil`, and hands it to `update`.
    /// `element` 不為 `nil` 時公布活動，並把它交給 `update`。
    public func userActivity<P>(
        _ activityType: String,
        element: P?,
        _ update: @escaping @MainActor (P, UserActivity) -> Void
    ) -> some View {
        var advertised: (@MainActor (UserActivity) -> Void)?
        if let element { advertised = { update(element, $0) } }
        return UserActivityView(content: self, type: activityType, update: advertised)
    }

    /// Continues an activity of `activityType` that was started on another device, found
    /// in the system's history, or opened through its ``UserActivity/link``. The one that launched the
    /// app is delivered once this view appears.
    ///
    /// For a web page's universal link the type is ``UserActivity/browsingWebType``; without
    /// a view for it the URL goes to ``View/onOpenURL(perform:)``.
    ///
    /// Check what it holds: it comes from outside the app.
    ///
    /// 繼續一個 `activityType` 類型的活動：它在另一台裝置上開始、在系統的歷史紀錄中被找到，或經由其 ``UserActivity/link`` 開啟。啟動 app 的那個活動會在此 view
    /// 出現後送達。網頁 universal link 的類型是 ``UserActivity/browsingWebType``;沒有 view 處理它時,URL 會送到 ``View/onOpenURL(perform:)``。
    /// 請檢查內容：它來自 app 之外。
    public func onContinueUserActivity(
        _ activityType: String,
        perform action: @escaping @MainActor (UserActivity) -> Void
    ) -> some View {
        OnContinueUserActivityView(content: self, type: activityType, action: action)
    }
}

/// The backend and the window an activity belongs to. 活動所屬的 backend 與視窗。
struct UserActivityHost {
    let backend: any BaseAppBackend
    let window: Any?

    @MainActor func advertise(_ activity: UserActivity) {
        func call<Backend: BackendFeatures.UserActivities>(_ backend: Backend) {
            backend.advertiseUserActivity(activity, window: window as? Backend.Window)
        }
        guard let backend = backend as? any BackendFeatures.UserActivities else {
            let name = "\(type(of: backend))"
            UserActivities.report(
                .unavailable(
                    DeviceServiceReport(service: name, call: "userActivity", answer: "not in this backend")),
                for: activity)
            return
        }
        call(backend)
    }

    @MainActor func withdraw(_ activity: UserActivity) {
        func call<Backend: BackendFeatures.UserActivities>(_ backend: Backend) {
            backend.withdrawUserActivity(activity, window: window as? Backend.Window)
        }
        if let backend = backend as? any BackendFeatures.UserActivities { call(backend) }
    }
}

extension EnvironmentValues {
    @MainActor var userActivityHost: UserActivityHost {
        UserActivityHost(backend: backend, window: window)
    }

    /// For ``View/onContinueUserActivity(_:perform:)``. 供 ``View/onContinueUserActivity(_:perform:)`` 使用。
    @MainActor var bringForward: @MainActor () -> Void {
        { self.bringWindowForward() }
    }
}

/// Advertises one view's activity while the view is on screen.
/// view 在畫面上時公布它的活動。
@MainActor
final class UserActivityAdvertiser {
    private var activity: UserActivity?
    private var sent: UserActivityContent?
    private var isVisible = false
    private var type = ""
    private var update: (@MainActor (UserActivity) -> Void)?
    private var host: UserActivityHost?

    func set(_ type: String, _ update: (@MainActor (UserActivity) -> Void)?, _ host: UserActivityHost) {
        if type != self.type { stop() }
        (self.type, self.update, self.host) = (type, update, host)
        apply()
    }

    func setVisible(_ isVisible: Bool) {
        self.isVisible = isVisible
        apply()
    }

    private func apply() {
        guard isVisible, let update, let host else { return stop() }
        let activity = activity ?? UserActivity(activityType: type)
        update(activity)
        if self.activity == nil {
            self.activity = activity
            activity.refresh = { [weak self, weak activity] in
                guard let activity else { return }
                self?.update?(activity)
            }
        }
        guard activity.content != sent else { return }
        sent = activity.content
        UserActivities.setAdvertised(activity)
        host.advertise(activity)
    }

    private func stop() {
        guard let activity else { return }
        host?.withdraw(activity)
        UserActivities.setWithdrawn(activity)
        self.activity = nil
        sent = nil
    }
}

struct UserActivityView<Content: View>: View {
    @Environment(\.userActivityHost) var host
    @State private var advertiser = UserActivityAdvertiser()

    var content: Content
    var type: String
    var update: (@MainActor (UserActivity) -> Void)?

    init(content: Content, type: String, update: (@MainActor (UserActivity) -> Void)?) {
        self.content = content
        self.type = type
        self.update = update
    }

    var body: some View {
        content
            .onAppear { [advertiser] in advertiser.setVisible(true) }
            .onDisappear { [advertiser] in advertiser.setVisible(false) }
            .onCommit { [advertiser, type, update, host] in advertiser.set(type, update, host) }
    }
}

/// Holds one view's registration with ``UserActivities``. 保存一個 view 在 ``UserActivities`` 的登記。
@MainActor
final class UserActivityListener {
    var type = "" {
        didSet {
            guard token != nil, type != oldValue else { return }
            stop()
            start()
        }
    }
    var action: (@MainActor (UserActivity) -> Void)?
    private var token: UInt64?

    func start() {
        guard token == nil else { return }
        token = UserActivities.addListener(for: type) { [weak self] activity in self?.action?(activity) }
    }

    func stop() {
        if let token { UserActivities.removeListener(token) }
        token = nil
    }
}

struct OnContinueUserActivityView<Content: View>: View {
    @Environment(\.bringForward) var bringForward
    @State private var listener = UserActivityListener()

    var content: Content
    var type: String
    var action: @MainActor (UserActivity) -> Void

    init(content: Content, type: String, action: @escaping @MainActor (UserActivity) -> Void) {
        self.content = content
        self.type = type
        self.action = action
    }

    var body: some View {
        // Refreshed each update so the closure sees the view's current values.
        // 每次更新都換新，讓閉包看到 view 目前的值。
        let _ = listener.type = type
        let _ = listener.action = { [action, bringForward] activity in
            action(activity)
            bringForward()
        }
        content
            .onAppear { [listener] in listener.start() }
            .onRemoval { [listener] in listener.stop() }  // a page in the background still listens / 背景中的頁面仍要聆聽
    }
}
