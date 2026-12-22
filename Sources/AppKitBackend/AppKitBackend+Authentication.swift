@_spi(Backends) import SwiftCrossUI

// LAContext, shared by UIKitBackend, AppKitBackend and GtkBackend on macOS. See
// AppleAuthenticationProvider. / LAContext,由 UIKitBackend、AppKitBackend 與 macOS 上的 GtkBackend 共用。
// 見 AppleAuthenticationProvider。
extension AppKitBackend: BackendFeatures.DeviceAuthentication {
    public func authenticationAvailability(
        of policy: AuthenticationPolicy,
        completion: @escaping @MainActor (AuthenticationAvailability) -> Void
    ) {
        completion(AppleAuthenticationProvider.availability(of: policy))
    }

    public func authenticate(
        reason: String,
        policy: AuthenticationPolicy,
        window: Window?,
        completion: @escaping @MainActor (Result<Authentication, AuthenticationError>) -> Void
    ) -> @MainActor () -> Void {
        AppleAuthenticationProvider.authenticate(
            reason: reason, policy: policy, completion: completion)
    }
}
