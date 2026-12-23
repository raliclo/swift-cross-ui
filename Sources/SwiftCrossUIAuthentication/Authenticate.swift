import Logging
@_spi(Backends) import SwiftCrossUI

/// Asks the system to authenticate the device's owner; see
/// ``EnvironmentValues/authenticate``. 要求系統驗證裝置的主人；見 ``EnvironmentValues/authenticate``。
@MainActor
public struct AuthenticateAction {
    let backend: any BaseAppBackend
    let window: Any?

    /// Shows the system's dialog with `reason`, and returns once the owner is
    /// authenticated. Throws ``AuthenticationError`` otherwise. Cancelling the
    /// task closes the dialog.
    ///
    /// - Parameters:
    ///   - reason: Why the app asks, shown to the user: "unlock your records".
    ///   - policy: What is accepted; ``AuthenticationPolicy/biometricsOrPasscode``
    ///     lets a user without a sensor in too.
    ///
    /// 以 `reason` 顯示系統的對話框，在主人通過驗證後回傳，否則丟出 ``AuthenticationError``。取消 task 會關閉對話框。`reason` 是顯示給
    /// 使用者的理由，例如「解鎖你的紀錄」;`policy` 為接受的方式,``AuthenticationPolicy/biometricsOrPasscode`` 讓沒有感測器的使用者也能通過。
    @discardableResult
    public func callAsFunction(
        _ reason: String,
        policy: AuthenticationPolicy = .biometricsOrPasscode
    ) async throws -> Authentication {
        let dialog = OpenAuthentication()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                present(reason, policy, dialog) { result in
                    dialog.cancel = nil
                    continuation.resume(with: result)
                }
            }
        } onCancel: {
            Task { @MainActor in
                dialog.isCancelled = true
                dialog.cancel?()
            }
        }
    }

    /// Whether `policy` can be used now. Shows nothing. `policy` 現在能否使用。不顯示任何東西。
    public func availability(
        of policy: AuthenticationPolicy = .biometricsOrPasscode
    ) async -> AuthenticationAvailability {
        if let backend = backend as? any BackendFeatures.DeviceAuthentication {
            return await withCheckedContinuation { continuation in
                backend.authenticationAvailability(of: policy) { continuation.resume(returning: $0) }
            }
        }
        #if os(macOS) || os(iOS) || os(visionOS)
            return AppleAuthenticationProvider.availability(of: policy)
        #else
            let (error, report) = withoutService
            return AuthenticationAvailability(biometryType: .none, error: error, report: report)
        #endif
    }

    /// The biometrics the device has, registered or not.
    /// 裝置具有的生物辨識，不論是否已登錄。
    public var biometryType: BiometryType {
        get async { await availability(of: .biometrics).biometryType }
    }

    private func present(
        _ reason: String,
        _ policy: AuthenticationPolicy,
        _ dialog: OpenAuthentication,
        completion: @escaping @MainActor (Result<Authentication, AuthenticationError>) -> Void
    ) {
        // Once, whatever the system does. / 不論系統怎麼做，只完成一次。
        var completion: (@MainActor (Result<Authentication, AuthenticationError>) -> Void)? = completion
        func present<Backend: BackendFeatures.DeviceAuthentication>(_ backend: Backend) {
            dialog.cancel = backend.authenticate(
                reason: reason, policy: policy, window: window as? Backend.Window
            ) { result in
                let finish = completion
                completion = nil
                finish?(result)
            }
        }
        if let backend = backend as? any BackendFeatures.DeviceAuthentication {
            present(backend)
        } else {
            #if os(macOS) || os(iOS) || os(visionOS)
                dialog.cancel = AppleAuthenticationProvider.authenticate(
                    reason: reason, policy: policy
                ) { result in
                    let finish = completion
                    completion = nil
                    finish?(result)
                }
            #else
                let (error, report) = withoutService
                Logger(label: "SwiftCrossUIAuthentication").warning("\(report)")
                completion?(.failure(error))
            #endif
        }
        if dialog.isCancelled { dialog.cancel?() }
    }

    #if !os(macOS) && !os(iOS) && !os(visionOS)
        /// What a system without LocalAuthentication, and a backend without a service of its own, says.
        /// 沒有 LocalAuthentication 的系統，且 backend 自己也沒有服務時的回答。
        private var withoutService: (AuthenticationError, DeviceServiceReport) {
            let name = "\(type(of: backend))"
            #if os(tvOS)
                // An Apple TV has neither a sensor nor a passcode. / Apple TV 既沒有感測器也沒有密碼。
                let report = DeviceServiceReport(
                    service: "LocalAuthentication", call: "LAContext", answer: "not on tvOS")
                return (.unavailable(report), report)
            #else
                let report = DeviceServiceReport(
                    service: name, call: "BackendFeatures.DeviceAuthentication",
                    answer: "not implemented")
                return (.unsupported(backend: name), report)
            #endif
        }
    #endif
}

@MainActor
private final class OpenAuthentication {
    var cancel: (@MainActor () -> Void)?
    var isCancelled = false
    nonisolated init() {}
}

extension EnvironmentValues {
    /// Authenticates the device's owner with a finger, a face, or the device's
    /// passcode.
    ///
    /// ```swift
    /// import SwiftCrossUIAuthentication
    ///
    /// @Environment(\.authenticate) var authenticate
    /// ...
    /// try await authenticate("unlock your records")
    /// isUnlocked = true
    /// ```
    ///
    /// | OS | Service |
    /// | --- | --- |
    /// | iOS, macOS (AppKit and GTK) | `LAContext`; `NSFaceIDUsageDescription` for Face ID |
    /// | Android | `BiometricPrompt`; `USE_BIOMETRIC` |
    /// | Windows (WinUI and GTK) | `UserConsentVerifier` (Windows Hello), else the account password |
    /// | Linux (GTK) | fprintd, and PAM for the account password |
    ///
    /// 以指紋、臉部或裝置密碼驗證裝置的主人。各系統使用的服務見上表。
    @MainActor
    public var authenticate: AuthenticateAction {
        AuthenticateAction(backend: backend, window: window)
    }
}
