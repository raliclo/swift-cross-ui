import DebugFeatures
import Foundation
/// A view that displays a selectable list of views.
public struct List<SelectionValue: Hashable, RowView: View>: TypeSafeView, View {
    typealias Children = ListViewChildren<PaddingModifierView<RowView>>

    public let body = EmptyView()

    /// The current selection, if any.
    var selection: Binding<SelectionValue?>
    var rowContent: (Int) -> RowView
    /// What selecting a row sets; `nil` when rows cannot be selected. / 選取某列時所設定的值；列不可選取時為 `nil`。
    var associatedSelectionValue: (Int) -> SelectionValue?
    /// What tells the rows apart. / 用來區別各列的值。
    var rowID: (Int) -> AnyHashable
    var find: (SelectionValue) -> Int?
    var rowCount: Int
    /// Set when the content is a ``DynamicViewContent`` whose rows can be dragged.
    /// 當內容是各列可被拖動的 ``DynamicViewContent`` 時設定。
    var reordering: Reordering?

    struct Reordering {
        var collectionID: AnyHashable?
        var hasMoveModifier: Bool
        var move: ((IndexSet, Int) -> Void)?
    }

    /// Creates a list view.
    ///
    /// - Parameters:
    ///   - data: A collection of `Identifiable` values to construct the list
    ///     from.
    ///   - selection: A binding to the ID of the value that is currently
    ///     selected.
    ///   - rowContent: A view builder that renders a single row of the list.
    ///     Receives an element of `data`.
    public init<Data: RandomAccessCollection>(
        _ data: Data,
        selection: Binding<SelectionValue?>,
        @ViewBuilder rowContent: @escaping (Data.Element) -> RowView
    ) where Data.Element: Identifiable, Data.Element.ID == SelectionValue, Data.Index == Int {
        self.init(data, id: \.id, selection: selection, rowContent: rowContent)
    }

    /// Creates a list view that renders `Text` views based on the elements of
    /// `data`.
    ///
    /// - Parameters:
    ///   - data: A collection of `Identifiable` values to construct the list
    ///     from.
    ///   - selection: A binding to the ID of the value that is currently
    ///     selected.
    public init<Data: RandomAccessCollection>(
        _ data: Data,
        selection: Binding<SelectionValue?>
    )
        where
        Data.Element: CustomStringConvertible & Identifiable,
        Data.Element.ID == SelectionValue,
        Data.Index == Int,
        RowView == Text
    {
        self.init(data, selection: selection) { item in
            return Text(item.description)
        }
    }

    /// Creates a list view that renders `Text` views based on the elements of
    /// `data`.
    ///
    /// - Parameters:
    ///   - data: A collection of values to construct the list from.
    ///   - id: A closure that returns the ID to use for a given element of
    ///     `data`.
    ///   - selection: A binding to the ID of the value that is currently
    ///     selected.
    public init<Data: RandomAccessCollection>(
        _ data: Data,
        id: @escaping (Data.Element) -> SelectionValue,
        selection: Binding<SelectionValue?>
    ) where Data.Element: CustomStringConvertible, RowView == Text, Data.Index == Int {
        self.init(data, id: id, selection: selection) { item in
            return Text(item.description)
        }
    }

    /// Creates a list view that renders `Text` views based on the elements of
    /// `data`.
    ///
    /// - Parameters:
    ///   - data: A collection of values to construct the list from.
    ///   - id: A key path to the ID to use for an element of `data`.
    ///   - selection: A binding to the ID of the value that is currently
    ///     selected.
    public init<Data: RandomAccessCollection>(
        _ data: Data,
        id: KeyPath<Data.Element, SelectionValue>,
        selection: Binding<SelectionValue?>
    ) where Data.Element: CustomStringConvertible, RowView == Text, Data.Index == Int {
        self.init(data, id: id, selection: selection) { item in
            return Text(item.description)
        }
    }

    /// Creates a list view.
    ///
    /// - Parameters:
    ///   - data: A collection of values to construct the list from.
    ///   - id: A key path to the ID to use for an element of `data`.
    ///   - selection: A binding to the ID of the value that is currently
    ///     selected.
    ///   - rowContent: A view builder that renders a single row of the list.
    ///     Receives an element of `data`.
    public init<Data: RandomAccessCollection>(
        _ data: Data,
        id: KeyPath<Data.Element, SelectionValue>,
        selection: Binding<SelectionValue?>,
        @ViewBuilder rowContent: @escaping (Data.Element) -> RowView
    ) where Data.Index == Int {
        self.init(data, id: { $0[keyPath: id] }, selection: selection, rowContent: rowContent)
    }

    /// Creates a list view.
    ///
    /// - Parameters:
    ///   - data: A collection of values to construct the list from.
    ///   - id: A closure that returns the ID to use for a given element of
    ///     `data`.
    ///   - selection: A binding to the ID of the value that is currently
    ///     selected.
    ///   - rowContent: A view builder that renders a single row of the list.
    ///     Receives an element of `data`.
    public init<Data: RandomAccessCollection>(
        _ data: Data,
        id: @escaping (Data.Element) -> SelectionValue,
        selection: Binding<SelectionValue?>,
        @ViewBuilder rowContent: @escaping (Data.Element) -> RowView
    ) where Data.Index == Int {
        self.selection = selection
        self.rowContent = { index in
            rowContent(data[index])
        }
        associatedSelectionValue = { index in
            id(data[index])
        }
        rowID = { index in
            AnyHashable(id(data[index]))
        }
        find = { selection in
            data.firstIndex { item in
                id(item) == selection
            }
        }
        rowCount = data.count
    }

    func children<Backend: BaseAppBackend>(
        backend: Backend,
        snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
        environment: EnvironmentValues
    ) -> Children {
        // TODO: Implement snapshotting
        Children()
    }

