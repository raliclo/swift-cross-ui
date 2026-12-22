@_spi(Backends) import SwiftCrossUI
import UIKit

extension UIKitBackend {
    public func createSelectableListView() -> Widget {
        let listView = UICustomTableView()
        listView.delegate = listView.customDelegate
        listView.dataSource = listView.customDelegate

        listView.customDelegate.allowSelections = true
        listView.backgroundColor = .clear

        return WrapperWidget(child: listView)
    }

    public func updateSelectableListView(
        _ selectableListView: Widget,
        environment: EnvironmentValues
    ) {
        let listView = (selectableListView as! WrapperWidget<UICustomTableView>).child
        listView.customDelegate.allowSelections = environment.isEnabled
        // `.sidebar`: the grouped background an iPad sidebar sits on, no
        // separators, and rounded inset selections (`styleCell`). A UITableView's
        // own style is fixed at init, so this is drawn rather than switched.
        // `.sidebar`:iPad 側邊欄所在的 grouped 背景、沒有分隔線、內縮的圓角選取(`styleCell`)。UITableView 的
        // style 在 init 時就固定了，所以這裡是畫出來而不是切換。
        let isSidebar = environment.backendListStyle == .sidebar
        if listView.customDelegate.isSidebar != isSidebar {
            listView.customDelegate.isSidebar = isSidebar
            listView.backgroundColor = isSidebar ? .systemGroupedBackground : .clear
            listView.separatorStyle = isSidebar ? .none : .singleLine
            listView.reloadData()
        }
    }

    public func baseItemPadding(
        ofSelectableListView listView: Widget
    ) -> SwiftCrossUI.EdgeInsets {
        // TODO: Figure out if there's a way to compute this more directly. At
        //   the moment these are just figures from empirical observations.
        SwiftCrossUI.EdgeInsets(top: 0, bottom: 0, leading: 0, trailing: 0)
    }

    public func minimumRowSize(ofSelectableListView listView: Widget) -> SIMD2<Int> {
        .zero
    }

    public func setItems(
        ofSelectableListView listView: Widget,
        to items: [Widget],
        withRowHeights rowHeights: [Int]
    ) {
        let listView = (listView as! WrapperWidget<UICustomTableView>).child
        listView.customDelegate.rowCount = items.count
        listView.customDelegate.widgets = items
        listView.customDelegate.rowHeights = rowHeights
        listView.reloadData()
    }

    public func setSelectionHandler(
        forSelectableListView listView: Widget,
        to action: @escaping (_ selectedIndex: Int) -> Void
    ) {
        let listView = (listView as! WrapperWidget<UICustomTableView>).child
        listView.customDelegate.selectionHandler = action
    }

    public func setSelectedItem(ofSelectableListView listView: Widget, toItemAt index: Int?) {
        let listView = (listView as! WrapperWidget<UICustomTableView>).child
        if let index {
            listView.selectRow(
                at: IndexPath(indexes: [0, index]),
                animated: false,
                scrollPosition: .none
            )
        } else {
            listView.selectRow(at: nil, animated: false, scrollPosition: .none)
        }
    }
}

class UICustomTableViewDelegate: NSObject, UITableViewDelegate, UITableViewDataSource {
    var widgets: [UIKitBackend.Widget] = []
    var rowHeights: [Int] = []

    /// Set instead of `widgets` when the framework hands rows over one at a
    /// time. See ``SwiftCrossUI/BackendFeatures/LazyListRows``.
    /// 當框架改為一次交出一列時，設定的是這個而不是 `widgets`。
    var lazyProvider: ((Int) -> (widget: UIKitBackend.Widget, height: Int)?)?
    var estimatedRowHeight = 0
    var knownRowHeights: [Int: Int] = [:]

    /// What makes `UITableView` recycle the cells. See `cellForRowAt`.
    /// 讓 `UITableView` 回收那些 cell 的東西。見 `cellForRowAt`。
    static let cellIdentifier = "dev.swiftcrossui.listRow"
    var rowCount = 0
    var allowSelections = false
    /// `.listStyle(.sidebar)`: see `UIKitBackend.updateSelectableListView`.
    var isSidebar = false

