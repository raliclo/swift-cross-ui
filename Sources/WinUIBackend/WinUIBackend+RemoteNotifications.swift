import Foundation
@_spi(Backends) import SwiftCrossUI
import WindowsPush

/// Remote push on Windows through WNS: the Windows App SDK
/// `PushNotificationManager`, through the provider GtkBackend on Windows
/// shares (WindowsPush). See WindowsPushNotifications.swift for what an
/// unpackaged app needs (the Azure app id) and what is reported without it.
///
/// Windows 上經由 WNS 的遠端推播:Windows App SDK `PushNotificationManager`,經由與 Windows 上的 GtkBackend
/// 共用的 provider(WindowsPush)。unpackaged app 需要什麼(Azure app id)、沒有時回報什麼，見 WindowsPushNotifications.swift。
extension WinUIBackend: BackendFeatures.RemoteNotifications {
    public func registerForRemoteNotifications(
        preferred: PushToken.Kind?,
        completion: @escaping @MainActor (Result<PushToken, PushRegistrationError>) -> Void
    ) {
        WindowsPushNotifications.shared.register(completion: completion)
    }

    public func unregisterForRemoteNotifications() {
        WindowsPushNotifications.shared.unregister()
    }

    public func setRemoteNotificationHandler(
        to action: @escaping @MainActor (RemoteNotification) -> Void
    ) {
        // runInMainThread is nonisolated: the push arrives on a thread-pool thread.
        // runInMainThread 是 nonisolated 的：推播在 thread pool 執行緒上抵達。
        nonisolated(unsafe) let backend = self
        WindowsPushNotifications.shared.setHandler(action) { work in
            backend.runInMainThread(action: work)
        }
    }
}
