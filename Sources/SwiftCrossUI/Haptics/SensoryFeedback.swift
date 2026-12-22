/// A tap, tick or buzz that answers something the user or the app did, as
/// SwiftUI's `SensoryFeedback`.
///
/// Played by ``View/sensoryFeedback(_:trigger:)`` or, in code, by
/// ``EnvironmentValues/playSensoryFeedback``. The value says what the feedback
/// means; each operating system has its own way of making it felt:
///
/// | OS | Service |
/// | --- | --- |
/// | iOS | `UINotificationFeedbackGenerator`, `UISelectionFeedbackGenerator`, `UIImpactFeedbackGenerator` |
/// | macOS (AppKit and GTK) | `NSHapticFeedbackManager`, on a Force Touch trackpad |
/// | Android | `View.performHapticFeedback` |
/// | Windows (WinUI and GTK) | `InputHapticsManager` (touchpad, pen, mouse), then `VibrationDevice` |
/// | Linux (GTK) | feedbackd, then the kernel's force feedback (`FF_HAPTIC`, `FF_RUMBLE`) |
///
/// A device without a haptic actuator answers
/// ``SensoryFeedbackError/unavailable(_:)``, which names what was asked and what
/// it said.
///
/// 對使用者或 app 的動作做出回應的一次輕敲、刻度感或震動，與 SwiftUI 的 `SensoryFeedback` 相同。由
/// ``View/sensoryFeedback(_:trigger:)`` 播放，或在程式碼中由 ``EnvironmentValues/playSensoryFeedback`` 播放。這個值
/// 說的是回饋的意義；各作業系統以自己的方式讓人感覺到它(見上表)。沒有觸覺致動器的裝置回答
/// ``SensoryFeedbackError/unavailable(_:)``,並指名問了什麼、得到什麼回答。
public struct SensoryFeedback: Equatable, Sendable {
    /// What the feedback means. 回饋的意義。
    @_spi(Backends)
    public enum Kind: Equatable, Sendable {
        case success, warning, error, selection, increase, decrease, start, stop
        case alignment, levelChange, pathComplete
        /// `intensity` is 0...1. / `intensity` 為 0...1。
        case impact(ImpactStyle, intensity: Double)
    }

    /// The weight or flexibility of an impact. 碰撞的重量或硬度。
    @_spi(Backends)
    public enum ImpactStyle: Equatable, Sendable {
        case light, medium, heavy, rigid, solid, soft

        /// Strength at full intensity, 0...1. 全強度時的力道,0...1。
        public var magnitude: Double {
            switch self {
                case .light: 0.4
                case .medium, .rigid, .solid, .soft: 0.7
                case .heavy: 1
            }
        }

        /// Pulse length on a motor: a rigid object rings short, a soft one long.
        /// 馬達上的脈衝長度：堅硬的物件響得短，柔軟的長。
        var milliseconds: UInt32 {
            switch self {
                case .rigid: 20
                case .soft: 50
                default: 35
            }
        }
    }

    @_spi(Backends)
    public let kind: Kind

    /// A task or action completed. 任務或動作已完成。
    public static let success = SensoryFeedback(kind: .success)
    /// A task or action produced a warning. 任務或動作產生了警告。
    public static let warning = SensoryFeedback(kind: .warning)
    /// An error occurred. 發生了錯誤。
    public static let error = SensoryFeedback(kind: .error)
    /// A UI element's value is changing. UI 元素的值正在改變。
    public static let selection = SensoryFeedback(kind: .selection)
    /// An important value rose above a significant threshold. 重要的值升到某個門檻之上。
    public static let increase = SensoryFeedback(kind: .increase)
    /// An important value fell below a significant threshold. 重要的值降到某個門檻之下。
    public static let decrease = SensoryFeedback(kind: .decrease)
    /// An activity started. 活動開始。
    public static let start = SensoryFeedback(kind: .start)
    /// An activity stopped. 活動停止。
    public static let stop = SensoryFeedback(kind: .stop)
    /// A dragged item lined up with something. 拖曳的項目與某物對齊。
    public static let alignment = SensoryFeedback(kind: .alignment)
    /// Movement between discrete levels of pressure. 在離散的壓力層級之間移動。
    public static let levelChange = SensoryFeedback(kind: .levelChange)
    /// A drawn path was completed. 繪製的路徑已完成。
    public static let pathComplete = SensoryFeedback(kind: .pathComplete)
    /// A physical impact: two UI objects colliding. 實體碰撞：兩個 UI 物件相撞。
    public static let impact = SensoryFeedback.impact()