    func asWidget<Backend: BaseAppBackend>(
        _ children: Children,
        backend: Backend
    ) -> Backend.Widget {
        let list = backend.createSelectableListView()
        guard reordering?.hasMoveModifier == true,
            let made = ReorderHosting.make(around: list, backend: backend)
        else { return list }
        let reordering = ListReordering()
        reordering.host = made.host
        children.reordering = reordering
        children.listWidget = AnyWidget(list)
        return made.widget
    }

    func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: Children,
        proposedSize: ProposedViewSize,
        environment: EnvironmentValues,
        backend: Backend
    ) -> ViewLayoutResult {
        // Every row is built and laid out in an environment that says it is a
        // list row, which is what lets `badge(_:)` on a row's content draw at
        // the row's trailing edge. Shadowed here, before either path, so the
        // node is created and laid out with the same value -- a row whose body
        // saw `false` when built and `true` when laid out would be rebuilt.
        // 每一列都在「這是清單列」的環境中建立與排版，這正是寫在列內容上的 `badge(_:)` 能畫在列尾端
        // 的原因。在兩條路徑之前就在此遮蔽，使節點建立與排版時看到同一個值——建立時看到 `false`、
        // 排版時看到 `true` 的列會被重建。
        let environment = environment.with(\.isListRowContent, true)
        let widget: Backend.Widget = children.listWidget?.into() ?? widget
        let arrangement = prepareReordering(children, environment: environment, backend: backend)
        // Padding that the backend could not remove (some frameworks have a small
        // constant amount of required padding within each row).
        let baseRowPadding = backend.baseItemPadding(ofSelectableListView: widget)
        let minimumRowSize = backend.minimumRowSize(ofSelectableListView: widget)
        let horizontalBasePadding = baseRowPadding.axisTotals.x
        let verticalBasePadding = baseRowPadding.axisTotals.y

        // Row padding, in one place, because both paths need exactly the same
        // wrapping and a copy of it would drift.
        // 列的內距集中在一處，因為兩條路徑需要的是完全相同的包裝，而複製一份會日後漂移。
        func padded(_ rowView: RowView) -> PaddingModifierView<RowView> {
            PaddingModifierView(
                body: TupleView1(rowView),
                insets: EdgeInsets.Internal(
                    top: max(6 - baseRowPadding.top, 0),
                    bottom: max(6 - baseRowPadding.bottom, 0),
                    leading: max(8 - baseRowPadding.leading, 0),
                    trailing: max(8 - baseRowPadding.trailing, 0)
                )
            )
        }

        // The lazy path, when the backend can ask for one row at a time.
        //
        // It returns before `rowViews` is built, and that early return is the
        // entire memory saving: `(0..<rowCount).map(rowContent)` below builds a
        // view for every row, and the loop after it builds a node for every
        // view. On P57 with ten thousand rows that was 423 MB.
        //
        // The size reported here is the proposal, not the content: a backend
        // that takes lazy rows scrolls them itself, so the framework must not
        // ask for a window as tall as ten thousand rows. That is the same rule
        // `ScrollingLists` established, arrived at from the other direction.
        //
        // 延遲路徑——當 backend 有辦法一次要一列時走這裡。
        //
        // 它在 `rowViews` 被建立**之前**就返回，而那個提早返回正是全部的記憶體節省所在:下方的
        // `(0..<rowCount).map(rowContent)` 會為每一列建一個 view，而它後面的迴圈再為每個 view 建一個
        // 節點。在 P57 上，一萬列時那是 423 MB。
        //
        // 此處回報的尺寸是那份**提案**，而不是內容:一個接受延遲列的 backend 會自己捲動它們，因此
        // 框架不可以去要一個「像一萬列那麼高」的視窗。那與 `ScrollingLists` 所確立的是同一條規則，
        // 只是從另一個方向抵達。
        if let lazyBackend = backend as? any BackendFeatures.LazyListRows {
            // `lazy` is the conformance and `backend` is still the full one.
            // Nodes can only be built by a backend that implements everything --
            // `AnyViewGraphNode`'s initialiser requires it -- so the narrow type
            // is used for the one call that needs it and nothing else.
            // `lazy` 是那個 conformance，而 `backend` 仍然是完整的那一個。節點只能由「實作了全部」的
            // backend 建立(`AnyViewGraphNode` 的 initialiser 如此要求)，因此那個較窄的型別只用在
            // 唯一需要它的那一個呼叫上，其餘一概不用。
            let proposedRowWidth: Double? =
                proposedSize.width.map {
                    max(Double(minimumRowSize.x), $0 - baseRowPadding.axisTotals.x)
                }

            /// Builds (or reuses) one row and returns its widget and height.
            /// 建立(或重用)一列，並回傳它的 widget 與高度。
            @MainActor
            func buildRow(_ index: Int) -> (widget: AnyWidget, height: Int)? {
                guard index >= 0, index < arrangement.displayedCount else { return nil }
                guard case .item(let row) = arrangement.entry(at: index) else {
                    return buildGap(at: index)
                }
                var rowEnvironment = environment
                // Native row requests are committed immediately, not cached size probes.
                rowEnvironment.allowLayoutCaching = false
                let rowView = padded(rowContent(row))
                // The row's node is the one built for this element, wherever
                // it was shown before. 這一列的節點是為這個元素建立的那一個，不論它之前顯示在哪裡。
                let key = rowID(row)
                children.place(key, at: index)
                let isNewNode = children.lazyNodes[key] == nil
                let node: AnyViewGraphNode<PaddingModifierView<RowView>>
                if let cached = children.lazyNodes[key] {
                    node = cached
                } else {
                    node = AnyViewGraphNode(
                        for: rowView,
                        backend: backend,
                        environment: environment
                    )
                    children.lazyNodes[key] = node
                    DebugFeatures.countLazyListRowBuilt()
                    DebugFeatures.recordLiveLazyListRows(children.lazyNodes.count)
                }
                // A lifetime-reporting backend frees each node precisely, when
                // its native factory unbinds that row, so it does not want the
                // 200-row LRU evicting rows the toolkit still has bound. It does
                // still get a cap, far above any real overscan -- see
                // `lazyLifetimeBackstopLimit` for why relying on the callback
                // alone is not safe.
                // 會回報生命週期的 backend 會在其原生 factory 對某列 unbind 時精確地釋放該節點,
                // 因此它不希望那個 200 列的 LRU 逐出「toolkit 仍綁著」的列。但它仍然會拿到一個上限,
                // 且遠高於任何真實的 overscan——「只依賴那個回呼為何不安全」見
                // `lazyLifetimeBackstopLimit`。
                children.touch(
                    key,
                    limit: backend is any BackendFeatures.LazyListRowLifetimes
                        ? ListViewChildren<RowView>.lazyLifetimeBackstopLimit
                        : ListViewChildren<RowView>.lazyCacheLimit
                )

                let result = node.computeLayout(
                    with: rowView,
                    proposedSize: ProposedViewSize(
                        children.committedRowWidth ?? proposedRowWidth,
                        nil
                    ),
                    environment: rowEnvironment
                )
                _ = node.commit()
                let height = LayoutSystem.roundSize(
                    result.size.height + baseRowPadding.axisTotals.y
                )
                children.lazyHeights[index] = height
                let widget = swipeableWidget(
                    for: node.widget,
                    key: key,
                    groups: result.preferences.swipeActions,
                    size: SIMD2(
                        LayoutSystem.roundSize(
                            children.committedRowWidth ?? proposedRowWidth ?? result.size.width
                        ),
                        LayoutSystem.roundSize(result.size.height)
                    ),
                    rowSize: result.size.vector,
                    isNewNode: isNewNode,
                    children: children,
                    environment: environment,
                    backend: backend
                )
                guard let widget else {
                    // Its first actions came after it was shown: build it again.
                    // 它的第一個動作在顯示之後才出現：重新建立。
                    children.lazyNodes[key] = nil
                    return buildRow(index)
                }
                return (widget, height)
            }
            /// The empty row where the lifted one would land. / 被拿起的列會落下之處的空列。
            @MainActor
            func buildGap(at index: Int) -> (widget: AnyWidget, height: Int)? {
                guard let reordering = children.reordering else { return nil }
                children.vacate(index)
                let gap: Backend.Widget
                if let made = reordering.gapWidget {
                    gap = made.into()
                } else {
                    gap = backend.createContainer()
                    backend.show(widget: gap)
                    reordering.gapWidget = AnyWidget(gap)
                }
                let padding = baseRowPadding.axisTotals.y
                let height = max(1, LayoutSystem.roundSize(Double(reordering.gapHeight) - padding))
                backend.setSize(
                    of: gap,
                    to: SIMD2(
                        LayoutSystem.roundSize(children.committedRowWidth ?? proposedRowWidth ?? 1),
                        height
                    )
                )
                return (AnyWidget(gap), LayoutSystem.roundSize(Double(height) + padding))
            }


            func install<B: BackendFeatures.LazyListRows>(_ lazy: B) {
                let listView = widget as! B.Widget
                if let lifecycle = backend as? any BackendFeatures.LazyListRowLifetimes {
                    func installRelease<L: BackendFeatures.LazyListRowLifetimes>(_ backend: L) {
                        backend.setLazyRowReleaseHandler(
                            ofSelectableListView: widget as! L.Widget
                        ) { [weak children] index in
                            children?.releaseLazyRow(at: index)
                            // Reported here rather than only where nodes are
                            // added, because this is the line whose absence the
                            // readout exists to make visible.
                            // 在此回報,而不是只在節點被加入的地方回報,因為這正是那行讀數
                            // 所要讓人看見「它有沒有發生」的那一行。
                            DebugFeatures.recordLiveLazyListRows(
                                children?.lazyNodes.count ?? 0
                            )
                        }
                    }
                    installRelease(lifecycle)
                }

                // One row is built before the count is handed over, purely to
                // have an estimate worth giving.
                //
                // Without it the first estimate is `minimumRowSize.y`, the table
                // believes the list is much shorter than it is, lays out far
                // more rows than it will show, and each real height that comes
                // back disagrees with the estimate and invalidates the ones
                // after it. Measured at ten thousand rows: the provider was
                // called more than 500 times to show twelve.
                //
                // 在把列數交出去之前先建一列，純粹是為了有一個值得交出去的估計值。
                //
                // 少了它，第一個估計值是 `minimumRowSize.y`，表格會以為這份清單比實際短得多，
                // 於是排出遠多於它將顯示的列數;而每一個回來的真實高度都與估計值不符，又讓它後面的
                // 那些失效。在一萬列時量到:為了顯示十二列，provider 被呼叫了 500 次以上。
                if children.lazyHeights.isEmpty, rowCount > 0 {
                    _ = buildRow(0)
                }

                // Rows whose element has left the data are freed here, once
                // per committed layout: nothing will ask for their ids again,
                // and the LRU alone would keep them until enough other rows
                // were visited.
                // 元素已離開資料的列在這裡釋放，每次提交的版面一次：不會再有東西要求它們的 id,而單靠 LRU 會一直
                // 留著它們，直到造訪了夠多其他列為止。
                if !children.lazyNodes.isEmpty {
                    children.retainLazyRows(
                        present: Set((0..<rowCount).map(rowID))
                    )
                }

                lazy.setLazyRows(
                    ofSelectableListView: listView,
                    count: arrangement.displayedCount,
                    estimatedRowHeight: max(
                        minimumRowSize.y,
                        LazyRowEstimate.height(from: children.lazyHeights)
                    ),
                    provider: { index in
                        guard let built = buildRow(index) else { return nil }
                        return (built.widget.into(), built.height)
                    }
                )
            }
            // **Not installed during a speculative size probe.** `computeLayout`
            // is called with `allowLayoutCaching` true by LayoutSystem and
            // WindowReference to ask "how big would this be?", sometimes several
            // times and at sizes that are never committed. Handing the backend a
            // row count and a provider on one of those would have it realize
            // containers for a layout that is about to be thrown away.
            //
            // **The cost, stated because it is silent:** a count or provider
            // change that arrives only on a cached pass is not applied on that
            // pass. That is safe today because a cached pass is always followed
            // by a real one before anything is shown -- `allowLayoutCaching`
            // defaults to false and is turned on only for the probe -- but if
            // that ever stops being true, the symptom is a list showing stale
            // rows with nothing reporting an error.
            //
            // **不在「推測性的尺寸探測」期間安裝。** LayoutSystem 與 WindowReference 會以
            // `allowLayoutCaching` 為 true 呼叫 `computeLayout`,用來問「這東西會有多大?」——有時會問
            // 好幾次,而且問的尺寸最後根本不會被採用。在那樣的一次呼叫中把列數與 provider 交給 backend,
            // 會讓它為一個即將被丟棄的版面實體化容器。
            //
            // **代價,寫明是因為它是無聲的:** 一個「只在快取那一趟抵達」的列數或 provider 變更,在那一趟
            // 不會被套用。這在今天是安全的,因為在任何東西被顯示之前,快取的那一趟之後必定跟著真正的
            // 一趟(`allowLayoutCaching` 預設為 false,只為探測而開啟);但若哪天那件事不再成立,其症狀
            // 會是「清單顯示著過期的列,而沒有任何東西回報錯誤」。
            if !environment.allowLayoutCaching {
                // Deferred to `commit`: see `pendingLazyInstall`. Measured on
                // iOS, P7 (2026-10-09): NavigationSplitView's width-0 probe of
                // its sidebar is not a cached pass, so installing here rebuilt
                // the List's visible rows at width 0 -- "Cherry" 144 pt tall,
                // "Elderberry" 232 -- and the committed pass, cached, never
                // replaced them: the sidebar showed two of five rows.
                // 延到 `commit`:見 `pendingLazyInstall`。iOS P7(2026-10-09)實測:NavigationSplitView 對 sidebar 的寬度 0
                // 探測不是快取的一趟，所以在這裡安裝會以寬度 0 重建 List 的可見列——「Cherry」高 144 pt、「Elderberry」232——
                // 而被提交的那一趟走快取，從未換掉它們:sidebar 五列只顯示兩列。
                children.pendingLazyInstall = { install(lazyBackend) }
            }

            // Nothing eager is left behind: a list that switches paths -- which
            // happens the first time a backend gains the conformance -- would
            // otherwise keep every node it built under the old one.
            // 不留下任何 eager 的殘留:一個切換了路徑的清單(當某個 backend 首次取得該 conformance 時
            // 就會發生)否則會留著它在舊路徑下建立的每一個節點。
            children.nodes = []

            return ViewLayoutResult(
                size: ViewSize(
                    max(proposedSize.width ?? Double(minimumRowSize.x), Double(minimumRowSize.x)),
                    proposedSize.height ?? Double(rowCount * minimumRowSize.y)
                ),
                childResults: []
            )
        }

        if reordering?.collectionID != nil, environment.reorderController != nil {
            logger.warnOnce("\(type(of: backend)) doesn't support reordering list rows; they can't be dragged")
        }
        let rowViews = (0..<rowCount).map(rowContent).map(padded)

        if rowCount > children.nodes.count {
            for rowView in rowViews.dropFirst(children.nodes.count) {
                let node = AnyViewGraphNode(
                    for: rowView,
                    backend: backend,
                    environment: environment
                )
                children.nodes.append(node)
            }
        } else if children.nodes.count > rowCount {
            children.nodes.removeLast(children.nodes.count - rowCount)
        }

        var childResults: [ViewLayoutResult] = []
        for (rowView, node) in zip(rowViews, children.nodes) {
            let proposedWidth: Double?
            if let width = proposedSize.width {
                proposedWidth = max(
                    Double(minimumRowSize.x),
                    width - baseRowPadding.axisTotals.x
                )
            } else {
                proposedWidth = nil
            }

            let childResult = node.computeLayout(
                with: rowView,
                proposedSize: ProposedViewSize(
                    proposedWidth,
                    nil
                ),
                environment: environment
            )
            childResults.append(childResult)
        }
        if childResults.contains(where: { !$0.preferences.swipeActions.isEmpty }) {
            logger.warnOnce("\(type(of: backend)) doesn't support swipeActions; rows don't move")
        }

        let height = childResults.map(\.size.height).map { rowHeight in
            max(
                rowHeight + verticalBasePadding,
                Double(minimumRowSize.y)
            )
        }.reduce(0, +)
        let minimumWidth =
            (childResults.map(\.size.width).max() ?? 0) + horizontalBasePadding
        // A backend that scrolls its own list gets a VIEWPORT; one that does
        // not keeps the full content height, which is the behaviour it has.
        //
        // Conformance-checked rather than required, because
        // backends outside the shipped five need not implement it. A backend that ignored a viewport
        // height would clip instead of scrolling, and missing rows read as a
        // layout fault rather than as an unimplemented method -- which is why
        // this asks rather than assumes.
        //
        // Measured before and after on P57: the window went from 9306 px at 50
        // rows, and taller than the display past 200, to the proposal.
        //
        // 會自行捲動清單的 backend 得到的是一個**視口**;不會的則保留完整內容高度,也就是它現有的行為。
        //
        // 此處採 conformance 檢查而非要求實作,因為五個已發布 backend 以外的 backend 不一定實作它。一個忽略視口高度的
        // backend 會變成裁切而不是捲動,而少掉的列讀起來像是版面問題、不像一個未實作的方法——
        // 這正是此處「詢問」而非「假定」的理由。
        //
        // 在 P57 上前後量測過:視窗高度從「50 列時 9306 像素、超過 200 列高過顯示器」變成那份提案。
        let reportedHeight: Double
        if backend is any BackendFeatures.ScrollingLists, let proposed = proposedSize.height {
            reportedHeight = min(height, proposed)
        } else {
            reportedHeight = height
        }

        let size = ViewSize(
            max(proposedSize.width ?? minimumWidth, minimumWidth),
            reportedHeight
        )

        return ViewLayoutResult(
            size: size,
            childResults: childResults
        )
    }

    func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget,
        children: Children,
        layout: ViewLayoutResult,
        environment: EnvironmentValues,
        backend: Backend
    ) {
        let outerWidget = widget
        let widget: Backend.Widget = children.listWidget?.into() ?? widget
        let baseRowPadding = backend.baseItemPadding(ofSelectableListView: widget)
        let verticalBasePadding = baseRowPadding.axisTotals.y

        // The lazy path committed each row as it was built, inside the
        // provider, because that is the only moment the backend is asking for
        // it. There is nothing to hand over here.
        // 延遲路徑在每一列被建立時就已經在 provider 裡 commit 過了，因為那才是 backend 索取它的
        // 唯一時刻。此處沒有東西要交出去。
        if backend is any BackendFeatures.LazyListRows {
            let committedWidth = max(
                Double(backend.minimumRowSize(ofSelectableListView: widget).x),
                layout.size.width - baseRowPadding.axisTotals.x
            )
            // Before the install runs, so rows are built at the committed
            // width even when the provider came from an uncommitted pass.
            // 在安裝執行之前設定，讓列以提交的寬度建立，即使 provider 來自未被提交的那一趟。
            children.committedRowWidth = committedWidth
            children.pendingLazyInstall?()
            let arrangement = children.reordering?.arrangement ?? ReorderArrangement(count: rowCount)
            // The index a row is shown at, which during a reordering drag is not its index
            // in the data. / 某列被顯示的索引；在重新排序的拖動期間，它不是資料中的索引。
            func shownSelection() -> Int? {
                selection.wrappedValue.flatMap { find($0) }
                    .flatMap { arrangement.displayedIndex(ofItem: $0) }
            }
            func dataIndex(ofShown shown: Int) -> Int? {
                guard shown >= 0, shown < arrangement.displayedCount,
                    case .item(let row) = arrangement.entry(at: shown), row < rowCount
                else { return nil }
                return row
            }
            children.pendingLazyInstall = nil
            if let swipeBackend = backend as? any BackendFeatures.ListSwipeActions {
                func setProvider<B: BackendFeatures.ListSwipeActions>(_ backend: B) {
                    backend.setSwipeActionsProvider(
                        ofSelectableListView: widget as! B.Widget
                    ) { [weak children] row, edge in
                        guard let children, let row = dataIndex(ofShown: row) else { return nil }
                        let key = rowID(row)
                        return SwipeActionsConfiguration(
                            children.swipeActionGroups[key] ?? [],
                            edge: edge
                        )
                    }
                }
                setProvider(swipeBackend)
            }
            if let scrollingBackend = backend as? any BackendFeatures.ScrollingLists {
                func setViewport<B: BackendFeatures.ScrollingLists>(backend: B) {
                    backend.setViewportHeight(
                        ofSelectableListView: widget as! B.Widget,
                        to: LayoutSystem.roundSize(layout.size.height)
                    )
                }
                setViewport(backend: scrollingBackend)
            }
            backend.setSize(of: widget, to: layout.size.vector)
            backend.setSelectionHandler(forSelectableListView: widget) { [weak children] selectedIndex in
                // A click while a row shows its actions puts the row back and
                // chooses nothing, as on iOS.
                // 有列正顯示動作時，點擊只會把該列移回，不選取任何東西，與 iOS 相同。
                if children?.closeSwipedRows() == true {
                    backend.setSelectedItem(
                        ofSelectableListView: widget,
                        toItemAt: shownSelection()
                    )
                    return
                }
                guard let row = dataIndex(ofShown: selectedIndex),
                    let chosen = associatedSelectionValue(row)
                else {
                    backend.setSelectedItem(ofSelectableListView: widget, toItemAt: shownSelection())
                    return
                }
                selection.wrappedValue = chosen
                // In a NavigationSplitView column, a chosen row moves a compact window to the
                // next column; Back clears it again. / 在 NavigationSplitView 的欄裡，選中的列會讓
                // compact 視窗前往下一欄;返回時再清除它。
                environment.splitColumnSelection?.report(true) {
                    let previous = selection.wrappedValue
                    selection.wrappedValue = nil
                    return { selection.wrappedValue = previous }
                }
            }
            backend.updateSelectableListView(widget, environment: environment)
            backend.setSelectedItem(
                ofSelectableListView: widget,
                toItemAt: shownSelection()
            )
            commitReordering(
                outerWidget,
                list: widget,
                children: children,
                size: layout.size.vector,
                rowPadding: baseRowPadding,
                environment: environment,
                backend: backend
            )
            return
        }

        let childResults = children.nodes.map { $0.commit() }
        backend.setItems(
            ofSelectableListView: widget,
            to: children.widgets.map { $0.into() },
            withRowHeights: childResults.map(\.size.height).map { height in
                // Rounded ONCE, after the padding is added, rather than
                // rounding the height and then adding. Since `EdgeInsets` is
                // `Double`, rounding first would drop the fraction of a
                // fractional base padding on every row.
                // **加上 padding 之後才取整一次**,而不是先把高度取整再相加。因為
                // `EdgeInsets` 是 `Double`,先取整的順序會在**每一列**都丟掉「帶分數的
                // base padding」的那個分數。
                LayoutSystem.roundSize(height + verticalBasePadding)
            }
        )

        // Before setSize, so the list knows its viewport when it is resized to
        // it rather than after. A scroll view told its height second briefly
        // lays out against the old one, which on a long list is a visible jump.
        // 放在 setSize 之前,好讓這個清單在「被調整成該尺寸」時就已經知道它的視口,而不是之後才知道。
        // 一個「後得知自己高度」的捲動視圖會先對著舊值排版一次,而在長清單上那是看得見的跳動。
        if let scrollingBackend = backend as? any BackendFeatures.ScrollingLists {
            func setViewport<B: BackendFeatures.ScrollingLists>(backend: B) {
                backend.setViewportHeight(
                    ofSelectableListView: widget as! B.Widget,
                    to: LayoutSystem.roundSize(layout.size.height)
                )
            }
            setViewport(backend: scrollingBackend)
        }

        backend.setSize(of: widget, to: layout.size.vector)
        backend.setSelectionHandler(forSelectableListView: widget) { selectedIndex in
            guard let chosen = associatedSelectionValue(selectedIndex) else {
                backend.setSelectedItem(ofSelectableListView: widget, toItemAt: nil)
                return
            }
            selection.wrappedValue = chosen
            // In a NavigationSplitView column, a chosen row moves a compact window to the
            // next column; Back clears it again. / 在 NavigationSplitView 的欄裡，選中的列會讓
            // compact 視窗前往下一欄;返回時再清除它。
            environment.splitColumnSelection?.report(true) {
                let previous = selection.wrappedValue
                selection.wrappedValue = nil
                return { selection.wrappedValue = previous }
            }
        }

        let selectedIndex: Int?
        if let selectedItem = selection.wrappedValue {
            selectedIndex = find(selectedItem)
        } else {
            selectedIndex = nil
        }

        backend.updateSelectableListView(widget, environment: environment)
        backend.setSelectedItem(ofSelectableListView: widget, toItemAt: selectedIndex)
    }

    /// The widget to show for a row: `row` itself, or a host around it that moves
    /// it aside to show its swipe actions, on a backend whose list cannot.
    ///
    /// `nil` when the row needs a host but `row` may already be inside the list,
    /// where it cannot be wrapped; the caller then builds the row again. The host
    /// stays once made, so a row whose actions go away keeps its widget.
    ///
    /// 一列要顯示的 widget:`row` 本身，或(在清單做不到的 backend 上)包在它外面、能把它移開以露出滑動動作的 host。
    /// 當該列需要 host、而 `row` 可能已在清單中無法再被包住時回傳 `nil`,由呼叫端重新建立該列。host 建立後就保留，
    /// 所以動作消失的列仍保有它的 widget。
    private func swipeableWidget<Backend: BaseAppBackend>(
        for row: AnyWidget,
        key: AnyHashable,
        groups: [SwipeActionGroup],
        size: SIMD2<Int>,
        rowSize: SIMD2<Int>,
        isNewNode: Bool,
        children: Children,
        environment: EnvironmentValues,
        backend: Backend
    ) -> AnyWidget? {
        if backend is any BackendFeatures.ListSwipeActions {
            children.swipeActionGroups[key] = groups.isEmpty ? nil : groups
            return row
        }
        guard let swipeBackend = backend as? any BaseAppBackend & BackendFeatures.RowSwipeGestures
        else {
            if !groups.isEmpty {
                logger.warnOnce("\(type(of: backend)) doesn't support swipeActions; rows don't move")
            }
            return row
        }

        if isNewNode { children.swipeHosts[key] = nil }
        if children.swipeHosts[key] == nil {
            guard !groups.isEmpty else { return row }
            guard isNewNode else { return nil }
            func makeHost<B: BaseAppBackend & BackendFeatures.RowSwipeGestures>(
                _ backend: B
            ) -> any AnyRowSwipeHost {
                RowSwipeHost(row: row.into(), backend: backend, environment: environment)
            }
            let host = makeHost(swipeBackend)
            // One row at a time shows its actions, as on every platform that has them.
            // 一次只有一列顯示動作，與每一個有此功能的平台相同。
            host.willOpen = { [weak children, weak host] in
                children?.closeSwipedRows(except: host)
            }
            host.onTap = { [weak children] in
                children?.closeSwipedRows() ?? false
            }
            children.swipeHosts[key] = host
        }
        guard let host = children.swipeHosts[key] else { return row }
        host.update(groups: groups, size: size, rowSize: rowSize, environment: environment)
        return host.widget
    }
}

