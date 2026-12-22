#if os(Windows)
    import Foundation
    import WindowsDeviceServices

    /// Haptics on Windows, shared by WinUIBackend and GtkBackend: the haptic
    /// touchpad, pen or mouse in use (`InputHapticsManager`), then the device's
    /// own motor (`VibrationDevice`). See `WindowsDeviceServices/haptics.c`.
    /// Windows 的觸覺，由 WinUIBackend 與 GtkBackend 共用：先是使用中的觸覺觸控板、筆或滑鼠(`InputHapticsManager`),
    /// 再是裝置本身的馬達(`VibrationDevice`)。見 `WindowsDeviceServices/haptics.c`。
    @MainActor
    public enum WindowsSensoryFeedbackProvider {
        /// The HID haptics usages (HID Usage Tables, page 0x0E).
        /// HID 觸覺 usage(HID Usage Tables,page 0x0E)。
        enum Waveform {
            static let click: UInt16 = 0x1003
            static let press: UInt16 = 0x1006
            static let release: UInt16 = 0x1007
            static let success: UInt16 = 0x1009
            static let error: UInt16 = 0x100A
            static let collide: UInt16 = 0x1012
            static let align: UInt16 = 0x1013
            static let step: UInt16 = 0x1014
            static let grow: UInt16 = 0x1015
        }

        static func waveform(for feedback: SensoryFeedback) -> (UInt16, intensity: Double) {
            switch feedback.kind {
                case .success, .pathComplete: (Waveform.success, 1)
                case .warning: (Waveform.error, 0.6)
                case .error: (Waveform.error, 1)
                case .selection, .levelChange: (Waveform.step, 0.6)
                case .increase: (Waveform.grow, 1)
                case .decrease: (Waveform.collide, 0.6)
                case .start: (Waveform.press, 1)
                case .stop: (Waveform.release, 1)
                case .alignment: (Waveform.align, 1)
                case .impact(let style, let intensity): (Waveform.click, style.magnitude * intensity)
            }
        }

        private final class Pending {
            let completion: @MainActor (Result<SensoryFeedbackReport, SensoryFeedbackError>) -> Void
            init(
                _ completion: @escaping @MainActor (
                    Result<SensoryFeedbackReport, SensoryFeedbackError>
                ) -> Void
            ) {
                self.completion = completion
            }
        }

        public static func play(
            _ feedback: SensoryFeedback,
            completion: @escaping @MainActor (
                Result<SensoryFeedbackReport, SensoryFeedbackError>
            ) -> Void
        ) {
            let (waveform, intensity) = waveform(for: feedback)
            let context = Unmanaged.passRetained(Pending(completion)).toOpaque()
            scui_win_haptics_play(
                waveform, Waveform.click, intensity,
                // @Sendable: called on a worker thread. Without it the closure is main-actor code
                // and the runtime stops the process there (P143 on Windows, CI run 51053526088).
                // @Sendable:會在 worker 執行緒上呼叫。少了它,closure 就是 main actor 的程式碼,runtime 會在那裡中止行程
                // (Windows 上的 P143,CI run 51053526088)。
                { @Sendable context, status, call, answer in
                    let report = SensoryFeedbackReport(
                        service: "Windows.Devices.Haptics",
                        call: call.map { String(cString: $0) } ?? "",
                        answer: answer.map { String(cString: $0) } ?? ""
                    )
                    // The address, which can cross to the main queue. / 位址，可以跨到 main queue。
                    let address = UInt(bitPattern: context)
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            guard let pointer = UnsafeMutableRawPointer(bitPattern: address) else { return }
                            let pending = Unmanaged<Pending>.fromOpaque(pointer).takeRetainedValue()
                            switch status {
                                case 1: pending.completion(.success(report))
                                case 0: pending.completion(.failure(.unavailable(report)))
                                default: pending.completion(.failure(.failed(report)))
                            }
                        }
                    }
                },
                context
            )
        }
    }
#endif
