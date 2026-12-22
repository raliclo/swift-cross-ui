import AppKit
@_spi(Backends) import SwiftCrossUI

// No conformance clause: `FullAppBackend` includes `BackendFeatures.TabViews`,
// and AppKitBackend declares itself a `FullAppBackend`.
// 不寫 conformance:`FullAppBackend` 已包含 `BackendFeatures.TabViews`,而 AppKitBackend 宣告自己是 `FullAppBackend`。
extension AppKitBackend {
    public func createTabView(content: Widget) -> Widget {
        AppKitTabView(content: content)
    }

    public func updateTabView(
        _ tabView: Widget,
        items: [TabViewItem],
        environment: EnvironmentValues,
        onSelect: @escaping @MainActor (Int) -> Void,
        onChromeChange: @escaping @MainActor () -> Void
    ) {
        let tabView = tabView as! AppKitTabView
        tabView.onSelect = onSelect
        tabView.appearance = environment.colorScheme.nsAppearance
        tabView.segments.selectedSegmentBezelColor =
            environment.tint?.resolve(in: environment).nsColor
        tabView.setItems(items)
    }

    public func setSelectedTab(ofTabView tabView: Widget, to index: Int) {
        (tabView as! AppKitTabView).select(index)
    }

    public func tabViewChrome(of tabView: Widget) -> TabViewChrome {
        (tabView as! AppKitTabView).chrome
    }

    public func nativeTabBarState(of tabView: Widget) -> NativeTabBarState {
        (tabView as! AppKitTabView).state
    }
}

/// An `NSTabView` whose tabs are an `NSSegmentedControl` of its own.
///
/// `NSTabView` draws its tabs with a segmented control too, but gives no way to
/// put an icon in one, to disable one, or to colour the selected one: on macOS 27
/// `NSTabViewItem.drawLabel(_:in:)` is not called, only `sizeOfLabel(_:)`. So this
/// is the arrangement of `NSTabViewController`'s `.segmentedControlOnTop`: a
/// tabless `NSTabView`, which draws the box, under a segmented control. The
/// control sits where `NSTabView` puts its own, and the content where
/// `NSTabView.contentRect` says.
///
/// A badge is a red capsule over the end of its segment, which is widened to make
/// room: `NSSegmentedControl` has no badge.
///
/// 一個分頁為獨立 `NSSegmentedControl` 的 `NSTabView`。`NSTabView` 同樣以分段控制項繪製分頁，但沒有辦法放圖示、停用某個分頁，或為選取的
/// 分頁上色:macOS 27 上 `NSTabViewItem.drawLabel(_:in:)` 不會被呼叫，只有 `sizeOfLabel(_:)` 會。所以採用 `NSTabViewController` 的
/// `.segmentedControlOnTop` 的配置：分段控制項之下是沒有分頁的 `NSTabView`,由它畫出方框。控制項位於 `NSTabView` 放置自己控制項之處，
/// 內容位於 `NSTabView.contentRect` 所示之處。徽章是蓋在分段尾端的紅色膠囊，該分段會加寬以騰出空間，因為 `NSSegmentedControl` 沒有徽章。
final class AppKitTabView: NSView {
    let segments = NSSegmentedControl()
    private let box = NSTabView()
    private let content: NSView
    private var badges: [Int: AppKitTabBadge] = [:]
    private(set) var items: [TabViewItem] = []
    private var selectedIndex = -1
    var onSelect: (@MainActor (Int) -> Void)?

    private static let badgeGap: CGFloat = 4

    /// Where `NSTabView` puts its own tabs and content, asked of a real one.
    /// `NSTabView` 放置其自己的分頁與內容之處，由一個真正的 `NSTabView` 回答。
    private static let reference: (content: NSEdgeInsets, tabsMidY: CGFloat) = {
        let size = NSSize(width: 400, height: 300)
        let tabView = NSTabView(frame: NSRect(origin: .zero, size: size))
        let item = NSTabViewItem()
        item.label = "Tab"
        tabView.addTabViewItem(item)
        tabView.layoutSubtreeIfNeeded()
        let content = tabView.contentRect
        let insets = NSEdgeInsets(
            top: content.minY,
            left: content.minX,
            bottom: size.height - content.maxY,
            right: size.width - content.maxX
        )
        return (insets, (insets.top / 2).rounded(.down))
    }()

    override var isFlipped: Bool { true }

    init(content: NSView) {
        self.content = content
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false

        box.tabViewType = .noTabsBezelBorder
        addSubview(box)

        segments.trackingMode = .selectOne
        segments.target = self
        segments.action = #selector(segmentChosen)
        addSubview(segments)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used for this view")
    }

    var chrome: TabViewChrome {
        let insets = Self.reference.content
        // Room for the control even where it is taller than NSTabView's own.
        // 即使控制項比 NSTabView 自己的高，也留有空間。
        let controlBottom = Self.reference.tabsMidY + segments.intrinsicContentSize.height / 2
        return TabViewChrome(
            top: Int(max(insets.top, controlBottom + 4).rounded(.up)),
            leading: Int(insets.left.rounded(.up)),
            bottom: Int(insets.bottom.rounded(.up)),
            trailing: Int(insets.right.rounded(.up)),
            minimumWidth: Int(
                (segments.intrinsicContentSize.width + insets.left + insets.right).rounded(.up)
            )
        )
    }

