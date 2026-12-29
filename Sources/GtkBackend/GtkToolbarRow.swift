import CGtk
import Gtk
@_spi(Backends) import SwiftCrossUI

/// A row of toolbar items that shows what fits and keeps the rest in a menu. GTK has no such bar -- GtkHeaderBar and
/// GtkActionBar force their window to be as wide as their buttons -- but it lets a widget lay its children out itself:
/// `gtk_custom_layout_new`, whose minimum here is the menu button alone.
///
/// 一排工具列項目，顯示放得下的，其餘收進選單。GTK 沒有這種列:GtkHeaderBar 與 GtkActionBar 會強迫視窗至少與按鈕一樣寬;但它允許 widget 自己排列
/// 子元件:`gtk_custom_layout_new`,此處的最小寬度只有選單按鈕。
@MainActor
final class GtkToolbarRow {
    private static let spacing: Int32 = 6
    private static let fixedSpace: Int32 = 18
    private nonisolated(unsafe) static let key = "scui-toolbar-row"

    let widget: UnsafeMutablePointer<GtkWidget>
    private(set) var items: [ToolbarItem]
    /// One per item; `nil` for a spacer. 每個項目一個；間隔為 `nil`。
    private(set) var buttons: [Gtk.Button?] = []
    private let more: UnsafeMutablePointer<GtkWidget>
    private var menuButtons: [Gtk.Button] = []
    /// Which items were last shown. 最近一次顯示了哪些項目。
    private var shown: [Bool]
    /// Declared from the far edge inwards, as `gtk_header_bar_pack_end` orders them.
    /// 由遠端向內宣告，如同 `gtk_header_bar_pack_end` 的順序。
    private let isReversed: Bool
    private weak var window: Gtk.Window?

    init(
        _ items: [ToolbarItem],
        isReversed: Bool = false,
        window: Gtk.Window,
        makeButton: (ToolbarItem) -> Gtk.Button
    ) {
        self.items = items
        self.isReversed = isReversed
        self.window = window
        shown = items.map { _ in true }
        widget = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0)
        more = gtk_menu_button_new()
        buttons = items.indices.map { index in
            guard items[index].kind == .button else { return nil }
            var item = items[index]
            item.action = { [weak self] in self?.items[index].action() }
            let button = makeButton(item)
            gtk_box_append(widget.cast(), button.widgetPointer)
            // Connects the button's signals; see `Window.setHeaderBar`. 連接按鈕的 signal;見 `Window.setHeaderBar`。
            button.parentWidget = window
            return button
        }
        if items.contains(where: { $0.kind == .spacer(.flexible) }) {
            gtk_widget_set_hexpand(widget, 1)
        }

