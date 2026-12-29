import DebugFeatures

/// Holds the once-per-process flag for ``ForEach``'s eager-children warning.
///
/// A separate non-generic type because `ForEach` is generic and Swift does not
/// allow static stored properties in generic types -- a flag on `ForEach` itself
/// fails with `static stored properties not supported in
/// generic types`. Putting it here also makes the "once" correct rather than
/// accidental: a static on a generic type would be one flag PER SPECIALISATION,
/// so `ForEach<[Int], Int, Text>` and `ForEach<[String], String, Text>` would
/// each warn separately and the message would repeat with no new information.
///
/// 存放 ``ForEach`` 積極求值警告的「每個行程一次」旗標。
///
/// 之所以是獨立的非泛型型別：`ForEach` 是泛型，而 Swift 不允許泛型型別具有 static stored property
/// ——把旗標放在 `ForEach` 上會得到 `static stored properties not supported in generic
/// types`。放在此處也讓那個「一次」成為正確的語意、而非湊巧：泛型型別上的 static 會是**每個特化
/// 各一份**，於是 `ForEach<[Int], Int, Text>` 與 `ForEach<[String], String, Text>` 會各警告一次，
/// 而那則訊息重複出現時不會帶有任何新資訊。
enum EagerForEachWarning {
    /// Deliberately high. Not a recommendation about list size -- the point past
    /// which "slow to appear" stops being plausibly something else.
    /// 刻意設得很高。它不是對清單大小的建議——而是「出現得慢」不再能被合理歸因於別的東西的那個點。
    static let threshold = 500

    /// `nonisolated(unsafe)` because every caller is already on the main actor
    /// and a diagnostic flag has nothing for isolation to protect.
    /// 標記 `nonisolated(unsafe)`：所有呼叫端本就在 main actor 上，而一個診斷旗標沒有任何東西需要
    /// 隔離來保護。
    nonisolated(unsafe) static var hasFired = false
}

/// A view that displays a variable amount of children.
public struct ForEach<Items: Collection, ID: Hashable, Child> {
    /// A variable-length collection of elements to display.
    var elements: Items
    /// A method to display the elements as views.
    var child: (Items.Element) -> Child
    /// The path to the property used as Identifier
    var idKeyPath: KeyPath<Items.Element, ID>?
}

extension ForEach: TypeSafeView, View where Child: View {
    /// Says once, when a `ForEach` builds a great many children in one update,
    /// that it did so eagerly.
    ///
    /// **The failure this names is currently invisible.** Nothing stops
    /// `ScrollView { LazyVStack { ForEach(0..<10_000) { ... } } }` from
    /// constructing ten thousand widget trees before the first frame. The app
    /// does not crash, log, or warn -- it simply takes a long time to appear,
    /// which reads as a hang with no cause attached. `LazyVStack` is eager here
    /// (see ``LazyVStack``, which says so in its own documentation), and the
    /// name is the only thing suggesting otherwise, so the developer's first
    /// guess will not be the right one.
    ///
    /// Behind ``DebugFeatures`` because it is a diagnostic, not a policy: a
    /// large `ForEach` is legitimate, and a release build should not pay for
    /// counting or complaining about one.
    ///
    /// The threshold is deliberately high. It is not a recommendation about
    /// list size -- it is the point past which "slow to appear" stops being
    /// plausibly something else.
    ///
    /// 當某個 `ForEach` 在一次更新中建立了極大量的子項時，說一次：它是積極求值地建的。
    ///
    /// **它所指出的失敗目前是看不見的。** 沒有任何東西會阻止
    /// `ScrollView { LazyVStack { ForEach(0..<10_000) { ... } } }` 在第一幀之前建出一萬棵 widget 樹。
    /// app 不會崩潰、不會記錄、也不會警告——它只是很久才出現，而那讀起來像是一次沒有任何線索的當機。
    /// `LazyVStack` 在此處是積極求值的（見 ``LazyVStack``，它自己的文件就這麼說），而唯一暗示相反的
    /// 就只有那個名字，因此開發者的第一個猜測不會是正確的那一個。
    ///
    /// 置於 ``DebugFeatures`` 之後，因為它是診斷而非政策：一個很大的 `ForEach` 是合理的，而 release
    /// build 不該為「計數並抱怨它」付出代價。
    ///
    /// 門檻刻意設得很高。它不是對清單大小的建議——它是「出現得慢」不再能被合理歸因於別的東西的那個點。
    static func warnIfEagerlyLarge(built count: Int) {
        guard DebugFeatures.isEnabled,
            count >= EagerForEachWarning.threshold,
            !EagerForEachWarning.hasFired
        else { return }
        EagerForEachWarning.hasFired = true
        DebugFeatures.log(
            """
            ForEach built \(count) children eagerly in one update. This tree's \
            LazyVStack and LazyHStack are NOT lazy -- they delegate to VStack and \
            HStack, so every child is created up front along with its onAppear. \
            See the documentation on LazyVStack in Views/LazyStacks.swift. If the \
            app appears to hang before its first frame, this is a candidate cause.
            """
        )
    }

