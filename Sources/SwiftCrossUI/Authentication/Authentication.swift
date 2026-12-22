import Foundation

/// What may prove that the person at the device is its owner.
/// 什麼可以證明裝置前的人就是它的主人。
public enum AuthenticationPolicy: Equatable, Sendable {
    /// Biometrics only. 只接受生物辨識。
    ///
    /// Windows is the exception: its Windows Hello dialog always offers the
    /// Hello PIN beside the finger or face, and an app cannot remove it.
    /// Windows 是例外：它的 Windows Hello 對話框總是在指紋或臉部旁提供 Hello PIN,app 無法移除。
    case biometrics
    /// Biometrics, or what unlocks the device: its passcode, PIN, pattern or
    /// account password. A device without biometrics asks for that directly.
    /// 生物辨識，或解鎖裝置的方式：密碼、PIN、圖形或帳號密碼。沒有生物辨識的裝置會直接要求後者。
    case biometricsOrPasscode
}

/// The kind of biometrics a device has. 裝置具有的生物辨識種類。
public enum BiometryType: String, Equatable, Sendable {
    case none
    /// Touch ID, or another fingerprint reader. Touch ID 或其他指紋辨識器。
    case fingerprint
    /// Face ID, or another face camera. Face ID 或其他臉部辨識相機。
    case face
    /// Optic ID, or another iris reader. Optic ID 或其他虹膜辨識器。
    case iris
}

/// A successful authentication. 成功的驗證。
public struct Authentication: Equatable, Sendable {
    /// How it was proven. 以什麼方式證明。
    public enum Method: Equatable, Sendable {
        case biometrics(BiometryType)
        case passcode
        /// Biometrics or passcode: the system does not say which (iOS and macOS
        /// for ``AuthenticationPolicy/biometricsOrPasscode``, Windows Hello).
        /// 生物辨識或密碼：系統沒有說是哪一種(iOS 與 macOS 的 ``AuthenticationPolicy/biometricsOrPasscode``、Windows Hello)。
        case unspecified
    }

    public var method: Method
    /// What was asked of the system, and its answer. 向系統問了什麼與它的回答。
    public var report: DeviceServiceReport

    @_spi(Backends)
    public init(method: Method, report: DeviceServiceReport) {
        self.method = method
        self.report = report
    }
}

/// Why nobody was authenticated. 沒有完成驗證的原因。
public enum AuthenticationError: Error, Equatable, CustomStringConvertible {
    /// The system asked, and the finger, face or passcode was wrong.
    /// 系統詢問了，而指紋、臉部或密碼是錯的。
    case rejected(DeviceServiceReport)
    /// The user, the system or the cancelled task closed the dialog.
    /// 使用者、系統或被取消的 task 關閉了對話框。
    case cancelled(DeviceServiceReport)
    /// Too many wrong tries: the system refuses to ask for now.
    /// 錯誤次數過多：系統暫時拒絕再問。
    case lockedOut(DeviceServiceReport)
    /// There is a sensor, but no finger or face is registered.
    /// 有感測器，但沒有登錄指紋或臉部。
    case notEnrolled(DeviceServiceReport)
    /// The device has no passcode to fall back on. 裝置沒有設定可作為備援的密碼。
    case passcodeNotSet(DeviceServiceReport)
    /// The user or a policy does not let this app use the sensor.
    /// 使用者或政策不讓此 app 使用感測器。
    case notAuthorized(DeviceServiceReport)
    /// The device has no biometric sensor, or none that is reachable.
    /// 裝置沒有生物辨識感測器，或沒有可使用的。
    case unavailable(DeviceServiceReport)
    /// The service is there and failed. 有服務，但失敗了。
    case failed(DeviceServiceReport)
    /// The backend in use cannot authenticate: only backends outside the
    /// shipped five (Curses, LVGL, Qt) say this.
    /// 使用中的 backend 無法驗證：只有已發布的五個以外的 backend 會如此回報。
    case unsupported(backend: String)

