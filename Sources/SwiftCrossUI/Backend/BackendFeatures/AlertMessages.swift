extension BackendFeatures {
    /// Alerts with a line of text under the title.
    ///
    /// Apart from ``Alerts``, so that a backend without a second text still shows the message: it is then joined to the
    /// title. / 標題下方帶一段文字的 alert。與 ``Alerts`` 分開，讓沒有第二段文字的 backend 仍會顯示訊息：併入標題。
    @MainActor
    public protocol AlertMessages<Alert>: Alerts {
        /// Sets the message of an alert.
        ///
        /// Called once at most, after `updateAlert` and before `showAlert`.
        /// 設定 alert 的訊息。最多呼叫一次，在 `updateAlert` 之後、`showAlert` 之前。
        func setMessage(ofAlert alert: Alert, to message: String)
    }
}

extension BackendFeatures.Alerts {
    /// `updateAlert` with a message, shown wherever this backend can show one.
    /// 帶訊息的 `updateAlert`,訊息顯示在這個 backend 能顯示的地方。
    func updateAlert(
        _ alert: Alert,
        title: String,
        message: String?,
        actionLabels: [String],
        environment: EnvironmentValues
    ) {
        guard let message, !message.isEmpty else {
            updateAlert(alert, title: title, actionLabels: actionLabels, environment: environment)
            return
        }
        guard let backend = self as? any BackendFeatures.AlertMessages else {
            let joined = title.isEmpty ? message : "\(title)\n\n\(message)"
            updateAlert(alert, title: joined, actionLabels: actionLabels, environment: environment)
            return
        }
        updateAlert(alert, title: title, actionLabels: actionLabels, environment: environment)
        func apply<Backend: BackendFeatures.AlertMessages>(_ backend: Backend) {
            backend.setMessage(ofAlert: alert as! Backend.Alert, to: message)
        }
        apply(backend)
    }
}
