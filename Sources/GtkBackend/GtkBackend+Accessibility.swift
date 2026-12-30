import CGtk
import Gtk
import GtkCHelpers
import SwiftCrossUI

extension GtkBackend: BackendFeatures.Accessibility {
    /// `GTK_ACCESSIBLE_PROPERTY_LABEL`, which is what an assistive technology
    /// announces for the widget.
    ///
    /// 螢幕閱讀器為這個 widget 所唸出的東西,對應 `GTK_ACCESSIBLE_PROPERTY_LABEL`。
    ///
    /// **On a button, the content goes out of the accessibility tree while a
    /// label is set.** Measured 2026-09-17 with an external AT-SPI dump of P69
    /// on WSLg: `button 'Close' -> panel -> panel -> label 'X'`. The label
    /// property named the button correctly and the visible "X" was still a
    /// node underneath it, so a screen reader walking the tree would reach
    /// both. AT-SPI has no "not important" filter to hide it the way Android's
    /// compressed tree does. AppKit resolves the same case by giving the button
    /// no accessibility children.
    ///
    /// Only for the BUTTON role, and only while a label is set. An unlabelled
    /// button's name is computed from that very content -- P69's `Delete` and
    /// `Volume` are named that way -- so hiding it unconditionally would leave
    /// them nameless. And `.accessibilityLabel` on a container must not hide
    /// the controls inside it.
    ///
    /// **在按鈕上,只要設了標籤,內容就離開無障礙樹。** 2026-09-17 以 WSLg 上 P69 的外部 AT-SPI dump
    /// 量到:`button 'Close' -> panel -> panel -> label 'X'`。label 屬性正確地為按鈕命名,而看得見的
    /// 「X」仍是它底下的一個節點,因此走訪樹的螢幕閱讀器兩者都會抵達。AT-SPI 沒有 Android 壓縮樹那種
    /// 「不重要」過濾可以藏掉它。AppKit 處理同一情形的方式,是讓按鈕沒有無障礙子節點。
    ///
    /// 只針對 BUTTON 角色,且只在設了標籤時。未設標籤的按鈕,名稱正是從這些內容算出來的——P69 的
    /// `Delete` 與 `Volume` 就是如此——無條件隱藏會讓它們沒有名字。而加在容器上的 `.accessibilityLabel`
    /// 不應該把容器裡的控制項藏起來。
    public func setAccessibilityLabel(ofWidget widget: Widget, to label: String?) {
        let widget = accessibilityTarget(of: widget)
        guard keep(label, as: .label, of: widget) else { return }
        updateStringProperty(of: widget, GTK_ACCESSIBLE_PROPERTY_LABEL, to: label)
        #if os(Windows)
            // **AccessKit names a label from its value, not its label.** Its
            // Windows adapter takes UIA's Name from the value for Role::Label
            // (accesskit_windows 0.29 `name()` -> `label_comes_from_value`), and a
            // GtkLabel's value is the text GTK attaches as runs, so
            // `.accessibilityLabel("Half past twelve")` on Text("12:30") read
            // `name='12:30'` (P69, 2026-09-19, todo-Gtk.md). An explicit value wins
            // over the runs (accesskit_consumer `write_value`), and GTK maps
            // VALUE_TEXT to it, so the label is given as the value too. The node stays
            // a UIA Text control, as it should; a different role, or a wrapper,
            // would make it a Group. Windows only: AT-SPI reads the label already.
            // Setting both a label and an accessibilityValue on one Text makes the
            // later of the two the Name here.
            // **AccessKit 以 label 節點的值命名，而不是它的 label。** 它的 Windows adapter 對 Role::Label 取值作為 UIA 的
            // Name(accesskit_windows 0.29 的 `name()` -> `label_comes_from_value`),而 GtkLabel 的值就是 GTK 掛上的文字
            // run,所以 Text("12:30") 上的 `.accessibilityLabel("Half past twelve")` 讀到 `name='12:30'`(P69,2026-09-19,
            // todo-Gtk.md)。明確設定的值優先於 run(accesskit_consumer 的 `write_value`),而 GTK 把 VALUE_TEXT 對應到它，
            // 因此也把標籤設為值。節點仍是 UIA 的 Text 控制項，本該如此；換 role 或包一層都會讓它變成 Group。僅限 Windows:
            // AT-SPI 本來就讀得到標籤。同一個 Text 同時設標籤與 accessibilityValue 時，後設的那個成為此處的 Name。
            if widget is CustomLabel {
                updateStringProperty(of: widget, GTK_ACCESSIBLE_PROPERTY_VALUE_TEXT, to: label)
            }
        #endif
        guard gtk_accessible_get_accessible_role(accessible(widget)) == GTK_ACCESSIBLE_ROLE_BUTTON
        else { return }
        var child = gtk_widget_get_first_child(widget.widgetPointer)
        while let current = child {
            Self.setHides(current, label != nil, because: Self.hiddenByLabelKey)
            child = gtk_widget_get_next_sibling(current)
        }
    }

