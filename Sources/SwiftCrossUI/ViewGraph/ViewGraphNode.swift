import Foundation

/// A view graph node storing a view, its widget, and its children (likely a
/// collection of more nodes).
///
/// This is where updates are initiated when a view's state updates, and where state is persisted
/// even when a view gets recomputed by its parent.
@MainActor
public class ViewGraphNode<NodeView: View, Backend: BaseAppBackend> {
    /// Tracking of the `@Observable` models this node's body reads; see ``ModelObserver``.
    /// 此節點 body 所讀之 `@Observable` 模型的追蹤；見 ``ModelObserver``。
    let modelObservation = ModelObservation()

    /// The view's single widget for the entirety of its lifetime in the view graph.
    ///
    public var widget: Backend.Widget {
        _widget!
    }
    /// Only optional because of some initialisation order requirements. Private and wrapped to
    /// hide this inconvenient detail.
    private var _widget: Backend.Widget?
    /// The view's children (usually just contains more view graph nodes, but can handle extra logic
    /// such as figuring out how to update variable length array of children efficiently).
    ///
    /// It's type-erased because otherwise complex implementation details would
    /// be forced to the user or other compromises would have to be made. I
    /// believe that this is the best option with Swift's current generics landscape.
    public var children: any ViewGraphNodeChildren {
        get {
            _children!
        }
        set {
            _children = newValue
        }
    }
    /// Only optional because of some initialisation order requirements. Private and wrapped to
    /// hide this inconvenient detail.
    private var _children: (any ViewGraphNodeChildren)?
    /// A copy of the view itself (from the latest computed body of its parent).
    public var view: NodeView
    /// The backend used to create the view's widget.
    public var backend: Backend

    /// The view's most recently computed layout. Doesn't include cached layouts,
    /// as this is the layout that is currently 'ready to commit'.
    public var currentLayout: ViewLayoutResult?
    /// A cache of update results keyed by the proposed size they were for. Gets
    /// cleared before the results' sizes become invalid.
    var resultCache: [ProposedViewSize: ViewLayoutResult]
    /// What restores each cached result as the committed one, when reuse is
    /// recorded; cleared with `resultCache`. See ``LayoutReuse``.
    /// 讓每個快取結果成為被 commit 者所需的還原資料(有記錄重用時);與 `resultCache` 一起清除。見 ``LayoutReuse``。
    var reuseRecords: [ProposedViewSize: LayoutReuseRecord] = [:]
    /// The body the view's default layout evaluated last, kept so that a
    /// re-layout and the commit use it instead of evaluating `body` again. Nil for
    /// views that do not use the default layout. See
    /// `EnvironmentValues.reusesBodies`.
    /// view 的預設排版上次求值出的 body,保存下來讓重新排版與 commit 使用,而不是再求值一次 `body`。不使用預設
    /// 排版的 view 則為 nil。見 `EnvironmentValues.reusesBodies`。
    private var lastBody: Any?
    /// The most recent size proposed by the parent view. Used when updating the wrapped
    /// view as a result of a state change rather than the parent view updating. Proposals
    /// that get cached responses don't update this size, as this size should stay in sync
    /// with currentLayout.
    private(set) var lastProposedSize: ProposedViewSize
    /// Whether the widget has had its first update yet.
    private var hasHadFirstUpdate = false

    /// A cancellable handle to the view's state property observations.
    private var cancellables: [Cancellable]

    /// The environment most recently provided by this node's parent.
    private var parentEnvironment: EnvironmentValues

    /// The fade a container gives the view when it inserts or removes it under
    /// an animation without a `.transition` (Transition.swift).
    /// 容器在動畫中插入或移除此 view、而它沒有 `.transition` 時給它的淡入淡出(Transition.swift)。
    var defaultTransition: DefaultTransitionSlot?
    /// Where the parent's layout last placed the widget in its container.
    /// 父層排版上次把 widget 放在其容器中的位置。
    var committedPosition: SIMD2<Int>?
    /// The focus ring setting last handed to the backend for this node widget;
    /// see `FocusEffectApplication`.
    /// 上次為這個節點的 widget 交給 backend 的焦點環設定;見 `FocusEffectApplication`。
    private var appliedFocusEffectDisabled: Bool?

