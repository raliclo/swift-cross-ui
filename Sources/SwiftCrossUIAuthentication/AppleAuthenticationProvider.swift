#if os(macOS) || os(iOS) || os(visionOS)
    import Foundation
    import LocalAuthentication
    @_spi(Backends) import SwiftCrossUI

    /// Authentication on iOS and macOS: `LAContext`, whatever the backend:
    /// UIKitBackend, AppKitBackend, GtkBackend on macOS.
    /// iOS 與 macOS 的驗證:`LAContext`,不論 backend 是 UIKitBackend、AppKitBackend 或 macOS 上的 GtkBackend。
    @MainActor
    enum AppleAuthenticationProvider {
        nonisolated static let service = "LAContext"

        nonisolated static func policy(_ policy: AuthenticationPolicy) -> (LAPolicy, String) {
            switch policy {
                case .biometrics:
                    (.deviceOwnerAuthenticationWithBiometrics, "deviceOwnerAuthenticationWithBiometrics")
                case .biometricsOrPasscode:
                    (.deviceOwnerAuthentication, "deviceOwnerAuthentication")
            }
        }

        nonisolated static func biometryType(_ type: LABiometryType) -> BiometryType {
            switch type {
                case .touchID: .fingerprint
                case .faceID: .face
                case .opticID: .iris
                default: .none
            }
        }

        /// `canEvaluatePolicy`, which shows nothing. `canEvaluatePolicy`,不顯示任何東西。
        static func availability(
            of policy: AuthenticationPolicy
        ) -> AuthenticationAvailability {
            let context = LAContext()
            let (laPolicy, name) = Self.policy(policy)
            var error: NSError?
            let can = context.canEvaluatePolicy(laPolicy, error: &error)
            // Only valid after canEvaluatePolicy. / 只有在 canEvaluatePolicy 之後才有效。
            let type = biometryType(context.biometryType)
            let report = DeviceServiceReport(
                service: service, call: "canEvaluatePolicy(.\(name))",
                answer: "\(can), biometryType \(type.rawValue)" + (error.map { ", \(describe($0))" } ?? ""))
            let failure = can ? nil : Self.error(error, report: report)
            var reachable = true
            if case .unavailable? = failure { reachable = false }
            return AuthenticationAvailability(
                biometryType: reachable ? type : .none,
                error: failure,
                report: report)
        }

        static func authenticate(
            reason: String,
            policy: AuthenticationPolicy,
            completion: @escaping @MainActor (Result<Authentication, AuthenticationError>) -> Void
        ) -> @MainActor () -> Void {
            let context = LAContext()
            let (laPolicy, name) = Self.policy(policy)
            if policy == .biometrics {
                // No "Enter Password" button: it would only end the dialog with .userFallback.
                // 不顯示「輸入密碼」按鈕：它只會以 .userFallback 結束對話框。
                context.localizedFallbackTitle = ""
            }
            // biometryType is only valid after canEvaluatePolicy. / biometryType 只有在 canEvaluatePolicy 之後才有效。
            _ = context.canEvaluatePolicy(laPolicy, error: nil)
            let type = biometryType(context.biometryType)
            let call = "evaluatePolicy(.\(name))"
            context.evaluatePolicy(laPolicy, localizedReason: reason) { @Sendable success, error in
                let error = error as NSError?
                Task { @MainActor in
                    let report = DeviceServiceReport(
                        service: service, call: call,
                        answer: success ? "true" : error.map(describe) ?? "false without an error")
                    if success {
                        // The type was read before; the context is not used off the main actor.
                        completion(
                            .success(
                                Authentication(
                                    method: policy == .biometrics ? .biometrics(type) : .unspecified,
                                    report: report)))
                    } else {
                        completion(.failure(Self.error(error, report: report)))
                    }
                }
            }
            return { context.invalidate() }
        }

        nonisolated static func error(
            _ error: NSError?, report: DeviceServiceReport
        ) -> AuthenticationError {
            guard let error, error.domain == LAError.errorDomain,
                let code = LAError.Code(rawValue: error.code)
            else { return .failed(report) }
            switch code {
                case .authenticationFailed: return .rejected(report)
                case .userCancel, .systemCancel, .appCancel, .userFallback: return .cancelled(report)
                case .biometryLockout: return .lockedOut(report)
                case .biometryNotEnrolled: return .notEnrolled(report)
                case .passcodeNotSet: return .passcodeNotSet(report)
                #if os(macOS)
                    // A Mac without a built-in sensor, whose Magic Keyboard with Touch ID is not there: none
                    // paired, or not connected. LocalAuthentication still names Touch ID as the type.
                    // 沒有內建感測器、也沒有 Touch ID 巧控鍵盤的 Mac:未配對或未連線。LocalAuthentication 仍說種類是 Touch ID。
                    case .biometryNotPaired, .biometryDisconnected: return .unavailable(report)
                #endif
                // No sensor, or the user turned Face ID off for this app: the second still names the type.
                // 沒有感測器，或使用者為此 app 關閉了 Face ID:後者仍會說出種類。
                case .biometryNotAvailable:
                    let context = LAContext()
                    _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
                    return context.biometryType == .none ? .unavailable(report) : .notAuthorized(report)
                default: return .failed(report)
            }
        }

        nonisolated static func describe(_ error: NSError) -> String {
            "\(error.domain) \(error.code) (\(error.localizedDescription))"
        }
    }
#endif