    typealias Children = ForEachViewChildren<Items, ID, Child>

    /// Creates a view that creates child views on demand based on a collection
    /// of data.
    ///
    /// One instance of `child` will be rendered for every element in
    /// `elements`.
    ///
    /// - Parameters:
    ///   - elements: The collection to build an array of views from.
    ///   - keyPath: A key path to the element type's ID.
    ///   - child: A view builder that returns an appropriate view for
    ///     each element of `elements`.
    public init(
        _ elements: Items,
        id keyPath: KeyPath<Items.Element, ID>,
        @ViewBuilder _ child: @escaping (Items.Element) -> Child
    ) {
        self.elements = elements
        self.child = child
        self.idKeyPath = keyPath
    }

    public var body: EmptyView {
        return EmptyView()
    }

    public var _asMenuItems: [MenuItem] {
        elements.map(child).flatMap(\._asMenuItems)
    }

    /// Needed for `ForEach` inside a ``Picker``, and this one is the trap.
    ///
    /// `ForEach.body` is `EmptyView` (just above), so the default
    /// `body._asPickerOptions` would return [] -- a `Picker` built from a
    /// `ForEach` would come up EMPTY with no error anywhere. That is the most
    /// likely way anyone writes a picker with more than three options, so the
    /// omission would have looked like "tagged pickers do not work" rather than
    /// like a missing override.
    ///
    /// ``Picker`` 中要使用 `ForEach` 就必須有它,而**這一個正是陷阱所在**。
    ///
    /// `ForEach.body` 是 `EmptyView`(就在上方),因此預設的 `body._asPickerOptions` 會回傳 []
    /// ——一個由 `ForEach` 建出的 `Picker` 會是**空的**,而任何地方都不會有錯誤。而那正是「選項超過
    /// 三個時」最可能的寫法,因此少了這個覆寫,症狀看起來會像「帶標籤的 picker 不能用」,
    /// 而不像「少了一個覆寫」。
    public var _asPickerOptions: [PickerOption] {
        elements.map(child).flatMap(\._asPickerOptions)
    }

    public var _asSwipeActions: [SwipeActionElement] {
        elements.map(child).flatMap(\._asSwipeActions)
    }

    func children<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> Children {
        return Children(
            from: self,
            backend: backend,
            idKeyPath: idKeyPath,
            snapshots: snapshots,
            environment: environment
        )
    }

    func asWidget<Backend: BaseAppBackend>(
        _ children: Children,
        backend: Backend
    ) -> Backend.Widget {
        return backend.createContainer()
    }

    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: Children,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        let environment = prepareReordering(children, environment: environment)

        func insertChild(_ child: Backend.Widget, atIndex index: Int) {
            children.queuedChanges.append(.insertChild(AnyWidget(child), index))
        }

        func removeChild(atIndex index: Int) {
            children.queuedChanges.append(.removeChild(index))
        }

        func swap(childAt firstIndex: Int, withChildAt secondIndex: Int) {
            children.queuedChanges.append(.swapChildren(firstIndex, secondIndex))
        }

        // Use the previous update Method when no keyPath is set on a
        // [Hashable] Collection to optionally keep the old behaviour.
        guard let idKeyPath else {
            return deprecatedUpdate(
                widget,
                children: children,
                proposedSize: proposedSize,
                environment: environment,
                backend: backend
            )
        }

        // Under an animation, inserted children run their `.transition` and
        // removed ones depart with it (Transition.swift).
        // 在動畫中，插入的子元件執行它們的 `.transition`,移除的則帶著它離場(Transition.swift)。
        let transaction =
            children.hasCommitted ? TransitionLookup.animatedTransaction(in: environment) : nil
        var oldIdentifiers = children.identifiers
        let newIdentifiers = elements.map { $0[keyPath: idKeyPath] }

