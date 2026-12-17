import AndroidGraphics
import AndroidKit
import SwiftJava

/// `Table` on Android.
///
/// A grid rather than a `TableLayout`. Android's `TableLayout` sizes its columns from their
/// contents, and the layout system above this has already decided every cell's size and expects
/// the columns to be equal -- which is what UIKitBackend's `TableWidget` does, and taking the same
/// rule means the two phone platforms draw the same table. A `TableLayout` would produce a
/// different geometry from the same view tree, and a screenshot that could not be read against
/// the other one.
///
/// Headers and cells are separate lists rather than one child list with the first N treated as
/// headers, because `setColumnLabels` and `setCells` are separate calls that arrive in either
/// order, and a single list would make each one need to know what the other had most recently
/// done.
///
/// Until 2026-12-17 this was `TableContainer.kt`; it is now a `SwiftViewGroup` driven by this
/// object, with the same geometry. What crosses JNI: measure is 4 calls per child (its layout
/// params, their width and height, `measure`), layout one `layout` per child -- both were free
/// in Kotlin. Drawing: the clip to the table's frame is the view's clip
/// bounds, set when the size changes, so it costs nothing per frame (Kotlin clipped in `draw` and
/// `dispatchDraw`); `onDraw` crosses only while a row is selected or a column sorted, and then is
/// the upcall plus 2 calls for the band and 3 for the arrow. A tap is the upcall and 1-3 reads.
///
/// Android 上的 `Table`。採用格線而非 `TableLayout`:Android 的 `TableLayout` 會依內容決定各欄寬度，而其上的版面系統早已
/// 決定了每一個 cell 的尺寸，並預期各欄等寬——那正是 UIKitBackend 的 `TableWidget` 所做的，採用同一條規則意味著兩個手機平台
/// 畫出同樣的表格。header 與 cell 分成兩個清單，因為 `setColumnLabels` 與 `setCells` 是兩個獨立、抵達順序不定的呼叫。
///
/// 2026-12-17 之前這是 `TableContainer.kt`;現在是由這個物件驅動的 `SwiftViewGroup`,幾何相同。跨 JNI 的部分：measure 是每個
/// 子 view 4 次(取 layout params、寫寬與高、`measure`),layout 是每個子 view 一次 `layout`——兩者在
/// Kotlin 中都不需跨界。繪製：裁到表格範圍是 view 的 clip bounds,於尺寸改變時設定，因此每幀不花成本(Kotlin 在 `draw` 與
/// `dispatchDraw` 中裁切);`onDraw` 只在有選取列或排序欄時跨界，此時是上呼叫加色帶 2 次、箭頭 3 次。一次點擊是上呼叫加 1-3 次讀取。
final class TableHooks: SwiftViewGroupHooks {
    private(set) var hooks: SwiftHooks = [.measure, .layout, .sizeChanged]

    private var headers: [AndroidKit.View] = []
    private var cells: [AndroidKit.View] = []
    private var rowHeights: [Int32] = []
    var headerHeight: Int32 = 0

    private let bandPaint: AndroidGraphics.Paint
    private let arrowPaint: AndroidGraphics.Paint
    private let sortArrow: AndroidGraphics.Path
    private var width: Int32 = 0

    init(environment: JNIEnvironment? = nil) {
        bandPaint = AndroidGraphics.Paint(environment: environment)
        arrowPaint = AndroidGraphics.Paint(environment: environment)
        sortArrow = AndroidGraphics.Path(environment: environment)
    }

    // MARK: Row selection (#125)

