import Foundation

#if os(macOS)
    import Security
#endif

/// The part of registering for push that every backend does the same way:
/// callers that ask while a registration is in flight wait for that one, the
/// answer goes to all of them, and an OS that never answers is reported after
/// a timeout instead of leaving `register()` hanging. Foundation only, so the
/// Apple, Android, Windows and Linux backends share it.
///
/// 每個 backend 註冊推播時都一樣的部分：註冊進行中再呼叫的人等同一次的結果、結果送給所有人，OS 一直不回答時
/// 逾時回報，而不是讓 `register()` 永遠卡住。只用 Foundation,所以 Apple、Android、Windows 與 Linux backend 共用。
@_spi(Backends)
@MainActor
public final class PushRegistrationWaiters {
    public typealias Completion = @MainActor (Result<PushToken, PushRegistrationError>) -> Void

    private var waiting: [Completion] = []
    private var generation = 0
    /// What the service is, for the timeout's message. / 服務名稱，供逾時訊息使用。
    private let service: String
    private let timeout: TimeInterval

    public init(service: String, timeout: TimeInterval = 60) {
        self.service = service
        self.timeout = timeout
    }

    /// Whether a registration is in flight. / 是否有註冊正在進行。
    public var isWaiting: Bool { !waiting.isEmpty }

    /// Adds `completion`; returns `true` when it is the first, so the caller
    /// should start the OS registration now.
    /// 加入 `completion`;是第一個時回傳 `true`,呼叫者應在此時開始向 OS 註冊。
    public func add(_ completion: @escaping Completion) -> Bool {
        waiting.append(completion)
        guard waiting.count == 1 else { return false }
        generation += 1
        let mine = generation
        let service = self.service
        let timeout = self.timeout
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            guard let self, self.generation == mine, self.isWaiting else { return }
            self.finish(
                .failure(
                    PushRegistrationError(
                        .platform, "\(service) did not answer within \(Int(timeout)) s"
                    )
                )
            )
        }
        return true
    }

    /// Hands `result` to everyone waiting. A result with nobody waiting (a
    /// token the service rotated on its own) is dropped here; the backend
    /// keeps it in ``RemoteNotifications/currentToken`` by its own route.
    /// 把 `result` 交給所有等待者。沒有人等待時(服務自行輪替的 token)在此丟棄。
    public func finish(_ result: Result<PushToken, PushRegistrationError>) {
        let pending = waiting
        waiting = []
        generation += 1
        for completion in pending { completion(result) }
    }

    /// Maps the error Apple's `didFailToRegisterForRemoteNotificationsWithError`
    /// gives. A missing `aps-environment` entitlement is the app's setup, not
    /// the device: it is `.notConfigured`, with what to add.
    /// 對應 Apple `didFailToRegisterForRemoteNotificationsWithError` 給的錯誤。缺 `aps-environment`
    /// entitlement 是 app 的設定問題而非裝置：歸為 `.notConfigured`,並說明要加什麼。
    public nonisolated static func appleRegistrationError(_ error: any Error) -> PushRegistrationError {
        let nsError = error as NSError
        let words = "\(nsError.localizedDescription) (\(nsError.domain) \(nsError.code))"
        // On macOS the entitlement can be read back: an app without it gets an OSStatus from
        // apsd (13 on macOS 27) that does not name it. / macOS 上可讀回 entitlement:沒有它時 apsd 回 OSStatus(macOS 27 為 13),不會提到它。
        if words.contains("aps-environment") || apsEntitlement() == false {
            return PushRegistrationError(
                .notConfigured,
                "APNs: \(words); the app has no aps-environment entitlement. Sign the app with one "
                    + "(development or production) from a provisioning profile with the "
                    + "Push Notifications capability."
            )
        }
        return PushRegistrationError(.platform, "APNs answered: \(words)")
    }

    /// Whether the running app is signed with an `aps-environment` entitlement, or `nil` where
    /// that cannot be read (iOS has no public API for it). / 執行中的 app 是否帶 `aps-environment` entitlement;讀不到時為 `nil`。
    nonisolated static func apsEntitlement() -> Bool? {
        #if os(macOS)
            guard let task = SecTaskCreateFromSelf(nil) else { return nil }
            let key = "com.apple.developer.aps-environment" as CFString
            return SecTaskCopyValueForEntitlement(task, key, nil) != nil
        #else
            return nil
        #endif
    }
}