    /// The dynamic property updater for this view.
    private var dynamicPropertyUpdater: DynamicPropertyUpdater<NodeView>

    /// Creates a node for a given view while also creating the nodes for its children, creating
    /// the view's widget, and starting to observe its state for changes.
    public init(
        for nodeView: NodeView,
        backend: Backend,
        snapshot: ViewGraphSnapshotter.NodeSnapshot? = nil,
        environment: EnvironmentValues
    ) {
        self.backend = backend

        // Restore node snapshot if present.
        self.view = nodeView
        snapshot?.restore(to: view)

        // First create the view's child nodes and widgets
        let childSnapshots = snapshot.map { snapshot in
            snapshot.isValid(for: NodeView.self) ? snapshot.children : [snapshot]
        }

        currentLayout = nil
        resultCache = [:]
        lastProposedSize = .zero
        // Without a parent's body slots, as `computeLayout` stores it.
        // 不帶父層的 body 欄位，與 `computeLayout` 儲存時相同。
        parentEnvironment = environment.withoutBodyCache()
        cancellables = []

        dynamicPropertyUpdater = DynamicPropertyUpdater(for: nodeView)

        var viewEnvironment = updateEnvironment(environment)

        dynamicPropertyUpdater.update(view, with: viewEnvironment, previousValue: nil)

        // The body `children` evaluates is recorded and handed to `asWidget`, so a
        // new node evaluates it once, not twice; see `BodyHandoff`.
        // `children` 求值的 body 會被記下並交給 `asWidget`,讓新節點只求值一次而非兩次;見 `BodyHandoff`。
        let owner = ObjectIdentifier(NodeView.self)
        let capture = BodyCapture(owner: owner)
        viewEnvironment.bodyCapture = capture
        viewEnvironment.cachedBody = nil
        let children = observe(with: backend) {
            view.children(
                backend: backend,
                snapshots: childSnapshots,
                environment: viewEnvironment
            )
        }
        self.children = children

        // Then create the widget for the view itself
        let widget = BodyHandoff.offering(capture.body, to: owner) {
            view.asWidget(
                children,
                backend: backend
            )
        }
        _widget = widget

        let tag = String(String(describing: NodeView.self).split(separator: "<")[0])
        backend.tag(widget: widget, as: tag)

        // Update the view and its children when state changes (children are always updated first).
        // One update slot for the whole node: every property runs the same update, so
        // writes to several of them in one frame merge into one (see observeAsUIUpdater).
        // 整個節點共用一個更新名額：每個屬性執行的都是同一次更新，所以同一幀寫入其中好幾個時合併成一次(見 observeAsUIUpdater)。
        let updateSlot = DispatchSemaphore(value: 1)
        forEachField(of: view) { name, _, fieldValue in
            // Ungated, for the same reason as the `App.state` notice in
            // `_App.swift`: a view whose `state` is no longer observed compiles
            // and then stops updating, and `#if DEBUG` kept the explanation out
            // of the release builds this project makes by default. This one runs
            // per node creation rather than once, but the check is a string
            // compare inside a reflection walk that happens anyway, and the
            // warning itself only fires on code that is already broken.
            //
            // 不設條件，理由與 `_App.swift` 中的 `App.state` 提示相同：一個 `state` 不再被觀察的
            // view 能夠編譯，然後就此停止更新，而 `#if DEBUG` 使這段說明不存在於本專案預設產生的
            // release 建置中。此處是每次建立節點時執行、而非只執行一次，但該檢查只是一趟本來就
            // 會發生的 reflection 走訪中的一次字串比較，而警告本身也只會對已經壞掉的程式碼觸發。
            if name == "state", fieldValue is ObservableObject {
                logger.warning(
                    """
                    the View.state protocol requirement has been removed in favour of \
                    SwiftUI-style @State annotations; decorate \(NodeView.self).state \
                    with the @State property wrapper to restore previous behaviour
                    """
                )
            }

            guard let value = fieldValue as? any ObservableProperty else {
                return // i.e. continue
            }

            let cancellable = value.didChange.observeAsUIUpdater(backend: backend, slot: updateSlot) { [weak self] in
                self?.bottomUpUpdate()
            }
            cancellables.append(cancellable)
        }
    }