    /// The highlight is drawn rather than made into a child view. **The opposite choice from
    /// UIKitBackend's `TableWidget`, and for a platform reason rather than a preference.** A
    /// `ViewGroup` draws itself in `onDraw` and its children afterwards in `dispatchDraw`, so
    /// anything painted there is *already* behind every cell -- no ordering to maintain, and
    /// nothing for `clearCells` to disturb. `setWillNotDraw(false)` is required (the forwarder
    /// does it for the onDraw bit): a `ViewGroup` is assumed to draw nothing and its `onDraw` is
    /// skipped by default, which fails as a silent no-op.
    ///
    /// nil for no row: Kotlin carried -1 across JNI for this; the sentinel is gone with the boundary.
    ///
    /// 高亮是畫出來的，而不是做成一個子 view。**與 UIKitBackend 的 `TableWidget` 相反的選擇，理由來自平台。** `ViewGroup`
    /// 先在 `onDraw` 畫自己、之後才在 `dispatchDraw` 畫子元件，因此在那裡畫下的東西本來就在每一個 cell 之後。
    /// `setWillNotDraw(false)` 是必要的(轉接類別為 onDraw 位元做了這件事):否則 `onDraw` 預設會被整個略過，且無聲無息。
    /// 沒有選取列時為 nil:Kotlin 為此跨 JNI 傳 -1;邊界不在了，哨兵值也一併拿掉。
    private(set) var selectedRow: Int?
    /// Called with the row a tap landed on, or nil for the header or below the last row.
    /// 以點擊落在的列呼叫；落在表頭或最後一列下方時為 nil。
    var selectionHandler: ((Int?) -> Void)?

    // MARK: Column sorting (#125)

    private(set) var sortedColumn: Int?
    private(set) var sortAscending = true
    /// Called with the column a header tap landed on. 以標題點擊落在的欄呼叫。
    var sortHandler: ((Int) -> Void)?

    func setSelectedRow(_ row: Int?, view: SwiftViewGroup) {
        let changed = row != selectedRow
        selectedRow = row
        if row != nil {
            // The theme's own highlight, with the selectable list's colour as the fallback.
            // `colorControlHighlight` is what the platform paints under a pressed row, so a table
            // that uses it agrees with the rest of the device. The fallback is the value
            // `createSelectableListView` arrived at by measurement on an Android 16 emulator.
            // Resolved on every update that sets a row, so a theme change reaches it at the next
            // update; Kotlin resolved it on every draw.
            // 主題自己的高亮色，以可選取清單的顏色為退路。`colorControlHighlight` 是平台在一列被按下時所塗的顏色，因此採用它的
            // 表格與裝置的其餘部分一致。退路值是 `createSelectableListView` 在 Android 16 模擬器上量出來的那一個。
            // 於每次設定選取列的更新時解析，主題改變因此在下一次更新時生效;Kotlin 每次繪製都解析。
            let colour = view.getContext()?.themeColor(AndroidAttributes.colorControlHighlight) ?? 0x32a1_a1a1
            if colour != bandColour {
                bandColour = colour
                bandPaint.setColor(colour)
                view.invalidate()
            }
        }
        guard changed else { return }
        updateDrawHook(view)
        view.invalidate()
    }

    private var bandColour: Int32?

    func setSortIndicator(column: Int?, ascending: Bool, view: SwiftViewGroup) {
        guard column != sortedColumn || ascending != sortAscending else { return }
        sortedColumn = column
        sortAscending = ascending
        rebuildSortArrow()
        updateDrawHook(view)
        view.invalidate()
    }

    func setHandlersChanged(view: SwiftViewGroup) {
        updateTouchHook(view)
    }

    // MARK: Children

    func clearHeaders(view: SwiftViewGroup) {
        for header in headers {
            view.removeView(header)
        }
        headers.removeAll()
        rebuildSortArrow()
    }

    func addHeader(_ header: AndroidKit.View, view: SwiftViewGroup) {
        headers.append(header)
        view.addView(header)
        rebuildSortArrow()
    }

    // Removed from the view, not just dropped from the list. A cell whose widget the view graph
    // has replaced stays on screen otherwise, drawn over its successor at whatever position it last
    // had. Same note as UIKitBackend's TableWidget, and for the same reason.
    // 從 view 中移除，而不只是從清單中丟棄。否則，view graph 已替換掉其 widget 的 cell 仍會留在畫面上，以它最後所在的位置
    // 覆蓋在後繼者之上。與 UIKitBackend 的 TableWidget 是同一條說明，理由也相同。
    func setCells(_ newCells: [AndroidKit.View], rowHeights newHeights: [Int32], view: SwiftViewGroup) {
        for cell in cells {
            view.removeView(cell)
        }
        cells = newCells
        rowHeights = newHeights
        for cell in cells {
            view.addView(cell)
        }
        if selectedRow != nil {
            view.invalidate()
        }
    }

