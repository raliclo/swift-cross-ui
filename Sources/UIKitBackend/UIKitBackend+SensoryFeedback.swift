@_spi(Backends) import SwiftCrossUI
import UIKit

#if os(iOS)
    import CoreHaptics
#endif

// The three feedback generators of UIKit, one call per feedback as SwiftUI makes it. They return
// nothing, and on a device without a Taptic Engine -- an iPad, the simulator -- do nothing, so Core
// Haptics is asked what the hardware is. The generator is called either way: Core Haptics speaks of
// the device, and an iPad can play through a Magic Keyboard trackpad or an Apple Pencil Pro.
//
// UIKit 的三個 feedback generator,每種回饋一次呼叫，與 SwiftUI 相同。它們不回傳任何東西，而在沒有 Taptic Engine 的裝置上
// (iPad、模擬器)什麼也不做，所以向 Core Haptics 詢問硬體。不論如何都會呼叫 generator:Core Haptics 說的是裝置本身，而 iPad
// 可以經由 Magic Keyboard 的觸控板或 Apple Pencil Pro 播放。
extension UIKitBackend: BackendFeatures.SensoryFeedbacks {
    public func playSensoryFeedback(
        _ feedback: SensoryFeedback,
        window: Window?,
        completion: @escaping @MainActor (Result<SensoryFeedbackReport, SensoryFeedbackError>) -> Void
    ) {
        #if os(iOS)
            let call = Self.generate(feedback, in: window?.rootViewController?.view)
            guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
                completion(
                    .failure(
                        .unavailable(
                            SensoryFeedbackReport(
                                service: "Core Haptics",
                                call: "CHHapticEngine.capabilitiesForHardware().supportsHaptics",
                                answer: "false on \(UIDevice.current.model); \(call) was called anyway"
                            ))))
                return
            }
            completion(
                .success(
                    SensoryFeedbackReport(
                        service: "UIFeedbackGenerator",
                        call: call,
                        answer: "no answer; supportsHaptics is true")))
        #else
            // tvOS and visionOS have no feedback generators: the remote and the headset have
            // no actuator an app can reach. / tvOS 與 visionOS 沒有 feedback generator:遙控器與頭戴裝置沒有 app
            // 能使用的致動器。
            completion(
                .failure(
                    .unavailable(
                        SensoryFeedbackReport(
                            service: "UIKit", call: "UIFeedbackGenerator",
                            answer: "not in this system's SDK"))))
        #endif
    }

    #if os(iOS)
        private static func generate(_ feedback: SensoryFeedback, in view: UIView?) -> String {
            func notify(_ type: UINotificationFeedbackGenerator.FeedbackType, _ name: String) -> String {
                let generator = view.map { UINotificationFeedbackGenerator(view: $0) }
                    ?? UINotificationFeedbackGenerator()
                generator.notificationOccurred(type)
                return "UINotificationFeedbackGenerator.notificationOccurred(.\(name))"
            }
            func impact(
                _ style: UIImpactFeedbackGenerator.FeedbackStyle, _ name: String, _ intensity: Double
            ) -> String {
                let generator = view.map { UIImpactFeedbackGenerator(style: style, view: $0) }
                    ?? UIImpactFeedbackGenerator(style: style)
                generator.impactOccurred(intensity: intensity)
                return "UIImpactFeedbackGenerator(.\(name)).impactOccurred(intensity: \(intensity))"
            }

            switch feedback.kind {
                case .success: return notify(.success, "success")
                case .warning: return notify(.warning, "warning")
                case .error: return notify(.error, "error")
                case .selection, .levelChange, .alignment:
                    let generator = view.map { UISelectionFeedbackGenerator(view: $0) }
                        ?? UISelectionFeedbackGenerator()
                    generator.selectionChanged()
                    return "UISelectionFeedbackGenerator.selectionChanged()"
                case .increase: return impact(.rigid, "rigid", 0.8)
                case .decrease: return impact(.soft, "soft", 0.8)
                case .start: return impact(.medium, "medium", 1)
                case .stop, .pathComplete: return impact(.light, "light", 1)
                case .impact(let style, let intensity):
                    switch style {
                        case .light: return impact(.light, "light", intensity)
                        case .medium, .solid: return impact(.medium, "medium", intensity)
                        case .heavy: return impact(.heavy, "heavy", intensity)
                        case .rigid: return impact(.rigid, "rigid", intensity)
                        case .soft: return impact(.soft, "soft", intensity)
                    }
            }
        }
    #endif
}
