@_spi(Backends) import SwiftCrossUI

// Records what was played, for tests. / 記錄播放了什麼，供測試使用。
extension DummyBackend: BackendFeatures.SensoryFeedbacks {
    public func playSensoryFeedback(
        _ feedback: SensoryFeedback,
        window: Window?,
        completion: @escaping @MainActor (Result<SensoryFeedbackReport, SensoryFeedbackError>) -> Void
    ) {
        playedSensoryFeedback.append(feedback)
        completion(
            .success(
                SensoryFeedbackReport(service: "DummyBackend", call: "\(feedback)", answer: "recorded")))
    }
}
