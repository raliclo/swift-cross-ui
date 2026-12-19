#if os(Windows)
    import CWindowsPush
    import Foundation
    import WinSDK
    @_spi(Backends) import SwiftCrossUI

    /// WNS for both backends on Windows (WinUIBackend and GtkBackend): device
    /// services follow the OS, not the UI toolkit (testapp/plan/plan-android-jni.md
    /// section 6). Windows App SDK `PushNotificationManager` through
    /// CWindowsPush (raw WinRT ABI, one implementation for both).
    ///
    /// The test apps run unpackaged, with the Windows App Runtime bootstrapped
    /// (swift-winui's WindowsAppRuntimeInitializer under WinUI; here under GTK).
    /// An unpackaged app gets a channel only with the Azure app id registered for
    /// WNS (`CreateChannelAsync(remoteId)`), which the app supplies through
    /// ``RemoteNotificationsConfiguration/wnsRemoteID`` or `SCUI_WNS_REMOTE_ID`;
    /// without one registration fails as ``PushRegistrationError/Kind/notConfigured``
    /// before WNS is asked. With one that WNS does not know, WNS answers and
    /// that answer is reported (`.platform`, with the extended error).
    ///
    /// Windows 上兩個 backend(WinUIBackend 與 GtkBackend)的 WNS:裝置服務跟著 OS,不跟 UI toolkit。經由
    /// CWindowsPush(直接走 WinRT ABI,兩者共用一份)使用 Windows App SDK `PushNotificationManager`。測試 app
    /// 以 unpackaged 方式執行並啟動 Windows App Runtime。unpackaged app 只有帶著為 WNS 註冊的 Azure app id
    /// (`CreateChannelAsync(remoteId)`)才拿得到 channel,由 app 經 `wnsRemoteID` 或 `SCUI_WNS_REMOTE_ID` 提供；
    /// 沒有時在詢問 WNS 之前就以 `.notConfigured` 失敗。給了 WNS 不認得的 id 時，回報 WNS 的回答(`.platform`,含 extended error)。
    @MainActor
    public final class WindowsPushNotifications {
        public static let shared = WindowsPushNotifications()

        private let waiters = PushRegistrationWaiters(service: "WNS", timeout: 120)
        private var handler: (@MainActor (RemoteNotification) -> Void)?
        private var registered = false
        private var expirationTicks: Int64 = 0

        /// The backend's `runInMainThread`, since a push arrives on a
        /// thread-pool thread and each backend's main loop is its own.
        /// backend 的 `runInMainThread`:推播在 thread pool 執行緒上抵達，而每個 backend 的主迴圈各不相同。
        public func setHandler(
            _ action: @escaping @MainActor (RemoteNotification) -> Void,
            post: @escaping @Sendable (@escaping @MainActor () -> Void) -> Void
        ) {
            handler = action
            windowsPushPost = post
        }

        public func register(
            completion: @escaping @MainActor (Result<PushToken, PushRegistrationError>) -> Void
        ) {
            guard waiters.add(completion) else { return }
            if let error = start() {
                waiters.finish(.failure(error))
                return
            }
            guard let remoteID = Self.remoteID() else {
                waiters.finish(
                    .failure(
                        PushRegistrationError(
                            .notConfigured,
                            "WNS: no Azure app id. An unpackaged app needs the application (client) "
                                + "id of a Microsoft Entra (Azure AD) app registered for WNS: set "
                                + "RemoteNotifications.configuration.wnsRemoteID or SCUI_WNS_REMOTE_ID"
                        )
                    )
                )
                return
            }
            var bytes = [UInt8](repeating: 0, count: 16)
            withUnsafeBytes(of: remoteID.uuid) { raw in
                // UUID is big-endian throughout; GUID's first three fields are little-endian.
                // UUID 全為 big-endian;GUID 前三個欄位是 little-endian。
                let u = Array(raw)
                bytes = [u[3], u[2], u[1], u[0], u[5], u[4], u[7], u[6]] + u[8..<16]
            }
            let status = scui_wns_create_channel(bytes)
            if let error = Self.error(status) {
                waiters.finish(.failure(error))
                return
            }
            print("[WNS] CreateChannelAsync(\(remoteID.uuidString)) started")
            Task { @MainActor in await self.pollChannel() }
        }

        public func unregister() {
            guard registered else { return }
            scui_wns_unregister()
        }

        /// Bootstraps the runtime if needed, checks IsSupported, Register().
        /// 必要時啟動 runtime,檢查 IsSupported,呼叫 Register()。
        private func start() -> PushRegistrationError? {
            guard !registered else { return nil }
            let bootstrap = Self.bootstrapPath()
            var supported: Int32 = 0
            let status = bootstrap.withCString(encodedAs: UTF16.self) { path in
                scui_wns_start(path, &supported)
            }
            if let error = Self.error(status) { return error }
            guard supported != 0 else {
                return PushRegistrationError(
                    .serviceUnavailable,
                    "WNS: PushNotificationManager.IsSupported() returned false on this Windows"
                )
            }
            let registration = scui_wns_register(windowsPushReceived)
            if let error = Self.error(registration) { return error }
            registered = true
            print("[WNS] PushNotificationManager: supported, registered")
            return nil
        }

        private func pollChannel() async {
            while true {
                var status = ScuiWnsStatus()
                var channelStatus: Int32 = 0
                var extended: Int32 = 0
                var uri = [CChar](repeating: 0, count: 2048)
                var expiration: Int64 = 0
                let state = scui_wns_channel_poll(
                    &status, &channelStatus, &extended, &uri, Int32(uri.count), &expiration
                )
                if state == 0 {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    continue
                }
                if state < 0 {
                    let words = Self.error(status)?.message ?? "an error"
                    waiters.finish(.failure(PushRegistrationError(.platform, "WNS answered CreateChannelAsync with \(words)")))
                    return
                }
                let address = String(cString: uri)
                if channelStatus == 2, !address.isEmpty {
                    // FILETIME ticks since 1601 to a Date. / 1601 年起的 FILETIME tick 轉成 Date。
                    let seconds = Double(expiration) / 10_000_000 - 11_644_473_600
                    waiters.finish(
                        .success(
                            PushToken(
                                kind: .wns, value: address,
                                expiration: expiration > 0 ? Date(timeIntervalSince1970: seconds) : nil
                            )
                        )
                    )
                } else {
                    waiters.finish(
                        .failure(
                            PushRegistrationError(
                                .platform,
                                "WNS answered CreateChannelAsync with status \(channelStatus), "
                                    + "extended error \(Self.hex(extended))"
                            )
                        )
                    )
                }
                return
            }
        }

        fileprivate func received(_ data: Data) {
            let payload = String(decoding: data, as: UTF8.self)
            let notification = RemoteNotification(payload: payload, service: .wns)
            print("[WNS] PushReceived, \(data.count) bytes")
            if let handler {
                handler(notification)
            } else {
                RemoteNotifications.deliver(notification)
            }
        }


        static func remoteID() -> Foundation.UUID? {  // WinSDK has a UUID typedef too / WinSDK 也有 UUID typedef
            if let configured = RemoteNotifications.configuration.wnsRemoteID { return configured }
            guard let text = ProcessInfo.processInfo.environment["SCUI_WNS_REMOTE_ID"] else { return nil }
            return Foundation.UUID(uuidString: text)
        }

        /// The Windows App SDK bootstrapper: in swift-winui's resource bundle beside a WinUI exe, or
        /// beside a GtkBackend exe (testapp/compile.zsh -gtk4 copies it there); the first that exists.
        /// Windows App SDK 的啟動器：WinUI exe 旁 swift-winui 的資源 bundle 裡，或 GtkBackend exe 旁(compile.zsh -gtk4 複製)。
        static func bootstrapPath() -> String {
            let exe = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
            let candidates = [
                "swift-winui_CWinAppSDK.resources/Microsoft.WindowsAppRuntime.Bootstrap.dll",
                "swift-winui_CWinAppSDK.bundle/Microsoft.WindowsAppRuntime.Bootstrap.dll",
                "Microsoft.WindowsAppRuntime.Bootstrap.dll",
            ].map { exe.appendingPathComponent($0).path }
            return candidates.first { FileManager.default.fileExists(atPath: $0) } ?? candidates[0]
        }

        static func error(_ status: ScuiWnsStatus) -> PushRegistrationError? {
            guard status.hresult != 0 else { return nil }
            let step = withUnsafeBytes(of: status.step) { raw in
                String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
            }
            return PushRegistrationError(.platform, "WNS: \(step) failed with \(hex(status.hresult))")
        }

        static func hex(_ value: Int32) -> String {
            "0x" + String(UInt32(bitPattern: value), radix: 16, uppercase: true)
        }
    }

    private let windowsPushReceived: ScuiWnsReceived = { bytes, length in
        let data = bytes.map { Data(bytes: $0, count: Int(length)) } ?? Data()
        // A thread-pool thread: the backend's main loop takes it from here.
        // thread pool 執行緒：由 backend 的主迴圈接手。
        windowsPushPost? { WindowsPushNotifications.shared.received(data) }
    }

    /// The backend's `runInMainThread` (nonisolated on both backends), set by
    /// `setHandler`. / backend 的 `runInMainThread`(兩個 backend 上都是 nonisolated),由 `setHandler` 設定。
    nonisolated(unsafe) private var windowsPushPost: (@Sendable (@escaping @MainActor () -> Void) -> Void)?
#endif
