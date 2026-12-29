import AppKit
@_spi(Backends) import SwiftCrossUI

/// The bar of the items placed at `.bottomBar`.
///
/// SwiftUI has no `.bottomBar` on macOS, and `NSToolbar` only goes under the title bar. Mac windows do carry a bar of
/// controls along the bottom edge, drawn by the app -- Finder's path and status bars, Xcode's debug bar -- so this is a
/// view: a row of borderless toolbar buttons on the title bar's material, with a menu for those that do not fit.
///
/// `.bottomBar` 項目所在的列。SwiftUI 在 macOS 上沒有 `.bottomBar`,`NSToolbar` 也只能位於標題列之下。但 Mac 的視窗確實會沿著
/// 底部放一條由 app 自己畫的控制列(Finder 的路徑列與狀態列、Xcode 的除錯列),所以這是一個 view:一排工具列按鈕，襯著標題列的材質，
/// 放不下的收進選單。
final class BottomBarView: NSVisualEffectView {
    static let height: CGFloat = 36
    private static let margin: CGFloat = 10
    private static let gap: CGFloat = 8
    private static let fixedSpace: CGFloat = 16

    private(set) var items: [ToolbarItem] = []
    private var buttons: [NSButton?] = []
    private let more = NSButton()
    private var overflow: [Int] = []

    init() {
        super.init(frame: .zero)
        material = .titlebar
        blendingMode = .withinWindow
        translatesAutoresizingMaskIntoConstraints = false
        style(more)
        more.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: "More")
        more.toolTip = "More"
        more.setAccessibilityLabel("More")
        more.target = self
        more.action = #selector(showOverflow)
        addSubview(more)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    private func style(_ button: NSButton) {
        button.setButtonType(.momentaryPushIn)
        button.bezelStyle = .texturedRounded
    }

    func setItems(_ newItems: [ToolbarItem]) {
        // `==` leaves the actions out, so they are taken over either way. `==` 不比較動作，因此兩種情況都會接收新的動作。
        let isSame = items == newItems
        items = newItems
        guard !isSame else { return }
        buttons.forEach { $0?.removeFromSuperview() }
        buttons = newItems.indices.map { index in
            let item = newItems[index]
            guard item.kind == .button else { return nil }
            let button = NSButton()
            style(button)
            if let image = item.nativeImage {
                button.image = image
                button.title = ""
                button.toolTip = item.label
                button.setAccessibilityLabel(item.label)
            } else {
                button.title = item.label
            }
            button.isEnabled = item.isEnabled
            button.tag = index
            button.target = self
            button.action = #selector(press(_:))
            addSubview(button)
            return button
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let widths = items.indices.map { index in
            if let button = buttons[index] { return Double(button.fittingSize.width + Self.gap) }
            return items[index].kind == .spacer(.fixed) ? Double(Self.fixedSpace) : 0
        }
        let available = Double(bounds.width - 2 * Self.margin + Self.gap)
        let shown = ToolbarOverflow.shown(
            items, widths: widths, available: available, moreWidth: Double(more.fittingSize.width + Self.gap)
        )
        overflow = items.indices.filter { !shown[$0] && buttons[$0] != nil }
        more.isHidden = overflow.isEmpty

        var used = overflow.isEmpty ? 0 : Double(more.fittingSize.width + Self.gap)
        var flexible = 0
        for index in items.indices where shown[index] {
            used += widths[index]
            if items[index].kind == .spacer(.flexible) { flexible += 1 }
        }
        let share = flexible > 0 ? max(0, available - used) / Double(flexible) : 0

        func place(_ button: NSButton, at x: CGFloat) {
            let size = button.fittingSize
            button.frame = NSRect(x: x, y: ((bounds.height - size.height) / 2).rounded(), width: size.width, height: size.height)
        }
        var x = Self.margin
        for index in items.indices {
            buttons[index]?.isHidden = !shown[index]
            guard shown[index] else { continue }
            if let button = buttons[index] { place(button, at: x.rounded()) }
            x += items[index].kind == .spacer(.flexible) ? CGFloat(share) : CGFloat(widths[index])
        }
        if !overflow.isEmpty {
            place(more, at: bounds.width - Self.margin - more.fittingSize.width)
        }
    }

    @objc private func press(_ sender: NSButton) {
        items[sender.tag].action()
    }

    @objc private func pressMenuItem(_ sender: NSMenuItem) {
        guard items.indices.contains(sender.tag) else { return }
        items[sender.tag].action()
    }

    @objc private func showOverflow() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for index in overflow {
            let item = NSMenuItem(title: items[index].label, action: #selector(pressMenuItem(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            item.isEnabled = items[index].isEnabled
            item.image = items[index].nativeImage
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: more.bounds.height + 4), in: more)
    }
}

extension ToolbarItem {
    /// The symbol, through the same table `Image(systemName:)` uses. 符號，走與 `Image(systemName:)` 相同的那張表。
    var nativeImage: NSImage? {
        guard let systemImage, let symbol = SystemSymbol.named(systemImage), !symbol.sfSymbol.isEmpty else {
            return nil
        }
        return NSImage(systemSymbolName: symbol.sfSymbol, accessibilityDescription: symbol.name)
    }
}

extension NSCustomWindow {
    /// The size SwiftCrossUI sees is the content's without this. SwiftCrossUI 看到的尺寸是內容扣掉這個高度。
    var bottomBarHeight: CGFloat {
        bottomBar == nil ? 0 : BottomBarView.height
    }

    /// Shows `items` along the bottom, or takes the bar away when there are none. The window grows by the bar, its top
    /// edge staying where it is, so the content keeps its size; in full screen the content gives way instead.
    /// 沿著底部顯示 `items`,沒有項目時移除該列。視窗隨之增高、上緣不動，因此內容維持尺寸；全螢幕時則由內容讓出空間。
    func setBottomBar(_ items: [ToolbarItem]) {
        guard items.isEmpty != (bottomBar == nil) else {
            bottomBar?.setItems(items)
            return
        }
        let change = items.isEmpty ? -BottomBarView.height : BottomBarView.height
        bottomBar?.removeFromSuperview()
        bottomBar = items.isEmpty ? nil : BottomBarView()
        bottomBar?.setItems(items)
        contentMinSize.height += change
        contentMaxSize.height += change
        if !styleMask.contains(.fullScreen) {
            var frame = frame
            frame.origin.y -= change
            frame.size.height += change
            setFrame(frame, display: false)
        } else {
            let content = contentRect(forFrameRect: self.frame)
            let size = SIMD2(Int(content.width), Int(content.height - bottomBarHeight))
            DispatchQueue.main.async { [weak self] in self?.customDelegate.resizeHandler?(size) }
        }
        installContent()
    }

    /// Makes `mainChild` the content view, or puts it above the bottom bar in one.
    /// 讓 `mainChild` 成為 content view,有底部列時則把它放進一個容器、位於底部列之上。
    func installContent() {
        guard let mainChild else { return }
        guard let bottomBar else {
            if contentView !== mainChild {
                mainChild.removeFromSuperview()
                contentView = mainChild
            }
            return
        }
        let container = AppKitHitTestingContainer()
        contentView = container
        mainChild.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(mainChild)
        container.addSubview(bottomBar)
        NSLayoutConstraint.activate([
            mainChild.topAnchor.constraint(equalTo: container.topAnchor),
            mainChild.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            bottomBar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            bottomBar.heightAnchor.constraint(equalToConstant: BottomBarView.height),
        ])
    }
}
