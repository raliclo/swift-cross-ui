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

extension BackendFeatures {
    /// Authentication of the device's owner, used by `\.authenticate` of the module
    /// SwiftCrossUIAuthentication. AndroidBackend, WinUIBackend and GtkBackend
    /// (Windows, Linux) implement it; on Apple's systems that module calls
    /// LocalAuthentication itself, for the reason ``DeviceLocations`` gives.
    ///
    /// 驗證裝置的主人，由 SwiftCrossUIAuthentication 模組的 `\.authenticate` 使用。AndroidBackend、WinUIBackend 與
    /// GtkBackend(Windows、Linux)實作它；在 Apple 的系統上由該模組自己呼叫 LocalAuthentication,理由見 ``DeviceLocations``。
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
