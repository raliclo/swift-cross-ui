/// A view that can be rendered by any backend.
@MainActor
public protocol View {
    /// The view's content (composed of other views).
    associatedtype Content: View

    /// The view's contents.
    @ViewBuilder var body: Content { get }

    /// Gets the view's children as a type-erased collection of view graph
    /// nodes.
    ///
    /// The collection is type-erased to avoid leaking complex requirements to
    /// users implementing their own regular views.
    ///
    /// - Parameters:
    ///   - backend: The app's backend.
    ///   - snapshots: A list of snapshots, used to restore view state during a
    ///     hot reload.
    ///   - environment: The current environment.
    /// - Returns: The view's children as a type-erased collection of view graph
    ///   nodes.
    func children<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> any ViewGraphNodeChildren

    // TODO: Perhaps this can be split off into a separate protocol for the `TupleViewN`s
    //   if we can set up the generics right for VStack.
    /// Gets the view's children in a format that can be consumed by the
    /// ``LayoutSystem``.
    ///
    /// This really only needs to be its own method for views such as ``VStack``
    /// which treat their child's children as their own and skip over their
    /// direct child. Only needs to be implemented by the `TupleViewN`s.
    ///
    /// - Parameters:
    ///   - backend: The app's backend.
    ///   - children: The view's children.
    /// - Returns: The view's children in a format that can be consumed by the
    /// ``LayoutSystem``.
    func layoutableChildren<Backend: BaseAppBackend>(
        backend: Backend,
        children: any ViewGraphNodeChildren
    ) -> [LayoutSystem.LayoutableChild]

    /// Creates the view's widget using the supplied backend.
    ///
    /// A view is represented by the same widget instance for the whole time
    /// that it's visible even if its content is changing; keep that in mind
    /// while deciding the structure of the widget. For example, a view
    /// displaying one of two children should use ``BackendFeatures/GenericContainers/createContainer()``
    /// to create a container for the displayed child instead of just directly
    /// returning the widget of the currently displayed child (which would
    /// result in you not being able to ever switch to displaying the other
    /// child). This constraint significantly simplifies view implementations
    /// without requiring widgets to be re-created after every single update.
    ///
    /// - Parameters:
    ///   - children: The view's children.
    ///   - backend: The app's backend.
    /// - Returns: The view's widget created using the given backend.
    func asWidget<Backend: BaseAppBackend>(
        _ children: any ViewGraphNodeChildren,
        backend: Backend
    ) -> Backend.Widget

    /// Computes this view's layout after a state change or a change in
    /// available space.
    ///
    /// This method should _not_ apply the layout to `widget`; that should be
    /// done in ``commit(_:children:layout:environment:backend:)`` instead.
    ///
    /// `proposedSize` is the size suggested by the parent container, but child
    /// views always get the final call on their own size.
    ///
    /// - Parameters:
    ///   - widget: The view's underlying widget.
    ///   - children: The view's children.
    ///   - proposedSize: The size suggested to the view by its parent
    ///     container.
    ///   - environment: The current environment.
    ///   - backend: The app's backend.
    /// - Returns: The view's computed size, along with any propagated
    ///   preferences.
    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: any ViewGraphNodeChildren,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult

    /// Commits the last computed layout to the underlying widget hierarchy.
    ///
    /// - Parameters:
    ///   - widget: The view's underlying widget.
    ///   - children: The view's children.
    ///   - layout: The layout to use for the view. Guaranteed to be the
    ///     last value returned by
    ///     ``computeLayout(_:children:proposedSize:environment:backend:)``.
    ///   - environment: The current environment.
    ///   - backend: The app's backend.
    func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: any ViewGraphNodeChildren,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    )

    /// Returns this view as an array of ``MenuItem``s.
    ///
    /// The default implementation forwards to ``body``; you should never have to override this.
    ///
    /// - Warning: This is an implementation detail and is subject to be changed or removed at any
    ///   time.
    var _asMenuItems: [MenuItem] { get }

    /// Returns the tagged options this view offers a ``Picker``.
    ///
    /// The default implementation forwards to ``body``, the same as
    /// ``_asMenuItems``; you should only override it in a view that either
    /// CARRIES a tag or CONTAINS several children, because those are the two
    /// cases `body` cannot answer for.
    ///
    /// - Warning: This is an implementation detail and is subject to be changed
    ///   or removed at any time.
    ///
    /// 回傳此 view 提供給 ``Picker`` 的帶標籤選項。
    ///
    /// 預設實作與 ``_asMenuItems`` 相同地轉發給 ``body``;只有在「**帶有**標籤」或
    /// 「**容納多個**子項」的 view 上才需要覆寫它,因為那兩種情況是 `body` 回答不了的。
    var _asPickerOptions: [PickerOption] { get }

    /// Returns the buttons, texts and symbols this view offers
    /// ``View/swipeActions(edge:allowsFullSwipe:content:)``.
    ///
    /// The default implementation forwards to ``body``, the same as ``_asMenuItems``;
    /// a view whose `body` is not its content has to override it.
    ///
    /// - Warning: This is an implementation detail and is subject to be changed
    ///   or removed at any time.
    ///
    /// 回傳此 view 提供給 ``View/swipeActions(edge:allowsFullSwipe:content:)`` 的按鈕、文字與符號。預設實作與
    /// ``_asMenuItems`` 相同地轉發給 ``body``;`body` 不是其內容的 view 必須覆寫它。
    var _asSwipeActions: [SwipeActionElement] { get }
}

