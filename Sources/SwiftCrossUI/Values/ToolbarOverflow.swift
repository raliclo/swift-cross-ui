/// Chooses what a toolbar shows when it is too narrow, for the platforms whose toolbar does not do it by itself.
/// 在工具列太窄時選出要顯示的項目，供工具列不會自行處理的平台使用。
@_spi(Backends)
public enum ToolbarOverflow {
    /// Whether each item stays in the bar; a button that does not belongs in the overflow menu, in the order given.
    ///
    /// Everything stays when everything fits. Otherwise the overflow button takes its room, and buttons leave until the
    /// rest fits: the lowest ``ToolbarItemVisibilityPriority`` first, and the last of those first. A fixed spacer left at
    /// an end, or beside another one, leaves too; it never goes in the menu.
    ///
    /// 每個項目是否留在列上；不留的按鈕屬於溢位選單，依給定的順序。全部放得下時全部留下。否則先扣掉溢位按鈕的空間，再讓按鈕離開直到
    /// 其餘放得下：優先度最低的先走，其中又以最後一個先走。剩在兩端、或緊鄰另一個間隔的固定間隔也離開；它不會進選單。
    ///
    /// - Parameters:
    ///   - items: The items of one bar, in order. 一條列上的項目，依序。
    ///   - widths: Their widths; what a flexible spacer needs at least is 0. 各自的寬度；彈性間隔至少需要 0。
    ///   - available: The room for them. 可用的空間。
    ///   - moreWidth: The overflow button's width. 溢位按鈕的寬度。
    public static func shown(
        _ items: [ToolbarItem],
        widths: [Double],
        available: Double,
        moreWidth: Double
    ) -> [Bool] {
        var shown = items.map { _ in true }
        func used() -> Double {
            zip(shown, widths).reduce(0) { $0 + ($1.0 ? $1.1 : 0) }
        }
        guard used() > available else { return shown }
        while used() + moreWidth > available {
            let candidates = items.indices.filter { shown[$0] && items[$0].kind == .button }
            guard let lowest = candidates.map({ items[$0].visibilityPriority }).min(),
                let next = candidates.last(where: { items[$0].visibilityPriority == lowest })
            else { break }
            shown[next] = false
            dropIdleSpacers(items, &shown)
        }
        return shown
    }

    private static func dropIdleSpacers(_ items: [ToolbarItem], _ shown: inout [Bool]) {
        var needsButton = true
        var lastSpacer: Int?
        for index in items.indices where shown[index] {
            switch items[index].kind {
                case .button:
                    needsButton = false
                    lastSpacer = nil
                case .spacer(.fixed):
                    if needsButton { shown[index] = false } else { lastSpacer = index }
                    needsButton = true
                case .spacer:
                    // A flexible spacer places what is around it even at an end. 彈性間隔即使在兩端仍決定旁邊項目的位置。
                    lastSpacer = nil
                    needsButton = true
            }
        }
        if let lastSpacer { shown[lastSpacer] = false }
    }
}
