import AndroidKit
import Foundation
import SwiftJava
@_spi(Backends) import SwiftCrossUI

// Authentication on Android: the platform's BiometricPrompt, through swift-java. Its callback is an
// abstract class, so Kotlin/SwiftBiometricCallback.kt hands it to a SwiftCallback.
//
// Biometrics are asked for as BIOMETRIC_STRONG (class 3), what LAContext guarantees on Apple's
// systems; a phone whose face unlock is only class 2 answers "not enrolled" for it, and the
// passcode is there for .biometricsOrPasscode. The manifest needs USE_BIOMETRIC.
//
// Android 上的驗證：平台的 BiometricPrompt,經由 swift-java。它的 callback 是抽象類別，因此由 Kotlin/SwiftBiometricCallback.kt 交給
// SwiftCallback。生物辨識以 BIOMETRIC_STRONG(class 3)要求，也就是 LAContext 在 Apple 系統上所保證的等級；臉部解鎖只有 class 2 的手機
// 會回答「未登錄」,而 .biometricsOrPasscode 仍有密碼可用。manifest 需要 USE_BIOMETRIC。

@JavaClass("android.hardware.biometrics.BiometricManager")
class AndroidBiometricManager: JavaObject {
    /// Throws SecurityException without USE_BIOMETRIC. 沒有 USE_BIOMETRIC 時丟出 SecurityException。
    @JavaMethod func canAuthenticate(_ authenticators: Int32) throws -> Int32
}

@JavaClass("android.hardware.biometrics.BiometricPrompt$AuthenticationCallback")
class AndroidBiometricPromptCallback: JavaObject {}

/// The Swift side of `Kotlin/SwiftBiometricCallback.kt`. `Kotlin/SwiftBiometricCallback.kt` 的 Swift 側。
@JavaClass(
    "dev.swiftcrossui.androidbackend.SwiftBiometricCallback",
    extends: AndroidBiometricPromptCallback.self
)
class SwiftBiometricCallback: AndroidBiometricPromptCallback {
    @JavaMethod
    @_nonoverride convenience init(_ callback: SwiftCallback?, environment: JNIEnvironment? = nil)
}

@JavaClass("android.hardware.biometrics.BiometricPrompt")
class AndroidBiometricPrompt: JavaObject {
    @JavaMethod
    func authenticate(
        _ cancel: AndroidKit.CancellationSignal?,
        _ executor: AndroidExecutor?,
        _ callback: AndroidBiometricPromptCallback?
    ) throws
}

@JavaClass("android.hardware.biometrics.BiometricPrompt$Builder")
class AndroidBiometricPromptBuilder: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(
        _ context: AndroidKit.Context?, environment: JNIEnvironment? = nil)

    @JavaMethod func setTitle(_ title: CharSequence?) -> AndroidBiometricPromptBuilder?
    @JavaMethod func setAllowedAuthenticators(_ types: Int32) -> AndroidBiometricPromptBuilder?
    @JavaMethod
    func setNegativeButton(
        _ text: CharSequence?,
        _ executor: AndroidExecutor?,
        _ listener: AndroidKit.DialogInterface.OnClickListener?
    ) -> AndroidBiometricPromptBuilder?
    @JavaMethod func build() throws -> AndroidBiometricPrompt?
}

extension AndroidBackend: BackendFeatures.DeviceAuthentication {
    private static let service = "android.hardware.biometrics"

    private static func biometryType() -> BiometryType {
        guard let packages = activity.getPackageManager() else { return .none }
        if packages.hasSystemFeature("android.hardware.fingerprint") { return .fingerprint }
        if packages.hasSystemFeature("android.hardware.biometrics.face") { return .face }
        return packages.hasSystemFeature("android.hardware.biometrics.iris") ? .iris : .none
    }

