@_spi(Backends) import SwiftCrossUI
import UIKit

/// `UISwipeActionsConfiguration` for
/// ``SwiftCrossUI/View/swipeActions(edge:allowsFullSwipe:content:)``.
///
/// tvOS has no swipe actions and no touch to make them with, so there the
/// provider is kept and never asked.
///
/// 供 ``SwiftCrossUI/View/swipeActions(edge:allowsFullSwipe:content:)`` 使用的 `UISwipeActionsConfiguration`。tvOS 沒有滑動動作，
/// 也沒有可用來滑動的觸控，所以在那裡 provider 會被保留但從不被詢問。
extension UIKitBackend: BackendFeatures.ListSwipeActions {
    public func setSwipeActionsProvider(
        ofSelectableListView listView: Widget,
        to provider: @escaping @MainActor (Int, HorizontalEdge) -> SwipeActionsConfiguration?
    ) {
        let table = (listView as! WrapperWidget<UICustomTableView>).child
        table.customDelegate.swipeActionsProvider = provider
    }
}

#if !os(tvOS)
    extension UICustomTableViewDelegate {
        func tableView(
            _ tableView: UITableView,
            leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath
        ) -> UISwipeActionsConfiguration? {
            configuration(row: indexPath.row, edge: .leading)
        }

        // An empty configuration, not `nil`: for the trailing edge UIKit reads `nil`
        // as "the default", which may be a Delete button of its own.
        // 回傳空的 configuration 而不是 `nil`:在尾端，UIKit 把 `nil` 解讀為「預設」，那可能是它自己的刪除按鈕。
        func tableView(
            _ tableView: UITableView,
            trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
        ) -> UISwipeActionsConfiguration? {
            configuration(row: indexPath.row, edge: .trailing)
                ?? UISwipeActionsConfiguration(actions: [])
        }

        private func configuration(
            row: Int,
            edge: HorizontalEdge
        ) -> UISwipeActionsConfiguration? {
            guard let configuration = swipeActionsProvider?(row, edge) else { return nil }
            let actions = configuration.actions.map { action in
                // `.normal` with the action's own colour: `.destructive` makes UIKit
                // take the row out by itself, also when the app only asked for a
                // confirmation. / 使用 `.normal` 加上動作自己的顏色:`.destructive` 會讓 UIKit 自行移除該列，
                // 即使 app 只是要求確認。
                let contextual = UIContextualAction(
                    style: .normal,
                    title: action.title.isEmpty ? nil : action.title
                ) { _, _, completion in
                    completion(true)
                    action.perform()
                }
                contextual.backgroundColor = action.fill.uiColor
                if let symbol = action.symbol {
                    contextual.image = UIImage(systemName: symbol.sfSymbol)
                }
                return contextual
            }
            let result = UISwipeActionsConfiguration(actions: actions)
            result.performsFirstActionWithFullSwipe = configuration.allowsFullSwipe
            return result
        }
    }
#endif
