extension BackendFeatures {
    /// Dragging the items of a ``View/reorderContainer(for:isEnabled:move:)``.
    ///
    /// The backend says where the pointer is; SwiftCrossUI finds the item under it,
    /// moves its picture and lays the other items out around the gap. A mouse starts
    /// the drag by moving, a finger by holding still, and Escape or a cancelled touch
    /// ends it with nothing changed. ``ReorderTracker`` makes those decisions.
    ///
    /// 拖動 ``View/reorderContainer(for:isEnabled:move:)`` 的項目。backend 說出指標在哪裡;SwiftCrossUI 找出其下的項目、移動它的
    /// 圖像，並讓其他項目圍繞空位排版。滑鼠以移動開始拖動，手指以按住不動開始,Escape 或被取消的觸控會結束拖動而不改變任何東西。
    /// 這些判斷由 ``ReorderTracker`` 負責。
    @MainActor
    public protocol ReorderGestures: Core {
        /// Wraps `child`, which has the items somewhere inside it.
        /// 包住 `child`,項目在它裡面的某處。
        func createReorderTarget(wrapping child: Widget) -> Widget

        /// Replaces the target's handlers. All locations are in the target's own
        /// coordinates, in points.
        /// 替換目標的 handler。所有位置都以目標自己的座標表示，單位為點。
        ///
        /// - Parameters:
        ///   - shouldBegin: Whether there is an item to lift where the press began, given
        ///     how far the pointer has moved since. On `true` the press belongs to the drag.
        ///     按下之處是否有可拿起的項目，並給出指標之後移動了多遠。回傳 `true` 時這次按壓歸拖動所有。
        ///   - onMove: The pointer moved. / 指標移動了。
        ///   - onEnd: The pointer was released, or the drag cancelled. / 指標放開，或拖動被取消。
        func updateReorderTarget(
            _ target: Widget,
            environment: EnvironmentValues,
            shouldBegin: @escaping (_ location: SIMD2<Double>, _ translation: SIMD2<Double>) -> Bool,
            onMove: @escaping (SIMD2<Double>) -> Void,
            onEnd: @escaping (_ cancelled: Bool) -> Void
        )

        /// Scrolls the innermost scroll view under the pointer, inside the target or
        /// around it, when the pointer is near its edge; ``ReorderAutoScroll`` says how
        /// far. Called about 60 times a second during a drag.
        /// 當指標靠近邊緣時，捲動指標之下最內層的捲動視圖(在目標之內或之外)；捲動多遠由 ``ReorderAutoScroll`` 決定。拖動期間每秒約呼叫
        /// 60 次。
        ///
        /// - Returns: Where the pointer now is in the target, or `nil` when nothing scrolled.
        ///   指標現在位於目標中的位置；沒有捲動時為 `nil`。
        func scrollForReordering(
            in target: Widget,
            at location: SIMD2<Double>
        ) -> SIMD2<Double>?
    }
}
