import CGtk
import Foundation
import Gtk
@_spi(Backends) import SwiftCrossUI

typealias GtkWidgetPointer = UnsafeMutablePointer<GtkWidget>

/// What one GTK widget is to a screen reader. GTK keeps its own accessible properties write-only, so this is read from the
/// widgets themselves and from what the accessibility modifiers left on them.
///
/// Two readers: `GtkAccessibilityElement`, for what the app did not say about it, and the bridges to NSAccessibility and
/// UI Automation, which show the whole tree on a GTK built without AccessKit.
///
/// 一個 GTK widget 對螢幕閱讀器而言是什麼。GTK 自己的無障礙屬性只能寫入，因此從 widget 本身以及各個無障礙 modifier 留在它們身上的內容讀出。讀取者有二:
/// `GtkAccessibilityElement`(app 沒有說明的部分),以及通往 NSAccessibility 與 UI Automation 的橋接(GTK 建置時沒有 AccessKit 時，由它呈現整棵樹)。
@MainActor
struct GtkAccessibleItem {
    enum Role {
        case group, staticText, button, heading, link, searchField, textField, image, toggle, checkBox, tabBar, slider
        case comboBox, progress
    }

    /// Texts the modifiers set, kept on the widget. modifier 設定的文字，存放在 widget 上。
    enum Text: String {
        case label = "scui-accessibility-label"
        case hint = "scui-accessibility-hint"
        case value = "scui-accessibility-value"
        case identifier = "gtk-builder-id"
    }

    static let hiddenKey = "scui-accessibility-hidden"

    let widget: GtkWidgetPointer
    var role: Role
    var traits: AccessibilityTraits = []
    var label: String?
    var value: String?
    var isOn = false
    var element: GtkAccessibilityElement?
    /// Only for a group. 只有群組才有。
    var children: [GtkAccessibleItem] = []

    var hint: String? { Self.text(.hint, of: widget) ?? element?.sole?.hint }
    var identifier: String? { Self.text(.identifier, of: widget) }
    var isEnabled: Bool { gtk_widget_is_sensitive(widget) != 0 }

    // MARK: Actions / 動作

    var canPress: Bool {
        if let element { return element.canPress }
        return traits.contains(.isButton) || role == .toggle || role == .checkBox || role == .comboBox
    }

    /// False on a disabled widget: `gtk_widget_activate` runs a button all the same. 元件停用時回傳 false:`gtk_widget_activate` 仍會執行停用的按鈕。
    func press() -> Bool {
        guard isEnabled else { return false }
        if let element { return element.press() }
        return canPress && gtk_widget_activate(widget) != 0
    }

    /// Moves a slider by one step, or an adjustable element. 將滑桿或可調整的元素移動一步。
    var adjust: (@MainActor (AccessibilityAdjustmentDirection) -> Void)? {
        if let element { return element.adjust }
        guard role == .slider, Self.isA(widget, gtk_range_get_type()) else { return nil }
        let widget = widget
        return { direction in
            guard gtk_widget_is_sensitive(widget) != 0, let adjustment = gtk_range_get_adjustment(widget.range) else { return }
            let step = gtk_adjustment_get_step_increment(adjustment)
            let sign: Double = direction == .increment ? 1 : -1
            gtk_adjustment_set_value(adjustment, gtk_adjustment_get_value(adjustment) + sign * step)
        }
    }

    /// Named actions, in order: the app's, then the buttons a combined element stands for.
    /// 依序的具名動作：先是 app 的，再來是合併元素所代表的按鈕。
    var namedActions: [(name: String, perform: @MainActor () -> Void)] { element?.namedActions ?? [] }

    // MARK: Reading widgets / 讀取 widget

    static func isA(_ widget: GtkWidgetPointer, _ type: GType) -> Bool {
        g_type_check_instance_is_a(UnsafeMutableRawPointer(widget).assumingMemoryBound(to: GTypeInstance.self), type) != 0
    }

    static func text(_ key: Text, of widget: GtkWidgetPointer) -> String? {
        g_object_get_data(widget.object, key.rawValue).map { String(cString: $0.assumingMemoryBound(to: CChar.self)) }
    }

    static func set(_ key: Text, of widget: GtkWidgetPointer, to text: String?) {
        g_object_set_data_full(widget.object, key.rawValue, text.map { UnsafeMutableRawPointer(g_strdup($0)) }) { g_free($0) }
    }

    static func isHidden(_ widget: GtkWidgetPointer) -> Bool {
        gtk_widget_get_visible(widget) == 0 || g_object_get_data(widget.object, hiddenKey) != nil
    }

    static func children(of widget: GtkWidgetPointer) -> [GtkWidgetPointer] {
        var result: [GtkWidgetPointer] = []
        var child = gtk_widget_get_first_child(widget)
        while let current = child {
            if g_object_get_data(current.object, standInKey) == nil { result.append(current) }
            child = gtk_widget_get_next_sibling(current)
        }
        return result
    }

