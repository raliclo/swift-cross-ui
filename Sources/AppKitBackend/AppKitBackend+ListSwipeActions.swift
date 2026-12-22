import AppKit
@_spi(Backends) import SwiftCrossUI

/// `NSTableViewRowAction` for
/// ``SwiftCrossUI/View/swipeActions(edge:allowsFullSwipe:content:)``.
/// 供 ``SwiftCrossUI/View/swipeActions(edge:allowsFullSwipe:content:)`` 使用的 `NSTableViewRowAction`。
extension AppKitBackend {  // BackendFeatures.ListSwipeActions, through FullAppBackend
    public func setSwipeActionsProvider(
        ofSelectableListView listView: Widget,
        to provider: @escaping @MainActor (Int, HorizontalEdge) -> SwipeActionsConfiguration?
    ) {
        let table = (listView as! NSScrollView).documentView as! NSCustomTableView
        table.customDelegate.swipeActionsProvider = provider
    }
}

extension NSCustomTableViewDelegate {
    @MainActor
    func tableView(
        _ tableView: NSTableView,
        rowActionsForRow row: Int,
        edge: NSTableView.RowActionEdge
    ) -> [NSTableViewRowAction] {
        guard
            let configuration = swipeActionsProvider?(row, edge == .leading ? .leading : .trailing)
        else { return [] }
        let allowsFullSwipe = configuration.allowsFullSwipe
        let actions = configuration.actions.map { action in
            let rowAction = NSTableViewRowAction(
                style: action.role == .destructive ? .destructive : .regular,
                title: action.title
            ) { [weak tableView] _, _ in
                // AppKit calls this on the main thread; the block has no isolation of its own.
                // AppKit 在主執行緒呼叫它；這個 block 本身沒有 isolation。
                MainActor.assumeIsolated {
                    // `NSTableView` cannot turn a full swipe off: it always runs the
                    // outermost action. It does so while handling the trackpad's
                    // gesture event, where a click arrives with a mouse event, so the
                    // two are told apart here and the row only goes back.
                    // `NSTableView` 無法關閉「滑到底」:它一定會執行最外側的動作。那發生在處理觸控板的手勢事件時，而點擊帶來的是
                    // 滑鼠事件，因此在這裡區分兩者，不允許時該列只會回到原位。
                    let isFullSwipe =
                        [.gesture, .endGesture, .swipe, .scrollWheel]
                            .contains(NSApp.currentEvent?.type)
                    tableView?.rowActionsVisible = false
                    if allowsFullSwipe || !isFullSwipe { action.perform() }
                }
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
        // AppKit lays them out from left to right; the first belongs at the outer edge.
        // AppKit 由左到右排列它們；第一個應位於最外側。
        return edge == .leading ? actions : actions.reversed()
    }
}
