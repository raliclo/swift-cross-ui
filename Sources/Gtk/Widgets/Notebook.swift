import CGtk

/// `GtkNotebook`: tabs along the top and one page below them.
///
/// The tabs are widgets the caller makes. A press on a tab does not switch the
/// page: ``tabPressed`` is told, and the owner calls ``select(_:)``, so a page
/// can be refused.
///
/// `GtkNotebook`:上方一列分頁，下方一個頁面。分頁由呼叫端建立的 widget 組成。按下分頁不會切換頁面：而是通知 ``tabPressed``,由擁有者呼叫
/// ``select(_:)``,因此可以拒絕切換。
public final class Notebook: Widget {
    public private(set) var pages: [Fixed] = []
    private var labels: [Widget] = []
    /// Called with a page's index when the user picks its tab.
    /// 使用者選擇某頁的分頁時，以其索引呼叫。
    public var tabPressed: ((Int) -> Void)?
    private var isSwitching = false

    public convenience init() {
        self.init(gtk_notebook_new())
        // Only the header is its own; the frame around the pages is left out.
        // 只保留上方的分頁列，不畫頁面周圍的外框。
        gtk_notebook_set_show_border(opaquePointer, 0)
    }

    override public func registerSignals() {
        super.registerSignals()
        let handler:
            @convention(c) (
                UnsafeMutableRawPointer, UnsafeMutableRawPointer, UInt32, UnsafeMutableRawPointer
            ) -> Void = { notebook, _, index, data in
                // The class handler, which switches, runs after this one.
                // 負責切換的類別 handler 在此之後才執行。
                SignalBox2<UnsafeMutableRawPointer, UInt32>.run(data, notebook, index)
            }
        addSignal(name: "switch-page", handler: gCallback(handler)) {
            [weak self] (notebook: UnsafeMutableRawPointer, index: UInt32) in
            guard let self, !self.isSwitching else { return }
            g_signal_stop_emission_by_name(notebook, "switch-page")
            self.tabPressed?(Int(index))
        }
    }

    /// Gives the notebook one page per label. Pages already there are kept, with
    /// what they hold. 讓 notebook 的每個標籤各有一頁。已存在的頁面連同其內容保留。
    public func setTabs(_ newLabels: [Widget]) {
        isSwitching = true
        defer { isSwitching = false }
        while pages.count > newLabels.count {
            gtk_notebook_remove_page(opaquePointer, gint(pages.count - 1))
            pages.removeLast().parentWidget = nil
            labels.removeLast().parentWidget = nil
        }
        for (index, label) in newLabels.enumerated() {
            if index < pages.count {
                labels[index].parentWidget = nil
                gtk_notebook_set_tab_label(
                    opaquePointer, pages[index].widgetPointer, label.widgetPointer
                )
                labels[index] = label
            } else {
                let page = Fixed()
                gtk_notebook_append_page(opaquePointer, page.widgetPointer, label.widgetPointer)
                pages.append(page)
                labels.append(label)
                page.parentWidget = self
            }
            label.parentWidget = self
        }
    }

    /// The page on screen. 畫面上的頁面。
    public var currentPage: Int? {
        let page = gtk_notebook_get_current_page(opaquePointer)
        return page < 0 ? nil : Int(page)
    }

    /// Shows a page. 顯示某個頁面。
    public func select(_ index: Int) {
        guard index != currentPage else { return }
        isSwitching = true
        gtk_notebook_set_current_page(opaquePointer, gint(index))
        isSwitching = false
    }

    /// What the tabs need: their own width, and their height.
    /// 分頁列所需：自己的寬度與高度。
    public var headerSize: (width: Int, height: Int) {
        // The header is the notebook's first child, above the stack of pages.
        // 分頁列是 notebook 的第一個子元件，位於頁面堆疊之上。
        guard let header = gtk_widget_get_first_child(widgetPointer) else { return (0, 0) }
        var minimum = GtkRequisition()
        var natural = GtkRequisition()
        gtk_widget_get_preferred_size(header, &minimum, &natural)
        return (Int(minimum.width), Int(natural.height))
    }
}
