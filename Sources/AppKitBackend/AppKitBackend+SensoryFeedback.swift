@_spi(Backends) import SwiftCrossUI

// NSHapticFeedbackManager, shared with GtkBackend on macOS. See MacSensoryFeedbackProvider.
// NSHapticFeedbackManager,與 macOS 上的 GtkBackend 共用。見 MacSensoryFeedbackProvider。
extension AppKitBackend: BackendFeatures.SensoryFeedbacks {
    public func playSensoryFeedback(
        _ feedback: SensoryFeedback,
        window: Window?,
        completion: @escaping @MainActor (Result<SensoryFeedbackReport, SensoryFeedbackError>) -> Void
    ) {
        completion(MacSensoryFeedbackProvider.play(feedback))
    }
}
