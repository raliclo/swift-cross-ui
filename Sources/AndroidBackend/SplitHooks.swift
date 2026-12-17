import AndroidKit
import SwiftJava

/// `NavigationSplitView` on Android: a `SwiftViewGroup` that measures and lays out its two
/// children side by side. It was `SplitContainer.kt`, a bare ViewGroup, until 2026-12-17; the
/// geometry is the same, moved into Swift, and the measure and layout hooks replace that
/// ViewGroup's overrides.
///
/// Side by side, not a drawer. Android's own idiom for this on a phone is a navigation drawer that
/// slides over the content, and that is the wrong shape here for the same reason it was on iPhone:
/// the layout system asks `sidebarWidth(ofSplitView:)` and hands the remainder to the trailing
/// child, which is a statement about two columns that exist at once. A drawer would make that
/// width a lie whenever it was closed. `SlidingPaneLayout` was the other candidate and has the
/// same problem: it overlaps the panes below a width threshold, so the same app would report one
/// geometry and draw another.
///
/// The 30% is `PhoneSplitWidget`'s fraction, which is
/// `UISplitViewController.preferredPrimaryColumnWidthFraction`'s default, so the two phone
/// platforms in this repository put the divider in the same place and their screenshots compare.
///
/// The children are read back as child 0 (leading) and child 1 (trailing), not kept here: a
/// reference from this object would be a JNI global reference to a view whose parent holds it.
///
/// Android 上的 `NavigationSplitView`:一個把兩個子 view 並排量測、排版的 `SwiftViewGroup`。2026-12-17 之前它是
/// `SplitContainer.kt`(一個單純的 ViewGroup);幾何相同、移到 Swift,由 measure 與 layout hook 取代那個 ViewGroup
/// 的覆寫。採並排而非抽屜：版面系統詢問 `sidebarWidth(ofSplitView:)` 並把其餘寬度交給 trailing child,那是「兩欄同時
/// 存在」的陳述;抽屜關閉時那個寬度就成了謊言。`SlidingPaneLayout` 低於某個寬度閾值時會讓兩個面板重疊，同樣會回報一種
/// 幾何、畫出另一種。30% 是 `PhoneSplitWidget` 的比例(`UISplitViewController.preferredPrimaryColumnWidthFraction`
/// 的預設值),讓本倉庫兩個手機平台的分隔線在同一處、截圖可以對照。子 view 以第 0 個(leading)與第 1 個(trailing)
/// 讀回，不存在這裡：從這個物件指向它們的參照，會是指向「其父 view 持有這個物件」之 view 的 JNI 全域參照。
final class SplitHooks: SwiftViewGroupHooks {
    private static let preferredFraction: Float = 0.3

    let hooks: SwiftHooks = [.measure, .layout]

    private var minimumSidebarWidth: Int32 = 0
    private var maximumSidebarWidth: Int32 = .max
    private var resizeHandler: (() -> Void)?

    private var lastReportedWidth: Int32 = -1
    private var lastReportedHeight: Int32 = -1

    func setChildren(_ view: SwiftViewGroup, leading: AndroidKit.View, trailing: AndroidKit.View) {
        view.removeAllViews()
        view.addView(leading)
        view.addView(trailing)
    }

    func setResizeHandler(_ handler: (() -> Void)?) {
        resizeHandler = handler
    }

    func setSidebarWidthBounds(_ view: SwiftViewGroup, _ minimum: Int32, _ maximum: Int32) {
        minimumSidebarWidth = minimum
        maximumSidebarWidth = maximum
        view.requestLayout()
    }