class ListViewChildren<RowView: View>: ViewGraphNodeChildren {
    /// Every row, when the backend takes them all at once.
    /// 當 backend 一次收下全部時，這裡是每一列。
    var nodes: [AnyViewGraphNode<RowView>]
    /// The native list, when it is inside the target of a reordering drag, and what the drag
    /// needs. / 當原生清單位於重新排序拖動的目標之內時，即為該清單;以及該拖動所需的東西。
    var listWidget: AnyWidget?
    var reordering: ListReordering?


    /// Rows built on demand, keyed by the id of the element each one shows,
    /// when the backend asks for them one at a time. Keyed by id rather than
    /// index so that a row's `@State` stays with its element: deleting or
    /// inserting a row shifts the indices, and a node keyed by index would hand
    /// one row's state to its neighbour.
    ///
    /// **Bounded, and the bound is what replaces a `setRowRecycler` in the
    /// protocol.** Without a limit this is "build lazily and then keep for
    /// ever", which reaches the same memory as building eagerly the moment
    /// somebody scrolls to the bottom -- slower to get there and no better when
    /// it arrives.
    ///
    /// 依需求建立的列，以其所顯示元素的 id 為鍵——當 backend 一次要一列時使用。以 id 而非索引為鍵，
    /// 使一列的 `@State` 跟著它的元素走：刪除或插入一列後，索引會位移，而以索引為鍵的節點會把一列的
    /// 狀態交給它的鄰居。
    ///
    /// **有上限，而那個上限正是協定中不需要 `setRowRecycler` 的原因。** 少了上限，這就是
    /// 「延遲建立、然後永遠留著」——只要有人捲到底，它就會抵達與「一次全建」相同的記憶體用量:
    /// 到達得比較慢，抵達之後並沒有比較好。
    var lazyNodes: [AnyHashable: AnyViewGraphNode<RowView>] = [:]

