#if os(macOS)
    import AppKit
    import IOKit

    /// Haptics on macOS: `NSHapticFeedbackManager`, shared by AppKitBackend and
    /// GtkBackend. Only a Force Touch trackpad can be felt, and `perform` returns
    /// nothing whether there is one or not. So the I/O registry is asked first:
    /// a trackpad with an actuator is an `AppleMultitouchDevice` whose
    /// `ActuationSupported` is true, built in or a Magic Trackpad. A Mac mini
    /// (Mac16,10, 2026-12-22) has no such device at all.
    ///
    /// macOS 的觸覺:`NSHapticFeedbackManager`,由 AppKitBackend 與 GtkBackend 共用。只有 Force Touch 觸控板感覺得到，
    /// 而 `perform` 不論有沒有都不回傳任何東西，所以先問 I/O registry:有致動器的觸控板是一個 `ActuationSupported` 為
    /// true 的 `AppleMultitouchDevice`,內建或 Magic Trackpad 皆然。Mac mini(Mac16,10,2026-12-22)完全沒有這種裝置。
    @MainActor
    public enum MacSensoryFeedbackProvider {
        public static func play(
            _ feedback: SensoryFeedback
        ) -> Result<SensoryFeedbackReport, SensoryFeedbackError> {
            let devices = actuationSupport()
            guard devices.contains(true) else {
                return .failure(
                    .unavailable(
                        SensoryFeedbackReport(
                            service: "I/O Registry",
                            call: "IOServiceMatching(\"AppleMultitouchDevice\").ActuationSupported",
                            answer: devices.isEmpty
                                ? "no multitouch device"
                                : "false on all \(devices.count) multitouch devices"
                        )))
            }
            let pattern: NSHapticFeedbackManager.FeedbackPattern
            let name: String
            switch feedback.kind {
                case .alignment, .pathComplete: (pattern, name) = (.alignment, "alignment")
                case .levelChange, .increase, .decrease, .selection:
                    (pattern, name) = (.levelChange, "levelChange")
                default: (pattern, name) = (.generic, "generic")
            }
            NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
            return .success(
                SensoryFeedbackReport(
                    service: "NSHapticFeedbackManager",
                    call: "perform(.\(name), performanceTime: .now)",
                    answer: "no answer; ActuationSupported is true"
                ))
        }

        /// `ActuationSupported` of every multitouch device. 每個多點觸控裝置的 `ActuationSupported`。
        static func actuationSupport() -> [Bool] {
            var iterator: io_iterator_t = 0
            guard
                IOServiceGetMatchingServices(
                    kIOMainPortDefault, IOServiceMatching("AppleMultitouchDevice"), &iterator)
                    == KERN_SUCCESS
            else { return [] }
            defer { IOObjectRelease(iterator) }
            var result: [Bool] = []
            while case let device = IOIteratorNext(iterator), device != 0 {
                defer { IOObjectRelease(device) }
                let value = IORegistryEntryCreateCFProperty(
                    device, "ActuationSupported" as CFString, kCFAllocatorDefault, 0)
                result.append((value?.takeRetainedValue() as? Bool) ?? false)
            }
            return result
        }
    }
#endif
