import Foundation
import GtkCHelpers
@_spi(Backends) import SwiftCrossUI

// Haptics follow the OS, not GTK (plan-android-jni.md section 6): NSHapticFeedbackManager on macOS
// (shared with AppKitBackend), Windows.Devices.Haptics on Windows (shared with WinUIBackend), and
// feedbackd or the kernel's force feedback on Linux and WSL.
// 觸覺跟著作業系統，而不是 GTK(plan-android-jni.md 第 6 節):macOS 上是 NSHapticFeedbackManager(與 AppKitBackend 共用),
// Windows 上是 Windows.Devices.Haptics(與 WinUIBackend 共用),Linux 與 WSL 上是 feedbackd 或核心的 force feedback。
extension GtkBackend: BackendFeatures.SensoryFeedbacks {
    public func playSensoryFeedback(
        _ feedback: SensoryFeedback,
        window: Window?,
        completion: @escaping @MainActor (Result<SensoryFeedbackReport, SensoryFeedbackError>) -> Void
    ) {
        #if os(Windows)
            WindowsSensoryFeedbackProvider.play(feedback, completion: completion)
        #elseif os(macOS)
            completion(MacSensoryFeedbackProvider.play(feedback))
        #else
            let pulses = feedback.pulses
            let context = Unmanaged.passRetained(PendingFeedback(completion)).toOpaque()
            scui_haptics_play(
                Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName,
                pulses.map(\.strength),
                pulses.map(\.milliseconds),
                Int32(pulses.count),
                { context, status, call, answer in
                    // Called from the GTK main loop. / 由 GTK main loop 呼叫。
                    let report = SensoryFeedbackReport(
                        service: "Linux haptics",
                        call: call.map { String(cString: $0) } ?? "",
                        answer: answer.map { String(cString: $0) } ?? ""
                    )
                    let address = UInt(bitPattern: context)
                    MainActor.assumeIsolated {
                        guard let pointer = UnsafeMutableRawPointer(bitPattern: address) else { return }
                        let pending = Unmanaged<PendingFeedback>.fromOpaque(pointer)
                            .takeRetainedValue()
                        switch status {
                            case 1: pending.completion(.success(report))
                            case 0: pending.completion(.failure(.unavailable(report)))
                            default: pending.completion(.failure(.failed(report)))
                        }
                    }
                },
                context
            )
        #endif
    }
}

#if !os(Windows) && !os(macOS)
    private final class PendingFeedback {
        let completion: @MainActor (Result<SensoryFeedbackReport, SensoryFeedbackError>) -> Void

        init(
            _ completion: @escaping @MainActor (
                Result<SensoryFeedbackReport, SensoryFeedbackError>
            ) -> Void
        ) {
            self.completion = completion
        }
    }
#endif
