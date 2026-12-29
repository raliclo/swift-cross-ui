import DefaultBackend
import Foundation
@_spi(Backends) import SwiftCrossUI

#if canImport(CGtk)
    import CGtk
    import Gtk
    import GtkBackend
#endif
#if os(Android)
    import AndroidBackend
    import AndroidKit
    import AndroidView
    import SwiftJava
#endif
#if !canImport(CGtk) && canImport(UIKitBackend)
    import UIKit
    import UIKitBackend
#elseif !canImport(CGtk) && canImport(AppKitBackend)
    import AppKit
    import AppKitBackend
#elseif !canImport(CGtk) && canImport(WinUIBackend)
    import WinUI
    import WinUIBackend
#endif

// P158: the toolbar's bottom bar, spacers, overflow by visibilityPriority, and toolbarVisibility.
//
// The four top items are too wide for the window, so some must leave. What is on screen is read from the native views:
//   1. "Archive" has low priority and is gone; "Publish", high, is there although it is last.
//   2. The two priorities change places and so do the items. "Duplicate document" was disabled and is enabled now.
//   3. In the bottom bar "Compose" is at the left; a flexible spacer puts "Filter" far from it, and a fixed one puts
//      "Sort" near Filter. The bar is at the bottom of the window.
//   4. toolbarVisibility(.hidden) takes both bars away, and on a phone the status bar; then they come back.
// The action file then presses "Filter", and "Remove every filter" in the bottom bar's overflow menu.
// `-p158 plain`: no priorities, so the last item leaves first and 1 must FAIL.
//
// Logs "P158 PASS (...)" or "P158 FAIL (...)".
//
// P158:工具列的底部列、間隔、依 visibilityPriority 溢位，以及 toolbarVisibility。頂端四個項目比視窗寬，所以必須有項目離開。畫面上有什麼是從原生 view
// 讀出的:1.「Archive」優先度低，已不在;「Publish」優先度高，雖然排最後仍在。2. 兩者的優先度互換，項目也隨之互換。
// 「Duplicate document」原本停用，現在可用。3. 底部列中「Compose」在左側；彈性間隔讓「Filter」離它很遠，固定間隔讓「Sort」緊鄰 Filter。這條列位於
// 視窗底部。4. toolbarVisibility(.hidden) 讓兩條列都消失，在手機上還有狀態列；之後它們會回來。接著動作檔按下「Filter」,以及底部列溢位選單中的
// 「Remove every filter」。`-p158 plain`:沒有優先度，因此最後一個項目先離開，第 1 項必須 FAIL。
//
// Build this file as a standalone app target.

enum P158 {
    static let title = "P158 Bars"
    static let isPlain = CommandLine.arguments.contains("plain")
    static let removeAll = "Remove every filter and show the whole list again"

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p158-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }
}

/// An item as the native views show it, in the window's points. 原生 view 所顯示的項目，單位為視窗的點。
struct P158Shown {
    var x: Double
    var y: Double
    var width: Double
    var isEnabled = true
}

/// What the window's native views show. 視窗的原生 view 顯示的內容。
@MainActor
struct P158Reading {
    var height = 0.0
    var items: [String: P158Shown] = [:]
    /// `nil` where the window has no status bar. 視窗沒有狀態列時為 `nil`。
    var statusBarHidden: Bool?

    static var take: (@MainActor () -> P158Reading)?
}