    /// The elements a screen reader finds at `widget`: itself, or those inside when it is only a container.
    /// 螢幕閱讀器在 `widget` 處找到的元素：它本身，或在它只是容器時為其內部的元素。
    static func tree(at widget: GtkWidgetPointer) -> [GtkAccessibleItem] {
        guard !isHidden(widget) else { return [] }
        if let element = GtkAccessibilityElement.of(widget) { return [element.item] }
        if let leaf = leaf(at: widget) { return [leaf] }
        let inside = children(of: widget).flatMap(tree(at:))
        guard let label = text(.label, of: widget), !inside.isEmpty else { return inside }
        return [GtkAccessibleItem(widget: widget, role: .group, label: label, children: inside)]
    }

    /// The same without groups: every element that is not a container. 同上但不含群組：每個不是容器的元素。
    static func leaves(at widget: GtkWidgetPointer) -> [GtkAccessibleItem] {
        func flat(_ item: GtkAccessibleItem) -> [GtkAccessibleItem] {
            item.role == .group && !item.children.isEmpty ? item.children.flatMap(flat) : [item]
        }
        return tree(at: widget).flatMap(flat)
    }

    /// The item for `widget` alone, for a bridge that kept its address. 單就 `widget` 而言的項目，供記住其位址的橋接使用。
    static func item(at widget: GtkWidgetPointer) -> GtkAccessibleItem? {
        tree(at: widget).first { $0.widget == widget }
    }

    private static func leaf(at widget: GtkWidgetPointer) -> GtkAccessibleItem? {
        let said = text(.label, of: widget)
        var item = GtkAccessibleItem(widget: widget, role: .staticText, label: said, value: text(.value, of: widget))
        if isA(widget, gtk_label_get_type()) {
            item.traits = .isStaticText
            item.label = said ?? gtk_label_get_text(OpaquePointer(widget)).map { String(cString: $0) }
            return item.label?.isEmpty == false ? item : nil
        }
        if isA(widget, gtk_switch_get_type()) {
            item.role = .toggle
            item.isOn = gtk_switch_get_active(OpaquePointer(widget)) != 0
        } else if isA(widget, gtk_check_button_get_type()) {
            item.role = .checkBox
            item.isOn = gtk_check_button_get_active(widget.cast()) != 0
            item.label = said ?? joinedText(in: widget)
        } else if isA(widget, gtk_toggle_button_get_type()) {
            item.role = .toggle
            item.isOn = gtk_toggle_button_get_active(widget.cast()) != 0
            item.label = said ?? joinedText(in: widget)
        } else if isA(widget, gtk_button_get_type()) || isA(widget, gtk_menu_button_get_type()) {
            item.role = .button
            item.traits = .isButton
            item.label = said ?? joinedText(in: widget) ?? titleButtonName(widget)
        } else if isA(widget, gtk_drop_down_get_type()) {
            item.role = .comboBox
            item.value = item.value ?? joinedText(in: widget)
        } else if isA(widget, gtk_password_entry_get_type()) {
            item.role = .textField
        } else if isA(widget, gtk_editable_get_type()) {
            item.role = isA(widget, gtk_search_entry_get_type()) ? .searchField : .textField
            item.value = item.value ?? gtk_editable_get_text(OpaquePointer(widget)).map { String(cString: $0) }
        } else if isA(widget, gtk_text_view_get_type()) {
            item.role = .textField
        } else if isA(widget, gtk_range_get_type()) {
            guard !isA(widget, gtk_scrollbar_get_type()) else { return nil }
            item.role = .slider
            item.value = item.value ?? "\(gtk_range_get_value(widget.range))"
        } else if isA(widget, gtk_progress_bar_get_type()) {
            item.role = .progress
            item.value = item.value ?? "\(Int(gtk_progress_bar_get_fraction(OpaquePointer(widget)) * 100))%"
        } else if isA(widget, gtk_picture_get_type()) || isA(widget, gtk_image_get_type()) {
            item.role = .image
            item.traits = .isImage
        } else {
            return nil
        }
        return item
    }

    /// GTK names the buttons of its title bar for its own bridges only. In GTK's words, in the user's language.
    /// GTK 只為自己的橋接命名其標題列的按鈕。這裡使用 GTK 的用詞與使用者的語言。
    private static func titleButtonName(_ widget: GtkWidgetPointer) -> String? {
        ["close": "Close", "minimize": "Minimize", "maximize": "Maximize"].first { gtk_widget_has_css_class(widget, $0.key) != 0 }
            .flatMap { g_dgettext("gtk40", $0.value).map { String(cString: $0) } }
    }

    private static func joinedText(in widget: GtkWidgetPointer) -> String? {
        let texts = children(of: widget).flatMap { child -> [String] in
            guard gtk_widget_get_visible(child) != 0 else { return [] }
            if isA(child, gtk_label_get_type()) {
                return gtk_label_get_text(OpaquePointer(child)).map { [String(cString: $0)] } ?? []
            }
            return joinedText(in: child).map { [$0] } ?? []
        }.filter { !$0.isEmpty }
        return texts.isEmpty ? nil : texts.joined(separator: " ")
    }
}

extension UnsafeMutablePointer where Pointee == GtkWidget {
    var object: UnsafeMutablePointer<CGtk.GObject> { cast() }
    fileprivate var range: UnsafeMutablePointer<GtkRange> { cast() }

    fileprivate func cast<T>() -> UnsafeMutablePointer<T> {
        UnsafeMutableRawPointer(self).assumingMemoryBound(to: T.self)
    }
}