    /// `GTK_ACCESSIBLE_PROPERTY_DESCRIPTION`, the supplementary text.
    /// 補充說明文字,對應 `GTK_ACCESSIBLE_PROPERTY_DESCRIPTION`。
    public func setAccessibilityHint(ofWidget widget: Widget, to hint: String?) {
        let widget = accessibilityTarget(of: widget)
        guard keep(hint, as: .hint, of: widget) else { return }
        updateStringProperty(of: widget, GTK_ACCESSIBLE_PROPERTY_DESCRIPTION, to: hint)
    }

    /// The current value, as `GTK_ACCESSIBLE_PROPERTY_VALUE_TEXT`.
    ///
    /// **`VALUE_TEXT`, not `DESCRIPTION`.** GTK has a numeric value trio --
    /// `VALUE_NOW`, `VALUE_MIN`, `VALUE_MAX` -- for things like sliders, and
    /// `VALUE_TEXT` is the string form for everything else. Putting a value into
    /// the description instead would announce it in the wrong place and would
    /// not update as a value.
    ///
    /// 目前的值,以 `GTK_ACCESSIBLE_PROPERTY_VALUE_TEXT` 表示。
    ///
    /// **用 `VALUE_TEXT`,不是 `DESCRIPTION`。** GTK 有一組數值三元組——`VALUE_NOW`、`VALUE_MIN`、
    /// `VALUE_MAX`——供 slider 之類使用,而 `VALUE_TEXT` 是其餘一切的字串形式。若改把值塞進 description,
    /// 它會在錯誤的位置被播報,而且不會以「值」的方式更新。
    public func setAccessibilityValue(ofWidget widget: Widget, to value: String?) {
        let widget = accessibilityTarget(of: widget)
        guard keep(value, as: .value, of: widget) else { return }
        updateStringProperty(of: widget, GTK_ACCESSIBLE_PROPERTY_VALUE_TEXT, to: value)
    }

    /// `GTK_ACCESSIBLE_STATE_HIDDEN`: present in the widget tree, absent from
    /// the accessibility one.
    ///
    /// 出現在 widget 樹中、但不出現在無障礙樹中,對應 `GTK_ACCESSIBLE_STATE_HIDDEN`。
    public func setAccessibilityHidden(ofWidget widget: Widget, to hidden: Bool) {
        // `scui_gtype_boolean()`, not `G_TYPE_BOOLEAN`. The G_TYPE_* names are
        // macros and Swift cannot see them, which is why `scui_gtype_string()`
        // already existed for the drop target -- this adds the boolean beside
        // it rather than inventing a second mechanism.
        // 用 `scui_gtype_boolean()`,不是 `G_TYPE_BOOLEAN`。G_TYPE_* 這組名稱是巨集,Swift 看不到,
        // 而那正是 drop target 早已有 `scui_gtype_string()` 的原因——此處是在它旁邊補上 boolean,
        // 而不是另外發明第二套機制。
        let widget = accessibilityTarget(of: widget)
        // The reason stays on the widget: an element around it may hide it as well, and GTK forgets the state on mapping.
        // 原因保存在 widget 上：外層的元素也可能隱藏它，而且 GTK 在 map 時會忘掉這個狀態。
        Self.setHides(
            widget.widgetPointer, hidden, because: GtkAccessibleItem.hiddenKey
        )
        GtkAccessibilityElement.contentChanged(in: widget.widgetPointer)
    }

