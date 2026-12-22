extension BackendFeatures {
    /// Backend methods for haptic feedback, used by
    /// ``View/sensoryFeedback(_:trigger:)`` and
    /// ``EnvironmentValues/playSensoryFeedback``.
    ///
    /// The service follows the operating system, not the UI toolkit:
    /// ``MacSensoryFeedbackProvider`` serves AppKit and GTK on macOS,
    /// ``WindowsSensoryFeedbackProvider`` WinUI and GTK on Windows. All five
    /// shipped backends implement it (CLAUDE.md).
    ///
    /// 觸覺回饋的 backend 方法，由 ``View/sensoryFeedback(_:trigger:)`` 與 ``EnvironmentValues/playSensoryFeedback`` 使用。
    /// 服務跟著作業系統，不跟 UI toolkit:macOS 上的 AppKit 與 GTK 共用 ``MacSensoryFeedbackProvider``,Windows 上的 WinUI
    /// 與 GTK 共用 ``WindowsSensoryFeedbackProvider``。已發布的五個 backend 全部實作(CLAUDE.md)。
    @MainActor
    public protocol SensoryFeedbacks: Core {
        /// Plays `feedback`. `completion` is called once, on the main actor, with
        /// what the system was asked and answered; a device with no actuator is
        /// ``SensoryFeedbackError/unavailable(_:)``.
        /// 播放 `feedback`。`completion` 在 main actor 上呼叫一次，帶著向系統問了什麼與它的回答；沒有致動器的裝置是
        /// ``SensoryFeedbackError/unavailable(_:)``。
        func playSensoryFeedback(
            _ feedback: SensoryFeedback,
            window: Window?,
            completion: @escaping @MainActor (
                Result<SensoryFeedbackReport, SensoryFeedbackError>
            ) -> Void
        )
    }
}