    /// Triggers the view to be updated as part of a bottom-up chain of updates (where either the
    /// current view gets updated due to a state change and has potential to trigger its parent to
    /// update as well, or the current view's child has propagated such an update upwards).
    /// What this node last told the window it was drawing.
    ///
    /// `nil` until the first bottom-up update, so the first comparison cannot
    /// fire spuriously against a value the window already applied at launch.
    /// -- Wrong as of 2026-11-12: nil made the first comparison always differ,
    /// so it did fire, every time. `bottomUpUpdate` now seeds it from the last
    /// top-down layout before comparing.
    /// 這個節點上一次告訴視窗它正在繪製的東西。
    ///
    /// 在第一次 bottom-up 更新之前為 `nil`，因此第一次比較不會對著「視窗在啟動時早已套用的值」
    /// 誤觸發。——2026-11-12 起此說法有誤:nil 讓第一次比較必定不同，所以每次都會觸發。`bottomUpUpdate` 現在會在比較前
    /// 以上一次由上往下的排版結果填入它。
    private var lastWindowChromeSignature: String?

    /// Whether `proposal` differs from `last`, and in every axis where it does
    /// it proposes exactly `size`, the size the last proposal produced.
    /// `proposal` 是否與 `last` 不同，而且在每個不同的軸上提議的正好是 `size`，也就是上次提議算出的尺寸。
    static func proposesOwnSize(_ proposal: ProposedViewSize, last: ProposedViewSize, size: ViewSize) -> Bool {
        guard proposal != last else { return false }
        // Not after a proposal that gave neither axis, or an infinite one: the node then chose an ideal
        // size from a degenerate stack cache with no minimum lengths, and its own commit would
        // redistribute from that cache and starve a child. P41's `.fixedSize()` time row kept its
        // `ForEach`, laid out at (nil, nil), and the ":" between the fields came out 0 wide on every
        // backend (2026-11-13).
        // 上次的提議兩軸都沒給、或有一軸是無限大時不沿用：節點那時是從沒有最小長度的退化 stack 快取選出理想尺寸，它自己的
        // commit 會從那份快取重新分配，把子元件擠掉。P41 加了 `.fixedSize()` 的時間列沿用了以 (nil, nil) 排版的 `ForEach`,
        // 欄位之間的 ":" 在每個 backend 上都變成 0 寬(2026-11-13)。
        let lastAxes = [last.width, last.height]
        guard lastAxes.contains(where: { $0 != nil }), !lastAxes.contains(where: { $0?.isInfinite == true }) else {
            return false
        }
        func matches(_ new: Double?, _ old: Double?, _ own: Double) -> Bool {
            new == old || new == own
        }
        return matches(proposal.width, last.width, size.width)
            && matches(proposal.height, last.height, size.height)
    }

