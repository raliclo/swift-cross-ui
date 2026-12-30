/// Presents an alert to the user.
///
/// Returns once an action has been selected and the corresponding action
/// handler has been run. Returns the index of the selected action. By default,
/// the alert will have a single button labelled "OK". All buttons will dismiss
/// the alert even if you provide your own actions.
@MainActor
public struct PresentAlertAction {
    let environment: EnvironmentValues

    /// Presents an alert to the user.
    ///
    /// - Parameters:
    ///   - title: The title of the alert.
    ///   - actions: A list of actions the user can perform.
    /// - Returns: The index of the chosen action.
    @discardableResult
    public func callAsFunction(
        _ title: String,
        @AlertActionsBuilder actions: () -> [AlertAction] = { [.default] }
    ) async -> Int {
        let actions = actions()

        func presentAlert<Backend: BackendFeatures.Alerts>(backend: Backend) async -> Int {
            await withCheckedContinuation { continuation in
                backend.runInMainThread {
                    let alert = backend.createAlert()
                    backend.updateAlert(
                        alert,
                        title: title,
                        actionLabels: actions.map(\.label),
                        environment: environment
                    )
                    let window = environment.window.map { $0 as! Backend.Window }
                    backend.showAlert(alert, window: window) { actionIndex in
                        actions[actionIndex].action()
                        continuation.resume(returning: actionIndex)
                    }
                }
            }
        }

        guard let backend = environment.backend as? any BackendFeatures.Alerts else {
            fatalError("\(type(of: environment.backend)) does not support alerts")
        }
        return await presentAlert(backend: backend)
    }

    /// An alert with a message and plain buttons. A backend that answers with something else than one of them, as one
    /// whose window went away does, counts as the last: put the button that changes nothing there.
    /// 帶訊息與一般按鈕的 alert。backend 回答的若不是其中任何一個(例如視窗已消失),視為最後一個：請把「什麼都不變」的按鈕放在那裡。
    func callAsFunction(_ title: String, message: String, choices: [String]) async -> Int {
        func present<Backend: BackendFeatures.Alerts>(_ backend: Backend) async -> Int {
            await withCheckedContinuation { continuation in
                backend.runInMainThread {
                    let alert = backend.createAlert()
                    backend.updateAlert(
                        alert, title: title, message: message, actionLabels: choices, environment: environment
                    )
                    let window = environment.window.map { $0 as! Backend.Window }
                    backend.showAlert(alert, window: window) { index in
                        continuation.resume(returning: choices.indices.contains(index) ? index : choices.count - 1)
                    }
                }
            }
        }
        guard let backend = environment.backend as? any BackendFeatures.Alerts else {
            logger.warnOnce("\(type(of: environment.backend)) does not support alerts")
            return choices.count - 1
        }
        return await present(backend)
    }
}
