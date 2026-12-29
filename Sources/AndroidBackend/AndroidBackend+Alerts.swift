import AndroidKit
@_spi(Backends) import SwiftCrossUI

extension AndroidBackend: BackendFeatures.AlertMessages {
    public typealias Alert = AndroidAlert

    public func createAlert() -> AndroidAlert {
        AndroidAlert(environment: Self.env)
    }

    public func updateAlert(
        _ alert: AndroidAlert,
        title: String,
        actionLabels: [String],
        environment: EnvironmentValues
    ) {
        alert.hooks.update(title: title, buttons: actionLabels)
    }

    public func setMessage(ofAlert alert: AndroidAlert, to message: String) {
        alert.hooks.message = message
    }

    public func showAlert(
        _ alert: AndroidAlert,
        window: Window?,
        responseHandler handleResponse: @escaping (Int) -> Void
    ) {
        alert.hooks.responseHandler = handleResponse
        // The alert's window's activity: from a later window, its own
        // ScuiWindowActivity, so the alert shows over that window.
        // alert 所屬視窗的 activity:來自之後的視窗時是它自己的 ScuiWindowActivity,讓 alert 顯示在那個視窗上。
        let fragmentActivity = presentingActivity(for: window).as(FragmentActivity.self)!
        alert.fragment.showIn(fragmentActivity, "AlertFragment")
    }

    public func dismissAlert(_ alert: AndroidAlert, window: Window?) {
        alert.fragment.dismiss()
    }
}
