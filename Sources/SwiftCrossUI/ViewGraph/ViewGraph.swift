import Foundation

/// The root of the view graph which shadows a root view's structure with extra metadata,
/// cross-update state persistence, and behind the scenes backend widget handling.
///
/// This is where state updates are propagated through the view hierarchy, and also where view
/// bodies get recomputed. The root node is type-erased because otherwise the selected backend
/// would have to get propagated through the entire scene graph which would leak it into
/// ``Scene`` implementations (exposing users to unnecessary internal details).
@MainActor
public class ViewGraph<Root: View> {
    /// The view graph's
    public typealias RootNode = AnyViewGraphNode<Root>

    /// The root node storing the node for the root view's body.
    public var rootNode: RootNode
    /// A cancellable handle to observation of the view's state.
    private var cancellable: Cancellable?
    /// The root view being managed by this view graph.
    private var view: Root
    /// The latest size proposal.
    private var latestProposal: ProposedViewSize
    /// The latest proposal as of the last commit (used when updated the root
    /// view due to a state change as opposed to a window resizing event).
    private var committedProposal: ProposedViewSize
    /// The current size of the root view.
    private var currentRootViewResult: ViewLayoutResult

    /// The environment most recently provided by this node's parent scene.
    private var parentEnvironment: EnvironmentValues

    private var isFirstUpdate = true
    private var setIncomingURLHandler: ((@escaping (URL) -> Void) -> Void)?

    /// Creates a view graph for a root view with a specific backend.
    ///
    /// - Parameters:
    ///   - view: The root view to create a graph for.
    ///   - backend: The app's backend.
    ///   - environment: The current environment.
    public init<Backend: BaseAppBackend>(
        for view: Root,
        backend: Backend,
        environment: EnvironmentValues
    ) {
        rootNode = AnyViewGraphNode(for: view, backend: backend, environment: environment)

        self.view = view
        latestProposal = .zero
        committedProposal = .zero
        parentEnvironment = environment
        currentRootViewResult = ViewLayoutResult.leafView(size: .zero)
        setIncomingURLHandler =
            (backend as? any BackendFeatures.IncomingURLs)?.setIncomingURLHandler(to:)
    }

    /// Recomputes the entire UI (e.g. due to the root view's state updating).
    ///
    /// If the update is due to the parent scene getting updated then the view
    /// is recomputed and passed as `newView`.
    public func computeLayout(
        with newView: Root? = nil,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues
    ) -> ViewLayoutResult {
        // Stored without the pass-only flag; the root receives it for this pass.
        // 存下時不帶只屬於這一趟的旗標;根節點在這一趟收到它。
        var storedEnvironment = environment
        storedEnvironment.reusesBodies = false
        parentEnvironment = storedEnvironment
        latestProposal = proposedSize

        let result = rootNode.computeLayout(
            with: newView ?? view,
            proposedSize: proposedSize,
            environment: environment
        )
        self.currentRootViewResult = result
        if let newView {
            self.view = newView
        }
        return result
    }

    /// Commits the result of the last computeLayout call to the underlying
    /// widget hierarchy.
    public func commit() {
        committedProposal = latestProposal
        self.currentRootViewResult = rootNode.commit()
        LayoutReuse.reportCounts()
        if isFirstUpdate {
            // **Weak**, because backends keep this handler for the life of the app
            // (a static in UIKitBackend and WinUIBackend, the app delegate in
            // AppKitBackend), so a strong capture kept the first window's whole view
            // graph alive after the window closed and no `onDisappear` in it ever
            // ran. Found 2026-10-22 on the iPad with P75's Close: WindowReference
            // was released, and `leaks --traceTree` showed a global in the binary
            // as the only path to the graph's root node.
            // **弱參照**,因為各 backend 讓這個 handler 與 app 同壽(UIKitBackend 與 WinUIBackend 存在 static,
            // AppKitBackend 存在 app delegate),強捕捉會讓第一個視窗的整個 view graph 在視窗關閉後
            // 仍然存活，其中的 `onDisappear` 一個也不會執行。2026-10-22 在 iPad 上以 P75 的 Close 發現:
            // WindowReference 已釋放，而 `leaks --traceTree` 顯示通往 graph 根節點的唯一路徑是 binary 裡的一個全域變數。
            setIncomingURLHandler? { [weak self] url in
                if UserActivities.receive(url: url) || DocumentCommands.receive(url) { return }
                self?.currentRootViewResult.preferences.onOpenURL?(url)
            }
            isFirstUpdate = false
        }
    }

    public func snapshot() -> ViewGraphSnapshotter.NodeSnapshot {
        ViewGraphSnapshotter.snapshot(of: rootNode)
    }
}