        // If the identifiers of our elements have changed, then we must rearrange
        // our nodes and widgets so that child view states remain with their
        // corresponding identifiers.
        if oldIdentifiers != newIdentifiers {
            var oldIdentifierMap = children.identifierMap
            var oldNodes = children.nodes
            var seenIdentifiers = Set<ID>()
            var oldNodesReused = 0
            children.nodes = []
            children.identifierMap = [:]
            children.identifiers = []
            children.layoutableChildren = []

            var offset = 0
            var duplicateCount = 0
            for (index, element) in elements.enumerated() {
                let identifier = newIdentifiers[index]
                let childContent = child(element)
                let node: AnyViewGraphNode<Child>

                if !seenIdentifiers.insert(identifier).inserted {
                    // We cannot keep view state attached to the correct ForEach element
                    // when there are duplicate identifiers. Any elements with unique
                    // identifiers are guaranteed to keep functioning correctly. Elements
                    // with non-unique identifiers will get their corresponding view graph
                    // nodes recreated each time the identifiers of our elements change,
                    // unless they are the first element with the shared identifier, in which
                    // case they will inherit the view graph node of the previous first element
                    // with that same identifier.
                    logger.warning(
                        "duplicate identifier in ForEach; view state may not act as you would expect",
                        metadata: ["identifier": "\(identifier)"]
                    )
                    duplicateCount += 1
                }

                if let oldIndex = oldIdentifierMap.removeValue(forKey: identifier) {
                    // If the identifier already has a corresponding node, reuse it.
                    node = oldNodes[oldIndex]
                    oldNodesReused += 1

                    // If the node's corresponding widget isn't already at the correct
                    // position (accounting for insertions), then swap it with the widget
                    // at the target position and update our accounting accordinly.
                    if index != offset + oldIndex {
                        // When talking about current widget indices, we add `offset` to oldIndex.
                        // When talking about old element indices, we subtract `offset` from index.
                        swap(childAt: offset + oldIndex, withChildAt: index)
                        oldNodes.swapAt(oldIndex, index - offset)
                        oldIdentifierMap[oldIdentifiers[index - offset]] = oldIndex
                        oldIdentifiers.swapAt(oldIndex, index - offset)
                    }
                } else {
                    // If the identifier is new, create a node for it and insert its
                    // widget at the correct position.
                    node = AnyViewGraphNode(
                        for: childContent,
                        backend: backend,
                        environment: environment
                    )
                    // Its transition first: the default fade wraps the widget
                    // before it goes in. / 先準備轉場：預設的淡入會在 widget 放進去之前把它包起來。
                    if let transaction {
                        TransitionLookup.prepareInsertion(of: node, transaction: transaction)
                    }
                    insertChild(TransitionLookup.outerWidget(of: node).into(), atIndex: index)

                    // `offset` tracks how many elements have been inserted, which we
                    // use to adjust old indices. All nodes before the one we just
                    // inserted are already at their final position, so we never have
                    // to adjust old indices that point to before our latest insertion, otherwise
                    // such a simple adjustment wouldn't be possible.
                    offset += 1
                }

                children.nodes.append(node)
                children.identifierMap[identifier] = index
                children.identifiers.append(identifier)
                children.layoutableChildren.append(
                    LayoutSystem.LayoutableChild(node) { child(element) }
                )
            }

            // TODO: We should be able to reuse unused widgets in newly created nodes.
            // Remove unused widgets, starting from the end of the container for
            // cheaper removals.
            let removalCount = oldNodes.count - oldNodesReused
            if removalCount > 0 {
                for i in (0..<removalCount).reversed() {
                    // The unused node at this index: the reused ones fill the
                    // front of `oldNodes`. / 此索引上未被使用的節點:被重用的節點佔滿 `oldNodes` 的前段。
                    let index = children.nodes.count + i
                    if transaction != nil,
                        let departure = children.departing.depart(
                            ErasedViewGraphNode(wrapping: oldNodes[oldNodesReused + i]),
                            environment: environment
                        )
                    {
                        children.queuedChanges.append(.depart(departure, index))
                    } else {
                        removeChild(atIndex: index)
                    }
                }
            }

            Self.warnIfEagerlyLarge(built: children.nodes.count - oldNodesReused)
        }

