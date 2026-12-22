extension View {
    /// Plays `feedback` when `trigger` changes, as SwiftUI's modifier does. The
    /// first value plays nothing. `trigger` 改變時播放 `feedback`,與 SwiftUI 的 modifier 相同。第一個值不播放。
    ///
    /// ```swift
    /// Button("Save") { saves += 1 }
    ///     .sensoryFeedback(.success, trigger: saves)
    /// ```
    ///
    /// A device without haptic hardware does nothing; see
    /// ``View/onSensoryFeedback(perform:)`` to learn that.
    /// 沒有觸覺硬體的裝置什麼也不做；要得知這件事，見 ``View/onSensoryFeedback(perform:)``。
    public func sensoryFeedback<T: Equatable>(
        _ feedback: SensoryFeedback,
        trigger: T
    ) -> some View {
        SensoryFeedbackModifier(content: self, trigger: trigger) { _, _ in feedback }
    }

    /// Plays `feedback` when `trigger` changes and `condition`, given the old
    /// and new value, is true.
    /// `trigger` 改變且 `condition`(以舊值與新值呼叫)為 true 時播放 `feedback`。
    public func sensoryFeedback<T: Equatable>(
        _ feedback: SensoryFeedback,
        trigger: T,
        condition: @escaping (_ oldValue: T, _ newValue: T) -> Bool
    ) -> some View {
        SensoryFeedbackModifier(content: self, trigger: trigger) { old, new in
            condition(old, new) ? feedback : nil
        }
    }

    /// Plays the feedback `feedback` returns for a change of `trigger`; `nil`
    /// plays nothing. `trigger` 改變時播放 `feedback` 所回傳的回饋；回傳 `nil` 則不播放。
    public func sensoryFeedback<T: Equatable>(
        trigger: T,
        _ feedback: @escaping (_ oldValue: T, _ newValue: T) -> SensoryFeedback?
    ) -> some View {
        SensoryFeedbackModifier(content: self, trigger: trigger, feedback: feedback)
    }

    /// Calls `action` with the outcome of every feedback the
    /// ``View/sensoryFeedback(_:trigger:)`` modifiers inside this view play.
    ///
    /// Not in SwiftUI. For an app that wants another cue -- a sound, a flash --
    /// where the device answers ``SensoryFeedbackError/unavailable(_:)``.
    ///
    /// 以此 view 內各 ``View/sensoryFeedback(_:trigger:)`` modifier 每次播放的結果呼叫 `action`。SwiftUI 沒有這個。
    /// 供想在裝置回答 ``SensoryFeedbackError/unavailable(_:)`` 時改用其他提示(聲音、閃光)的 app 使用。
    public func onSensoryFeedback(
        perform action: @escaping @MainActor (
            SensoryFeedback, Result<SensoryFeedbackReport, SensoryFeedbackError>
        ) -> Void
    ) -> some View {
        environment(\.sensoryFeedbackObserver, SensoryFeedbackObserver(action: action))
    }
}

/// Who hears how a feedback went. 得知回饋結果的對象。
struct SensoryFeedbackObserver {
    var action: @MainActor (
        SensoryFeedback, Result<SensoryFeedbackReport, SensoryFeedbackError>
    ) -> Void
}

private struct SensoryFeedbackObserverKey: EnvironmentKey {
    static var defaultValue: SensoryFeedbackObserver? { nil }
}

extension EnvironmentValues {
    var sensoryFeedbackObserver: SensoryFeedbackObserver? {
        get { self[SensoryFeedbackObserverKey.self] }
        set { self[SensoryFeedbackObserverKey.self] = newValue }
    }
}

struct SensoryFeedbackModifier<Content: View, T: Equatable>: View {
    @Environment(\.playSensoryFeedback) var play
    @Environment(\.sensoryFeedbackObserver) var observer

    var content: Content
    var trigger: T
    var feedback: (_ oldValue: T, _ newValue: T) -> SensoryFeedback?

    init(
        content: Content,
        trigger: T,
        feedback: @escaping (_ oldValue: T, _ newValue: T) -> SensoryFeedback?
    ) {
        self.content = content
        self.trigger = trigger
        self.feedback = feedback
    }

    var body: some View {
        content.onChange(of: trigger) { old, new in
            guard let feedback = feedback(old, new) else { return }
            play.play(feedback) { [observer] result in
                logger.debug(
                    "sensory feedback",
                    metadata: ["feedback": "\(feedback)", "result": "\(result)"])
                observer?.action(feedback, result)
            }
        }
    }
}
