import CGtk
import Foundation
import Gtk
import GtkCHelpers
@_spi(Backends) import SwiftCrossUI

// Authentication follows the OS, not GTK (plan-android-jni.md section 6): LAContext on macOS (shared
// with AppKitBackend), Windows Hello and the account password on Windows (shared with WinUIBackend),
// and fprintd and PAM on Linux and WSL, in a dialog of this backend (gtk_authentication.c).
// 驗證跟著作業系統，而不是 GTK(plan-android-jni.md 第 6 節):macOS 上是 LAContext(與 AppKitBackend 共用),Windows 上是 Windows
// Hello 與帳號密碼(與 WinUIBackend 共用),Linux 與 WSL 上是 fprintd 與 PAM,以這個 backend 自己的對話框呈現(gtk_authentication.c)。
extension GtkBackend: BackendFeatures.DeviceAuthentication {
    public func authenticationAvailability(
        of policy: AuthenticationPolicy,
        completion: @escaping @MainActor (AuthenticationAvailability) -> Void
    ) {
        #if os(macOS)
            completion(AppleAuthenticationProvider.availability(of: policy))
        #elseif os(Windows)
            WindowsAuthenticationProvider.availability(of: policy, completion: completion)
        #else
            LinuxAuthentication.query { completion($0.availability(of: policy)) }
        #endif
    }

    public func authenticate(
        reason: String,
        policy: AuthenticationPolicy,
        window: Window?,
        completion: @escaping @MainActor (Result<Authentication, AuthenticationError>) -> Void
    ) -> @MainActor () -> Void {
        #if os(macOS)
            return AppleAuthenticationProvider.authenticate(
                reason: reason, policy: policy, completion: completion)
        #elseif os(Windows)
            return WindowsAuthenticationProvider.authenticate(
                reason: reason, policy: policy,
                window: window.flatMap { scui_window_hwnd($0.widgetPointer) },
                completion: completion)
        #else
            let dialog = LinuxAuthentication(completion)
            let parent = window.map { UnsafeMutableRawPointer($0.widgetPointer) }
            LinuxAuthentication.query { known in dialog.open(reason, policy, known, parent: parent) }
            return { dialog.cancel() }
        #endif
    }
}

#if !os(Windows) && !os(macOS)
    /// One dialog of gtk_authentication.c. 一個 gtk_authentication.c 的對話框。
    @MainActor
    private final class LinuxAuthentication {
        struct Known: Sendable {
            var finger: Int32
            var fingerReport: DeviceServiceReport
            var password: Int32
            var passwordReport: DeviceServiceReport

            var hasFinger: Bool { Int(finger) == SCUI_AUTH_READY }
            var hasPassword: Bool { Int(password) == SCUI_AUTH_READY }

            func availability(of policy: AuthenticationPolicy) -> AuthenticationAvailability {
                let fingerError: AuthenticationError? =
                    switch Int(finger) {
                        case SCUI_AUTH_READY: nil
                        case SCUI_AUTH_NOT_SET: .notEnrolled(fingerReport)
                        case SCUI_AUTH_UNAVAILABLE: .unavailable(fingerReport)
                        default: .failed(fingerReport)
                    }
                let passwordError: AuthenticationError? =
                    switch Int(password) {
                        case SCUI_AUTH_READY: nil
                        case SCUI_AUTH_NOT_SET: .passcodeNotSet(passwordReport)
                        default: .unavailable(passwordReport)
                    }
                let type: BiometryType =
                    hasFinger || Int(finger) == SCUI_AUTH_NOT_SET ? .fingerprint : .none
                switch policy {
                    case .biometrics:
                        return AuthenticationAvailability(
                            biometryType: type, error: fingerError, report: fingerReport)
                    case .biometricsOrPasscode:
                        return AuthenticationAvailability(
                            biometryType: type,
                            error: hasFinger || hasPassword ? nil : passwordError,
                            report: hasFinger && !hasPassword ? fingerReport : passwordReport)
                }
            }
        }

        @MainActor
        private final class Query {
            let known: @MainActor (Known) -> Void
            init(_ known: @escaping @MainActor (Known) -> Void) { self.known = known }
        }

        static func query(_ known: @escaping @MainActor (Known) -> Void) {
            scui_auth_query(
                { context, finger, fingerAnswer, password, passwordAnswer in
                    let known = Known(
                        finger: finger,
                        fingerReport: DeviceServiceReport(
                            service: "fprintd", call: "query",
                            answer: fingerAnswer.map { String(cString: $0) } ?? ""),
                        password: password,
                        passwordReport: DeviceServiceReport(
                            service: "PAM", call: "query",
                            answer: passwordAnswer.map { String(cString: $0) } ?? ""))
                    let address = UInt(bitPattern: context)
                    MainActor.assumeIsolated {
                        guard let pointer = UnsafeRawPointer(bitPattern: address) else { return }
                        Unmanaged<Query>.fromOpaque(pointer).takeRetainedValue().known(known)
                    }
                },
                Unmanaged.passRetained(Query(known)).toOpaque()
            )
        }

        private var completion:
            (@MainActor (Result<Authentication, AuthenticationError>) -> Void)?
        private var handle: OpaquePointer?

        init(
            _ completion: @escaping @MainActor (
                Result<Authentication, AuthenticationError>
            ) -> Void
        ) {
            self.completion = completion
        }

        func open(
            _ reason: String, _ policy: AuthenticationPolicy, _ known: Known,
            parent: UnsafeMutableRawPointer?
        ) {
            guard completion != nil else { return }  // cancelled meanwhile / 期間已取消
            if let error = known.availability(of: policy).error {
                end(.failure(error))
                return
            }
            handle = scui_auth_present(
                parent?.assumingMemoryBound(to: GtkWindow.self),
                reason,
                known.hasFinger ? 1 : 0,
                policy == .biometricsOrPasscode && known.hasPassword ? 1 : 0,
                { context, status, call, answer in
                    let report = DeviceServiceReport(
                        service: "GtkBackend authentication dialog",
                        call: call.map { String(cString: $0) } ?? "",
                        answer: answer.map { String(cString: $0) } ?? ""
                    )
                    let address = UInt(bitPattern: context)
                    MainActor.assumeIsolated {
                        guard let pointer = UnsafeRawPointer(bitPattern: address) else { return }
                        Unmanaged<LinuxAuthentication>.fromOpaque(pointer).takeRetainedValue()
                            .finished(status, report)
                    }
                },
                Unmanaged.passRetained(self).toOpaque()
            )
        }

        private func finished(_ status: Int32, _ report: DeviceServiceReport) {
            handle = nil
            switch Int(status) {
                case SCUI_AUTH_FINGER_MATCHED:
                    end(.success(Authentication(method: .biometrics(.fingerprint), report: report)))
                case SCUI_AUTH_PASSWORD_MATCHED:
                    end(.success(Authentication(method: .passcode, report: report)))
                case SCUI_AUTH_CANCELLED: end(.failure(.cancelled(report)))
                case SCUI_AUTH_REJECTED: end(.failure(.rejected(report)))
                default: end(.failure(.failed(report)))
            }
        }

        func cancel() {
            if let handle {
                scui_auth_cancel(handle)
            } else {
                end(
                    .failure(
                        .cancelled(
                            DeviceServiceReport(
                                service: "GtkBackend authentication dialog", call: "the app",
                                answer: "cancelled before it opened"))))
            }
        }

        private func end(_ result: Result<Authentication, AuthenticationError>) {
            let finish = completion
            completion = nil
            finish?(result)
        }
    }
#endif