extension SwiftCrossUI.View {
    func p158Probe(_ labels: [String]) -> some SwiftCrossUI.View {
        #if canImport(CGtk)
            return inspect(.afterUpdate) { (native: Gtk.Widget) in
                P158Reading.take = {
                    var top = native.widgetPointer
                    while let parent = gtk_widget_get_parent(top) { top = parent }
                    var reading = P158Reading(height: Double(gtk_widget_get_height(top)))
                    func walk(_ widget: UnsafeMutablePointer<GtkWidget>) {
                        guard gtk_widget_get_mapped(widget) != 0 else { return }
                        let instance = UnsafeMutableRawPointer(widget).assumingMemoryBound(to: GTypeInstance.self)
                        if g_type_check_instance_is_a(instance, gtk_label_get_type()) != 0,
                            let text = gtk_label_get_text(OpaquePointer(widget)).map({ String(cString: $0) }),
                            labels.contains(text)
                        {
                            var bounds = graphene_rect_t()
                            if gtk_widget_compute_bounds(widget, top, &bounds) != 0 {
                                reading.items[text] = P158Shown(
                                    x: Double(bounds.origin.x),
                                    y: Double(bounds.origin.y),
                                    width: Double(bounds.size.width),
                                    isEnabled: gtk_widget_is_sensitive(widget) != 0
                                )
                            }
                        }
                        var child = gtk_widget_get_first_child(widget)
                        while let current = child {
                            walk(current)
                            child = gtk_widget_get_next_sibling(current)
                        }
                    }
                    walk(top)
                    return reading
                }
            }
        #elseif os(Android)
            return inspect(.afterUpdate) { (native: AndroidKit.View) in
                P158Reading.take = {
                    var reading = P158Reading()
                    guard let root = native.getRootView() else { return reading }
                    let density = Double(native.getResources().getDisplayMetrics().density)
                    reading.height = Double(root.getHeight()) / density
                    func walk(_ view: AndroidKit.View) {
                        guard view.getVisibility() == 0 else { return }
                        if let text = view.as(AndroidKit.TextView.self)?.getText()?.toString(), labels.contains(text) {
                            var x = Double(view.getLeft())
                            var y = Double(view.getTop())
                            var parent = view.getParent()?.as(AndroidKit.View.self)
                            while let current = parent {
                                x += Double(current.getLeft())
                                y += Double(current.getTop())
                                parent = current.getParent()?.as(AndroidKit.View.self)
                            }
                            reading.items[text] = P158Shown(
                                x: (x + Double(view.getPaddingLeft())) / density,
                                y: y / density,
                                width: Double(view.getWidth() - view.getPaddingLeft() - view.getPaddingRight()) / density,
                                isEnabled: view.isEnabled()
                            )
                        }
                        guard let group = view.as(AndroidKit.ViewGroup.self) else { return }
                        for index in 0..<group.getChildCount() {
                            if let child = group.getChildAt(index) { walk(child) }
                        }
                    }
                    walk(root)
                    if let insets = root.getRootWindowInsets(),
                        let types = try? JavaClass<WindowInsetsType>(environment: native.javaEnvironment)
                    {
                        reading.statusBarHidden = !insets.isVisible(types.statusBars())
                    }
                    return reading
                }
            }
        #elseif canImport(UIKitBackend)
            return inspect(.afterUpdate) { (native: UIView) in
                P158Reading.take = { [weak native] in
                    var reading = P158Reading()
                    guard let window = native?.window else { return reading }
                    reading.height = Double(window.bounds.height)
                    func walk(_ view: UIView, _ isEnabled: Bool) {
                        guard !view.isHidden, view.alpha > 0 else { return }
                        let isEnabled = isEnabled && ((view as? UIControl)?.isEnabled ?? true)
                        if let text = (view as? UILabel)?.text, labels.contains(text) {
                            let frame = view.convert(view.bounds, to: window)
                            if window.bounds.contains(frame) {
                                reading.items[text] = P158Shown(
                                    x: Double(frame.minX),
                                    y: Double(frame.minY),
                                    width: Double(frame.width),
                                    isEnabled: isEnabled
                                )
                            }
                        }
                        for child in view.subviews { walk(child, isEnabled) }
                    }
                    walk(window, true)
                    #if os(iOS)
                        reading.statusBarHidden = window.windowScene?.statusBarManager?.isStatusBarHidden
                    #endif
                    return reading
                }
            }
        #elseif canImport(AppKitBackend)
            return inspect(.afterUpdate) { (native: NSView) in
                P158Reading.take = { [weak native] in
                    var reading = P158Reading()
                    guard let window = native?.window, let content = window.contentView else { return reading }
                    reading.height = Double(window.frame.height)
                    // NSToolbar knows what it shows; the rest is in its overflow menu.
                    // NSToolbar 知道自己顯示了什麼；其餘在它的溢位選單裡。
                    for item in window.toolbar?.visibleItems ?? [] where labels.contains(item.label) {
                        reading.items[item.label] = P158Shown(x: 0, y: 0, width: 0, isEnabled: item.isEnabled)
                    }
                    func walk(_ view: NSView) {
                        guard !view.isHidden else { return }
                        if let button = view as? NSButton, labels.contains(button.title) {
                            let frame = button.convert(button.bounds, to: nil)
                            reading.items[button.title] = P158Shown(
                                x: Double(frame.minX),
                                y: Double(window.frame.height - frame.maxY),
                                width: Double(frame.width),
                                isEnabled: button.isEnabled
                            )
                        }
                        view.subviews.forEach(walk)
                    }
                    walk(content)
                    return reading
                }
            }
        #elseif !canImport(CGtk) && canImport(WinUIBackend)
            return inspect(.afterUpdate) { (native: WinUI.FrameworkElement) in
                P158Reading.take = { [weak native] in
                    var reading = P158Reading()
                    guard let root = native?.xamlRoot?.content as? WinUI.FrameworkElement else { return reading }
                    reading.height = root.actualHeight
                    func walk(_ element: WinUI.DependencyObject, _ isEnabled: Bool) {
                        if let shown = element as? WinUI.UIElement, shown.visibility != .visible { return }
                        let isEnabled = isEnabled && ((element as? WinUI.Button)?.isEnabled ?? true)
                        if let block = element as? WinUI.TextBlock, labels.contains(block.text), block.actualWidth > 0,
                            let transform = try? block.transformToVisual(root),
                            let corner = try? transform.transformPoint(.init(x: 0, y: 0))
                        {
                            reading.items[block.text] = P158Shown(
                                x: Double(corner.x), y: Double(corner.y), width: block.actualWidth, isEnabled: isEnabled
                            )
                        }
                        let count = (try? WinUI.VisualTreeHelper.getChildrenCount(element)) ?? 0
                        for index in 0..<count {
                            if let child = try? WinUI.VisualTreeHelper.getChild(element, index) {
                                walk(child, isEnabled)
                            }
                        }
                    }
                    walk(root, true)
                    return reading
                }
            }
        #else
            return self
        #endif
    }
}