    /// The window-facing part of a set of preferences, as one comparable string.
    ///
    /// A string rather than `Equatable` on `PreferenceValues`, which cannot have
    /// it: that type holds `onOpenURL`, a closure, and closures have no equality.
    /// 把 preference 中「面向視窗」的部分壓成一個可比較的字串。
    ///
    /// 用字串而非讓 `PreferenceValues` 實作 `Equatable`——它做不到：該型別持有 `onOpenURL`，
    /// 那是一個 closure，而 closure 沒有相等性。
    private static func windowChromeSignature(of preferences: PreferenceValues) -> String {
        let title = preferences.navigationTitle ?? ""
        // Everything `ToolbarItem`'s `==` compares, not the labels alone: a button that only became enabled has to reach
        // the window as well. / 涵蓋 `ToolbarItem` 的 `==` 所比較的一切，不只標籤：只是變成可按的按鈕也必須送達視窗。
        let toolbar = preferences.toolbarItems.map { item in
            "\(item.label)\u{1f}\(item.systemImage ?? "")\u{1f}\(item.placement)\u{1f}\(item.isEnabled)"
                + "\u{1f}\(item.kind)\u{1f}\(item.visibilityPriority.rawValue)"
        }.joined(separator: "\u{1f}")
            + [ToolbarPlacement.automatic, .bottomBar, .statusBar]
            .map { preferences.hides($0) ? "-" : "+" }.joined()
        // The three window behaviours too: `WindowReference` applies them from the
        // same preferences. Without them a toggle bound to
        // `preferredWindowMinimizeBehavior` reached the backend only when the
        // change happened to resize the content (P113 on Android, 2026-10-27:
        // the state read `minimizable=true`, `setBehaviors` was not called).
        // 也包含三項視窗行為:`WindowReference` 從同一份 preference 套用它們。少了它們，綁定到
        // `preferredWindowMinimizeBehavior` 的開關只有在改變恰好讓內容改變尺寸時才會到達 backend
        // (2026-10-27 Android 上的 P113:狀態讀到 `minimizable=true`,`setBehaviors` 沒有被呼叫)。
        let behaviors = [
            preferences.windowDismissBehavior,
            preferences.preferredWindowMinimizeBehavior,
            preferences.windowResizeBehavior,
        ].map { $0.map { "\($0)" } ?? "-" }.joined(separator: ",")
        return "\(title)\u{1e}\(toolbar)\u{1e}\(behaviors)"
    }