    private func columnWidth(_ width: Int32) -> Int32 {
        headers.isEmpty ? width : width / Int32(headers.count)
    }

    // MARK: Hooks

    func measure(_ view: SwiftViewGroup, widthSpec: Int32, heightSpec: Int32) {
        // The same sentinel guard as CustomContainer.onMeasure: a negative layoutParams width is
        // MATCH_PARENT or WRAP_CONTENT, not a size.
        // 與 CustomContainer.onMeasure 相同的哨兵值防護：負的 layoutParams 寬度代表 MATCH_PARENT 或 WRAP_CONTENT,而不是尺寸。
        let params = view.getLayoutParams()
        let requestedWidth = params?.width ?? -1
        let requestedHeight = params?.height ?? -1
        let width = requestedWidth >= 0 ? requestedWidth : MeasureSpec.size(widthSpec)
        let height = requestedHeight >= 0 ? requestedHeight : MeasureSpec.size(heightSpec)
        view.setMeasured(width, height)

        let column = columnWidth(width)
        for header in headers {
            measure(header, width: column, height: headerHeight)
        }
        for (index, cell) in cells.enumerated() {
            let row = headers.isEmpty ? 0 : index / headers.count
            measure(cell, width: column, height: row < rowHeights.count ? rowHeights[row] : 0)
        }
    }

    private func measure(_ child: AndroidKit.View, width: Int32, height: Int32) {
        let safeWidth = max(0, width)
        let safeHeight = max(0, height)
        // Every pass, as Kotlin did: a cell's own onMeasure reads its layout params, and setSize
        // elsewhere writes them. 與 Kotlin 相同每一輪都寫：cell 自己的 onMeasure 會讀它的 layout params,而別處的
        // setSize 也會寫它們。
        if let params = child.getLayoutParams() {
            params.width = safeWidth
            params.height = safeHeight
        }
        child.measure(MeasureSpec.exactly(safeWidth), MeasureSpec.exactly(safeHeight))
    }

    func layout(_ view: SwiftViewGroup, changed: Bool, left: Int32, top: Int32, right: Int32, bottom: Int32) {
        let column = columnWidth(right - left)

        for (index, header) in headers.enumerated() {
            let x = Int32(index) * column
            header.layout(x, 0, x + column, headerHeight)
        }

        guard !headers.isEmpty else { return }

        var y = headerHeight
        for (row, rowHeight) in rowHeights.enumerated() {
            for col in 0..<headers.count {
                let index = row * headers.count + col
                if index >= cells.count {
                    break
                }
                let x = Int32(col) * column
                cells[index].layout(x, y, x + column, y + rowHeight)
            }
            y += rowHeight
        }
    }

    /// Nothing draws outside the table's own frame. Rows are laid out at the heights SwiftCrossUI
    /// computed, and when they add up to more than the table was given the last rows landed below
    /// it. The parent is a CustomContainer, which deliberately does not clip, so P23's long row 3
    /// spilled over the paragraph under the table (2026-10-04). P23 accepts a long cell truncated,
    /// scrolled or clipped -- not spilled -- and UIKit's table clips to its bounds. The clip bounds
    /// clip the view's own drawing and its children's, which is what clipping both `draw` and
    /// `dispatchDraw` to (0, 0, width, height) did in Kotlin.
    ///
    /// 任何東西都不畫在表格自己的範圍外。列依 SwiftCrossUI 算好的高度排列，加總超過表格得到的高度時，最後幾列落在表格下方。
    /// 父 view 是刻意不裁切的 CustomContainer,所以 P23 很長的第 3 列蓋到了表格下方的段落(2026-10-04)。P23 接受長儲存格被
    /// 截斷、捲動或裁切——但不接受溢出——而 UIKit 的表格會裁到自己的範圍。clip bounds 同時裁切 view 自己與子 view 的繪製，
    /// 也就是 Kotlin 把 `draw` 與 `dispatchDraw` 都裁到 (0, 0, width, height) 的效果。
    func sizeChanged(_ view: SwiftViewGroup, width: Int32, height: Int32, oldWidth: Int32, oldHeight: Int32) {
        self.width = width
        view.setClipBounds(AndroidGraphics.Rect(0, 0, width, height))
        rebuildSortArrow()
    }