@main
struct P158App: App {
    var body: some Scene {
        WindowGroup(P158.title) {
            P158View()
        }
        .defaultSize(width: 420, height: 380)
    }
}

struct P158View: SwiftCrossUI.View {
    @State var isSwapped = false
    @State var topVisibility = Visibility.automatic
    @State var bottomVisibility = Visibility.automatic
    @State var filtered = 0
    @State var removed = 0
    @State var status = "Reading the bars"

    static let archive = "Archive"
    static let duplicate = "Duplicate document"
    static let rename = "Rename document"
    static let publish = "Publish"
    static let labels = [archive, duplicate, rename, publish, "Compose", "Filter", "Sort", P158.removeAll]

    var body: some SwiftCrossUI.View {
        VStack(alignment: .leading, spacing: 12) {
            Text(P158.title)
            Text(status)
            Text("Pressed: filter \(filtered), menu \(removed)")
        }
        .padding(16)
        .p158Probe(Self.labels)
        .toolbar {
            ToolbarItem(Self.archive) {}
                .visibilityPriority(priority(isHigh: isSwapped))
            ToolbarItem(Self.duplicate, isEnabled: isSwapped) {}
            ToolbarItem(Self.rename) {}
            ToolbarItem(Self.publish) {}
                .visibilityPriority(priority(isHigh: !isSwapped))

            ToolbarItem("Compose", placement: .bottomBar) {}
            ToolbarSpacer(placement: .bottomBar)
            ToolbarItem("Filter", placement: .bottomBar) { filtered += 1 }
            ToolbarSpacer(.fixed, placement: .bottomBar)
            ToolbarItem("Sort", placement: .bottomBar) {}
            ToolbarItem(P158.removeAll, placement: .bottomBar) { removed += 1 }
                .visibilityPriority(.low)
        }
        .toolbarVisibility(topVisibility, for: .automatic)
        .toolbarVisibility(bottomVisibility, for: .bottomBar, .statusBar)
        .task { await run() }
    }