    /// GtkAccessible has no identifier property. GTK's AT-SPI bridge reports a
    /// widget's buildable id as AccessibleId, and GtkBuilder keeps that id as the
    /// "gtk-builder-id" object data, so the identifier goes there; it is also the
    /// widget's name, which GTK Inspector shows and CSS can select.
    /// GtkAccessible 沒有識別碼屬性。GTK 的 AT-SPI 橋接把 widget 的 buildable id 回報為 AccessibleId,而 GtkBuilder
    /// 把那個 id 存成 "gtk-builder-id" 物件資料，所以識別碼放在那裡;它也是 widget 的名稱,GTK Inspector 會顯示，CSS
    /// 也能選取。
    public func setAccessibilityIdentifier(ofWidget widget: Widget, to identifier: String?) {
        let object = UnsafeMutableRawPointer(widget.widgetPointer).assumingMemoryBound(to: CGtk.GObject.self)
        if let identifier {
            g_object_set_data_full(object, "gtk-builder-id", g_strdup(identifier), { g_free($0) })
            gtk_widget_set_name(widget.widgetPointer, identifier)
        } else {
            g_object_set_data(object, "gtk-builder-id", nil)
            gtk_widget_set_name(widget.widgetPointer, nil)
        }
    }

    private static let hiddenByLabelKey = "scui-accessibility-label-hides"
    private static let followsMappingKey = "scui-accessibility-follows-mapping"

    /// **`gtk_widget_map` ends by setting HIDDEN to false itself** (`gtkwidget.c`, 4.14 and 4.24), after the "map" signal,
    /// so a widget hidden before its window opened was back in the AT-SPI tree once shown (P161 on Ubuntu 24.04,
    /// 2026-12-29). The state is given again from an idle callback after each mapping.
    /// **`gtk_widget_map` 在最後會自行把 HIDDEN 設為 false**(`gtkwidget.c`,4.14 與 4.24),且在 "map" 訊號之後，因此在視窗開啟前就隱藏的 widget
    /// 顯示後又回到 AT-SPI 樹中(P161 於 Ubuntu 24.04,2026-12-29)。每次 map 之後會在 idle callback 中再給一次這個狀態。
    private static func followMapping(of widget: GtkWidgetPointer) {
        guard g_object_get_data(widget.object, followsMappingKey) == nil else { return }
        g_object_set_data(widget.object, followsMappingKey, UnsafeMutableRawPointer(bitPattern: 1))
        let mapped: @convention(c) (gpointer?, gpointer?) -> Void = { widget, _ in
            guard let widget else { return }
            g_idle_add_full(
                G_PRIORITY_HIGH,
                { widget in
                    MainActor.assumeIsolated {
                        if let widget { GtkBackend.setHiddenState(of: widget.assumingMemoryBound(to: GtkWidget.self)) }
                    }
                    return 0
                },
                g_object_ref(widget),
                { widget in if let widget { g_object_unref(widget) } }
            )
        }
        g_signal_connect_data(
            widget.object, "map", unsafeBitCast(mapped, to: GCallback.self), nil, nil, GConnectFlags(rawValue: 0)
        )
    }

    private static func setHiddenState(of widget: GtkWidgetPointer) {
        let hidden = [GtkAccessibleItem.hiddenKey, hiddenByElementKey, hiddenByLabelKey].contains {
            g_object_get_data(widget.object, $0) != nil
        }
        var state = GTK_ACCESSIBLE_STATE_HIDDEN
        var value = GValue()
        g_value_init(&value, scui_gtype_boolean())
        g_value_set_boolean(&value, hidden ? 1 : 0)
        defer { g_value_unset(&value) }
        gtk_accessible_update_state_value(OpaquePointer(widget), 1, &state, &value)
    }