    func onDraw(_ view: SwiftViewGroup, canvas: AndroidGraphics.Canvas) {
        if let column = sortedColumn, column < headers.count, !arrowIsEmpty {
            // The header's own text colour, so the arrow is legible under whichever theme is
            // running -- a hard-coded black disappears on a dark theme. Read per draw, as Kotlin
            // did, since the header's colour is set after it is added.
            // 用標題自己的文字顏色，好讓箭頭在任何主題下都看得見——寫死的黑色在深色主題上會消失。與 Kotlin 相同每次繪製時讀取，
            // 因為標題的顏色是在加入之後才設定的。
            arrowPaint.setColor(headerTextColour(column, view: view))
            canvas.drawPath(sortArrow, arrowPaint)
        }

        guard let row = selectedRow, row < rowHeights.count else { return }
        var top = headerHeight
        for index in 0..<row {
            top += rowHeights[index]
        }
        canvas.drawRect(0, Float(top), Float(width), Float(top + rowHeights[row]), bandPaint)
    }

    /// Whether a tap is worth reporting, which is not the same as whether it hit a row. A tap on
    /// the header or below the last row reports nil: that is a deselection the user performed, and
    /// on a touchscreen it is the only way to perform one.
    /// 一次點擊值不值得回報，與它有沒有打中某一列並不是同一件事。點在表頭上、或最後一列下方，回報的是 nil:那是使用者做出的
    /// 一次取消選取，而在觸控螢幕上，那是做出這件事的唯一方式。
    func touchEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        guard selectionHandler != nil || sortHandler != nil else { return false }
        switch event.getAction() {
            // Consumed at DOWN, or UP never arrives. Android sends the rest of a gesture to whoever
            // accepted its first event.
            // 在 DOWN 時就消費掉，否則 UP 永遠不會抵達。Android 會把手勢的其餘部分送給接受了它第一個事件的那一方。
            case MotionAction.down:
                return true
            case MotionAction.up:
                let y = Int32(event.getY())
                // The header belongs to sorting when sorting was asked for, and to deselection
                // otherwise -- the same split UIKitBackend's TableWidget makes.
                // 有人要求排序時，標題列歸排序所有；否則歸取消選取——與 UIKitBackend 的 TableWidget 所做的區分相同。
                if y < headerHeight, let sortHandler {
                    if let column = columnAt(Int32(event.getX()), width: view.getWidth()) {
                        sortHandler(column)
                    }
                    return true
                }
                let tapped = rowAt(y)
                if let selectionHandler {
                    // The hook runs on the UI thread, which is the main actor. The handler is a
                    // plain closure, so it is called directly: wrapping it in assumeIsolated sends a
                    // non-Sendable value into a @MainActor closure, which Swift 6 rejects (CI 2026-12-17).
                    // hook 在 UI 執行緒上執行，也就是 main actor。handler 是普通 closure,所以直接呼叫；包進
                    // assumeIsolated 會把非 Sendable 的值送進 @MainActor closure,Swift 6 會拒絕(CI 2026-12-17)。
                    selectionHandler(tapped)
                }
                return true
            default:
                return false
        }
    }

    // MARK: Helpers

    private func columnAt(_ x: Int32, width: Int32) -> Int? {
        guard !headers.isEmpty else { return nil }
        let column = columnWidth(width)
        guard column > 0 else { return 0 }
        return min(headers.count - 1, max(0, Int(x / column)))
    }

    private func rowAt(_ y: Int32) -> Int? {
        if y < headerHeight {
            return nil
        }
        var top = headerHeight
        for (row, height) in rowHeights.enumerated() {
            let bottom = top + height
            if y < bottom {
                return row
            }
            top = bottom
        }
        return nil
    }

    private func headerTextColour(_ column: Int, view: SwiftViewGroup) -> Int32 {
        if let text = headers[column].as(AndroidKit.TextView.self) {
            return text.getCurrentTextColor()
        }
        return view.getContext()?.themeColor(AndroidAttributes.textColorPrimary) ?? Int32(bitPattern: 0xFF00_0000)
    }

    private var arrowIsEmpty = true

    /// The sort arrow, drawn as a triangle rather than set as text on the header: the header views
    /// are rebuilt from Swift on every `setColumnLabels`, so an arrow appended to a header's text
    /// would be erased by the next update. Points up for ascending, matching what `NSTableView`
    /// draws unprompted. Built when the sort, the headers or the width change, not per draw.
    /// 排序箭頭畫成三角形，而不是設定成標題文字：標題 view 在每次 `setColumnLabels` 時都由 Swift 重建，附加在文字上的箭頭會被
    /// 下一次更新抹掉。遞增時朝上，與 `NSTableView` 的預設一致。在排序、標題或寬度改變時建立，而不是每次繪製。
    private func rebuildSortArrow() {
        arrowIsEmpty = true
        guard let sortedIndex = sortedColumn, sortedIndex < headers.count else { return }
        let column = columnWidth(width)
        let right = Float(Int32(sortedIndex + 1) * column) - Float(column) / 8
        let size = min(Float(headerHeight) / 3, Float(column) / 6)
        guard size > 0 else { return }
        let centerY = Float(headerHeight) / 2

        sortArrow.reset()
        if sortAscending {
            sortArrow.moveTo(right - size, centerY + size / 2)
            sortArrow.lineTo(right, centerY + size / 2)
            sortArrow.lineTo(right - size / 2, centerY - size / 2)
        } else {
            sortArrow.moveTo(right - size, centerY - size / 2)
            sortArrow.lineTo(right, centerY - size / 2)
            sortArrow.lineTo(right - size / 2, centerY + size / 2)
        }
        sortArrow.close()
        arrowIsEmpty = false
    }

    private func updateDrawHook(_ view: SwiftViewGroup) {
        var wanted = hooks
        if selectedRow != nil || sortedColumn != nil {
            wanted.insert(.onDraw)
        } else {
            wanted.remove(.onDraw)
        }
        apply(wanted, to: view)
    }

    private func updateTouchHook(_ view: SwiftViewGroup) {
        var wanted = hooks
        if selectionHandler != nil || sortHandler != nil {
            wanted.insert(.touch)
        } else {
            wanted.remove(.touch)
        }
        apply(wanted, to: view)
    }

    private func apply(_ wanted: SwiftHooks, to view: SwiftViewGroup) {
        guard wanted != hooks else { return }
        hooks = wanted
        view.setHooks(wanted.rawValue)
    }
}

/// `View.MeasureSpec` arithmetic, done in Swift rather than through a JNI call per spec: the mode
/// is the top two bits (EXACTLY = 1 << 30), the size the rest, as android.view.View.MeasureSpec.
/// 在 Swift 中計算 `View.MeasureSpec`,而不是每個 spec 一次 JNI 呼叫：模式是最高兩個位元(EXACTLY = 1 << 30),其餘是尺寸，
/// 與 android.view.View.MeasureSpec 相同。
private enum MeasureSpec {
    private static let modeMask: Int32 = 0x3 << 30
    private static let exactlyMode: Int32 = 1 << 30

    static func size(_ spec: Int32) -> Int32 {
        spec & ~modeMask
    }

    static func exactly(_ size: Int32) -> Int32 {
        (size & ~modeMask) | exactlyMode
    }
}

/// `MotionEvent.getAction()` values this file reads. 本檔讀取的 `MotionEvent.getAction()` 值。
private enum MotionAction {
    static let down: Int32 = 0
    static let up: Int32 = 1
}