    /// - Parameter reusingBodies: True when a child's resize started this update,
    ///   false when this node's own state did. See
    ///   `EnvironmentValues.reusesBodies`.
    private func bottomUpUpdate(reusingBodies: Bool = false) {
        // **A node its parent has never laid out does not start a bottom-up update.**
        //
        // A node builds its children (init, `view.children`) BEFORE its own widget
        // (`view.asWidget`, then `_widget = widget`), and `asWidget` runs app code:
        // `body`, and `.onAppear`'s action. If that code spins the run loop --
        // `Process.waitUntilExit()` does, and so does anything modal -- the main queue
        // drains in the middle of construction, a queued publish reaches a child that
        // already observes it, the child resizes, and `onResize` climbs to this node
        // while `_widget` is still nil. `computeLayout` then read `widget` and trapped
        // at `_widget!`. SoftPCB-UI hit it with a `waitUntilExit` inside `body`
        // (2026-09-27, 8 levels of onResize above a half-built RootView); P73
        // reproduces it 10 times in 10 and its control 0 in 10.
        //
        // Dropping the update loses nothing. A node that has not had its first layout
        // will get one top-down, from its parent, and that reads the current state.
        // Going ahead would also be wrong for a node that DOES have a widget: its
        // first layout calls `backend.show`, which must wait until the widget has been
        // added to its parent's -- the comment in `computeLayout` says so -- and a
        // parent still inside `asWidget` has not done that yet.
        //
        // **一個父節點從未排版過的節點,不發起由下往上的更新。**
        //
        // 節點先建子節點(init、`view.children`),**之後**才建自己的 widget(`view.asWidget`,接著
        // `_widget = widget`),而 `asWidget` 會執行 app 的程式碼:`body` 與 `.onAppear` 的動作。若那段
        // 程式碼轉了 run loop——`Process.waitUntilExit()` 會,任何模態的東西也會——主佇列就會在建構中途被
        // 清空,一個排隊中的發布抵達一個早已在觀察它的子節點,子節點改變尺寸,`onResize` 爬到本節點,而此時
        // `_widget` 仍是 nil。`computeLayout` 接著讀 `widget`,在 `_widget!` 處中止。SoftPCB-UI 以 `body`
        // 裡的一個 `waitUntilExit` 撞上它(2026-09-27,在一個建到一半的 RootView 之上爬了 8 層 onResize);
        // P73 以 10 次中 10 次重現它,而它的對照組 10 次中 0 次。
        //
        // 丟掉這次更新不會損失任何東西。一個還沒有第一次排版的節點,會從父節點那裡得到一次由上往下的排版,
        // 而那一次讀的就是當下的狀態。若照常進行,對一個**已經有** widget 的節點也是錯的:它的第一次排版會呼叫
        // `backend.show`,而那必須等到 widget 已被加進父節點的 widget 之後——`computeLayout` 裡的註解就是
        // 這麼說的——而一個仍在 `asWidget` 裡的父節點還沒做到這件事。
        guard hasHadFirstUpdate else { return }

        // First we compute what size the view will be after the update. If it will change size,
        // propagate the update to this node's parent instead of updating straight away.
        let currentSize = currentLayout?.size
        // What the window applied from this node at the last top-down pass, when no
        // bottom-up update has recorded one yet. Without it the first bottom-up
        // update compared against nil and always asked the window to lay out again.
        // 還沒有由下往上的更新記錄過時，取視窗在上一次由上往下時從這個節點套用的值。少了它，第一次由下往上的更新會拿 nil
        // 比較，每次都要求視窗再排一次。
        if lastWindowChromeSignature == nil, let currentLayout {
            lastWindowChromeSignature = Self.windowChromeSignature(of: currentLayout.preferences)
        }
        var passEnvironment = parentEnvironment
        passEnvironment.reusesBodies = reusingBodies
        let newLayout = self.computeLayout(
            proposedSize: lastProposedSize,
            environment: passEnvironment
        )

        self.currentLayout = newLayout
        if newLayout.size != currentSize {
            resultCache[lastProposedSize] = newLayout
            // Nothing recorded this result's state. / 沒有任何東西記錄這個結果的狀態。
            reuseRecords[lastProposedSize] = nil
            parentEnvironment.onResize(newLayout.size)
        } else {
            _ = self.commit()

            // A state change that does not resize anything can still change what
            // the WINDOW draws, and that has to be carried upwards. Otherwise
            // `.navigationTitle(someState)` writes its first value at launch and
            // every later one is computed, stored and never read -- P50 showed
            // "TITLE B" in its body and "TITLE A" in its title bar, in one
            // screenshot, on 2026-09-10.
            //
            // Compared rather than announced unconditionally: notifying on every
            // committed state change would make each one re-lay-out the whole
            // window, which is what `onResize` costs and why it is rare. The
            // signature covers exactly what `WindowReference` applies from
            // preferences -- the title, the toolbar's labels and the window behaviours.
            //
            // 一次不改變尺寸的狀態改變，仍然可能改變**視窗**所繪製的東西，而那件事必須被往上帶。
            // 否則 `.navigationTitle(某個狀態)` 只會在啟動時寫入它的第一個值，其後每一個
            // 都被算出、被存下、從未被讀取——2026-09-10，P50 在同一張截圖裡內容顯示「TITLE B」、
            // 標題列顯示「TITLE A」。
            //
            // 採比較而非無條件通知：若每一次已提交的狀態改變都通知，等於讓每一次都重排整個視窗，
            // 而那正是 `onResize` 的成本、也是它罕見的原因。這個簽章涵蓋的，恰好是 `WindowReference`
            // 會從 preference 中套用的東西——標題、工具列的標籤與視窗行為。
            let signature = Self.windowChromeSignature(of: newLayout.preferences)
            if signature != lastWindowChromeSignature {
                lastWindowChromeSignature = signature
                parentEnvironment.requestWindowUpdate()
            }
        }
    }

    private func updateEnvironment(_ environment: EnvironmentValues) -> EnvironmentValues {
        environment.with(\.onResize) { [weak self] _ in
            guard let self else { return }
            // A child resized; this node itself did not change, so it re-lays out
            // its kept body. See `EnvironmentValues.reusesBodies`.
            // 子節點改變了尺寸;這個節點本身沒變,所以它重新排版保存的 body。見 `EnvironmentValues.reusesBodies`。
            self.bottomUpUpdate(reusingBodies: true)
        }
    }