    /// A sidebar row has a clear background, so the table's shows through, and a
    /// rounded selection inset from the edges, as an iPad sidebar draws it; a
    /// default row keeps UIKit's. Cells are reused, so both branches set both.
    /// 側邊欄的列背景透明，讓表格的背景透出，並有內縮的圓角選取，如 iPad 側邊欄;預設的列維持 UIKit 的樣子。
    /// cell 會被重用，所以兩個分支都要設兩者。
    func styleCell(_ cell: UITableViewCell) {
        guard isSidebar else {
            cell.backgroundColor = nil
            cell.selectedBackgroundView = nil
            return
        }
        cell.backgroundColor = .clear
        let background = UIView()
        let pill = UIView()
        pill.backgroundColor = .systemGray4
        pill.layer.cornerRadius = 10
        pill.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(pill)
        NSLayoutConstraint.activate([
            pill.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 8),
            pill.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -8),
            pill.topAnchor.constraint(equalTo: background.topAnchor, constant: 2),
            pill.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -2),
        ])
        cell.selectedBackgroundView = background
    }

    /// The actions a row reveals when swiped. / 列被滑動時露出的動作。
    var swipeActionsProvider: (@MainActor (Int, HorizontalEdge) -> SwipeActionsConfiguration?)?
    var selectionHandler: ((Int) -> Void)?

    /// Called when a row stops being displayed, so the framework can drop the
    /// view-graph node it built for it.
    ///
    /// Without this the framework keeps every node it has ever built, bounded
    /// only by ``ListViewChildren/lazyLifetimeBackstopLimit``. `UITableView`
    /// recycles its own cells either way, so the growth never shows in the view
    /// hierarchy -- only in memory.
    ///
    /// 當某一列不再被顯示時呼叫,好讓框架丟掉它為那一列建立的 view graph 節點。
    ///
    /// 少了它,框架會保留它建過的每一個節點,上限只有
    /// ``ListViewChildren/lazyLifetimeBackstopLimit``。`UITableView` 無論如何都會回收它自己的 cell,
    /// 因此這種成長不會出現在 view 階層裡——只會出現在記憶體上。
    var lazyReleaseHandler: ((Int) -> Void)?

    // MARK: Row lifetimes (BackendFeatures.LazyListRowLifetimes)

    /// The row that has just scrolled away.
    ///
    /// **UIKit hands the index over directly**, unlike AppKit, whose equivalent
    /// callback documents its own row parameter as possibly -1. So there is no
    /// bookkeeping here -- only the check that the row is not on screen again
    /// already.
    ///
    /// A reload ends and begins displaying the same index, and the two can
    /// arrive in either order; the framework's handler drops the node for that
    /// index, so reporting a row the table is still showing would leave a
    /// visible cell whose Swift side has been released and which nothing
    /// updates afterwards.
    ///
    /// 剛剛捲離畫面的那一列。
    ///
    /// **UIKit 直接把索引交出來**,不像 AppKit——它的對應回呼對自己的 row 參數寫明「可能是 -1」。
    /// 因此此處沒有任何簿記,只有一項檢查:那一列是不是已經又回到畫面上了。
    ///
    /// 一次 reload 會讓同一個索引先結束顯示、再開始顯示,而兩者抵達的順序不定;框架的 handler 會丟掉
    /// 該索引的節點,因此回報一個表格仍在顯示的列,會留下一個「Swift 那側已被釋放」的可見 cell,
    /// 其後不再有任何東西更新它。
    func tableView(
        _ tableView: UITableView,
        didEndDisplaying cell: UITableViewCell,
        forRowAt path: IndexPath
    ) {
        guard let lazyReleaseHandler else { return }
        guard tableView.indexPathsForVisibleRows?.contains(path) != true else { return }
        lazyReleaseHandler(path.row)
    }

    // MARK: UITableViewDataSource

    func tableView(
        _ tableView: UITableView,
        numberOfRowsInSection section: Int
    ) -> Int {
        return rowCount
    }

    func tableView(
        _ tableView: UITableView,
        cellForRowAt path: IndexPath
    ) -> UITableViewCell {
        // **Dequeued, not constructed.** `UITableViewCell()` every time is the
        // same leak the AppKit half had with `NSTableRowView()`: a table only
        // recycles a cell it can identify, so an unidentified one is made fresh
        // for every row and kept. On AppKit that took the live row views from 30
        // to 1,745 and the process from 104 MB to 225 MB while scrolling.
        //
        // The content view is emptied first because a recycled cell still holds
        // the widget of whichever row used it last, and `addSubview` would stack
        // them: the row would show two rows' text on top of each other, which is
        // the failure that looks like a rendering bug rather than a reuse bug.
        //
        // **用 dequeue，不要用 construct。** 每次 `UITableViewCell()` 與 AppKit 那一半的
        // `NSTableRowView()` 是同一個洩漏:表格只回收「它認得出來」的 cell，因此沒有識別碼的 cell 會
        // 為每一列重新建立並被留著。在 AppKit 上，那讓存活的 row view 從 30 變成 1,745、行程在捲動時
        // 從 104 MB 變成 225 MB。
        //
        // 先清空 content view，因為一個被回收的 cell 仍然持有「上一個用它的那一列」的 widget，而
        // `addSubview` 會把它們疊起來:那一列會同時顯示兩列的文字——那種失效看起來像算繪缺陷，
        // 而不像回收缺陷。
        let cell =
            tableView.dequeueReusableCell(withIdentifier: Self.cellIdentifier)
            ?? UITableViewCell(style: .default, reuseIdentifier: Self.cellIdentifier)
        styleCell(cell)
        for subview in cell.contentView.subviews {
            subview.removeFromSuperview()
        }
        if let lazyProvider {
            guard let built = lazyProvider(path.row) else { return cell }
            if knownRowHeights[path.row] != built.height {
                knownRowHeights[path.row] = built.height
                // UIKit has no `noteHeightOfRows`; the height is re-read on the
                // next layout pass, and the row is already being laid out now.
                // Recording it is enough, and asking for a reload from inside
                // `cellForRowAt` is how a table ends up in an infinite layout.
                // UIKit 沒有 `noteHeightOfRows`;高度會在下一次版面計算時重新讀取，而這一列此刻本來就
                // 正在被排版。記下來就夠了——而在 `cellForRowAt` 之內要求 reload，正是一個表格陷入
                // 無窮版面計算的方式。
            }
            cell.contentView.addSubview(built.widget.view)
            return cell
        }
        cell.contentView.addSubview(widgets[path.row].view)
        return cell
    }

    func numberOfSections(in table: UITableView) -> Int {
        return 1
    }

    // MARK: UITableViewDelegate

    func tableView(_ tableView: UITableView, heightForRowAt path: IndexPath) -> CGFloat {
        // The provider is not called here. See the AppKit half: answering a
        // height question by building the row builds the whole list at the first
        // layout, which is the thing being avoided.
        // 此處不呼叫 provider。見 AppKit 那一半:靠建立該列來回答高度問題，會在第一次版面計算時就把
        // 整份清單建出來——正是本項所要避免的事。
        if lazyProvider != nil {
            return CGFloat(knownRowHeights[path.row] ?? estimatedRowHeight)
        }
        return CGFloat(rowHeights[path.row])
    }

    func tableView(
        _ tableView: UITableView,
        willSelectRowAt path: IndexPath
    ) -> IndexPath? {
        if allowSelections {
            selectionHandler?(path.row)
            return path
        } else {
            return nil
        }
    }
}

class UICustomTableView: UITableView {
    var customDelegate = UICustomTableViewDelegate()
}