    /// The weight of the objects in an impact. 碰撞物件的重量。
    public struct Weight: Equatable, Sendable {
        let style: ImpactStyle
        public static let light = Weight(style: .light)
        public static let medium = Weight(style: .medium)
        public static let heavy = Weight(style: .heavy)
    }

    /// How rigid the objects in an impact are. 碰撞物件的硬度。
    public struct Flexibility: Equatable, Sendable {
        let style: ImpactStyle
        public static let rigid = Flexibility(style: .rigid)
        public static let solid = Flexibility(style: .solid)
        public static let soft = Flexibility(style: .soft)
    }

    /// An impact of objects of `weight`; `intensity` is 0...1.
    /// `weight` 重量之物件的碰撞;`intensity` 為 0...1。
    public static func impact(weight: Weight = .medium, intensity: Double = 1) -> SensoryFeedback {
        SensoryFeedback(kind: .impact(weight.style, intensity: clamped(intensity)))
    }

    /// An impact of objects of `flexibility`; `intensity` is 0...1.
    /// `flexibility` 硬度之物件的碰撞;`intensity` 為 0...1。
    public static func impact(
        flexibility: Flexibility, intensity: Double = 1
    ) -> SensoryFeedback {
        SensoryFeedback(kind: .impact(flexibility.style, intensity: clamped(intensity)))
    }

    private static func clamped(_ intensity: Double) -> Double {
        intensity.isFinite ? min(max(intensity, 0), 1) : 0
    }

    /// The feedback as motor pulses, for the systems that drive a motor
    /// directly (Linux): strength 0...1 and length in milliseconds, a pulse of
    /// strength 0 being a pause.
    /// 以馬達脈衝表示的回饋，供直接驅動馬達的系統(Linux)使用：強度 0...1 與毫秒長度，強度 0 是停頓。
    @_spi(Backends)
    public var pulses: [(strength: Double, milliseconds: UInt32)] {
        switch kind {
            case .success: [(0.5, 30), (0, 80), (0.9, 40)]
            case .warning: [(0.9, 40), (0, 100), (0.6, 40)]
            case .error: [(0.8, 40), (0, 60), (0.8, 40), (0, 60), (1, 60)]
            case .selection, .alignment, .levelChange: [(0.4, 15)]
            case .increase, .pathComplete: [(0.4, 15), (0, 40), (0.7, 25)]
            case .decrease: [(0.7, 25), (0, 40), (0.4, 15)]
            case .start: [(0.8, 40)]
            case .stop: [(0.8, 30), (0, 60), (0.8, 30)]
            case .impact(let style, let intensity):
                [(style.magnitude * intensity, style.milliseconds)]
        }
    }
}

extension SensoryFeedback: CustomStringConvertible {
    public var description: String {
        switch kind {
            case .impact(let style, let intensity): "impact(\(style), intensity: \(intensity))"
            default: "\(kind)"
        }
    }
}

/// What was asked of the operating system to play a ``SensoryFeedback``, and
/// what it answered. 為了播放 ``SensoryFeedback`` 向作業系統提出的要求，以及它的回答。
public struct SensoryFeedbackReport: Equatable, Sendable, CustomStringConvertible {
    /// The service, e.g. "UIFeedbackGenerator". 服務。
    public var service: String
    /// The call made, with its argument. 所做的呼叫與其引數。
    public var call: String
    /// What the system answered; "no answer" for a call that returns nothing.
    /// 系統的回答；呼叫沒有回傳值時為「no answer」。
    public var answer: String

