/// An action that closes the enclosing window.
///
/// Use the ``EnvironmentValues/dismissWindow`` environment value to get an instance
/// of this action, then call it to close the enclosing window.
///
/// Example usage:
/// ```swift
/// struct ContentView: View {
///     @Environment(\.dismissWindow) var dismissWindow
///
///     var body: some View {
///         VStack {
///             Text("Window Content")
///             Button("Close") {
///                 dismissWindow()
///             }
///         }
///     }
/// }
/// ```
@MainActor
public struct DismissWindowAction {
    let backend: any BaseAppBackend
    let window: MainActorBox<Any?>
    /// The document the window shows, which is asked first. 視窗所顯示的文件，會先被詢問。
    var document: (any AnyOpenDocument)?

    /// Closes the enclosing window.
    ///
    /// In a ``DocumentGroup`` window with unsaved changes the user is asked first, as with the close button.
    /// 在有未儲存變更的 ``DocumentGroup`` 視窗中，會先詢問使用者，與按下關閉按鈕相同。
    public func callAsFunction() {
        guard let window = window.value else {
            logger.warning("dismissWindow() accessed outside of a window's scope")
            return
        }

        if let document, !document.closeRequested() { return }

        // NB: Must come after the `guard` above so that it captures the correct `window` binding
        func closeWindow<Backend: BackendFeatures.WindowClosing>(backend: Backend) {
            backend.close(window: window as! Backend.Window)
        }
        guard let backend = backend as? any BackendFeatures.WindowClosing else {
            logger.warnOnce("\(type(of: backend)) doesn't support closing windows")
            return
        }
        closeWindow(backend: backend)
    }
}