    /// BiometricManager.Authenticators: BIOMETRIC_STRONG 0x000F, DEVICE_CREDENTIAL 0x8000.
    private static func authenticators(_ policy: AuthenticationPolicy) -> Int32 {
        policy == .biometrics ? 0x000F : 0x800F
    }

    private static func availability(of policy: AuthenticationPolicy) -> AuthenticationAvailability {
        let type = biometryType()
        let isSecure =
            activity.getSystemService("keyguard")?.as(AndroidKit.KeyguardManager.self)?
            .isDeviceSecure() ?? false
        let types = authenticators(policy)
        let call = "BiometricManager.canAuthenticate(0x\(String(types, radix: 16)))"
        func report(_ answer: String) -> DeviceServiceReport {
            DeviceServiceReport(
                service: service, call: call,
                answer: "\(answer), biometryType \(type.rawValue), isDeviceSecure \(isSecure)")
        }
        guard let manager = activity.getSystemService("biometric")?.as(AndroidBiometricManager.self)
        else {
            let none = report("no biometric service")
            return AuthenticationAvailability(
                biometryType: type, error: .unavailable(none), report: none)
        }
        let answer: Int32
        do {
            answer = try manager.canAuthenticate(types)
        } catch {
            let refused = report("\(error)")
            return AuthenticationAvailability(
                biometryType: type, error: .notAuthorized(refused), report: refused)
        }
        let names: [Int32: String] = [
            0: "BIOMETRIC_SUCCESS", 1: "BIOMETRIC_ERROR_HW_UNAVAILABLE",
            11: "BIOMETRIC_ERROR_NONE_ENROLLED", 12: "BIOMETRIC_ERROR_NO_HARDWARE",
            15: "BIOMETRIC_ERROR_SECURITY_UPDATE_REQUIRED",
        ]
        let known = report("\(answer) \(names[answer] ?? "")")
        let error: AuthenticationError? =
            switch answer {
                case 0: nil
                case _ where policy == .biometricsOrPasscode && !isSecure: .passcodeNotSet(known)
                case 11: .notEnrolled(known)
                case 12: .unavailable(known)
                default: .failed(known)
            }
        return AuthenticationAvailability(biometryType: type, error: error, report: known)
    }

    public func authenticationAvailability(
        of policy: AuthenticationPolicy,
        completion: @escaping @MainActor (AuthenticationAvailability) -> Void
    ) {
        completion(Self.availability(of: policy))
    }