    /// Recomputes the view's body and computes its layout and the layout of
    /// its children.
    ///
    /// The view may or may not propagate the update to its children depending
    /// on the nature of the update. If `newView` is provided (in the case that
    /// the parent's body got updated) then it simply replaces the old view
    /// while inheriting the old view's state.
    ///
    /// - Parameters:
    ///   - newView: The recomputed view.
    ///   - proposedSize: The view's proposed size.
    ///   - environment: The current environment.
    /// - Returns: The result of laying out the view.
    public func computeLayout(
        with newView: NodeView? = nil,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues
    ) -> ViewLayoutResult {
        // Defensively ensure that all future scene implementations obey this
        // precondition. By putting the check here instead of only in views
        // that require `environment.window` (such as the alert modifier view),
        // we decrease the likelihood of a bug like this flying under the radar.
        precondition(
            environment.window != nil,
            "View graph updated without parent window present in environment"
        )

        if !hasHadFirstUpdate {
            // We show the widget here instead of in init, because in init the widget
            // hasn't been added to its parent widget yet.
            backend.show(widget: widget)
            hasHadFirstUpdate = true
        }

        // The enclosing computation, if any, learns this node's last proposal --
        // a cache hit included, since a hit writes no state. See `LayoutReuse`.
        // 外層的計算(若有)會得知這個節點最後收到的提議尺寸——命中快取也算，因為命中時不寫任何狀態。見 `LayoutReuse`。
        if LayoutReuse.isRecording {
            LayoutReuse.recordCall(reuseCall(for: proposedSize))
        }

        // In a stack's commit-time redistribution, a child proposed, in each axis,
        // either its last proposal or exactly the size that proposal produced
        // keeps that layout: proposing a view its own size gives that size back.
        // See `EnvironmentValues.isStackRedistribution`.
        // 在 stack commit 時的重新分配中，若子元件在每一軸收到的不是上次的提議，就是那次提議算出的尺寸，就沿用那次排版：
        // 把一個 view 自己的尺寸提議給它，得到的就是那個尺寸。見 `EnvironmentValues.isStackRedistribution`。
        if environment.isStackRedistribution, !parentEnvironment.allowLayoutCaching, let currentLayout,
            Self.proposesOwnSize(proposedSize, last: lastProposedSize, size: currentLayout.size)
        {
            return currentLayout
        }

        if proposedSize == lastProposedSize && !resultCache.isEmpty
            && (!parentEnvironment.allowLayoutCaching || environment.allowLayoutCaching),
            let currentLayout
        {
            // If the previous proposal is the same as the current one, and our
            // cache hasn't been invalidated, then we can reuse the current layout.
            // But only if the previous layout was computed without caching, or the
            // current layout is being computed with caching, cause otherwise we could
            // end up using a layout computed with caching while computing a layout
            // without caching.
            return currentLayout
        } else if environment.allowLayoutCaching, let cachedResult = resultCache[proposedSize] {
            // If this layout pass is a probing pass (not a final pass), then we
            // can reuse any layouts that we've computed since the cache was last
            // cleared. The cache gets cleared on commit.
            return cachedResult
        }

        // The final call for a proposal a probe already computed: put that
        // computation's state back instead of computing again. See `LayoutReuse`.
        // 某個提議尺寸的最後一次呼叫，而試探已經算過它：把那次計算的狀態放回，而不是再算一次。見 `LayoutReuse`。
        var reuseCandidate: ViewLayoutResult?
        if !environment.allowLayoutCaching, LayoutReuse.isRecording,
            let record = reuseRecords[proposedSize], record.isReusable,
            let cached = resultCache[proposedSize]
        {
            LayoutReuse.candidateCount += 1
            if LayoutReuse.isEnabled && !LayoutReuse.isChecking {
                if let newView {
                    // A new view starts with new `@State`; without this a view given only in the final call lost
                    // its state, and a `.task` under a `.frame` ran again on every update of its parent (P153, 2026-12-25).
                    // 新的 view 帶著新的 `@State`;少了這一步，只在最後一次呼叫才給的 view 會遺失狀態,`.frame` 底下的 `.task` 也會在
                    // 上層每次更新時重新執行(P153,2026-12-25)。
                    dynamicPropertyUpdater.update(newView, with: updateEnvironment(environment), previousValue: view)
                    view = newView
                }
                restoreLayout(for: proposedSize)
                return cached
            }
            reuseCandidate = cached
        }
        // Not reused: count why, for `LayoutReuse.reportCounts()`.
        // 沒有重用：記下原因，給 `LayoutReuse.reportCounts()`。
        if reuseCandidate == nil, !environment.allowLayoutCaching, LayoutReuse.isRecording {
            LayoutReuse.countFreshFinalCall(hadRecord: reuseRecords[proposedSize] != nil)
        }

        // Stored without the pass-only values: `reusesBodies` belongs to this pass,
        // and the body cache belongs to whichever view it was meant for. Kept, the
        // first would make this node's own later update skip evaluating its body.
        // 存下時不帶只屬於這一趟的值:`reusesBodies` 屬於這一趟,body 快取屬於它原本要給的那個 view。若留著,前者
        // 會讓這個節點之後自己的更新跳過求值 body。
        var storedEnvironment = environment.withoutBodyCache()
        storedEnvironment.reusesBodies = false
        storedEnvironment.isStackRedistribution = false
        parentEnvironment = storedEnvironment
        lastProposedSize = proposedSize

        let previousView: NodeView?
        if let newView {
            previousView = view
            view = newView
        } else {
            previousView = nil
        }

        var viewEnvironment = updateEnvironment(environment)
        viewEnvironment.isStackRedistribution = false

        dynamicPropertyUpdater.update(view, with: viewEnvironment, previousValue: previousView)

        // The kept body on a re-layout, a fresh one recorded otherwise. Always
        // assigned, so a cache meant for an ancestor never reaches this view.
        //
        // A re-layout DOES hand this node a view -- the parent lays out its kept
        // body, which contains this node's view as it was -- so `newView` being
        // set does not mean anything changed. Nothing above changed in a
        // re-layout by definition; a change arrives as a full update.
        //
        // 重新排版時用保存的 body,否則求值新的並記下。一律賦值,讓給祖先的快取永遠到不了這個 view。重新排版**確實**
        // 會交給這個節點一個 view——父層排版的是它保存的 body,裡面裝著這個節點原本的 view——所以 `newView` 有值
        // 不代表有東西變了。依定義,重新排版時上面什麼都沒變;改變是以完整更新的形式抵達的。
        let owner = ObjectIdentifier(NodeView.self)
        let capture = BodyCapture(owner: owner)
        viewEnvironment.bodyCapture = capture
        if environment.reusesBodies, let lastBody {
            viewEnvironment.cachedBody = CachedBody(owner: owner, body: lastBody)
        } else {
            viewEnvironment.cachedBody = nil
        }

        let frame = LayoutReuse.isRecording ? LayoutReuse.push() : nil
        // A pass laying out the body it kept reads no model afresh, so it keeps the
        // tracking that holds what that body read. / 排版保存之 body 的趟次不會重新讀取模型，因此保留記著那個 body 讀過什麼的追蹤。
        let result = observe(with: backend, retrack: viewEnvironment.cachedBody == nil) {
            view.computeLayout(
                widget,
                children: children,
                proposedSize: proposedSize,
                environment: viewEnvironment,
                backend: backend
            )
        }
        if frame != nil {
            LayoutReuse.pop()
        }
        if let body = capture.body {
            lastBody = body
        }

        // We assume that the view's sizing behaviour won't change between consecutive
        // layout computations and the following commit, because groups of updates
        // following that pattern are assumed to be occurring within a single overarching
        // view update. Under that assumption, we can cache view layout results.
        resultCache[proposedSize] = result

        if let frame {
            let snapshot = LayoutReuse.snapshot(of: children)
            var finalEnvironment = storedEnvironment
            finalEnvironment.allowLayoutCaching = false
            let calls = Array(frame.calls.values)
            reuseRecords[proposedSize] = LayoutReuseRecord(
                lastBody: lastBody,
                environment: finalEnvironment,
                childrenSnapshot: snapshot.value,
                calls: calls,
                isReusable: snapshot.supported && !frame.isUnsafe
                    && calls.allSatisfy { $0.isReusable() }
            )
        }
        if let reuseCandidate, reuseCandidate.size != result.size {
            LayoutReuse.reportMismatch(
                view: "\(NodeView.self)", proposal: proposedSize,
                reused: reuseCandidate.size, computed: result.size
            )
        }

        currentLayout = result
        return result
    }

