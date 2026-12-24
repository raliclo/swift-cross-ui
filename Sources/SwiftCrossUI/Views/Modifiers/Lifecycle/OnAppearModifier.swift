extension View {
    /// Adds an action to be performed before this view appears.
    ///
    /// The exact moment that the action gets called is an internal detail and
    /// may change at any time, but it is guaranteed to be after accessing the
    /// view's ``View/body`` and before the view appears on screen. Currently,
    /// if these docs have been kept up to date, the action gets called just
    /// before creating the view's widget.
    ///
    /// In a ``TabView`` the action runs again each time the user comes back to
    /// the tab, while the tab's state is kept, as in SwiftUI.
    ///
    /// 在 ``TabView`` 中，每次使用者回到該分頁時動作都會再執行一次，而分頁的狀態會保留，與 SwiftUI 相同。
    ///
    /// - Parameter action: The action to perform when this view appears.
    public func onAppear(perform action: @escaping @MainActor () -> Void) -> some View {
        OnAppearModifier(body: TupleView1(self), action: action)
    }
}

struct OnAppearModifier<Content: View>: TypeSafeView {
    var body: TupleView1<Content>
    var action: @MainActor () -> Void

    func children<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> OnAppearModifierChildren {
        let children = OnAppearModifierChildren(
            wrappedChildren: defaultChildren(
                backend: backend,
                snapshots: snapshots,
                environment: environment
            ),
            action: action,
            isVisible: environment.viewAppearance?.isVisible ?? true
        )
        environment.viewAppearance?.add(children)
        return children
    }

    func layoutableChildren<Backend: BaseAppBackend>(
        backend: Backend,
        children: OnAppearModifierChildren
    ) -> [LayoutSystem.LayoutableChild] {
        defaultLayoutableChildren(backend: backend, children: children.wrappedChildren)
    }

    func asWidget<Backend: BaseAppBackend>(
        _ children: OnAppearModifierChildren,
        backend: Backend
    ) -> Backend.Widget {
        // A view made while its page is hidden appears when the page does. / 頁面隱藏時建立的 view,在頁面出現時才算出現。
        if children.isVisible { action() }
        return defaultAsWidget(children.wrappedChildren, backend: backend)
    }

    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: OnAppearModifierChildren,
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
        children: OnAppearModifierChildren,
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

class OnAppearModifierChildren: ViewGraphNodeChildren, ViewAppearance.Observer {
    var wrappedChildren: any ViewGraphNodeChildren
    /// The latest view's action, for a page that comes back (``ViewAppearance``).
    /// 最新 view 的動作，供回到畫面的頁面使用(``ViewAppearance``)。
    var action: @MainActor () -> Void
    fileprivate var isVisible: Bool

    var widgets: [AnyWidget] {
        wrappedChildren.widgets
    }

    var erasedNodes: [ErasedViewGraphNode] {
        wrappedChildren.erasedNodes
    }

    init(
        wrappedChildren: any ViewGraphNodeChildren,
        action: @escaping @MainActor () -> Void,
        isVisible: Bool
    ) {
        self.wrappedChildren = wrappedChildren
        self.action = action
        self.isVisible = isVisible
    }

    func appearanceChanged(isVisible: Bool) {
        self.isVisible = isVisible
        if isVisible { action() }
    }
}
