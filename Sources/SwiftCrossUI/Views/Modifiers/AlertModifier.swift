extension View {
    public func alert(
        _ title: String,
        isPresented: Binding<Bool>,
        @AlertActionsBuilder actions: () -> [AlertAction]
    ) -> some View {
        AlertModifierView(
            child: self,
            title: title,
            isPresented: isPresented,
            actions: actions()
        )
    }

    public func alert(
        _ title: Binding<String?>,
        @AlertActionsBuilder actions: () -> [AlertAction]
    ) -> some View {
        AlertModifierView(
            child: self,
            title: title.wrappedValue ?? "",
            isPresented: Binding {
                title.wrappedValue != nil
            } set: { newValue in
                if !newValue {
                    title.wrappedValue = nil
                }
            },
            actions: actions()
        )
    }

    /// Presents an alert about `data` while it is not `nil`.
    ///
    /// ```swift
    /// .alert("Delete the file?", item: $file) { file in
    ///     Button("Delete \(file.name)") { delete(file) }
    ///     Button("Keep") {}
    /// } message: { file in
    ///     Text("\(file.name) cannot be restored.")
    /// }
    /// ```
    ///
    /// Choosing an action sets `data` to `nil`; so does setting it to `nil` elsewhere close the alert. The alert keeps
    /// what it was opened with: another value while it is up changes nothing, as in SwiftUI.
    ///
    /// 在 `data` 不是 `nil` 期間，顯示關於它的 alert。選擇動作會把 `data` 設為 `nil`;在別處設為 `nil` 也會關閉 alert。alert 維持開啟時的
    /// 內容：顯示期間換成另一個值不會改變任何東西，與 SwiftUI 相同。
    public func alert<T>(
        _ title: String,
        item data: Binding<T?>,
        @AlertActionsBuilder actions: (T) -> [AlertAction]
    ) -> some View {
        AlertModifierView(
            child: self,
            title: title,
            isPresented: data.isPresent(),
            actions: data.wrappedValue.map(actions) ?? []
        )
    }

    /// Presents an alert about `data`, with a message under its title, while it is not `nil`.
    /// 在 `data` 不是 `nil` 期間，顯示關於它的 alert,標題下方帶一段訊息。
    public func alert<T>(
        _ title: String,
        item data: Binding<T?>,
        @AlertActionsBuilder actions: (T) -> [AlertAction],
        message: (T) -> Text
    ) -> some View {
        AlertModifierView(
            child: self,
            title: title,
            message: data.wrappedValue.map(message)?.string,
            isPresented: data.isPresent(),
            actions: data.wrappedValue.map(actions) ?? []
        )
    }

    public func alert<T>(
        _ title: Text,
        item data: Binding<T?>,
        @AlertActionsBuilder actions: (T) -> [AlertAction]
    ) -> some View {
        alert(title.string, item: data, actions: actions)
    }

    public func alert<T>(
        _ title: Text,
        item data: Binding<T?>,
        @AlertActionsBuilder actions: (T) -> [AlertAction],
        message: (T) -> Text
    ) -> some View {
        alert(title.string, item: data, actions: actions, message: message)
    }
}

extension Binding {
    /// Whether there is a value; setting `false` removes it, and setting `true` does nothing.
    /// 是否有值；設為 `false` 會移除它，設為 `true` 沒有作用。
    @MainActor
    func isPresent<Wrapped>() -> Binding<Bool> where Value == Wrapped? {
        Binding<Bool>(
            get: { wrappedValue != nil },
            set: { newValue in
                if !newValue {
                    wrappedValue = nil
                }
            }
        )
    }
}

/// The view behind every alert and confirmation dialog. 所有 alert 與確認對話框背後的 view。
struct AlertModifierView<Child: View>: TypeSafeView {
    typealias Children = AlertModifierViewChildren<Child>

    var body = EmptyView()

    var child: Child
    var title: String
    var message: String?
    var isPresented: Binding<Bool>
    var actions: [AlertAction]

    func children<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> Children {
        AlertModifierViewChildren(
            childNode: AnyViewGraphNode(
                ViewGraphNode(
                    for: child,
                    backend: backend,
                    environment: environment
                )
            ),
            alert: nil
        )
    }

    func asWidget<Backend: BaseAppBackend>(
        _ children: Children,
        backend: Backend
    ) -> Backend.Widget {
        children.childNode.widget.into()
    }

    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: Children,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        children.childNode.computeLayout(
            with: child,
            proposedSize: proposedSize,
            environment: environment
        )
    }

    @CastBackend<BackendFeatures.Alerts>(backendGenericName: "NewBackend")
    func commit<Backend: BaseAppBackend>(
        _: Backend.Widget,
        children: AlertModifierViewChildren<Child>,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        _ = children.childNode.commit()

        if isPresented.wrappedValue && children.alert == nil {
            let alert = backend.createAlert()
            backend.updateAlert(
                alert,
                title: title,
                message: message,
                actionLabels: actions.map(\.label),
                environment: environment
            )
            backend.showAlert(
                alert,
                window: .some(environment.window! as! NewBackend.Window)
            ) { responseId in
                children.alert = nil
                isPresented.wrappedValue = false
                // A response index the actions do not cover closes the alert
                // and runs nothing, rather than indexing out of range.
                // 動作未涵蓋的回應索引會關閉警示且不執行任何動作，而不是索引越界。
                if actions.indices.contains(responseId) {
                    actions[responseId].action()
                }
            }
            children.alert = alert
        } else if isPresented.wrappedValue == false && children.alert != nil {
            backend.dismissAlert(
                children.alert as! NewBackend.Alert,
                window: .some(environment.window! as! NewBackend.Window)
            )
            children.alert = nil
        }
    }
}

class AlertModifierViewChildren<Child: View>: ViewGraphNodeChildren {
    var childNode: AnyViewGraphNode<Child>
    var alert: Any?

    var widgets: [AnyWidget] {
        [childNode.widget]
    }

    var erasedNodes: [ErasedViewGraphNode] {
        [ErasedViewGraphNode(wrapping: childNode)]
    }

    init(
        childNode: AnyViewGraphNode<Child>,
        alert: Any?
    ) {
        self.childNode = childNode
        self.alert = alert
    }
}