    /// This node's call for `proposal`, as an enclosing computation records it.
    /// Weak, because a node can leave the graph before the pass commits.
    /// 外層計算所記錄的、這個節點對 `proposal` 的呼叫。用 weak,因為節點可能在這一輪 commit 之前離開 graph。
    private func reuseCall(for proposal: ProposedViewSize) -> LayoutReuseRecord.Call {
        LayoutReuseRecord.Call(
            node: ObjectIdentifier(self),
            proposal: proposal,
            isReusable: { [weak self] in
                guard let self else { return false }
                return self.resultCache[proposal] != nil
                    && self.reuseRecords[proposal]?.isReusable == true
            },
            restore: { [weak self] in
                self?.restoreLayout(for: proposal)
            }
        )
    }

    /// Puts back the state this node had right after computing `proposal`, and
    /// the same for every node that computation laid out, each from its own record.
    /// 放回這個節點剛算完 `proposal` 時的狀態，並對那次計算排版過的每個節點做同樣的事，各自依自己的紀錄。
    private func restoreLayout(for proposal: ProposedViewSize) {
        guard let record = reuseRecords[proposal], let result = resultCache[proposal] else {
            return
        }
        currentLayout = result
        lastProposedSize = proposal
        lastBody = record.lastBody
        parentEnvironment = record.environment
        LayoutReuse.restore(record.childrenSnapshot, into: children)
        for call in record.calls {
            call.restore()
        }
    }

