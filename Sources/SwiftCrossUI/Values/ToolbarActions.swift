/// Lets a backend keep its toolbar buttons, and with them an open overflow menu, while only the actions change.
///
/// `ToolbarItem`'s `==` leaves the action out, and the core sends the toolbar on every update because an action may have
/// captured new data. The items from here call whatever action was sent last.
///
/// 讓 backend 在只有動作改變時保留工具列按鈕，以及打開中的溢位選單。`ToolbarItem` 的 `==` 不含動作，而動作可能捕捉了新資料，因此核心每次更新都會
/// 送出工具列。由此取得的項目會呼叫最近一次送來的動作。
@_spi(Backends)
@MainActor
public final class ToolbarActions {
    private var items: [ToolbarItem] = []

    public nonisolated init() {}

    /// `newItems` with actions that stay current, and whether they look the same as the last ones.
    /// 帶有「始終為最新」之動作的 `newItems`,以及它們看起來是否與上次相同。
    public func take(_ newItems: [ToolbarItem]) -> (items: [ToolbarItem], isSame: Bool) {
        let isSame = items == newItems
        items = newItems
        let current = newItems.indices.map { index in
            var item = newItems[index]
            item.action = { [weak self] in
                guard let self, self.items.indices.contains(index) else { return }
                self.items[index].action()
            }
            return item
        }
        return (current, isSame)
    }
}
