import CGtk
import Foundation
import Gtk
import GtkCHelpers
@_spi(Backends) import SwiftCrossUI

/// Tab views as `GtkNotebook`, GTK's tabbed container.
///
/// `GtkStackSwitcher` is the other candidate; its tabs are a title or an icon,
/// not both, with a dot at most for a badge and no way to disable one.
///
/// 以 GTK 的分頁容器 `GtkNotebook` 實作 tab view。另一個候選是 `GtkStackSwitcher`,但其分頁只能是標題或圖示之一，徽章最多是一個點，而且無法停用某個分頁。
extension GtkBackend: BackendFeatures.TabViews {
    public func createTabView(content: Widget) -> Widget {
        GtkTabView(content: content)
    }

    public func updateTabView(
        _ tabView: Widget,
        items: [TabViewItem],
        environment: EnvironmentValues,
        onSelect: @escaping @MainActor (Int) -> Void,
        onChromeChange: @escaping @MainActor () -> Void
    ) {
        let tabView = tabView as! GtkTabView
        tabView.onSelect = onSelect
        tabView.setItems(items, environment: environment)
    }

    public func setSelectedTab(ofTabView tabView: Widget, to index: Int) {
        (tabView as! GtkTabView).select(index)
    }

    public func tabViewChrome(of tabView: Widget) -> TabViewChrome {
        let header = (tabView as! GtkTabView).notebook.headerSize
        return TabViewChrome(
            top: header.height,
            leading: 0,
            bottom: 0,
            trailing: 0,
            minimumWidth: header.width,
            idealWidth: header.width
        )
    }

    public func nativeTabBarState(of tabView: Widget) -> NativeTabBarState {
        (tabView as! GtkTabView).state
    }
}

/// A `GtkNotebook` whose selected page holds the content.
/// 由被選取頁面容納內容的 `GtkNotebook`。
final class GtkTabView: Fixed {
    let notebook = Notebook()
    private let content: Widget
    private var tabs: [GtkTabLabel] = []
    private var items: [TabViewItem] = []
    private var foreground: String?
    private var holder: Int?
    var onSelect: (@MainActor (Int) -> Void)?

    init(content: Widget) {
        self.content = content
        super.init()
        put(notebook, x: 0, y: 0)
        notebook.show()
        notebook.tabPressed = { [weak self] index in
            guard let self, self.items.indices.contains(index), self.items[index].isEnabled else {
                return
            }
            let onSelect = self.onSelect
            MainActor.assumeIsolated { onSelect?(index) }
        }
    }

    override func setSizeRequest(width: Int, height: Int) {
        super.setSizeRequest(width: width, height: height)
        notebook.setSizeRequest(width: width, height: height)
    }

    @MainActor
    func setItems(_ newItems: [TabViewItem], environment: EnvironmentValues) {
        let color = environment.suggestedForegroundColor.resolve(in: environment).gtkColor
        applyTint(environment)
        let newForeground = CSSProperty.rgba(color)
        guard newItems != items || newForeground != foreground else { return }
        items = newItems
        foreground = newForeground
        tabs = newItems.map { GtkTabLabel($0, environment: environment) }
        notebook.setTabs(tabs)
        if let holder, holder >= newItems.count {
            // Its page is gone; `select` puts the content in another.
            // 其頁面已不存在;`select` 會把內容放進另一頁。
            self.holder = nil
        }
    }

    /// The selected tab's marker in the tint, as GTK draws it in the accent.
    /// 以 tint 畫出被選取分頁的標記，如同 GTK 以強調色繪製。
    @MainActor
    private func applyTint(_ environment: EnvironmentValues) {
        guard environment.tint != nil || notebook.cssProviderScope == .display else { return }
        notebook.cssProviderScope = .display
        var rules = ""
        if let tint = environment.tint {
            let color = CSSProperty.rgba(tint.resolve(in: environment).gtkColor)
            rules = """
                .\(notebook.css.cssClass) > header > tabs > tab:checked {
                    box-shadow: inset 0 -3px \(color);
                    outline-color: \(color);
                }
                """
        }
        notebook.loadCSSText(from: notebook.css.stringRepresentation + "\n" + rules)
    }

