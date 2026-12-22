extension BackendFeatures {
    /// Backend methods for a list whose platform has row swipe actions of its
    /// own; used by ``View/swipeActions(edge:allowsFullSwipe:content:)``.
    ///
    /// AppKitBackend (`NSTableViewRowAction`) and UIKitBackend
    /// (`UISwipeActionsConfiguration`) implement it. A backend whose list has no
    /// such thing implements ``RowSwipeGestures`` instead, and ``List`` draws and
    /// moves the buttons itself.
    ///
    /// 平台清單自帶列滑動動作時所用的 backend 方法，供 ``View/swipeActions(edge:allowsFullSwipe:content:)`` 使用。
    /// AppKitBackend(`NSTableViewRowAction`)與 UIKitBackend(`UISwipeActionsConfiguration`)實作它。清單沒有這種功能的
    /// backend 改為實作 ``RowSwipeGestures``,由 ``List`` 自己繪製並移動按鈕。
    @MainActor
    public protocol ListSwipeActions: LazyListRows {
        /// Sets where the list asks for a row's actions when the user swipes it.
        ///
        /// - Parameters:
        ///   - listView: The list.
        ///   - provider: Returns the actions on an edge of the row at an index, or
        ///     `nil` when it has none, in which case the row must not move.
        ///
        /// 設定使用者滑動某一列時，清單向誰詢問該列的動作。`provider` 沒有動作時回傳 `nil`,此時該列不可移動。
        func setSwipeActionsProvider(
            ofSelectableListView listView: Widget,
            to provider: @escaping @MainActor (_ row: Int, _ edge: HorizontalEdge)
                -> SwipeActionsConfiguration?
        )
    }

    /// Backend methods for dragging a list row sideways; used by ``List`` to
    /// build ``View/swipeActions(edge:allowsFullSwipe:content:)`` on a platform
    /// whose list has no swipe actions.
    ///
    /// GtkBackend, WinUIBackend and AndroidBackend implement it.
    ///
    /// 將清單列往旁邊拖動的 backend 方法，供 ``List`` 在清單沒有滑動動作的平台上建構
    /// ``View/swipeActions(edge:allowsFullSwipe:content:)``。GtkBackend、WinUIBackend 與 AndroidBackend 實作它。
    @MainActor
    public protocol RowSwipeGestures: Clipping {
        /// Wraps a list row's content in a target that recognises a sideways drag.
        ///
        /// The target has to leave everything else to the list: a press that does
        /// not move still selects the row, and a drag that is more vertical than
        /// horizontal still scrolls the list.
        ///
        /// 將清單列的內容包進一個辨識橫向拖動的 target。其餘一切都要留給清單：沒有移動的按壓仍會選取該列，
        /// 垂直多於水平的拖動仍會捲動清單。
        func createRowSwipeTarget(wrapping child: Widget) -> Widget

        /// Sets what a sideways drag does.
        ///
        /// - Parameters:
        ///   - target: The target.
        ///   - environment: The current environment.
        ///   - shouldBegin: Called once, when the pointer has moved far enough
        ///     sideways, with the horizontal distance (negative is left). `false`
        ///     leaves the drag to the list.
        ///   - onChange: Called with the distance from where the press began.
        ///   - onEnd: Called once with the last distance, also when the platform
        ///     cancels the drag -- then with `cancelled` set.
        ///   - onTap: Called when a press ends without having moved. `true` means it
        ///     put a moved row back, and a backend that passes the press on to the
        ///     list itself must then not do so.
        ///
        /// 設定橫向拖動的作用。`shouldBegin` 在指標橫向移動得夠遠時呼叫一次，帶入水平距離(負值為向左);回傳 `false`
        /// 表示把這次拖動留給清單。`onChange` 帶入與按下處的距離。`onEnd` 以最後的距離呼叫一次；平台取消拖動時也會呼叫，
        /// 此時 `cancelled` 為 true。`onTap` 在按壓沒有移動就結束時呼叫；回傳 `true` 表示它把被移開的列移回，自行把按壓轉交給清單的 backend 就不可再轉交。
        func updateRowSwipeTarget(
            _ target: Widget,
            environment: EnvironmentValues,
            shouldBegin: @escaping @MainActor (Double) -> Bool,
            onChange: @escaping @MainActor (Double) -> Void,
            onEnd: @escaping @MainActor (_ distance: Double, _ cancelled: Bool) -> Void,
            onTap: @escaping @MainActor () -> Bool
        )
    }
}
