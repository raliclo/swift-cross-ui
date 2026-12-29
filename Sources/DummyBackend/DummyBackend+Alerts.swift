@_spi(Backends) import SwiftCrossUI

/// `BackendFeatures.AlertMessages` for tests: an alert keeps what it was given; `choose` presses one of its buttons.
/// 給測試用的 `BackendFeatures.AlertMessages`:alert 記下收到的內容;`choose` 按下它的某個按鈕。
extension DummyBackend: BackendFeatures.AlertMessages {
    @MainActor
    public final class Alert {
        /// Every alert shown and not yet closed, oldest first. 已顯示而尚未關閉的 alert,最舊的在前。
        public static var shown: [Alert] = []

        public var title = ""
        public var message: String?
        public var actionLabels: [String] = []
        var respond: ((Int) -> Void)?

        public func choose(_ label: String) {
            guard let index = actionLabels.firstIndex(of: label) else { return }
            Self.shown.removeAll { $0 === self }
            respond?(index)
        }
    }

    public func createAlert() -> Alert {
        Alert()
    }

    public func updateAlert(
        _ alert: Alert,
        title: String,
        actionLabels: [String],
        environment: EnvironmentValues
    ) {
        alert.title = title
        alert.actionLabels = actionLabels
    }

    public func setMessage(ofAlert alert: Alert, to message: String) {
        alert.message = message
    }

    public func showAlert(
        _ alert: Alert,
        window: Window?,
        responseHandler handleResponse: @escaping (Int) -> Void
    ) {
        alert.respond = handleResponse
        Alert.shown.append(alert)
    }

    public func dismissAlert(_ alert: Alert, window: Window?) {
        Alert.shown.removeAll { $0 === alert }
    }
}
