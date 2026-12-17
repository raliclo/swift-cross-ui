import AndroidKit
import SwiftJava

@_spi(Backends) import SwiftCrossUI

extension AndroidBackend: BackendFeatures.TableSelection {
    /// The handler is stored on the table's `TableHooks`, which reports a tap to it directly.
    /// `Table.commit` calls this on every commit, and every call only replaces the closure.
    ///
    /// Until 2026-12-17 the table was `TableContainer.kt` and a tap reached Swift through a
    /// `SwiftAction`, a `() -> Void` that could not carry the row: the row was read back over JNI
    /// and the handler found through an id table (`TableSelectionHandlers`). With the touch hook
    /// in Swift, the row is an argument and neither is needed.
    ///
    /// handler 存在表格的 `TableHooks` 上，由它直接回報點擊。`Table.commit` 每次 commit 都呼叫這裡，每次都只替換 closure。
    /// 2026-12-17 之前表格是 `TableContainer.kt`,點擊經由 `SwiftAction`(一個帶不動列號的 `() -> Void`)到達 Swift:列號要
    /// 經 JNI 讀回、handler 要經 id 表(`TableSelectionHandlers`)找到。觸控 hook 在 Swift 之後，列號就是參數，兩者都不再需要。
    public func setSelectionHandler(
        ofTable table: Widget,
        to action: @escaping (_ selectedRow: Int?) -> Void
    ) {
        let (view, hooks) = Self.tableHooks(table)
        hooks.selectionHandler = action
        hooks.setHandlersChanged(view: view)
    }

    public func setSelectedRow(ofTable table: Widget, to index: Int?) {
        let (view, hooks) = Self.tableHooks(table)
        hooks.setSelectedRow(index, view: view)
    }
}