        // Rebuilt on every pass, not only when the last commit cleared them:
        // each closure captures this pass's `child` and element, and a second
        // pass before the commit -- with a new `ForEach` value whose ids are
        // unchanged -- would otherwise lay the children out with the previous
        // value's closures.
        // 每一趟都重建，而不只在上次 commit 清空它們時：每個 closure 捕捉的是這一趟的 `child` 與元素，而 commit
        // 之前的第二趟——帶著 id 未變的新 `ForEach` 值——否則會用前一個值的 closure 排版子元件。
        if !children.nodes.isEmpty {
            children.layoutableChildren = zip(children.nodes, elements).map { (node, element) in
                LayoutSystem.LayoutableChild(node) { child(element) }
            }
        }
        if let reordering = children.reordering, children.nodes.count == elements.count {
            children.layoutableChildren = reordering.arranged(
                children.nodes.isEmpty ? [] : children.layoutableChildren
            )
        }

        // Before the overlap branch, and for the same reason it exists: a
        // ForEach has to arrange its own children the way its parent would.
        // A LazyVGrid whose content is a ForEach -- nearly every one -- sees a
        // single child, so if this branch is missing the grid puts that one
        // child in column zero and the ForEach lays its cells out as a vertical
        // list. See GridLayoutPlan.
        // 置於 overlap 分支之前,理由與該分支存在的理由相同:ForEach 必須以父層原本會採用的方式
        // 安排自己的子元件。一個「內容是 ForEach」的 LazyVGrid——幾乎全部都是——只看得到單一個
        // 子節點,因此若少了這個分支,格線會把那一個子節點放進第 0 欄,而 ForEach 再把它的儲存格
        // 排成一個垂直清單。見 GridLayoutPlan。
        if let plan = environment.layoutGridPlan {
            let result = LayoutSystem.computeGridLayout(
                children: children.layoutableChildren,
                plan: plan,
                environment: environment,
                // true: these children ARE the cells.
                // true:這些子節點**就是**那些儲存格。
                clearsPlanForChildren: true
            )
            children.stackLayoutCache = StackLayoutCache(
                priorityGroups: [],
                isHidden: [],
                totalSpacing: 0,
                minimumLengths: [],
                redistributeSpaceOnCommit: false
            )
            return result
        }

        // Overlapping, when the enclosing stack is a `ZStack` -- the same branch
        // `Group` has, and for the same reason.
        //
        // `ForEach` is meant to be invisible to the layout system and can only
        // manage that by arranging its children the way its parent would have.
        // A `ZStack` sets no orientation, so without this branch a `ForEach`
        // inside one falls back to whatever axis the *grandparent* used: squares
        // that should overlap appear in a column, outside the enclosing frame.
        //
        // Upstream's `usesZStackLayout` (#728) rather than the fork's earlier
        // `layoutOverlapsChildren` flag (e90a2b8d): two flags for one question is
        // one too many, and upstream's also carries `zStackContentAlignment`,
        // which a plain overlap could not.
        //
        // 當外層 stack 是 `ZStack` 時走重疊排版——與 `Group` 相同的分支，理由也相同。
        //
        // `ForEach` 本應對排版系統隱形，而它做到這件事的唯一方式，就是「以父層原本會採用的方式」
        // 安排自己的子元件。`ZStack` 不設定 orientation，因此少了這個分支，`ZStack` 中的 `ForEach`
        // 會退而採用**祖父層**所用的軸向：本應重疊的方塊排成一欄，落在外層 frame 之外。
        //
        // 採用 upstream 的 `usesZStackLayout`(#728),而非本 fork 先前的 `layoutOverlapsChildren`
        // 旗標(e90a2b8d):同一個問題有兩個旗標就是多了一個，而 upstream 那套還帶著
        // `zStackContentAlignment`,那是單純的重疊做不到的。
        if environment.usesZStackLayout {
            let result = children.withStackLayoutCache { cache in
                LayoutSystem.computeZStackLayout(
                    container: widget,
                    children: children.layoutableChildren,
                    cache: &cache,
                    proposedSize: proposedSize,
                    environment: environment,
                    backend: backend
                )
            }
            children.stackLayoutCache = StackLayoutCache(
                priorityGroups: [],
                isHidden: [],
                totalSpacing: 0,
                minimumLengths: [],
                redistributeSpaceOnCommit: proposedSize.width == nil || proposedSize.height == nil
            )
            return result
        }

