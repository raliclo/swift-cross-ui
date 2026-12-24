/// Holds one listener's registration with ``NotificationResponses``.
/// 保存一個聆聽者在 ``NotificationResponses`` 的登記。
@MainActor
final class NotificationResponseListener {
    var action: (@MainActor (NotificationResponse) -> Void)?
    var token: UInt64?

    func start() {
        guard token == nil else { return }
        token = NotificationResponses.addListener { [weak self] response in
            self?.action?(response)
        }
    }

    func stop() {
        if let token { NotificationResponses.removeListener(token) }
        token = nil
    }
}

struct OnNotificationResponseView<Content: View>: View {
    var content: Content
    var action: @MainActor (NotificationResponse) -> Void
    @State private var listener = NotificationResponseListener()

    var body: some View {
        // Refreshed each update so the closure sees the view's current values.
        // 每次更新都換新，讓閉包看到 view 目前的值。
        let _ = listener.action = action
        content
            .onAppear { listener.start() }
            .onRemoval { listener.stop() }  // a page in the background still listens / 背景中的頁面仍要聆聽
    }
}

extension View {
    /// Adds an action to run when the user taps one of this app's
    /// notifications, local or pushed. A tap that launched the app is
    /// delivered once this view appears. Mirrors `UNUserNotificationCenterDelegate`'s
    /// `userNotificationCenter(_:didReceive:withCompletionHandler:)`.
    ///
    /// 加入一個動作，在使用者點擊本 app 的通知(本機或推播)時執行。啟動 app 的那次點擊會在這個 view
    /// 出現後送達。對應 `UNUserNotificationCenterDelegate` 的 `didReceive`。
    public func onNotificationResponse(
        perform action: @escaping @MainActor (NotificationResponse) -> Void
    ) -> some View {
        OnNotificationResponseView(content: self, action: action)
    }
}