    /// Where each built row is shown, both ways round: the backend releases
    /// rows by index, and the nodes are keyed by id.
    /// 每個已建立的列顯示在哪裡，雙向記錄:backend 以索引釋放列，而節點以 id 為鍵。
    var lazyKeyAtIndex: [Int: AnyHashable] = [:]
    var lazyIndexOfKey: [AnyHashable: Int] = [:]

    /// The row hosts of rows with swipe actions, on a backend that builds them
    /// itself (``BackendFeatures/RowSwipeGestures``), keyed as `lazyNodes` is.
    /// 具有滑動動作之列的 host,用於自行建構它們的 backend,鍵與 `lazyNodes` 相同。
    var swipeHosts: [AnyHashable: any AnyRowSwipeHost] = [:]
    /// Each row's swipe actions, on a backend whose list asks for them
    /// (``BackendFeatures/ListSwipeActions``). / 每一列的滑動動作，用於由清單來詢問的 backend。
    var swipeActionGroups: [AnyHashable: [SwipeActionGroup]] = [:]

    /// Moves every row that shows its actions back, except `kept`.
    /// - Returns: Whether there was one.
    /// 把每一個正顯示動作的列移回原位，`kept` 除外。回傳是否有這樣的列。
    @discardableResult
    @MainActor
    func closeSwipedRows(except kept: (any AnyRowSwipeHost)? = nil) -> Bool {
        var closed = false
        for host in swipeHosts.values where host.isOpen && host !== kept {
            host.close()
            closed = true
        }
        return closed
    }