        return children.withStackLayoutCache { cache in
            LayoutSystem.computeStackLayout(
                container: widget,
                children: children.layoutableChildren,
                cache: &cache,
                proposedSize: proposedSize,
                environment: environment,
                backend: backend
            )
        }
    }

    @MainActor
    func deprecatedUpdate<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: Children,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        @inline(__always)
        func insertChild(_ child: Backend.Widget, atIndex index: Int) {
            children.queuedChanges.append(.insertChild(AnyWidget(child), index))
        }

        @inline(__always)
        func removeChild(atIndex index: Int) {
            children.queuedChanges.append(.removeChild(index))
        }

        let elementsStartIndex = elements.startIndex

        var layoutableChildren: [LayoutSystem.LayoutableChild] = []
        for (i, node) in children.nodes.enumerated() {
            guard i < elements.count else {
                break
            }
            let index = elements.index(elementsStartIndex, offsetBy: i)
            if children.isFirstUpdate {
                insertChild(node.widget.into(), atIndex: i)
            }
            let layoutableChild = LayoutSystem.LayoutableChild(node) { child(elements[index]) }
            layoutableChildren.append(layoutableChild)
        }
        children.isFirstUpdate = false

        let nodeCount = children.nodes.count
        let remainingElementCount = elements.count - nodeCount
        // Under an animation, inserted children run their `.transition` and
        // removed ones depart with it (Transition.swift).
        // 在動畫中，插入的子元件執行它們的 `.transition`,移除的則帶著它離場(Transition.swift)。
        let transaction =
            children.hasCommitted ? TransitionLookup.animatedTransaction(in: environment) : nil
        if remainingElementCount > 0 {
            let startIndex = elements.index(elementsStartIndex, offsetBy: nodeCount)
            for i in 0..<remainingElementCount {
                let element = elements[elements.index(startIndex, offsetBy: i)]
                let node = AnyViewGraphNode(
                    for: child(element),
                    backend: backend,
                    environment: environment
                )
                if let transaction {
                    TransitionLookup.prepareInsertion(of: node, transaction: transaction)
                }
                insertChild(TransitionLookup.outerWidget(of: node).into(), atIndex: children.nodes.count)
                children.nodes.append(node)
                let layoutableChild = LayoutSystem.LayoutableChild(node) { child(element) }
                layoutableChildren.append(layoutableChild)
            }
        } else if remainingElementCount < 0 {
            let unusedCount = -remainingElementCount
            for i in 0..<unusedCount {
                let index = nodeCount - i - 1
                if transaction != nil,
                    let departure = children.departing.depart(
                        ErasedViewGraphNode(wrapping: children.nodes[index]),
                        environment: environment
                    )
                {
                    children.queuedChanges.append(.depart(departure, index))
                } else {
                    removeChild(atIndex: index)
                }
            }
            children.nodes.removeLast(unusedCount)
        }

        children.layoutableChildren = layoutableChildren

        return children.withStackLayoutCache { cache in
            LayoutSystem.computeStackLayout(
                container: widget,
                children: layoutableChildren,
                cache: &cache,
                proposedSize: proposedSize,
                environment: environment,
                backend: backend
            )
        }
    }

    func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: Children,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        let reordering = children.reordering
        let rearranges = reordering?.needsRearranging(hasChanges: !children.queuedChanges.isEmpty) == true
        if rearranges { reordering?.restore(widget, backend: backend) }

        // Departures go in front of the ones already committed, in container
        // order; the layout queued them from the highest index down.
        // 離場依容器順序放在已 commit 的離場之前;排版是從最高索引往下排入佇列的。
        var departures: [DepartingViews.Departure] = []
        for change in children.queuedChanges {
            switch change {
                case .insertChild(let child, let index):
                    backend.insert(child.into(), into: widget, at: index)
                case .removeChild(let index):
                    backend.remove(childAt: index, from: widget)
                case .swapChildren(let firstIndex, let secondIndex):
                    backend.swap(childAt: firstIndex, withChildAt: secondIndex, in: widget)
                case .depart(let departure, let index):
                    if departure.isFinished {
                        backend.remove(childAt: index, from: widget)
                    } else {
                        departure.installWrapper(at: index, in: widget, backend: backend)
                        departures.insert(departure, at: 0)
                    }
            }
        }
        children.queuedChanges = []
        if rearranges {
            reordering?.rearrange(
                widget,
                widget: { TransitionLookup.outerWidget(of: children.nodes[$0]) },
                backend: backend
            )
        }
        children.departing.commit(departures)
        children.departing.liveCount = reordering?.arrangement.displayedCount ?? children.nodes.count
        children.departing.removeChild = { index in
            backend.remove(childAt: index, from: widget)
        }
        children.hasCommitted = true

        reordering?.beginPlacing()
        defer {
            reordering?.endPlacing(
                widget,
                size: layout.size.vector,
                widget: { [weak children] id in
                    guard let children, let id = id.base as? ID,
                        let index = children.identifierMap[id]
                    else { return nil }
                    return children.nodes[index].widget
                },
                backend: backend
            )
        }

        // The commit half of the overlap branch in `computeLayout`. Both are
        // needed: computing an overlap layout and then committing a stack one
        // would size the children as though they overlapped and then place them
        // in a column.
        //
        // `computeLayout` 中重疊分支的 commit 那一半。兩者缺一不可：以重疊方式計算版面、卻以 stack
        // 方式 commit，會得到「子元件依重疊計算尺寸、卻被排成一欄」的結果。
        if let plan = environment.layoutGridPlan {
            LayoutSystem.commitGridLayout(
                container: widget,
                children: children.layoutableChildren,
                plan: plan,
                layout: layout,
                environment: environment,
                backend: backend
            )
            return
        }

        if environment.usesZStackLayout {
            // A LOCAL copy, not `&children.stackLayoutCache`.
            //
            // **An `inout` on a class property holds an exclusive access for the
            // whole call**, and this call commits every child -- which can come
            // back here. P8 died at launch with "Simultaneous accesses to
            // 0x...: previous access started at ForEach.commit + 1388, current
            // access started at ForEach.commit + 1388" -- the same function at
            // the same offset, entered twice through
            // `layoutableChild`'s commit closure.
            //
            // Copying out and writing back means a re-entrant commit works on
            // its own copy. The outer write-back wins, so a cache built by the
            // inner pass is discarded and recomputed next time -- which is what
            // a cache is allowed to do, and is not what a crash is allowed to do.
            //
            // 用**局部副本**,不要用 `&children.stackLayoutCache`。
            //
            // **對一個 class 屬性取 `inout`,會在整個呼叫期間持有一個獨占存取**,而這個呼叫會
            // commit 每一個子節點——那可能繞回這裡。P8 一啟動就死於「Simultaneous accesses to
            // 0x...:先前的存取始於 ForEach.commit + 1388,當下的存取始於 ForEach.commit + 1388」
            // ——同一個函式、同一個位移,經由 `layoutableChild` 的 commit closure 進入了兩次。
            //
            // 先複製出來、結束後再寫回,重入的那次 commit 就會在它自己的副本上工作。外層的寫回勝出,
            // 因此內層那一輪建立的快取會被丟棄、下一次重新計算——那是一個快取**被允許**做的事,
            // 而崩潰不是。
            var cache = children.stackLayoutCache
            LayoutSystem.commitZStackLayout(
                container: widget,
                children: children.layoutableChildren,
                cache: &cache,
                layout: layout,
                environment: environment,
                backend: backend
            )
            children.stackLayoutCache = cache
            return
        }

        // A local copy, for the reason the ZStack branch above gives.
        // 局部副本,理由見上面 ZStack 那個分支。
        var cache = children.stackLayoutCache
        LayoutSystem.commitStackLayout(
            container: widget,
            children: children.layoutableChildren,
            cache: &cache,
            layout: layout,
            environment: environment,
            backend: backend
        )
        children.stackLayoutCache = cache

        // `layoutableChildren` is kept after a commit. A second commit can follow with no layout in
        // between, when the parent finds this view already has the size it proposes; with the list
        // emptied, a redistributing stack then indexed it by the old cache and trapped (P41 launched
        // with SCUI_P41_LOCALE=en_US on WinUI, 2026-12-24). `computeLayout` rebuilds it every time.
        // commit 之後保留 `layoutableChildren`。父層發現這個 view 已經是它提議的尺寸時，會沒有排版就再 commit 一次;
        // 清單若已清空，要重新分配空間的 stack 就會拿舊快取的索引去取它而中止(WinUI 上以 SCUI_P41_LOCALE=en_US
        // 啟動的 P41,2026-12-24)。`computeLayout` 每次都會重建它。
    }

    /// Takes the collection of ``DynamicViewContent/reorderable()`` out of the environment,
    /// so that a `ForEach` inside a row is not one too, and gets its arrangement ready.
    /// 把 ``DynamicViewContent/reorderable()`` 的集合從環境中取出，讓列中的 `ForEach` 不會也成為一個，並準備好它的排列。
    @MainActor
    private func prepareReordering(
        _ children: Children,
        environment: EnvironmentValues
    ) -> EnvironmentValues {
        guard let idKeyPath, let collectionID = environment.reorderableCollection?.id,
            let controller = environment.reorderController
        else {
            children.reordering?.update(controller: nil, collectionID: "", ids: elements.map { _ in 0 })
            return environment
        }
        let reordering = children.reordering ?? ReorderableItems()
        children.reordering = reordering
        reordering.update(
            controller: controller,
            collectionID: collectionID,
            ids: elements.map { AnyHashable($0[keyPath: idKeyPath]) }
        )
        return environment.with(\.reorderableCollection, nil)
    }
}