    /// Asked for by the layout system before this view has ever been measured, so it cannot be a
    /// stored value.
    ///
    /// `layoutParams.width` first because that is the size SwiftCrossUI assigned and it is correct
    /// one pass earlier than `measuredWidth`. It is also where MATCH_PARENT (-1) and WRAP_CONTENT
    /// (-2) turn up, and those are sentinels rather than widths -- taking 30% of -1 is how a
    /// sidebar ends up nine pixels wide. See the note in CustomContainer.onMeasure, which is the
    /// same trap in the same layoutParams.
    ///
    /// 版面系統會在本 view 被量測之前就詢問它，因此它不能是一個已儲存的值。優先採用 `layoutParams.width`,因為那是
    /// SwiftCrossUI 所指派的尺寸，而且比 `measuredWidth` 早一個回合就已正確。它同時也是 MATCH_PARENT(-1)與
    /// WRAP_CONTENT(-2)出現的地方，那些是哨兵值、不是寬度——對 -1 取 30%,正是側欄最後只有九個像素寬的成因。見
    /// CustomContainer.onMeasure 的說明。
    func resolvedSidebarWidth(_ view: SwiftViewGroup) -> Int32 {
        let assigned = view.getLayoutParams()?.width ?? -1
        let available = assigned > 0 ? assigned : view.getMeasuredWidth()
        if available <= 0 {
            return minimumSidebarWidth
        }
        // Math.round(float): floor(x + 0.5). Math.round(float):floor(x + 0.5)。
        let preferred = Int32((Float(available) * Self.preferredFraction + 0.5).rounded(.down))
        return max(minimumSidebarWidth, min(maximumSidebarWidth, preferred))
    }

    func measure(_ view: SwiftViewGroup, widthSpec: Int32, heightSpec: Int32) {
        let layoutParams = view.getLayoutParams()
        let requestedWidth = layoutParams?.width ?? -1
        let requestedHeight = layoutParams?.height ?? -1
        let width = requestedWidth >= 0 ? requestedWidth : Self.specSize(widthSpec)
        let height = requestedHeight >= 0 ? requestedHeight : Self.specSize(heightSpec)
        view.setMeasured(width, height)

        let sidebar = min(resolvedSidebarWidth(view), width)
        let count = view.getChildCount()
        if count > 0 {
            Self.measureSplitChild(view.getChildAt(0), width: sidebar, height: height)
        }
        if count > 1 {
            Self.measureSplitChild(view.getChildAt(1), width: width - sidebar, height: height)
        }

        // Posted, not called. A resize handler runs SwiftCrossUI's layout, which
        // writes layoutParams and calls requestLayout; doing that inside
        // onMeasure is laying out during a layout pass, which Android answers by
        // dropping the request. `post` puts it after this traversal finishes.
        //
        // Only on a change of size, so a steady state produces no calls at all.
        // A handler that fired every pass would re-enter layout every pass.
        //
        // 用 post,而不是直接呼叫。resize handler 會執行 SwiftCrossUI 的版面計算，而後者會寫入
        // layoutParams 並呼叫 requestLayout;在 onMeasure 之中做那件事，就是在版面回合之中要求版面
        // ——Android 對此的回應是丟棄該請求。`post` 會把它排在本次走訪結束之後。
        //
        // 僅在尺寸改變時觸發，因此穩定狀態不會產生任何呼叫。一個每回合都觸發的 handler,會導致每回合
        // 都重新進入版面計算。
        if width != lastReportedWidth || height != lastReportedHeight {
            lastReportedWidth = width
            lastReportedHeight = height
            if let handler = resizeHandler {
                let callback = SwiftCallback { event, _ in
                    if event == .run {
                        handler()
                    }
                    return nil
                }
                _ = view.post(callback.as(Runnable.self))
            }
        }
    }

    func layout(_ view: SwiftViewGroup, changed: Bool, left: Int32, top: Int32, right: Int32, bottom: Int32) {
        let height = bottom - top
        let sidebar = min(resolvedSidebarWidth(view), right - left)
        let count = view.getChildCount()
        if count > 0 {
            view.getChildAt(0)?.layout(0, 0, sidebar, height)
        }
        if count > 1 {
            view.getChildAt(1)?.layout(sidebar, 0, right - left, height)
        }
    }

    private static func measureSplitChild(_ child: AndroidKit.View?, width: Int32, height: Int32) {
        guard let child else { return }
        let safeWidth = max(0, width)
        let safeHeight = max(0, height)
        if let params = child.getLayoutParams() {
            params.width = safeWidth
            params.height = safeHeight
        }
        child.measure(exactly(safeWidth), exactly(safeHeight))
    }

    /// `View.MeasureSpec.getSize`.
    private static func specSize(_ spec: Int32) -> Int32 {
        spec & 0x3FFF_FFFF
    }

    /// `View.MeasureSpec.makeMeasureSpec(size, EXACTLY)`.
    private static func exactly(_ size: Int32) -> Int32 {
        Int32(bitPattern: (UInt32(bitPattern: size) & 0x3FFF_FFFF) | 0x4000_0000)
    }
}