    func select(_ index: Int) {
        guard notebook.pages.indices.contains(index) else { return }
        notebook.select(index)
        guard index != holder else { return }
        if let old = content.parentWidget as? Fixed {
            scui_release_focus_within(content.widgetPointer)
            old.remove(content)
        }
        notebook.pages[index].put(content, x: 0, y: 0)
        content.show()
        holder = index
    }

    var state: NativeTabBarState {
        NativeTabBarState(
            control: "GtkNotebook",
            items: tabs.map { tab in
                TabViewItem(
                    title: tab.title.label,
                    badge: tab.badge?.label,
                    isEnabled: tab.sensitive
                )
            },
            hasIcon: tabs.map(\.hasIcon),
            selectedIndex: notebook.currentPage
        )
    }
}

/// An icon, a title and a badge in a row. 排成一列的圖示、標題與徽章。
final class GtkTabLabel: Box {
    let title: Gtk.Label
    private(set) var badge: Gtk.Label?
    private(set) var hasIcon = false

    @MainActor
    init(_ item: TabViewItem, environment: EnvironmentValues) {
        title = Gtk.Label(string: item.title)
        super.init(gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 6))
        let color = environment.suggestedForegroundColor.resolve(in: environment).gtkColor

        if let icon = item.symbol.flatMap({ Self.icon($0, environment: environment) }) {
            icon.css.set(property: .foregroundColor(color))
            add(icon)
            icon.show()
            hasIcon = true
        }
        title.css.set(property: .foregroundColor(color))
        add(title)
        title.show()

        if let text = item.badge {
            let badge = Gtk.Label(string: text)
            badge.css.set(properties: [
                CSSProperty(key: "background-color", value: "#e01b24"),
                CSSProperty(key: "color", value: "#ffffff"),
                CSSProperty(key: "border-radius", value: "9px"),
                CSSProperty(key: "padding", value: "0 6px"),
                CSSProperty(key: "font-size", value: "smaller"),
                CSSProperty(key: "font-weight", value: "600"),
            ])
            gtk_widget_set_valign(badge.widgetPointer, GTK_ALIGN_CENTER)
            add(badge)
            badge.show()
            self.badge = badge
        }
        // Dimmed here as well: the colours above are explicit, so the theme's
        // insensitive colour does not reach the title.
        // 此處也要變淡：上方的顏色是明確指定的，主題的停用顏色不會套用到標題。
        gtk_widget_set_opacity(widgetPointer, item.isEnabled ? 1 : 0.4)
        sensitive = item.isEnabled
        show()
    }

    /// The SF Symbol on macOS, the icon theme's elsewhere; `nil` when neither has it.
    /// macOS 上為 SF Symbol,其他平台為 icon theme 的圖示；兩者都沒有時為 `nil`。
    @MainActor
    private static func icon(_ symbol: SystemSymbol, environment: EnvironmentValues) -> Widget? {
        let icon: Widget
        if let drawn = GtkBackend.sfSymbolTexture(for: symbol, in: environment) {
            let picture = Gtk.Picture()
            picture.takePaintable(drawn.texture)
            picture.setSizeRequest(width: drawn.size.x, height: drawn.size.y)
            icon = picture
        } else if let name = GtkBackend.availableIconName(for: symbol) {
            let image = Gtk.Image(iconName: name)
            image.pixelSize = 16
            icon = image
        } else {
            return nil
        }
        // Not stretched to the size of the row. 不拉伸到整列的大小。
        gtk_widget_set_halign(icon.widgetPointer, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(icon.widgetPointer, GTK_ALIGN_CENTER)
        return icon
    }
}