    /// Commits the view's most recently computed layout and any view state changes
    /// that have occurred since the last update (e.g. text content changes or font
    /// size changes).
    ///
    /// - Returns: The most recently computed layout. Guaranteed to match the
    ///   result of the last call to ``computeLayout(with:proposedSize:environment:)``.
    public func commit() -> ViewLayoutResult {
        guard let currentLayout else {
            logger.warning("layout committed before being computed, ignoring")
            return .leafView(size: .zero)
        }

        if parentEnvironment.allowLayoutCaching {
            logger.warning(
                "committing layout computed with caching enabled; results may be invalid",
                metadata: ["NodeView": "\(NodeView.self)"]
            )
        }
        if currentLayout.size.height == .infinity || currentLayout.size.width == .infinity {
            logger.warning(
                "infinite height or width on commit",
                metadata: [
                    "NodeView": "\(NodeView.self)",
                    "currentLayout.size": "\(currentLayout.size)",
                    "lastProposedSize": "\(lastProposedSize)",
                ]
            )
        }

        // Committed with the body that was laid out; see `lastBody`.
        // 以排版過的那個 body commit;見 `lastBody`。
        var commitEnvironment = parentEnvironment
        commitEnvironment.cachedBody = lastBody.map {
            CachedBody(owner: ObjectIdentifier(NodeView.self), body: $0)
        }
        // The focus ring setting, before the view commits its children, so that
        // an inner node setting lands after an outer one on a widget they share
        // (FocusEffectModifiers.swift).
        // 焦點環設定，在 view commit 子節點之前套用，讓共用同一個 widget 時，內層節點的設定晚於外層的落地
        // (FocusEffectModifiers.swift)。
        FocusEffectApplication.apply(
            parentEnvironment.focusEffectDisabledSetting,
            applied: &appliedFocusEffectDisabled,
            to: widget,
            backend: backend
        )
        view.commit(
            widget,
            children: children,
            layout: currentLayout,
            environment: commitEnvironment,
            backend: backend
        )
        resultCache = [:]
        reuseRecords = [:]
        defaultTransition?.commit(size: currentLayout.size.vector, environment: parentEnvironment)

        backend.showUpdate(of: widget)

        return currentLayout
    }
}

extension ViewGraphNode: ModelObserver {
    /// A model property the body read changed: update as a state change would.
    /// body 讀過的模型屬性改變了：比照狀態改變進行更新。
    func viewModelDidChange<B: BaseAppBackend>(backend: B) {
        bottomUpUpdate()
    }
}