    /// The heights those rows reported, so the backend can be told a real
    /// height for a row it has already seen.
    /// 那些列所回報的高度——好讓 backend 對「它已經看過的列」得到真實高度。
    var lazyHeights: [Int: Int] = [:]

    /// The lazy rows a layout pass would hand the backend, run by `commit`.
    /// Not run during `computeLayout`, because a pass that is not committed
    /// -- a split view proposing a width of 0 to ask what the sidebar needs --
    /// would otherwise rebuild the backend's visible rows at that width.
    /// 某次排版要交給 backend 的 lazy 列，由 `commit` 執行。不在 `computeLayout` 期間執行，因為一次不會被提交的排版
    /// ——split view 提議寬度 0 來問 sidebar 需要多少——否則會以那個寬度重建 backend 的可見列。
    var pendingLazyInstall: (@MainActor () -> Void)?
    /// The row width of the committed layout. Rows are built at this width,
    /// whichever pass built the provider. 提交版面的列寬。不論 provider 是哪一趟建的，列都以這個寬度建立。
    var committedRowWidth: Double?

    /// Least-recently-used first. A plain array because the cap is in the
    /// hundreds: an `O(n)` remove on a 200-entry array is not worth an index.
    ///
    /// **This cap bounds the framework's own nodes, not the platform's row
    /// views.** Those are recycled only if the backend lets the toolkit
    /// identify them: an AppKit delegate that built each `NSTableRowView`
    /// without an identifier grew RSS by about 30 KB per row visited (104 MB to
    /// 225 MB over ten thousand rows) whatever this cap was set to -- 50 and
    /// 200 both gave 143 MB. With identifiers, scrolling the whole list settles
    /// at 134 MB. Look at the backend's view recycling before this cap when
    /// memory grows with scrolling.
    ///
    /// **這個上限界住的是框架自己的節點，而不是平台的列 view。** 後者只有在 backend 讓 toolkit
    /// 認得出它們時才會被回收:一個為每一列建立沒有識別碼之 `NSTableRowView` 的 AppKit delegate,
    /// 每造訪一列 RSS 約增 30 KB(一萬列從 104 MB 到 225 MB),不論這個上限設為多少——50 與 200
    /// 都是 143 MB。有了識別碼之後，把整份清單捲完會停在 134 MB。記憶體隨捲動成長時，先查 backend
    /// 的 view 回收，再看這個上限。
    ///
    /// 最久未使用者在前。使用單純的陣列，因為上限只有數百:對一個 200 筆的陣列做 `O(n)` 移除，
    /// 不值得為它多維護一份索引。
    var lazyOrder: [AnyHashable] = []