/// Stores the child nodes of a ``ForEach`` view.
///
/// Also handles the ``ForEach`` view's widget unlike most ``ViewGraphNodeChildren``
/// implementations. This logic could mostly be moved into ``ForEach`` but it would still
/// be accessing ``ForEachViewChildren/storage`` so it'd just introduce an extra layer of
/// property accesses. It also means that the complexity is in a single type instead of
/// split across two.
///
/// Most of the complexity comes from resizing the list widget and moving around elements
/// when elements are added/removed.
class ForEachViewChildren<
    Items: Collection,
    ID: Hashable,
    Child: View
>: ViewGraphNodeChildren {
    /// The nodes for all current children of the ``ForEach`` view.
    var nodes: [AnyViewGraphNode<Child>] = []

    /// Runs `body` with a COPY of the stack layout cache, writing it back after.
    ///
    /// **`&stackLayoutCache` holds an exclusive access for the whole call**, and
    /// every caller of this cache goes on to compute or commit the children --
    /// which can come back into the same `ForEach`. P8 died at launch with
    /// "Simultaneous accesses to 0x...", both accesses reported at
    /// `ForEach.commit + 1388`: the same function, the same line, entered twice
    /// through a child's commit closure.
    ///
    /// A cache rebuilt a pass later is the cost. A process that stops is not.
    ///
    /// 以快取的**副本**執行 `body`,結束後再寫回。
    ///
    /// **`&stackLayoutCache` 會在整個呼叫期間持有一個獨占存取**,而這個快取的每一個使用者接著都會
    /// 去計算或 commit 那些子節點——那可能繞回同一個 `ForEach`。P8 一啟動就死於
    /// 「Simultaneous accesses to 0x...」,而兩次存取都被回報在 `ForEach.commit + 1388`:
    /// 同一個函式、同一行,經由某個子節點的 commit closure 進入了兩次。
    ///
    /// 代價是一個晚一輪才重建的快取。而一個停掉的行程不是代價,是失敗。
    func withStackLayoutCache<R>(_ body: (inout StackLayoutCache) -> R) -> R {
        var copy = stackLayoutCache
        defer { stackLayoutCache = copy }
        return body(&copy)
    }

    /// A map from element identifier to node index.
    var identifierMap: [ID: Int]

    /// The identifiers corresponding to ``nodes``.
    var identifiers: [ID]

    /// Changes queued during computeLayout.
    var queuedChanges: [Change] = []

    /// A queued widget operation to perform during `ForEach.commit`.
    enum Change: CustomStringConvertible {
        case insertChild(AnyWidget, Int)
        case removeChild(Int)
        case swapChildren(Int, Int)
        /// A removed child that departs with its transition: it stays in the
        /// container after the live children, or is removed at the commit if
        /// the transition has already ended.
        /// 帶著轉場離場的被移除子元件：留在容器中存活子元件之後;若轉場在 commit 時已結束則移除。
        case depart(DepartingViews.Departure, Int)

        var description: String {
            switch self {
                case .insertChild(let widget, let index):
                    "Insert widget \(ObjectIdentifier(widget.widget as AnyObject)) at \(index)"
                case .removeChild(let index):
                    "Remove widget at \(index)"
                case .swapChildren(let firstIndex, let secondIndex):
                    "Swap widgets at \(firstIndex) and \(secondIndex)"
                case .depart(_, let index):
                    "Keep departing widget at \(index)"
            }
        }
    }

    /// Only used by ``ForEach/deprecatedUpdate(_:children:proposedSize:environment:backend:)``.
    var isFirstUpdate = true

    /// Children removed under an animation, kept after the live children
    /// until their removal transitions end (Transition.swift).
    /// 在動畫中被移除的子元件，放在存活子元件之後，直到移除轉場結束(Transition.swift)。
    lazy var departing = DepartingViews()
    /// Children created before the first commit appear, they are not inserted.
    /// 第一次 commit 之前建立的子元件是出現，而不是插入。
    var hasCommitted = false
    /// Set once the items can be dragged; see ``DynamicViewContent/reorderable()``.
    /// 項目可被拖動之後設定;見 ``DynamicViewContent/reorderable()``。
    var reordering: ReorderableItems?

    /// A cache of the view's children, used when the ForEach's element
    /// identifiers haven't changed since the previous layout computation.
    var layoutableChildren: [LayoutSystem.LayoutableChild] = []

    var widgets: [AnyWidget] {
        nodes.map(\.widget)
    }

    // TODO: This pattern of erasing by wrapping in a temporary class seems
    //   inefficient. Could ErasedViewGraphNode maybe be a struct instead?
    var erasedNodes: [ErasedViewGraphNode] {
        nodes.map(ErasedViewGraphNode.init(wrapping:))
    }

    var stackLayoutCache = StackLayoutCache.initial

    init<Backend: BaseAppBackend>(
        from view: ForEach<Items, ID, Child>,
        backend: Backend,
        idKeyPath: KeyPath<Items.Element, ID>?,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) {
        identifierMap = [:]
        identifiers = []

        if idKeyPath == nil {
            // Deprecated code path. I'm not touching this anymore cause it's
            // gonna get deleted before any proper release.
            nodes = view.elements
                .map(view.child)
                .enumerated()
                .map { (index, child) in
                    let snapshot = index < snapshots?.count ?? 0 ? snapshots?[index] : nil
                    return ViewGraphNode(
                        for: child,
                        backend: backend,
                        snapshot: snapshot,
                        environment: environment
                    )
                }
                .map(AnyViewGraphNode.init(_:))
        } else {
            nodes = []
        }
    }
}

