@_spi(Backends) import SwiftCrossUI
import UIKit

// LAContext, shared by UIKitBackend, AppKitBackend and GtkBackend on macOS. See
// AppleAuthenticationProvider. / LAContext,由 UIKitBackend、AppKitBackend 與 macOS 上的 GtkBackend 共用。
// 見 AppleAuthenticationProvider。
extension UIKitBackend: BackendFeatures.DeviceAuthentication {
    #if os(tvOS)
        // LocalAuthentication is not on tvOS: an Apple TV has neither a sensor nor a passcode.
        // tvOS 沒有 LocalAuthentication:Apple TV 既沒有感測器也沒有密碼。
        private static let noOwner = DeviceServiceReport(
            service: "LocalAuthentication", call: "LAContext", answer: "not on tvOS")
    #endif

    public func authenticationAvailability(
        of policy: AuthenticationPolicy,
        completion: @escaping @MainActor (AuthenticationAvailability) -> Void
    ) {
        #if os(tvOS)
            completion(
                AuthenticationAvailability(
                    biometryType: .none, error: .unavailable(Self.noOwner), report: Self.noOwner))
        #else
            completion(AppleAuthenticationProvider.availability(of: policy))
        #endif
    }

    public func authenticate(
        reason: String,
        policy: AuthenticationPolicy,
        window: Window?,
        completion: @escaping @MainActor (Result<Authentication, AuthenticationError>) -> Void
    ) -> @MainActor () -> Void {
        #if os(tvOS)
            completion(.failure(.unavailable(Self.noOwner)))
            return {}
        #else
            return AppleAuthenticationProvider.authenticate(
                reason: reason, policy: policy, completion: completion)
        #endif
    }
}
