#if os(Windows)
    import Foundation
    import WindowsDeviceServices

    /// Authentication on Windows, shared by WinUIBackend and GtkBackend:
    /// Windows Hello, else the account's password. See
    /// `WindowsDeviceServices/authentication.c`.
    /// Windows 的驗證，由 WinUIBackend 與 GtkBackend 共用:Windows Hello,否則為帳號密碼。見
    /// `WindowsDeviceServices/authentication.c`。
    @MainActor
    @_spi(Backends)
    public final class WindowsAuthenticationProvider {
        /// What Windows said it has. / Windows 所說的它有什麼。
        struct Facts: Sendable {
            var hello: Int32
            var sensors: UInt32
            var enrolled: UInt32
            var answer: String

            var report: DeviceServiceReport {
                DeviceServiceReport(service: "Windows Hello", call: "query", answer: answer)
            }

            /// The sensor with something registered, else any sensor.
            /// 已有登錄的感測器，否則為任一感測器。
            var biometryType: BiometryType {
                let factors = sensors & enrolled != 0 ? sensors & enrolled : sensors
                if factors & 8 != 0 { return .fingerprint }
                if factors & 2 != 0 { return .face }
                return factors & 16 != 0 ? .iris : .none
            }

            /// Why Hello cannot be used with a finger or a face; `nil` when it can.
            /// Hello 不能以指紋或臉部使用的原因；可以時為 `nil`。
            var biometricsError: AuthenticationError? {
                if sensors == 0 { return .unavailable(report) }
                switch hello {
                    case 0: return sensors & enrolled == 0 ? .notEnrolled(report) : nil
                    case 1: return .unavailable(report)
                    case 2: return .notEnrolled(report)
                    case 3: return .notAuthorized(report)
                    default: return .failed(report)  // busy, or no answer / 忙碌中，或沒有回答
                }
            }

            func availability(of policy: AuthenticationPolicy) -> AuthenticationAvailability {
                switch policy {
                    case .biometrics:
                        AuthenticationAvailability(
                            biometryType: biometryType, error: biometricsError, report: report)
                    // Without Hello there is the account's password. / 沒有 Hello 時還有帳號密碼。
                    case .biometricsOrPasscode:
                        AuthenticationAvailability(
                            biometryType: biometryType, error: nil, report: report)
                }
            }
        }

        private final class Query {
            let known: @MainActor (Facts) -> Void
            init(_ known: @escaping @MainActor (Facts) -> Void) { self.known = known }
        }

        /// A char array of C. / C 的 char 陣列。
        private nonisolated static func text<T>(_ field: inout T) -> String {
            withUnsafeBytes(of: &field) { bytes in
                String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
            }
        }

        private static func query(_ known: @escaping @MainActor (Facts) -> Void) {
            scui_win_auth_query(
                { @Sendable context, facts in
                    guard var facts = facts?.pointee else { return }
                    let hello = WindowsAuthenticationProvider.text(&facts.helloAnswer)
                    let sensors = WindowsAuthenticationProvider.text(&facts.sensorAnswer)
                    let known = Facts(
                        hello: facts.hello, sensors: facts.sensors, enrolled: facts.enrolled,
                        answer: "\(hello); \(sensors)")
                    let address = UInt(bitPattern: context)
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            guard let pointer = UnsafeRawPointer(bitPattern: address) else { return }
                            Unmanaged<Query>.fromOpaque(pointer).takeRetainedValue().known(known)
                        }
                    }
                },
                Unmanaged.passRetained(Query(known)).toOpaque()
            )
        }

        public static func availability(
            of policy: AuthenticationPolicy,
            completion: @escaping @MainActor (AuthenticationAvailability) -> Void
        ) {
            query { completion($0.availability(of: policy)) }
        }

        public static func authenticate(
            reason: String,
            policy: AuthenticationPolicy,
            window: UnsafeMutableRawPointer?,
            completion: @escaping @MainActor (Result<Authentication, AuthenticationError>) -> Void
        ) -> @MainActor () -> Void {
            let dialog = WindowsAuthenticationProvider(completion)
            query { dialog.open(reason, policy, $0, window: window) }
            return { dialog.cancel() }
        }

        private var completion:
            (@MainActor (Result<Authentication, AuthenticationError>) -> Void)?
        private var handle: OpaquePointer?

        private init(
            _ completion: @escaping @MainActor (
                Result<Authentication, AuthenticationError>
            ) -> Void
        ) {
            self.completion = completion
        }

        private func open(
            _ reason: String, _ policy: AuthenticationPolicy, _ facts: Facts,
            window: UnsafeMutableRawPointer?
        ) {
            guard completion != nil else { return }  // cancelled meanwhile / 期間已取消
            if let error = facts.availability(of: policy).error {
                end(.failure(error))
                return
            }
            handle = Array(reason.utf16 + [0]).withUnsafeBufferPointer { text in
                scui_win_auth_start(
                    window,
                    text.baseAddress,
                    facts.hello == 0 ? 1 : 0,
                    { @Sendable context, status, call, answer in
                        let report = DeviceServiceReport(
                            service: "Windows",
                            call: call.map { String(cString: $0) } ?? "",
                            answer: answer.map { String(cString: $0) } ?? "")
                        let address = UInt(bitPattern: context)
                        DispatchQueue.main.async {
                            MainActor.assumeIsolated {
                                guard let pointer = UnsafeRawPointer(bitPattern: address) else {
                                    return
                                }
                                Unmanaged<WindowsAuthenticationProvider>.fromOpaque(pointer)
                                    .takeRetainedValue().finished(status, report)
                            }
                        }
                    },
                    Unmanaged.passRetained(self).toOpaque()
                )
            }
        }

        private func finished(_ status: Int32, _ report: DeviceServiceReport) {
            if let handle { scui_win_auth_release(handle) }
            handle = nil
            switch Int(status) {
                case SCUI_WIN_AUTH_HELLO:
                    // Windows does not say whether it was the finger, the face or the PIN.
                    // Windows 不會說是指紋、臉部還是 PIN。
                    end(.success(Authentication(method: .unspecified, report: report)))
                case SCUI_WIN_AUTH_PASSWORD:
                    end(.success(Authentication(method: .passcode, report: report)))
                case SCUI_WIN_AUTH_CANCELLED: end(.failure(.cancelled(report)))
                case SCUI_WIN_AUTH_REJECTED: end(.failure(.rejected(report)))
                case SCUI_WIN_AUTH_LOCKED_OUT: end(.failure(.lockedOut(report)))
                default: end(.failure(.failed(report)))
            }
        }

        private func cancel() {
            if let handle {
                scui_win_auth_cancel(handle)
            } else {
                end(
                    .failure(
                        .cancelled(
                            DeviceServiceReport(
                                service: "Windows", call: "the app",
                                answer: "cancelled before the dialog opened"))))
            }
        }

        private func end(_ result: Result<Authentication, AuthenticationError>) {
            let finish = completion
            completion = nil
            finish?(result)
        }
    }
#endif