    func priority(isHigh: Bool) -> ToolbarItemVisibilityPriority {
        P158.isPlain ? .automatic : isHigh ? .high : .low
    }

    func read(_ stage: String) async -> P158Reading {
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        let reading = P158Reading.take?() ?? P158Reading()
        let items = reading.items.sorted { ($0.value.y, $0.value.x) < ($1.value.y, $1.value.x) }.map {
            "\($0.key) \(Int($0.value.x)),\(Int($0.value.y)) w\(Int($0.value.width))\($0.value.isEnabled ? "" : " off")"
        }
        let bar = reading.statusBarHidden.map { ", status bar \($0 ? "hidden" : "shown")" } ?? ""
        P158.log("P158 \(stage): height \(Int(reading.height)), \(items.joined(separator: "; "))\(bar)")
        return reading
    }

    func run() async {
        var failures: [String] = []
        func expect(_ condition: Bool, _ what: String) {
            if !condition { failures.append(what) }
        }
        try? await Task.sleep(nanoseconds: 1_000_000_000)

        let first = await read("archive low")
        expect(first.items[Self.archive] == nil, "the low item stayed")
        expect(first.items[Self.publish] != nil, "the high item left")
        expect(first.items[Self.duplicate]?.isEnabled != true, "the disabled item is enabled")

        if let compose = first.items["Compose"], let filter = first.items["Filter"], let sort = first.items["Sort"] {
            let flexible = filter.x - compose.x - compose.width
            let fixed = sort.x - filter.x - filter.width
            expect(flexible > fixed + 40, "the flexible gap is \(Int(flexible)), the fixed \(Int(fixed))")
            // Text to text, so each button's own padding is in it; overlapping buttons gave 17 on WinUI.
            // 文字到文字的距離，因此含按鈕自己的 padding;WinUI 上重疊的按鈕曾得到 17。
            expect(fixed >= 20, "the fixed gap is \(Int(fixed))")
            expect(filter.y > first.height * 0.75, "the bottom bar is at \(Int(filter.y)) of \(Int(first.height))")
        } else {
            expect(false, "a bottom item is missing")
        }
        expect(first.items[P158.removeAll] == nil, "the wide bottom item stayed")

        isSwapped = true
        let second = await read("publish low")
        expect(second.items[Self.archive] != nil, "the item now high did not come")
        expect(second.items[Self.publish] == nil, "the item now low stayed")
        expect(second.items[Self.duplicate]?.isEnabled != false, "the enabled item is disabled")

        topVisibility = .hidden
        bottomVisibility = .hidden
        let hidden = await read("hidden")
        expect(hidden.items.isEmpty, "a hidden bar shows \(hidden.items.count) items")
        expect(hidden.statusBarHidden != false, "the status bar stayed")

        topVisibility = .visible
        bottomVisibility = .visible
        let back = await read("visible")
        expect(back.items[Self.archive] != nil && back.items["Filter"] != nil, "a bar did not come back")
        expect(back.statusBarHidden != true, "the status bar did not come back")

        // One bar can go alone, and then "More" names one button. 可以只隱藏一條列；此時「More」只指一顆按鈕。
        topVisibility = .hidden
        let bottomOnly = await read("bottom only")
        expect(bottomOnly.items[Self.archive] == nil && bottomOnly.items["Filter"] != nil, "not only the top bar went")

        status = "Press Filter, then More"
        P158.log("P158 waiting for the presses")
        // The view, and with it the toolbar, is updated all the while; the menu must stay open and work.
        // 其間 view 不斷更新，工具列也隨之更新；選單必須保持打開且可用。
        for tick in 0..<75 where failures.isEmpty && (filtered == 0 || removed == 0) {
            status = "Press Filter, then More (\(tick))"
            try? await Task.sleep(nanoseconds: 400_000_000)
        }
        if failures.isEmpty { expect(filtered == 1 && removed == 1, "pressed \(filtered) and \(removed) times") }

        let verdict = failures.isEmpty
            ? "P158 PASS (overflow by priority, spacers, bars hidden and back, both presses)"
            : "P158 FAIL (\(failures.joined(separator: "; ")))"
        P158.log(verdict)
        status = verdict
    }
}
