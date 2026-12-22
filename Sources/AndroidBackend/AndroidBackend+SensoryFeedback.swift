import AndroidKit
import SwiftJava
@_spi(Backends) import SwiftCrossUI

// View.performHapticFeedback, which needs no VIBRATE permission, follows the user's touch-feedback
// setting and says whether it played. The vibrator is asked first, so "this device has no motor" is
// told apart from "the user turned it off".
// View.performHapticFeedback 不需要 VIBRATE 權限、遵從使用者的觸覺回饋設定，並回答有沒有播放。先詢問震動器，才能區分「這個裝置
// 沒有馬達」與「使用者關掉了它」。
extension AndroidBackend: BackendFeatures.SensoryFeedbacks {
    public func playSensoryFeedback(
        _ feedback: SensoryFeedback,
        window: Window?,
        completion: @escaping @MainActor (Result<SensoryFeedbackReport, SensoryFeedbackError>) -> Void
    ) {
        let activity = presentingActivity(for: window)
        let vibrator = activity.getSystemService("vibrator_manager")?
            .as(AndroidKit.VibratorManager.self)?
            .getDefaultVibrator()
        guard let vibrator, vibrator.hasVibrator() else {
            completion(
                .failure(
                    .unavailable(
                        SensoryFeedbackReport(
                            service: "android.os.VibratorManager",
                            call: "getDefaultVibrator().hasVibrator()",
                            answer: vibrator == nil ? "no vibrator service" : "false"))))
            return
        }

        let (constant, name) = Self.hapticConstant(for: feedback)
        let view = activity.getWindow()?.getDecorView()
        let played = view?.performHapticFeedback(constant) ?? false
        let report = SensoryFeedbackReport(
            service: "android.view.View",
            call: "performHapticFeedback(\(name) = \(constant))",
            answer: "\(played)"
        )
        completion(played ? .success(report) : .failure(.failed(report)))
    }

    /// `HapticFeedbackConstants`, by value: public constants, the newest from API 34.
    /// `HapticFeedbackConstants` 的值：公開常數，最新的來自 API 34。
    private static func hapticConstant(for feedback: SensoryFeedback) -> (Int32, String) {
        switch feedback.kind {
            case .success, .pathComplete: return (16, "CONFIRM")
            case .warning, .error: return (17, "REJECT")
            case .selection: return (27, "SEGMENT_FREQUENT_TICK")
            case .increase, .decrease, .levelChange: return (26, "SEGMENT_TICK")
            case .start: return (12, "GESTURE_START")
            case .stop: return (13, "GESTURE_END")
            case .alignment: return (23, "GESTURE_THRESHOLD_ACTIVATE")
            case .impact(let style, let intensity):
                // The constants carry no strength, so weight times intensity picks one of three.
                // 這些常數不帶強度，因此以重量乘強度從三個裡選一個。
                switch style.magnitude * intensity {
                    case ..<0.45: return (4, "CLOCK_TICK")
                    case ..<0.85: return (6, "CONTEXT_CLICK")
                    default: return (0, "LONG_PRESS")
                }
        }
    }
}
