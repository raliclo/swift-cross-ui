@_spi(Backends) import SwiftCrossUI

// InputHapticsManager and VibrationDevice, shared with GtkBackend on Windows. See
// WindowsSensoryFeedbackProvider. / InputHapticsManager 與 VibrationDevice,與 Windows 上的 GtkBackend 共用。
// 見 WindowsSensoryFeedbackProvider。
extension WinUIBackend: BackendFeatures.SensoryFeedbacks {
    public func playSensoryFeedback(
        _ feedback: SensoryFeedback,
        window: Window?,
        completion: @escaping @MainActor (Result<SensoryFeedbackReport, SensoryFeedbackError>) -> Void
    ) {
        WindowsSensoryFeedbackProvider.play(feedback, completion: completion)
    }
}