    func setItems(_ newItems: [TabViewItem]) {
        guard newItems != items else { return }
        items = newItems

        while box.numberOfTabViewItems > newItems.count {
            box.removeTabViewItem(box.tabViewItem(at: box.numberOfTabViewItems - 1))
        }
        while box.numberOfTabViewItems < newItems.count {
            let item = NSTabViewItem()
            item.view = NSView()
            box.addTabViewItem(item)
        }

        segments.segmentCount = newItems.count
        badges.values.forEach { $0.removeFromSuperview() }
        badges = [:]
        let font = segments.font ?? .systemFont(ofSize: NSFont.systemFontSize)
        for (index, item) in newItems.enumerated() {
            box.tabViewItem(at: index).label = item.title
            segments.setLabel(item.title, forSegment: index)
            segments.setEnabled(item.isEnabled, forSegment: index)
            let icon = item.symbol.flatMap { symbol in
                NSImage(systemSymbolName: symbol.sfSymbol, accessibilityDescription: symbol.name)
            }
            segments.setImage(icon, forSegment: index)

            var width = (item.title as NSString).size(withAttributes: [.font: font]).width + 24
            if let icon {
                width += icon.size.width + 6
            }
            if let text = item.badge {
                let badge = AppKitTabBadge(text: text)
                badges[index] = badge
                addSubview(badge)
                // The label is centred in its segment, so the room is made on
                // both sides of it. 標籤在分段中置中，因此兩側都要騰出空間。
                width += 2 * (badge.frame.width + Self.badgeGap)
            }
            segments.setWidth(width.rounded(.up), forSegment: index)
        }
        if newItems.indices.contains(selectedIndex) {
            segments.selectedSegment = selectedIndex
        } else {
            selectedIndex = -1
        }
        needsLayout = true
    }

    func select(_ index: Int) {
        guard items.indices.contains(index) else { return }
        segments.selectedSegment = index
        guard index != selectedIndex || content.superview == nil else { return }
        selectedIndex = index
        box.selectTabViewItem(at: index)
        guard let page = box.tabViewItem(at: index).view else { return }
        content.removeFromSuperview()
        page.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: page.topAnchor),
            content.leftAnchor.constraint(equalTo: page.leftAnchor),
        ])
    }

    @objc private func segmentChosen() {
        let index = segments.selectedSegment
        // The selection is the framework's to change; the control follows it in
        // `select(_:)`, or stays when the binding refuses.
        // 選取狀態由框架改變；控制項在 `select(_:)` 中跟隨，或在 binding 不接受時維持原狀。
        segments.selectedSegment = selectedIndex
        if index != selectedIndex {
            onSelect?(index)
        }
    }

    override func layout() {
        super.layout()
        let middle = Self.reference.tabsMidY
        box.frame = NSRect(x: 0, y: middle, width: bounds.width, height: bounds.height - middle)
        // The content starts where `chrome` says, not where the shorter box does.
        // 內容從 `chrome` 所示之處開始，而不是較矮方框的起點。
        let chrome = chrome
        for index in 0..<box.numberOfTabViewItems {
            box.tabViewItem(at: index).view?.frame = box.convert(
                NSRect(
                    x: CGFloat(chrome.leading),
                    y: CGFloat(chrome.top),
                    width: bounds.width - CGFloat(chrome.leading + chrome.trailing),
                    height: bounds.height - CGFloat(chrome.top + chrome.bottom)
                ),
                from: self
            )
        }

        let size = segments.intrinsicContentSize
        segments.frame = NSRect(
            x: ((bounds.width - size.width) / 2).rounded(),
            y: (middle - size.height / 2).rounded(),
            width: size.width,
            height: size.height
        )
        // The control's width is its segments' and an even share of its borders.
        // 控制項的寬度等於各分段的寬度加上平均分配的框線。
        let widths = items.indices.map { segments.width(forSegment: $0) }
        let border = items.isEmpty
            ? 0 : (size.width - widths.reduce(0, +)) / CGFloat(items.count)
        var x = segments.frame.minX
        for index in items.indices {
            let end = x + widths[index] + border
            if let badge = badges[index] {
                badge.setFrameOrigin(
                    NSPoint(
                        x: (end - 10 - badge.frame.width).rounded(),
                        y: (middle - badge.frame.height / 2).rounded()
                    )
                )
            }
            x = end
        }
    }

    var state: NativeTabBarState {
        NativeTabBarState(
            control: "NSSegmentedControl",
            items: (0..<segments.segmentCount).map { index in
                TabViewItem(
                    title: segments.label(forSegment: index) ?? "",
                    badge: badges[index]?.text,
                    isEnabled: segments.isEnabled(forSegment: index)
                )
            },
            hasIcon: (0..<segments.segmentCount).map { segments.image(forSegment: $0) != nil },
            selectedIndex: segments.selectedSegment < 0 ? nil : segments.selectedSegment
        )
    }
}

/// White text on a red capsule, as a dock tile's badge; clicks pass through it.
/// 紅色膠囊上的白字，與 dock 圖示的徽章相同；點按會穿過它。
final class AppKitTabBadge: NSView {
    private let label: NSTextField
    var text: String { label.stringValue }

    init(text: String) {
        label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize - 1, weight: .semibold)
        label.textColor = .white
        label.sizeToFit()
        let height = label.frame.height + 1
        let width = max(label.frame.width + 6, height)
        super.init(frame: NSRect(x: 0, y: 0, width: width.rounded(.up), height: height.rounded(.up)))
        wantsLayer = true
        layer?.cornerRadius = frame.height / 2
        label.frame.origin = NSPoint(
            x: (frame.width - label.frame.width) / 2,
            y: (frame.height - label.frame.height) / 2
        )
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used for this view")
    }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.systemRed.cgColor
    }

    override var wantsUpdateLayer: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}