    public init(service: String, call: String, answer: String) {
        self.service = service
        self.call = call
        self.answer = answer
    }

    public var description: String {
        "\(service): \(call) -> \(answer)"
    }
}

/// Why a ``SensoryFeedback`` was not played. ``SensoryFeedback`` 沒有播放的原因。
public enum SensoryFeedbackError: Error, Equatable, CustomStringConvertible {
    /// The device has no haptic actuator. The report names what was asked and
    /// what it answered. 裝置沒有觸覺致動器；report 指名問了什麼、得到什麼回答。
    case unavailable(SensoryFeedbackReport)
    /// There is an actuator, but the system refused or failed: haptics turned
    /// off in settings, no permission to the device.
    /// 有致動器，但系統拒絕或失敗：設定中關閉了觸覺、沒有存取裝置的權限。
    case failed(SensoryFeedbackReport)
    /// The backend in use plays no feedback: only backends outside the shipped
    /// five (Curses, LVGL, Qt) say this.
    /// 使用中的 backend 不播放回饋：只有已發布的五個以外的 backend 會如此回報。
    case unsupported(backend: String)

    public var description: String {
        switch self {
            case .unavailable(let report): "no haptic hardware -- \(report)"
            case .failed(let report): "haptics failed -- \(report)"
            case .unsupported(let backend): "\(backend) plays no sensory feedback"
        }
    }
}

/// Plays a ``SensoryFeedback`` now; see ``EnvironmentValues/playSensoryFeedback``.
/// 立刻播放一個 ``SensoryFeedback``;見 ``EnvironmentValues/playSensoryFeedback``。
@MainActor
public struct PlaySensoryFeedbackAction {
    let backend: any BaseAppBackend
    let window: Any?

    /// Plays `feedback` and returns what the system was asked and answered.
    /// Throws ``SensoryFeedbackError`` when nothing was felt.
    /// 播放 `feedback`,回傳向系統問了什麼、得到什麼回答。沒有播放時丟出 ``SensoryFeedbackError``。
    @discardableResult
    public func callAsFunction(_ feedback: SensoryFeedback) async throws -> SensoryFeedbackReport {
        try await withCheckedThrowingContinuation { continuation in
            play(feedback) { continuation.resume(with: $0) }
        }
    }

    func play(
        _ feedback: SensoryFeedback,
        completion: @escaping @MainActor (Result<SensoryFeedbackReport, SensoryFeedbackError>) -> Void
    ) {
        guard let backend = backend as? any BackendFeatures.SensoryFeedbacks else {
            logger.warnOnce("\(type(of: backend)) does not play sensory feedback")
            completion(.failure(.unsupported(backend: "\(type(of: backend))")))
            return
        }
        func play<Backend: BackendFeatures.SensoryFeedbacks>(_ backend: Backend) {
            backend.playSensoryFeedback(
                feedback, window: window as? Backend.Window, completion: completion)
        }
        play(backend)
    }
}

extension EnvironmentValues {
    /// Plays a ``SensoryFeedback`` from code, and says whether it was played.
    ///
    /// SwiftUI has only the modifier. This is for feedback that no value
    /// triggers, and for an app that wants another cue where there is no haptic
    /// hardware.
    ///
    /// 從程式碼播放 ``SensoryFeedback``,並說明有沒有播放。SwiftUI 只有 modifier;這是給沒有值可觸發的回饋，以及
    /// 想在沒有觸覺硬體時改用其他提示的 app。
    @MainActor
    public var playSensoryFeedback: PlaySensoryFeedbackAction {
        PlaySensoryFeedbackAction(backend: backend, window: window)
    }
}
