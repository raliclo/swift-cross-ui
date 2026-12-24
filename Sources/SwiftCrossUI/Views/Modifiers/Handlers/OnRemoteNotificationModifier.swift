/// Holds one listener's registration with ``RemoteNotifications``.
/// 保存一個聆聽者在 ``RemoteNotifications`` 的登記。
@MainActor
final class RemoteNotificationListener {
    var action: (@MainActor (RemoteNotification) -> Void)?
    var token: UInt64?

    func start() {
        guard token == nil else { return }
        token = RemoteNotifications.addListener { [weak self] notification in
            self?.action?(notification)
        }
    }

    func stop() {
        if let token { RemoteNotifications.removeListener(token) }
        token = nil
    }
}

struct OnRemoteNotificationView<Content: View>: View {
    var content: Content
    var action: @MainActor (RemoteNotification) -> Void
    @State private var listener = RemoteNotificationListener()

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
    /// Adds an action to run when a push arrives while the app is in front.
    /// A push that arrived before any view listened is delivered once this
    /// view appears. Pushes that arrive in the background are shown by the OS
    /// instead; a tap on one comes to ``View/onNotificationResponse(perform:)``.
    /// Mirrors `application(_:didReceiveRemoteNotification:fetchCompletionHandler:)`.
    ///
    /// 加入一個動作，在 app 位於前景時有推播抵達就執行。在任何 view 聆聽前抵達的推播會在這個 view 出現後送達。
    /// 背景時抵達的推播改由 OS 顯示；點擊它會送到 ``View/onNotificationResponse(perform:)``。
    public func onRemoteNotification(
        perform action: @escaping @MainActor (RemoteNotification) -> Void
    ) -> some View {
        OnRemoteNotificationView(content: self, action: action)
    }
}