    public var description: String {
        switch self {
            case .rejected(let report): "not recognised -- \(report)"
            case .cancelled(let report): "authentication cancelled -- \(report)"
            case .lockedOut(let report): "locked out -- \(report)"
            case .notEnrolled(let report): "no biometrics registered -- \(report)"
            case .passcodeNotSet(let report): "no device passcode -- \(report)"
            case .notAuthorized(let report): "not allowed to authenticate -- \(report)"
            case .unavailable(let report): "no biometric hardware -- \(report)"
            case .failed(let report): "authentication failed -- \(report)"
            case .unsupported(let backend): "\(backend) cannot authenticate"
        }
    }
}

/// Whether an ``AuthenticationPolicy`` can be used now, learned without showing
/// anything. 某個 ``AuthenticationPolicy`` 現在能否使用，不顯示任何東西就得知。
public struct AuthenticationAvailability: Equatable, Sendable {
    /// The device's biometrics, registered or not; ``BiometryType/none`` without
    /// a sensor. 裝置的生物辨識，不論是否已登錄；沒有感測器時為 ``BiometryType/none``。
    public var biometryType: BiometryType
    /// Why it cannot be used; `nil` when it can. 不能使用的原因；可以使用時為 `nil`。
    public var error: AuthenticationError?
    /// What was asked, and the answer. 問了什麼與得到的回答。
    public var report: DeviceServiceReport

    public var isAvailable: Bool { error == nil }

    @_spi(Backends)
    public init(
        biometryType: BiometryType, error: AuthenticationError?, report: DeviceServiceReport
    ) {
        self.biometryType = biometryType
        self.error = error
        self.report = report
    }
}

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
        guard let backend = backend as? any BackendFeatures.DeviceAuthentication else {
            let name = "\(type(of: backend))"
            return AuthenticationAvailability(
                biometryType: .none, error: .unsupported(backend: name),
                report: DeviceServiceReport(
                    service: name, call: "BackendFeatures.DeviceAuthentication",
                    answer: "not implemented"))
        }
        return await withCheckedContinuation { continuation in
            backend.authenticationAvailability(of: policy) { continuation.resume(returning: $0) }
        }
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
        guard let backend = backend as? any BackendFeatures.DeviceAuthentication else {
            logger.warnOnce("\(type(of: backend)) cannot authenticate")
            completion(.failure(.unsupported(backend: "\(type(of: backend))")))
            return
        }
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
        present(backend)
        if dialog.isCancelled { dialog.cancel?() }
    }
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

extension BackendFeatures {
    /// Authentication of the device's owner, used by
    /// ``EnvironmentValues/authenticate``. It follows the operating system, not
    /// the UI toolkit: `AppleAuthenticationProvider` serves AppKit, GTK on macOS
    /// and UIKit, `WindowsAuthenticationProvider` WinUI and GTK on Windows. All
    /// five shipped backends implement it (CLAUDE.md).
    ///
    /// 驗證裝置的主人，由 ``EnvironmentValues/authenticate`` 使用。服務跟著作業系統，不跟 UI
    /// toolkit:`AppleAuthenticationProvider` 供 AppKit、macOS 上的 GTK 與 UIKit 使用,`WindowsAuthenticationProvider` 供 WinUI 與
    /// Windows 上的 GTK 使用。已發布的五個 backend 全部實作(CLAUDE.md)。
    @MainActor
    public protocol DeviceAuthentication: Core {
        /// Answers without showing anything. 不顯示任何東西就回答。
        func authenticationAvailability(
            of policy: AuthenticationPolicy,
            completion: @escaping @MainActor (AuthenticationAvailability) -> Void
        )

        /// Shows the system's dialog, and returns what closes it. `completion`
        /// is called on the main actor.
        /// 顯示系統的對話框，回傳用來關閉它的 closure。`completion` 在 main actor 上呼叫。
        func authenticate(
            reason: String,
            policy: AuthenticationPolicy,
            window: Window?,
            completion: @escaping @MainActor (Result<Authentication, AuthenticationError>) -> Void
        ) -> @MainActor () -> Void
    }
}
