import AppKit
@_spi(Backends) import SwiftCrossUI

/// `NSTableViewRowAction` for
/// ``SwiftCrossUI/View/swipeActions(edge:allowsFullSwipe:content:)``.
/// 供 ``SwiftCrossUI/View/swipeActions(edge:allowsFullSwipe:content:)`` 使用的 `NSTableViewRowAction`。
extension AppKitBackend: BackendFeatures.ListSwipeActions {
    public func setSwipeActionsProvider(
        ofSelectableListView listView: Widget,
        to provider: @escaping @MainActor (Int, HorizontalEdge) -> SwipeActionsConfiguration?
    ) {
        let table = (listView as! NSScrollView).documentView as! NSCustomTableView
        table.customDelegate.swipeActionsProvider = provider
    }
}

extension NSCustomTableViewDelegate {
    func tableView(
        _ tableView: NSTableView,
        rowActionsForRow row: Int,
        edge: NSTableView.RowActionEdge
    ) -> [NSTableViewRowAction] {
        guard
            let configuration = swipeActionsProvider?(row, edge == .leading ? .leading : .trailing)
        else { return [] }
        return configuration.actions.map { action in
            let rowAction = NSTableViewRowAction(
                style: action.role == .destructive ? .destructive : .regular,
                title: action.title
            ) { [weak tableView] _, _ in
                tableView?.rowActionsVisible = false
                action.perform()
            }
            rowAction.backgroundColor = action.fill.nsColor
            if let symbol = action.symbol {
                rowAction.image = NSImage(
                    systemSymbolName: symbol.sfSymbol,
                    accessibilityDescription: action.title
                )
            }
            return rowAction
        }
    }
}