extension View {
    public func children<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> any ViewGraphNodeChildren {
        defaultChildren(
            backend: backend,
            snapshots: snapshots,
            environment: environment
        )
    }

    /// The default `View.children` implementation. Haters may see this as a
    /// composition lover re-implementing inheritance; I see it as innovation.
    public func defaultChildren<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> any ViewGraphNodeChildren {
        // Recorded for the node, which hands it to `asWidget`; see `BodyHandoff`.
        // 為節點記下，由節點交給 `asWidget`;見 `BodyHandoff`。
        resolvedBody(environment).children(
            backend: backend, snapshots: snapshots, environment: environment.withoutBodyCache()
        )
    }

    public func layoutableChildren<Backend: BaseAppBackend>(
        backend: Backend,
        children: any ViewGraphNodeChildren
    ) -> [LayoutSystem.LayoutableChild] {
        defaultLayoutableChildren(backend: backend, children: children)
    }

    /// The default `View.layoutableChildren` implementation. Haters may see
    /// this as a composition lover re-implementing inheritance; I see it as
    /// innovation.
    public func defaultLayoutableChildren<Backend: BaseAppBackend>(
        backend: Backend,
        children: any ViewGraphNodeChildren
    ) -> [LayoutSystem.LayoutableChild] {
        body.layoutableChildren(backend: backend, children: children)
    }

    public func asWidget<Backend: BaseAppBackend>(
        _ children: any ViewGraphNodeChildren,
        backend: Backend
    ) -> Backend.Widget {
        defaultAsWidget(children, backend: backend)
    }

    /// The default `View.asWidget` implementation. Haters may see this as a
    /// composition lover re-implementing inheritance; I see it as innovation.
    /// Whether the default implementations may route through ``VStack``.
    ///
    /// **They may only do so when `body` came out of the `@ViewBuilder`.** An
    /// explicit `return` in a `body` opts out of the builder, so `Content`
    /// becomes the returned view itself -- `Text` rather than
    /// `TupleView1<Text>` -- and then the two halves of the default
    /// implementation stop agreeing about what `children` is.
    /// ``defaultChildren(backend:snapshots:environment:)`` asks `body` for them
    /// and gets `Text`'s; the three below hand those to a `VStack`, whose
    /// `layoutableChildren` finds none, so the stack lays out zero children,
    /// reports zero size, and draws nothing.
    ///
    /// It compiles, the body runs, and the view is silently absent.
    ///
    /// **`EmptyViewChildren` cannot decide this either way.** ``Text`` is an
    /// ``ElementaryView``, whose `Content` is `EmptyView`, so a `body` that
    /// returns a `Text` produces `EmptyViewChildren` -- the same children a
    /// genuinely empty builder body produces -- and that is exactly the case
    /// that breaks. Only a `TupleViewN` body means the builder ran, and
    /// delegating to `body` is right for everything else: an `EmptyView` body
    /// draws nothing either way.
    ///
    /// Recorded in testapp/plan/explicit-return-body.md.
    ///
    /// **The test is on `body`'s type, not on the children's.**
    /// A modifier built on `View` -- `.onAppear`, whose own `body` is a
    /// `TupleView1` -- hands back `TupleViewChildren` too, so asking the
    /// children took `return VStack { ... }.onAppear { ... }` for builder output,
    /// wrapped the modifier in a `VStack` and never called its `asWidget`: the
    /// view drew and the action never ran (P104's first runs, and a DummyBackend
    /// test in BodyReturnTests). Only a `TupleViewN` body means the builder ran.
    ///
    /// **判斷的是 `body` 的型別，而不是 children 的。** 以 `View` 寫成的 modifier——`.onAppear`,
    /// 它自己的 `body` 是 `TupleView1`——交回的也是 `TupleViewChildren`,所以問 children 會把
    /// `return VStack { ... }.onAppear { ... }` 當成 builder 的產物，把 modifier 包進 `VStack`,永遠不呼叫它的
    /// `asWidget`:view 畫出來了，動作卻從未執行(P104 最初幾次執行，以及 BodyReturnTests 中的 DummyBackend 測試)。
    /// 只有 `TupleViewN` 的 body 才代表 builder 執行過。
    ///
    /// **`EmptyViewChildren` 無法用來判斷這件事。** ``Text`` 是一個 ``ElementaryView``，其 `Content` 為
    /// `EmptyView`，因此一個回傳 `Text` 的 `body` 產生的正是 `EmptyViewChildren`——與一個真正空白的
    /// builder body 所產生的相同——而那恰恰就是會壞掉的那一種。只有 `TupleViewN` 的 body 才代表 builder
    /// 執行過;至於其餘各種情況，委派給 `body` 都是對的:一個 `EmptyView` 的 body 無論走哪一條路都不會
    /// 畫出任何東西。
    ///
    /// 預設實作是否可以繞道 ``VStack``。
    ///
    /// **只有在 `body` 出自 `@ViewBuilder` 時才可以。** 在 `body` 中使用顯式 `return` 會跳出 builder，
    /// 於是 `Content` 成為所回傳的 view 本身——是 `Text` 而非 `TupleView1<Text>`——此時預設實作的兩半
    /// 便對「`children` 是什麼」失去共識。
    /// ``defaultChildren(backend:snapshots:environment:)`` 是向 `body` 索取的，拿到的是 `Text` 的;
    /// 而下方那三個卻把它交給一個 `VStack`，該 `VStack` 的 `layoutableChildren` 一個也找不到，於是它
    /// 排列了零個子節點、回報零尺寸、什麼都不畫。
    ///
    /// 它編得過、body 也確實執行，而 view 靜默地不存在。`VStack` 途中會記下
    /// 「will not function correctly with non-TupleView content」，那是唯一的痕跡，而它並沒有提到
    /// 有一個 view 消失了。記於 testapp/plan/explicit-return-body.md。
    func bodyIsBuilderProduced(_ children: any ViewGraphNodeChildren) -> Bool {
        Content.self is any TupleView.Type
    }