    /// Sets one string-valued accessible property, or clears it with `nil`.
    ///
    /// **`gtk_accessible_update_property` is VARIADIC and Swift cannot call it.**
    /// The `_value` variant takes counted arrays instead and is the callable
    /// path -- the same escape hatch GLib provides throughout. Checked in
    /// `gtkaccessible.h` rather than assumed: both `update_property` and
    /// `update_state` have one, right below the variadic they mirror.
    ///
    /// A `nil` clears the property by resetting it, which is what removes a
    /// label rather than leaving a stale one being announced.
    ///
    /// 設定一個字串型的 accessible property;傳 `nil` 則清除它。
    ///
    /// **`gtk_accessible_update_property` 是可變參數函式,Swift 呼叫不了它。** `_value` 變體改收
    /// 帶計數的陣列,那才是可呼叫的路徑——與 GLib 一貫提供的逃生口相同。此處是**查** `gtkaccessible.h`
    /// 得知的、不是假設的:`update_property` 與 `update_state` 各有一個,就在它們所對應的可變參數版下方。
    ///
    /// 傳入 `nil` 會以重設的方式清除該屬性,而那正是「移除標籤」的做法——而不是留下一個過期的標籤
    /// 繼續被唸出來。
    private func updateStringProperty(
        of widget: Widget,
        _ property: GtkAccessibleProperty,
        to text: String?
    ) {
        Self.setAccessible(widget.widgetPointer, property, to: text)
    }

    static func setAccessible(_ widget: GtkWidgetPointer, _ property: GtkAccessibleProperty, to text: String?) {
        let target = OpaquePointer(widget)
        guard let text else {
            gtk_accessible_reset_property(target, property)
            return
        }
        var property = property
        var value = GValue()
        g_value_init(&value, scui_gtype_string())
        text.withCString { g_value_set_string(&value, $0) }
        defer { g_value_unset(&value) }
        gtk_accessible_update_property_value(target, 1, &property, &value)
    }

    /// Keeps `text` where `GtkAccessibleItem` reads it, since GTK does not give it back, and tells the element around it.
    /// `false` when `widget` is an element itself, which then has told GTK already.
    /// 把 `text` 存放在 `GtkAccessibleItem` 讀取之處(GTK 不會交回它),並告知外層的元素。`widget` 本身就是元素時回傳 `false`,此時它已經告訴 GTK 了。
    private func keep(_ text: String?, as key: GtkAccessibleItem.Text, of widget: Widget) -> Bool {
        GtkAccessibleItem.set(key, of: widget.widgetPointer, to: text)
        GtkAccessibilityElement.contentChanged(in: widget.widgetPointer)
        return GtkAccessibilityElement.of(widget.widgetPointer) == nil
    }

    private static let hiddenByElementKey = "scui-accessibility-element-hides"

    /// An element that stands for `child` takes it out of the tree, whatever `accessibilityHidden(_:)` says about it.
    /// 代表 `child` 的元素把它移出樹，不論 `accessibilityHidden(_:)` 對它怎麼說。
    static func setElementHides(_ child: GtkWidgetPointer, _ hides: Bool) { setHides(child, hides, because: hiddenByElementKey) }

    private static func setHides(_ widget: GtkWidgetPointer, _ hides: Bool, because key: String) {
        guard hides != (g_object_get_data(widget.object, key) != nil) else { return }
        g_object_set_data(widget.object, key, hides ? UnsafeMutableRawPointer(bitPattern: 1) : nil)
        if hides { followMapping(of: widget) }
        setHiddenState(of: widget)
    }
    /// Every `GtkWidget` implements `GtkAccessible`, so this is the same pointer
    /// widened -- the cast every hand-written binding in this tree makes.
    /// 每一個 `GtkWidget` 都實作了 `GtkAccessible`,因此這只是同一個指標的放寬——與本樹每一份
    /// 手寫綁定所做的轉型相同。
    /// `OpaquePointer`, because `GtkAccessible` is an INTERFACE and the importer
    /// gives interfaces no Swift type -- the same split `ListView` ran into,
    /// where `GtkWindow` is a struct and `GtkSelectionModel` is not. Read off
    /// the compiler rather than assumed from the neighbouring file.
    /// 使用 `OpaquePointer`,因為 `GtkAccessible` 是一個**介面**,而匯入器不會為介面產生 Swift 型別
    /// ——這與 `ListView` 遇到的分裂相同:`GtkWindow` 是 struct,而 `GtkSelectionModel` 不是。
    /// 此處的型別是**從編譯器讀來**的,不是從隔壁檔案推定的。
    private func accessible(_ widget: Widget) -> OpaquePointer {
        OpaquePointer(widget.widgetPointer)
    }
}