        gtk_menu_button_set_icon_name(OpaquePointer(more), "view-more-symbolic")
        gtk_widget_set_tooltip_text(more, "More")
        gtk_widget_set_child_visible(more, 0)
        gtk_box_append(widget.cast(), more)
        // The row lives as long as its widget, and with it the buttons' handlers.
        // 這個物件與它的 widget 同壽，按鈕的 handler 亦然。
        let row = Unmanaged.passRetained(self).toOpaque()
        g_object_set_data_full(UnsafeMutableRawPointer(widget).assumingMemoryBound(to: GObject.self), Self.key, row) {
            guard let pointer = $0 else { return }
            Unmanaged<GtkToolbarRow>.fromOpaque(pointer).release()
        }
        gtk_menu_button_set_create_popup_func(
            OpaquePointer(more),
            { _, data in
                guard let data else { return }
                let row = Unmanaged<GtkToolbarRow>.fromOpaque(data).takeUnretainedValue()
                MainActor.assumeIsolated { row.buildMenu() }
            },
            row,
            nil
        )
        gtk_widget_set_layout_manager(
            widget,
            gtk_custom_layout_new(
                { _ in GTK_SIZE_REQUEST_CONSTANT_SIZE },
                { widget, orientation, _, minimum, natural, minimumBaseline, naturalBaseline in
                    minimumBaseline?.pointee = -1
                    naturalBaseline?.pointee = -1
                    guard let widget else { return }
                    MainActor.assumeIsolated {
                        guard let row = GtkToolbarRow.of(widget) else { return }
                        let size = row.measure(orientation)
                        minimum?.pointee = size.minimum
                        natural?.pointee = size.natural
                    }
                },
                { widget, width, height, _ in
                    guard let widget else { return }
                    MainActor.assumeIsolated {
                        GtkToolbarRow.of(widget)?.allocate(width: width, height: height)
                    }
                }
            )
        )
    }

    private static func of(_ widget: UnsafeMutablePointer<GtkWidget>) -> GtkToolbarRow? {
        g_object_get_data(UnsafeMutableRawPointer(widget).assumingMemoryBound(to: GObject.self), key).map {
            Unmanaged<GtkToolbarRow>.fromOpaque($0).takeUnretainedValue()
        }
    }

    /// Takes over the actions of `newItems` when nothing else about them differs.
    /// 若 `newItems` 除了動作以外都沒有改變，就接收它們的動作。
    func takeActions(of newItems: [ToolbarItem]) -> Bool {
        guard items == newItems else { return false }
        items = newItems
        return true
    }

    private static func naturalSize(
        of widget: UnsafeMutablePointer<GtkWidget>,
        _ orientation: GtkOrientation
    ) -> Int32 {
        var minimum: Int32 = 0
        var natural: Int32 = 0
        gtk_widget_measure(widget, orientation, -1, &minimum, &natural, nil, nil)
        return natural
    }

    /// Each item's width with the gap after it. 每個項目的寬度，含其後的間距。
    private var widths: [Int32] {
        items.indices.map { index in
            if let button = buttons[index] {
                return Self.naturalSize(of: button.widgetPointer, GTK_ORIENTATION_HORIZONTAL) + Self.spacing
            }
            return items[index].kind == .spacer(.fixed) ? Self.fixedSpace : 0
        }
    }

    private func measure(_ orientation: GtkOrientation) -> (minimum: Int32, natural: Int32) {
        let moreSize = Self.naturalSize(of: more, orientation)
        guard orientation == GTK_ORIENTATION_HORIZONTAL else {
            let height = buttons.compactMap { $0 }.map { Self.naturalSize(of: $0.widgetPointer, orientation) }
                .reduce(moreSize, max)
            return (height, height)
        }
        let natural = max(0, widths.reduce(0, +) - Self.spacing)
        return (min(moreSize, natural), natural)
    }

    private func allocate(width: Int32, height: Int32) {
        let widths = widths
        let moreWidth = Self.naturalSize(of: more, GTK_ORIENTATION_HORIZONTAL)
        shown = ToolbarOverflow.shown(
            items,
            widths: widths.map(Double.init),
            available: Double(width + Self.spacing),
            moreWidth: Double(moreWidth + Self.spacing)
        )
        let overflows = items.indices.contains { !shown[$0] && buttons[$0] != nil }
        var used = overflows ? moreWidth + Self.spacing : 0
        var flexible: Int32 = 0
        for index in items.indices where shown[index] {
            used += widths[index]
            if items[index].kind == .spacer(.flexible) { flexible += 1 }
        }
        let rest = max(0, width + Self.spacing - used)
        let share = flexible > 0 ? rest / flexible : 0

        let isMirrored = gtk_widget_get_direction(widget) == GTK_TEXT_DIR_RTL
        func place(_ child: UnsafeMutablePointer<GtkWidget>, _ x: Int32, _ childWidth: Int32) {
            gtk_widget_set_child_visible(child, 1)
            var frame = GtkAllocation(
                x: isMirrored ? width - x - childWidth : x, y: 0, width: childWidth, height: height
            )
            gtk_widget_size_allocate(child, &frame, -1)
        }
        // A reversed row keeps to the far edge, beside the menu button. 反向的列靠向遠端，緊鄰選單按鈕。
        var x: Int32 = isReversed && flexible == 0 ? rest : 0
        for index in isReversed ? items.indices.reversed() : Array(items.indices) {
            guard shown[index] else {
                if let button = buttons[index] { gtk_widget_set_child_visible(button.widgetPointer, 0) }
                continue
            }
            if let button = buttons[index] {
                place(button.widgetPointer, x, widths[index] - Self.spacing)
            }
            x += items[index].kind == .spacer(.flexible) ? share : widths[index]
        }
        if overflows {
            place(more, width - moreWidth, moreWidth)
        } else {
            gtk_widget_set_child_visible(more, 0)
        }
    }

    /// Fills the menu with what is not in the row now. 以目前不在列上的項目填入選單。
    private func buildMenu() {
        guard let window else { return }
        let list = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0)!
        menuButtons = items.indices.filter { !shown[$0] && buttons[$0] != nil }.map { index in
            let button = Gtk.Button()
            button.label = items[index].label
            button.sensitive = items[index].isEnabled
            gtk_button_set_has_frame(button.widgetPointer.cast(), 0)
            if let label = gtk_button_get_child(button.widgetPointer.cast()) {
                gtk_widget_set_halign(label, GTK_ALIGN_START)
            }
            button.clicked = { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    gtk_menu_button_popdown(OpaquePointer(self.more))
                    self.items[index].action()
                }
            }
            gtk_box_append(list.cast(), button.widgetPointer)
            button.parentWidget = window
            return button
        }
        let popover = gtk_popover_new()!
        gtk_popover_set_child(UnsafeMutableRawPointer(popover).assumingMemoryBound(to: GtkPopover.self), list)
        gtk_menu_button_set_popover(OpaquePointer(more), popover)
    }
}
