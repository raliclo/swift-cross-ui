extension View {
    /// Adds an action to be performed after this view disappears.
    ///
    /// `onDisappear` actions on outermost views are called first and propagate
    /// down to the leaf views due to essentially relying on the `deinit` of the
    /// modifier view's ``ViewGraphNode``.
    ///
    /// In a ``TabView`` the action runs each time the user leaves the tab, while the
    /// tab's state is kept, as in SwiftUI. Taking down a tab already left runs nothing more.
    /// 在 ``TabView`` 中，每次使用者離開該分頁時動作都會執行，而分頁的狀態會保留，與 SwiftUI 相同。
    /// 拆除一個已經離開的分頁時，不會再執行一次。
    ///
    /// - Parameter action: The action to perform when this view disappears.
    public func onDisappear(perform action: @escaping @Sendable @MainActor () -> Void) -> some View
    {
        OnDisappearModifier(body: TupleView1(self), action: action, onlyWhenRemoved: false)
    }

    /// Adds an action for when the view is taken down, and not when a container only
    /// stops showing it: for listeners a page in the background still needs.
    /// 加入一個在 view 被拆除時執行的動作；容器只是不再顯示它時不執行。供背景頁面仍需要的聆聽者使用。
    func onRemoval(perform action: @escaping @Sendable @MainActor () -> Void) -> some View {
        OnDisappearModifier(body: TupleView1(self), action: action, onlyWhenRemoved: true)
    }
}

struct OnDisappearModifier<Content: View>: TypeSafeView {
    var body: TupleView1<Content>
    var action: @Sendable @MainActor () -> Void
    var onlyWhenRemoved: Bool

    func children<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> OnDisappearModifierChildren {
        let children = OnDisappearModifierChildren(
            wrappedChildren: defaultChildren(
                backend: backend,
                snapshots: snapshots,
                environment: environment
            ),
            action: action,
            isGone: !onlyWhenRemoved && environment.viewAppearance?.isVisible == false
        )
        if !onlyWhenRemoved { environment.viewAppearance?.add(children) }
        return children
    }

    func layoutableChildren<Backend: BaseAppBackend>(
        backend: Backend,
        children: OnDisappearModifierChildren
    ) -> [LayoutSystem.LayoutableChild] {
        defaultLayoutableChildren(
            backend: backend,
            children: children.wrappedChildren
        )
    }

    func asWidget<Backend: BaseAppBackend>(
        _ children: OnDisappearModifierChildren,
        backend: Backend
    ) -> Backend.Widget {
        defaultAsWidget(children.wrappedChildren, backend: backend)
    }

    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: OnDisappearModifierChildren,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        children.action = action
        return defaultComputeLayout(
            widget,
            children: children.wrappedChildren,
            proposedSize: proposedSize,
            environment: environment,
            backend: backend
        )
    }

    func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: OnDisappearModifierChildren,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        defaultCommit(
            widget,
            children: children.wrappedChildren,
            layout: layout,
            environment: environment,
            backend: backend
        )
    }
}

class OnDisappearModifierChildren: ViewGraphNodeChildren, ViewAppearance.Observer {
    var wrappedChildren: any ViewGraphNodeChildren
    var action: @Sendable @MainActor () -> Void
    /// Whether the view has left the screen already, its node kept (``ViewAppearance``).
    /// view 是否已離開畫面而節點仍保留(``ViewAppearance``)。
    private var isGone: Bool

    var widgets: [AnyWidget] {
        wrappedChildren.widgets
    }

    var erasedNodes: [ErasedViewGraphNode] {
        wrappedChildren.erasedNodes
    }

    init(
        wrappedChildren: any ViewGraphNodeChildren,
        action: @escaping @Sendable @MainActor () -> Void,
        isGone: Bool
    ) {
        self.wrappedChildren = wrappedChildren
        self.action = action
        self.isGone = isGone
    }

    func appearanceChanged(isVisible: Bool) {
        isGone = !isVisible
        guard isGone else { return }
        // After the update that is running, as `deinit` below does. / 在目前這次更新之後，與下方的 `deinit` 相同。
        Task { @MainActor [action] in
            action()
        }
    }

    deinit {
        guard !isGone else { return }
        Task { @MainActor [action] in
            action()
        }
    }
}
