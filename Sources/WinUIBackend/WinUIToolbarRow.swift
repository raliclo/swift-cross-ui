import WinAppSDK
import WinUI
import WindowsFoundation
@_spi(Backends) import SwiftCrossUI

/// A row of toolbar buttons that shows what fits and keeps the rest in a flyout behind a "More" button.
///
/// `CommandBar` does this with `IsDynamicOverflowEnabled`, but it is not in the bindings (see ``CustomWindow/toolbar``),
/// so the row places its buttons itself: each at the left of one shared grid cell, by its margin, once it has a size.
///
/// 一排工具列按鈕，顯示放得下的，其餘收在「More」按鈕後的 flyout。`CommandBar` 以 `IsDynamicOverflowEnabled` 做到這件事，但它不在綁定中
/// (見 ``CustomWindow/toolbar``),所以由這一排自己放置按鈕：全部位於同一個 grid 儲存格的左側，得到尺寸後以 margin 定位。
final class WinUIToolbarRow: WinUI.Grid {
    private static let fixedSpace = 16.0

    private(set) var items: [ToolbarItem] = []
    /// One per item; `nil` for a spacer. 每個項目一個；間隔為 `nil`。
    private(set) var buttons: [CustomButton?] = []
    private var buttonWidths: [Double] = []
    private let more = CustomButton()
    private let menu = MenuFlyout()
    private var overflow: [Int] = []

    override init() {
        super.init()
        more.label.text = "\u{2026}"
        more.content = more.label
        more.horizontalAlignment = .right
        more.visibility = .collapsed
        more.flyout = menu
        try? AutomationProperties.setName(more, "More")
        try? ToolTipService.setToolTip(more, "More")
        children.append(more)
        sizeChanged.addHandler { [weak self] _, _ in
            self?.arrangeItems()
        }
    }

    /// Shows `newItems`. When only their actions differ from the last ones the buttons stay, so an open flyout does too.
    /// 顯示 `newItems`。若與上次只有動作不同，按鈕保留，打開中的 flyout 也因此保留。
    @MainActor func setItems(_ newItems: [ToolbarItem], makeButton: (ToolbarItem) -> CustomButton) {
        let isSame = items == newItems
        items = newItems
        guard !isSame else { return }
        children.clear()
        children.append(more)
        buttonWidths = newItems.map { _ in 0 }
        buttons = newItems.indices.map { index in
            guard newItems[index].kind == .button else { return nil }
            var item = newItems[index]
            item.action = { [weak self] in self?.press(index) }
            let button = makeButton(item)
            button.horizontalAlignment = .left
            button.loaded.addHandler { [weak self] _, _ in
                self?.arrangeItems()
            }
            children.append(button)
            return button
        }
        arrangeItems()
    }

    private func press(_ index: Int) {
        guard items.indices.contains(index) else { return }
        let action = items[index].action
        MainActor.assumeIsolated { action() }
    }

    /// The width `button` asks for, or 0 until its template is there. `button` 要求的寬度；樣板就緒之前為 0。
    private func naturalWidth(of button: CustomButton) -> Double {
        button.margin = Thickness(left: 0, top: 0, right: 0, bottom: 0)
        guard
            (try? button.measure(WindowsFoundation.Size(width: .infinity, height: .infinity))) != nil
        else { return 0 }
        return Double(button.desiredSize.width).rounded(.up)
    }

    private func arrangeItems() {
        for (index, button) in buttons.enumerated() where buttonWidths[index] == 0 {
            guard let button else { continue }
            // Before it is loaded a button has no template, and measures as its text without the padding.
            // 載入之前按鈕還沒有樣板，量到的只有文字，不含 padding。
            guard button.isLoaded else { return }
            buttonWidths[index] = naturalWidth(of: button)
            guard buttonWidths[index] > 0 else { return }
            button.width = buttonWidths[index]
        }
        let available = actualWidth
        guard available > 0 else { return }
        let widths = items.indices.map { index in
            items[index].kind == .spacer(.fixed) ? Self.fixedSpace : buttonWidths[index]
        }
        let moreWidth = 48.0
        more.width = moreWidth
        let shown = ToolbarOverflow.shown(items, widths: widths, available: available, moreWidth: moreWidth)
        let newOverflow = items.indices.filter { !shown[$0] && buttons[$0] != nil }

        var used = newOverflow.isEmpty ? 0 : moreWidth
        var flexible = 0
        for index in items.indices where shown[index] {
            used += widths[index]
            if items[index].kind == .spacer(.flexible) { flexible += 1 }
        }
        let share = flexible > 0 ? max(0, available - used) / Double(flexible) : 0
        var x = 0.0
        for index in items.indices {
            buttons[index]?.visibility = shown[index] ? .visible : .collapsed
            guard shown[index] else { continue }
            buttons[index]?.margin = Thickness(left: x, top: 0, right: 0, bottom: 0)
            x += items[index].kind == .spacer(.flexible) ? share : widths[index]
        }

        more.visibility = newOverflow.isEmpty ? .collapsed : .visible
        overflow = newOverflow
        menu.items.clear()
        for index in overflow {
            let item = MenuFlyoutItem()
            item.text = items[index].label
            item.isEnabled = items[index].isEnabled
            item.click.addHandler { [weak self] _, _ in
                self?.press(index)
            }
            menu.items.append(item)
        }
    }
}
