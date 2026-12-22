// A List's rows follow their elements: after a deletion or an insertion, GtkListView's items
// have to exchange child widgets that still have a parent. GTK refuses such a widget and keeps
// the old one, which left a deleted row on screen (2026-12-22).
// List 的列跟著它的元素走：刪除或插入之後,GtkListView 的 item 之間要交換仍有 parent 的子 widget。GTK 會拒絕這種
// widget 並保留舊的，於是被刪除的列留在畫面上(2026-12-22)。
// Runs under Linux CI Xvfb; macOS widget tests require an AppKit application loop.
// 使用 Linux CI 的 Xvfb；macOS widget 測試需要 AppKit 應用程式迴圈。
#if canImport(GtkBackend) && os(Linux)
    import CGtk
    import Gtk
    import GtkBackend
    import Testing

    @MainActor
    struct GtkListRowReuseTests {
        // Which order the items are visited in is random, so each case runs 20 times.
        // 走訪 item 的順序是隨機的，因此每個案例跑 20 次。
        @Test(
            "Rows on screen follow the elements after a change",
            arguments: [
                ["Alpha", "Charlie", "Delta"],
                ["Zulu", "Alpha", "Bravo", "Charlie", "Delta"],
                ["Delta", "Charlie", "Bravo", "Alpha"],
            ]
        )
        func rowsFollowElements(after: [String]) {
            gtk_init()
            for _ in 0..<20 {
                #expect(GtkListRowReuse.shown(before: ["Alpha", "Bravo", "Charlie", "Delta"], after: after) == after)
            }
        }
    }

    @MainActor
    enum GtkListRowReuse {
        /// Shows `before` in a window, changes the rows to `after`, and reads the labels GTK displays, top to bottom.
        /// 在視窗中顯示 `before`,把列改成 `after`,再由上到下讀出 GTK 實際顯示的標籤。
        static func shown(before: [String], after: [String]) -> [String] {
            var labels: [String: Label] = [:]
            var elements = before
            let list = ListView()
            list.registerSignals()
            list.rowProvider = { index in
                guard elements.indices.contains(index) else { return nil }
                let element = elements[index]
                let label = labels[element] ?? Label(string: element)
                labels[element] = label
                return label
            }
            list.setRowCount(elements.count)

            let window = UnsafeMutableRawPointer(gtk_window_new()!).assumingMemoryBound(to: GtkWindow.self)
            gtk_window_set_default_size(window, 200, 300)
            gtk_window_set_child(window, list.widgetPointer)
            gtk_window_present(window)
            defer { gtk_window_destroy(window) }
            settle()

            elements = after
            list.setRowCount(elements.count)
            list.refreshBoundRows()
            settle()

            var shown: [(y: Double, text: String)] = []
            var row = gtk_widget_get_first_child(list.widgetPointer)
            while let current = row {
                if gtk_widget_get_mapped(current) != 0, let child = gtk_widget_get_first_child(current) {
                    var bounds = graphene_rect_t()
                    _ = gtk_widget_compute_bounds(current, list.widgetPointer, &bounds)
                    let label = labels.first { $0.value.widgetPointer == child }?.key ?? "?"
                    shown.append((Double(bounds.origin.y), label))
                }
                row = gtk_widget_get_next_sibling(current)
            }
            return shown.sorted { $0.y < $1.y }.map(\.text)
        }

        private static func settle() {
            for _ in 0..<40 {
                while g_main_context_iteration(nil, 0) != 0 {}
                g_usleep(2_000)
            }
        }
    }
#endif
