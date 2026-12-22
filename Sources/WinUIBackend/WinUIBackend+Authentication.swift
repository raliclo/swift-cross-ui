@_spi(Backends) import SwiftCrossUI
import WinSDK

// Windows Hello and the account's password, shared with GtkBackend on Windows. See
// WindowsAuthenticationProvider. / Windows Hello 與帳號密碼，與 Windows 上的 GtkBackend 共用。
// 見 WindowsAuthenticationProvider。
extension WinUIBackend: BackendFeatures.DeviceAuthentication {
    public func authenticationAvailability(
        of policy: AuthenticationPolicy,
        completion: @escaping @MainActor (AuthenticationAvailability) -> Void
    ) {
        WindowsAuthenticationProvider.availability(of: policy, completion: completion)
    }

    public func authenticate(
        reason: String,
        policy: AuthenticationPolicy,
        window: Window?,
        completion: @escaping @MainActor (Result<Authentication, AuthenticationError>) -> Void
    ) -> @MainActor () -> Void {
        WindowsAuthenticationProvider.authenticate(
            reason: reason,
            policy: policy,
            window: window?.getHWND().map { UnsafeMutableRawPointer($0) },
            completion: completion
        )
    }
}
