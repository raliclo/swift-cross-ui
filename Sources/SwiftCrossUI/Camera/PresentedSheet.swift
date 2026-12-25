/// A sheet opened by a call and not by a view's state, for an action such as
/// `captureMedia` where the system has no UI of its own.
/// 由呼叫而不是由 view 的狀態開啟的 sheet,供系統沒有自己的 UI 的動作(例如 `captureMedia`)使用。
@MainActor
@_spi(Backends) public final class PresentedSheet {
    private var close: (() -> Void)?

    /// Shows `content` over the window of `environment`; `nil` when the backend
    /// has no sheets or the window is gone. `onDismiss` is called once, after the
    /// user or ``dismiss()`` closed it.
    /// 在 `environment` 的視窗上顯示 `content`;backend 沒有 sheet 或視窗已不在時為 `nil`。使用者或 ``dismiss()`` 關閉它之後,`onDismiss` 會被呼叫一次。
    public init?(
        _ content: some View, in environment: EnvironmentValues, onDismiss: @escaping () -> Void
    ) {
        guard let backend = environment.backend as? any BaseAppBackend & BackendFeatures.Sheets,
            open(content, with: backend, environment, onDismiss)
        else { return nil }
    }

    public func dismiss() {
        close?()
    }

    private func open<Content: View, Backend: BaseAppBackend & BackendFeatures.Sheets>(
        _ content: Content, with backend: Backend, _ environment: EnvironmentValues,
        _ onDismiss: @escaping () -> Void
    ) -> Bool {
        guard let window = environment.window as? Backend.Window else { return false }
        let node = ViewGraphNode(for: content, backend: backend, environment: environment)
        let sheet = backend.createSheet(content: node.widget)
        let parent = environment.sheet as? Backend.Sheet
        var isOpen = true
        // Whoever closes it: a backend tells of its own closing too. / 不論由誰關閉:backend 也會回報由程式關閉的情況。
        let closed = { [self] in
            guard isOpen else { return }
            isOpen = false
            close = nil
            onDismiss()
        }
        func lay(out node: ViewGraphNode<Content, Backend>) {
            guard isOpen else { return }
            let inside = environment
                .with(\.dismiss, DismissAction(action: { [weak self] in self?.dismiss() }))
                .with(\.sheet, sheet)
                .with(\.keyboardRegion, nil)
                .with(\.onResize) { [weak node] _ in
                    if let node { lay(out: node) }
                }
            _ = node.computeLayout(with: content, proposedSize: .unspecified, environment: inside)
            let layout = node.commit()
            backend.setPresentationFillsWindow(of: sheet, window: window, false)
            backend.updateSheet(
                sheet, window: window, environment: environment, size: layout.size.vector,
                onDismiss: closed, cornerRadius: nil, detents: [], dragIndicatorVisibility: .automatic,
                backgroundColor: nil, interactiveDismissDisabled: false)
        }
        lay(out: node)
        backend.presentSheet(sheet, window: window, parentSheet: parent)
        close = {
            guard isOpen else { return }
            backend.dismissSheet(sheet, window: window, parentSheet: parent)
            withExtendedLifetime(node) { closed() }
        }
        return true
    }
}