extension ForEach where ID == Int {
    /// Creates a view that creates child views on demand based on a collection of data.
    @available(
        *,
        deprecated,
        renamed: "init(_:id:_:)",
        message: """
            ForEach requires an explicit 'id' parameter for non-Identifiable \
            elements to correctly persist state across view updates
            """
    )
    @_disfavoredOverload
    public init(
        _ elements: Items,
        @ViewBuilder _ child: @escaping (Items.Element) -> Child
    ) {
        self.elements = elements
        self.child = child
        self.idKeyPath = nil
    }
}

extension ForEach where Items.Element: Identifiable, ID == Items.Element.ID {
    /// Creates a view that creates child views on demand based on a collection of identifiable data.
    public init(
        _ elements: Items,
        @ViewBuilder _ child: @escaping (Items.Element) -> Child
    ) {
        self.elements = elements
        self.child = child
        self.idKeyPath = \.id
    }
}

// MARK: Deprecated MenuItem-based inits

extension ForEach where ID == Int {
    /// Creates a view that creates child views on demand based on a collection of data.
    @available(
        *,
        deprecated,
        message: """
            ForEach requires an explicit 'id' parameter for non-Identifiable \
            elements to correctly persist state across view updates
            """
    )
    @_disfavoredOverload
    public init(
        menuItems elements: Items,
        @ViewBuilder _ child: @escaping (Items.Element) -> Child
    ) {
        self.elements = elements
        self.child = child
        self.idKeyPath = nil
    }
}

extension ForEach {
    /// Creates a view that creates child views on demand based on a collection of data.
    @available(
        *,
        deprecated,
        renamed: "init(_:id:_:)",
        message: """
            Special treatment of menu item ForEach blocks is no longer necessary. \
            Remove the menuItems parameter label.
            """
    )
    public init(
        menuItems elements: Items,
        id keyPath: KeyPath<Items.Element, ID>,
        @ViewBuilder _ child: @escaping (Items.Element) -> Child
    ) {
        self.elements = elements
        self.child = child
        self.idKeyPath = keyPath
    }
}

extension ForEach where Items.Element: Identifiable, ID == Items.Element.ID {
    /// Creates a view that creates child views on demand based on a collection of data.
    @available(
        *,
        deprecated,
        renamed: "init(_:_:)",
        message: """
            Special treatment of menu item ForEach blocks is no longer necessary. \
            Remove the menuItems parameter label.
            """
    )
    public init(
        menuItems elements: Items,
        @ViewBuilder _ child: @escaping (Items.Element) -> Child
    ) {
        self.elements = elements
        self.child = child
        self.idKeyPath = \.id
    }
}