    public func authenticate(
        reason: String,
        policy: AuthenticationPolicy,
        window: Window?,
        completion: @escaping @MainActor (Result<Authentication, AuthenticationError>) -> Void
    ) -> @MainActor () -> Void {
        // Asked first: BiometricPrompt shows a dialog of its own for some of these errors.
        // 先詢問：對其中某些錯誤,BiometricPrompt 會顯示自己的對話框。
        let availability = Self.availability(of: policy)
        if let error = availability.error {
            completion(.failure(error))
            return {}
        }
        let type = availability.biometryType
        let activity = presentingActivity(for: window)
        let executor = activity.as(AndroidExecutorContext.self)?.getMainExecutor()
        let types = Self.authenticators(policy)
        let call = "BiometricPrompt.authenticate(0x\(String(types, radix: 16)))"
        nonisolated(unsafe) var misses = 0
        @Sendable func report(_ answer: String) -> DeviceServiceReport {
            DeviceServiceReport(service: "android.hardware.biometrics", call: call, answer: answer)
        }

        let callback = SwiftCallback(environment: Self.env) { event, args in
            // On the main executor. / 在 main executor 上。
            func number(_ index: Int) -> Int32 {
                index < args.count ? args[index]?.as(JavaInteger.self)?.intValue() ?? -1 : -1
            }
            let result: Result<Authentication, AuthenticationError>
            switch event {
                case .authenticationSucceeded:
                    // AUTHENTICATION_RESULT_TYPE_DEVICE_CREDENTIAL 1, _BIOMETRIC 2
                    let used = number(0)
                    result = .success(
                        Authentication(
                            method: used == 1
                                ? .passcode : used == 2 ? .biometrics(type) : .unspecified,
                            report: report("onAuthenticationSucceeded, type \(used), \(misses) misses")))
                case .authenticationError:
                    let code = number(0)
                    let text = args.count > 1 ? args[1]?.toString() ?? "" : ""
                    if misses >= 4 && (code == 5 || code == 10) {
                        // The fifth wrong finger usually ends in LOCKOUT (7), but twice on an API 36 emulator the
                        // screen went off instead and the prompt ended as "canceled" (CI runs 51151639270,
                        // 51162092794). A device that is locked now was locked by those fingers; one that is
                        // not, and the user pressed Cancel.
                        // 第五次錯誤指紋通常以 LOCKOUT(7)結束，但在 API 36 模擬器上有兩次改為關閉螢幕，提示以「canceled」結束(CI run
                        // 51151639270、51162092794)。此時裝置若已鎖定，就是被那些指紋鎖住的；沒有鎖定則是使用者按了取消。
                        let ended = "onAuthenticationError \(code) \(text), \(misses) misses"
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 700_000_000)
                            let locked =
                                AndroidBackend.activity.getSystemService("keyguard")?
                                .as(AndroidKit.KeyguardManager.self)?.isDeviceLocked() ?? false
                            let answer = report("\(ended), isDeviceLocked \(locked)")
                            completion(.failure(locked ? .lockedOut(answer) : .cancelled(answer)))
                        }
                        return nil
                    }
                    result = .failure(
                        Self.error(code, report("onAuthenticationError \(code) \(text), \(misses) misses")))
                case .authenticationFailed:
                    // A finger that is not known; the prompt goes on. / 不認得的指紋；提示會繼續。
                    misses += 1
                    log("authenticate: onAuthenticationFailed \(misses)")
                    return nil
                default: return nil
            }
            MainActor.assumeIsolated { completion(result) }
            return nil
        }

        let builder = AndroidBiometricPromptBuilder(
            activity.as(AndroidKit.Context.self), environment: Self.env)
        _ = builder.setTitle(Self.charSequence(from: reason))
        _ = builder.setAllowedAuthenticators(types)
        if policy == .biometrics {
            // Required without a passcode button, and its click does not reach the callback.
            // 沒有密碼按鈕時必須提供，而它的點擊不會送到 callback。
            let cancelled = SwiftCallback(environment: Self.env) { event, _ in
                if event == .dialogClick {
                    MainActor.assumeIsolated {
                        completion(.failure(.cancelled(report("the negative button"))))
                    }
                }
                return nil
            }
            _ = builder.setNegativeButton(
                Self.charSequence(from: activity.getString(17_039_360)),  // android.R.string.cancel
                executor,
                cancelled.as(AndroidKit.DialogInterface.OnClickListener.self))
        }
        let signal = AndroidKit.CancellationSignal(environment: Self.env)
        do {
            try builder.build()?.authenticate(
                signal, executor, SwiftBiometricCallback(callback, environment: Self.env))
        } catch {
            completion(.failure(.failed(report("\(error)"))))
            return {}
        }
        return { signal.cancel() }
    }

    /// `BiometricPrompt.BIOMETRIC_ERROR_*`.
    private nonisolated static func error(
        _ code: Int32, _ report: DeviceServiceReport
    ) -> AuthenticationError {
        switch code {
            // timeout, canceled by the system or the app, by the user, the negative button
            // 逾時、被系統或 app 取消、被使用者取消、negative button
            case 3, 5, 10, 13: .cancelled(report)
            case 7, 9: .lockedOut(report)  // LOCKOUT, LOCKOUT_PERMANENT
            case 11: .notEnrolled(report)
            case 12: .unavailable(report)
            case 14: .passcodeNotSet(report)
            default: .failed(report)
        }
    }
}