    /// Enough for any viewport anyone has, and small enough that the whole
    /// point survives: at the 31 KB a row measured on P57, 200 rows is about
    /// 6 MB against 423 MB for ten thousand.
    /// 足以容納任何人手上的視口，又小到讓這件事的意義得以存活:以 P57 上量到的每列 31 KB 計，
    /// 200 列約 6 MB，相對於一萬列的 423 MB。
    static var lazyCacheLimit: Int { 200 }

    /// The cap used when the backend reports row releases itself.
    ///
    /// **A backstop, not the mechanism.** A ``BackendFeatures/LazyListRowLifetimes``
    /// backend frees each node when its native factory unbinds the row, which is
    /// more precise than an LRU and is why the ordinary 200 cap is not used
    /// there: GTK's overscan can realize more containers than that, and evicting
    /// a node the toolkit still has bound only forces it to be rebuilt.
    ///
    /// But relying on the release callback ALONE means one missed callback grows
    /// this dictionary for ever, with nothing to catch it -- and a leak whose
    /// only symptom is memory is exactly the shape that gets found by a user
    /// rather than by the framework's own tests. So the LRU stays, with a cap far above any real
    /// overscan: it never fires in normal operation, and it bounds the damage
    /// when the callback does not arrive.
    ///
    /// 當 backend 會自行回報「列已被釋放」時所使用的上限。
    ///
    /// **這是兜底,不是機制本身。** 一個 ``BackendFeatures/LazyListRowLifetimes`` backend 會在其原生
    /// factory 對某一列 unbind 時釋放對應的節點,那比 LRU 精確,也正是該處不使用一般 200 上限的原因:
    /// GTK 的 overscan 可能實體化超過那個數量的容器,而逐出一個「toolkit 仍綁著」的節點,只會迫使它
    /// 被重建。
    ///
    /// 但**只**依賴那個 release callback,意謂著少收到一次回呼就會讓這個字典永遠成長,而且沒有任何東西
    /// 會攔下它——一個「唯一症狀是記憶體」的洩漏,正是那種由使用者、而非由框架自身的測試發現的形狀。因此 LRU
    /// 保留下來,並採用一個遠高於任何真實 overscan 的上限:它在正常運作下永遠不會觸發,而當那個回呼
    /// 沒有到達時,它會把損害界住。
    static var lazyLifetimeBackstopLimit: Int { 4000 }

