import AndroidKit
import SwiftJava

@_spi(Backends) import SwiftCrossUI

extension AndroidBackend: BackendFeatures.TableColumnSorting {
    /// The handler is stored on the table's `TableHooks`, as the selection handler is
    /// (AndroidBackend+TableSelection.swift says why the id table that was here went on
    /// 2026-12-17); every call only replaces the closure.
    ///
    /// **What is NOT here is the toggle rule.** The published protocol reports the column and lets
    /// ``TableSortOrder/toggled(byClicking:)`` decide once, in the framework -- so the rule exists
    /// in one place rather than once per backend that had to hand-roll its header.
    ///
    /// handler 存在表格的 `TableHooks` 上，與選取 handler 相同(原本在此的 id 表為何在 2026-12-17 移除，見
    /// AndroidBackend+TableSelection.swift);每次呼叫都只替換 closure。**不在這裡的，是那條切換規則。** 已發布的協定回報的是
    /// 欄位，並讓 ``TableSortOrder/toggled(byClicking:)`` 在框架裡決定一次——於是那條規則只存在於一個地方。
    public func setSortHandler(
        ofTable table: Widget,
        to action: @escaping (_ column: Int) -> Void
    ) {
        let (view, hooks) = Self.tableHooks(table)
        hooks.sortHandler = action
        hooks.setHandlersChanged(view: view)
    }

    public func setSortIndicator(ofTable table: Widget, column: Int?, ascending: Bool) {
        let (view, hooks) = Self.tableHooks(table)
        hooks.setSortIndicator(column: column, ascending: ascending, view: view)
    }
}