    public func defaultAsWidget<Backend: BaseAppBackend>(
        _ children: any ViewGraphNodeChildren,
        backend: Backend
    ) -> Backend.Widget {
        // The body `children` already evaluated, when the node offers it.
        // 節點提供時，用 `children` 已經求值過的 body。
        let body = BodyHandoff.take(for: Self.self) ?? self.body
        guard bodyIsBuilderProduced(children) else {
            return body.asWidget(children, backend: backend)
        }
        let vStack = VStack(content: body)
        return vStack.asWidget(children, backend: backend)
    }

    public func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: any ViewGraphNodeChildren,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        defaultComputeLayout(
            widget,
            children: children,
            proposedSize: proposedSize,
            environment: environment,
            backend: backend
        )
    }

    /// The default `View.computeLayout` implementation. Haters may see this as a
    /// composition lover re-implementing inheritance; I see it as innovation.
    public func defaultComputeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: any ViewGraphNodeChildren,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        // The kept body when the node supplies one; see `resolvedBody`. The cache
        // values are removed before going below this view.
        // 節點提供了保存的 body 時就用它;見 `resolvedBody`。往這個 view 之下傳之前移除快取值。
        return resolvedBody(environment).computeLayout(
            widget,
            children: children,
            proposedSize: proposedSize,
            environment: environment.withoutBodyCache(),
            backend: backend
        )
    }

    public func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: any ViewGraphNodeChildren,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        defaultCommit(
            widget,
            children: children,
            layout: layout,
            environment: environment,
            backend: backend
        )
    }

    public func defaultCommit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: any ViewGraphNodeChildren,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        // The body that was laid out, kept by the node, so what is committed is
        // what was measured -- and a commit builds no views of its own.
        // 用節點保存的、剛排版過的那個 body,讓 commit 的正是量測過的東西——而且 commit 自己不會建出任何 view。
        return resolvedBody(environment).commit(
            widget,
            children: children,
            layout: layout,
            environment: environment.withoutBodyCache(),
            backend: backend
        )
    }

    public var _asMenuItems: [MenuItem] { body._asMenuItems }

    public var _asPickerOptions: [PickerOption] { body._asPickerOptions }

    public var _asSwipeActions: [SwipeActionElement] { body._asSwipeActions }

    /// Resolves this view's menu content to the representation used by backends.
    ///
    /// This is the same resolution applied to ``Menu`` content and scene ``Commands``.
    /// - Returns: The resolved menu.
    @MainActor
    @_spi(Backends) public func resolvedMenuContent() -> ResolvedMenu {
        Menu.resolve(items: _asMenuItems)
    }
}