    init() {
        nodes = []
    }

    // `ListViewChildren<RowView>` spelled out rather than `Self`: a default
    // argument cannot reference the covariant `Self` of a non-final class --
    // "covariant 'Self' type cannot be referenced from a default argument
    // expression". Caught by building.
    // 此處寫出 `ListViewChildren<RowView>` 而不用 `Self`:預設引數無法引用非 final class 的
    // covariant `Self`——「covariant 'Self' type cannot be referenced from a default argument
    // expression」。以建置抓到。
    /// Notes that the row `key` was just used, and evicts if that put the
    /// cache over its limit.
    /// 記下 `key` 那一列剛被使用過，並在因此超出上限時逐出最久未使用的。
    func touch(_ key: AnyHashable, limit: Int = ListViewChildren<RowView>.lazyCacheLimit) {
        if let existing = lazyOrder.firstIndex(of: key) {
            lazyOrder.remove(at: existing)
        }
        lazyOrder.append(key)
        while lazyOrder.count > limit {
            let evicted = lazyOrder.removeFirst()
            forgetLazyRow(evicted)
            DebugFeatures.recordLiveLazyListRows(lazyNodes.count)
            // The HEIGHT is kept. It costs a few bytes, it is what the backend
            // needs to keep the scrollbar steady for a row it has already
            // measured once, and throwing it away would make the list resize
            // itself as the user scrolls back over old rows.
            // **高度保留下來。** 它只佔幾個位元組，而它正是 backend 對「已經量過一次的列」維持
            // 捲軸穩定所需要的;丟掉它會讓使用者往回捲過舊的列時，清單自己改變大小。
        }
    }

    /// Records that the row `key` is now shown at `index`.
    /// 記下 `key` 那一列現在顯示在 `index`。
    func place(_ key: AnyHashable, at index: Int) {
        if let previous = lazyIndexOfKey[key], previous != index,
            lazyKeyAtIndex[previous] == key
        {
            lazyKeyAtIndex[previous] = nil
        }
        lazyKeyAtIndex[index] = key
        lazyIndexOfKey[key] = index
    }
    /// The row at `index` is not one of the data any more. / 位於 `index` 的列不再是資料中的列。
    func vacate(_ index: Int) {
        guard let key = lazyKeyAtIndex.removeValue(forKey: index) else { return }
        if lazyIndexOfKey[key] == index { lazyIndexOfKey[key] = nil }
    }


    /// The backend unbound the row at `index`.
    ///
    /// Its node is freed only when that is still where the row is: after a
    /// reorder the same row can be bound at a new index before the old index
    /// is released, and freeing it then would drop a row the toolkit is
    /// showing.
    ///
    /// backend 對 `index` 那一列 unbind 了。只有當那一列仍在那個位置時才釋放它的節點：重新排序之後，同一列
    /// 可能在舊索引被釋放之前就已綁到新的索引上，那時釋放它會丟掉 toolkit 正在顯示的一列。
    func releaseLazyRow(at index: Int) {
        guard let key = lazyKeyAtIndex.removeValue(forKey: index),
            lazyIndexOfKey[key] == index
        else { return }
        forgetLazyRow(key)
        if let position = lazyOrder.firstIndex(of: key) {
            lazyOrder.remove(at: position)
        }
    }

    /// Frees the node of every row whose id is not in `present`: the element
    /// it was built for has left the data.
    /// 釋放每一個 id 不在 `present` 中的列的節點：它當初為之建立的元素已經離開資料。
    func retainLazyRows(present: Set<AnyHashable>) {
        for key in Array(lazyNodes.keys) where !present.contains(key) {
            forgetLazyRow(key)
        }
        lazyOrder.removeAll { !present.contains($0) }
    }

    private func forgetLazyRow(_ key: AnyHashable) {
        // A lifted row is out of the list and still keeps its state.
        // 被拿起的列不在清單中，但仍保有它的狀態。
        guard reordering?.liftedID != key else { return }
        lazyNodes[key] = nil
        swipeHosts[key] = nil
        swipeActionGroups[key] = nil
        if let index = lazyIndexOfKey.removeValue(forKey: key), lazyKeyAtIndex[index] == key {
            lazyKeyAtIndex[index] = nil
        }
    }

    var erasedNodes: [ErasedViewGraphNode] {
        (nodes + lazyNodes.values).map(ErasedViewGraphNode.init)
    }

    var widgets: [AnyWidget] {
        nodes.map(\.widget)
    }
}

/// How tall to assume an unbuilt row is.
///
/// **The median of what has been seen, not the mean.** A list whose first row
/// is a header three times the height of the rest would drag a mean upward and
/// leave the scrollbar claiming the list is half again as long as it is; the
/// median ignores it. With nothing seen yet there is no answer to give, and the
/// caller supplies the minimum row height instead.
///
/// 一個尚未建立的列，該假設它有多高。
///
/// **取已見過者的中位數，而不是平均值。** 一份「第一列是高度為其餘三倍的標頭」的清單會把平均值往上
/// 拉，讓捲軸宣稱這份清單比實際長了一半;中位數則會忽略它。在還沒看過任何一列時，這裡沒有答案可給，
/// 由呼叫端改用最小列高。
enum LazyRowEstimate {
    static func height(from seen: [Int: Int]) -> Int {
        guard !seen.isEmpty else { return 0 }
        let sorted = seen.values.sorted()
        return sorted[sorted.count / 2]
    }
}
