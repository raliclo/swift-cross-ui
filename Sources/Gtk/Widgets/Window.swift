//
//  Copyright © 2015 Tomas Linhart. All rights reserved.
//

import CGtk

open class Window: Widget {
    public var child: Widget?

    public convenience init() {
        self.init(gtk_window_new())
        registerSignals()
    }

    @GObjectProperty(named: "title") public var title: String?
    @GObjectProperty(named: "resizable") public var resizable: Bool
    @GObjectProperty(named: "deletable") public var deletable: Bool

    /// Whether the window offers to be minimized. GTK has no such property:
    /// where GTK draws the titlebar the minimize button belongs to the header
    /// bar, so this edits the bar's `decoration-layout` (see
    /// ``applyDecorationLayout()``); on macOS, where the titlebar is the
    /// NSWindow's own, GtkBackend clears its miniaturizable style as well.
    ///
    /// 視窗是否提供最小化。GTK 沒有這個屬性：由 GTK 繪製 titlebar 之處，最小化按鈕屬於 header bar,因此這裡
    /// 修改該 bar 的 `decoration-layout`(見 ``applyDecorationLayout()``);在 titlebar 是 NSWindow 自己的
    /// macOS 上,GtkBackend 另外清除其 miniaturizable 樣式。
    public var minimizable = true {
        didSet {
            if minimizable != oldValue {
                applyDecorationLayout()
            }
        }
    }

    /// The name of the window's icon, looked up in the icon theme.
    /// 視窗圖示的名稱，在圖示主題中查找。
    @GObjectProperty(named: "icon-name") public var iconName: String?

    /// Whether the titlebar GTK draws shows the window's icon at its leading
    /// edge, by adding `icon` to the header bar's `decoration-layout` (see
    /// ``applyDecorationLayout()``). GTK's default layout has no icon.
    ///
    /// GTK 繪製的標題列是否在前緣顯示視窗圖示，做法是把 `icon` 加進 header bar 的 `decoration-layout`
    /// (見 ``applyDecorationLayout()``)。GTK 的預設排列沒有圖示。
    public var showsIcon = false {
        didSet {
            if showsIcon != oldValue {
                applyDecorationLayout()
            }
        }
    }

    /// The largest content size the window may be resized to, or `nil` for no
    /// limit. GTK 4 has no maximum window size, so nothing here enforces it on
    /// its own: GtkBackend hands it to the platform window where one can take
    /// it (an NSWindow's `contentMaxSize` on macOS), and SwiftCrossUI's layout
    /// sets the window back to the limit after a resize beyond it everywhere.
    ///
    /// 視窗可被調整到的最大內容尺寸,`nil` 表示沒有上限。GTK 4 沒有最大視窗尺寸，所以這裡本身不會強制它:
    /// GtkBackend 把它交給能接受的平台視窗(macOS 上 NSWindow 的 `contentMaxSize`),而在所有平台上，超過上限的
    /// 調整之後,SwiftCrossUI 的排版都會把視窗設回上限。
    public var maximumContentSize: Size?

    @GObjectProperty(named: "modal") public var isModal: Bool
    @GObjectProperty(named: "decorated") public var isDecorated: Bool
    @GObjectProperty(named: "destroy-with-parent") public var destroyWithParent: Bool

    public var isActive: Bool {
        gtk_window_is_active(castedPointer()).toBool()
    }

    public var isMaximized: Bool {
        gtk_window_is_maximized(castedPointer()).toBool()
    }

    public var isFullscreen: Bool {
        gtk_window_is_fullscreen(castedPointer()).toBool()
    }

    /// Asks the window manager to maximize the window. It is a request, not a
    /// command: the window manager may ignore it, and it does not take effect
    /// synchronously, so ``isMaximized`` can still be false immediately after.
    public func maximize() {
        gtk_window_maximize(castedPointer())
    }

    public func unmaximize() {
        gtk_window_unmaximize(castedPointer())
    }

    public func setTransient(for other: Window) {
        gtk_window_set_transient_for(castedPointer(), other.castedPointer())
    }

    /// The window must not be used after destruction.
    public func destroy() {
        gtk_window_destroy(castedPointer())
    }

    public var defaultSize: Size {
        get {
            var width: gint = 0
            var height: gint = 0
            gtk_window_get_default_size(castedPointer(), &width, &height)

            return Size(width: Int(width), height: Int(height))
        }
        set(size) {
            gtk_window_set_default_size(castedPointer(), gint(size.width), gint(size.height))
        }
    }

    public var size: Size {
        get {
            // TODO: The default size is the current size of the window unless we're
            //   in full screen. But we can't simply use the widget size, cause that
            //   doesn't work before the first proper update or something like that.
            defaultSize
        }
        set {
            // We set the 'default size' here because setting the size of the window
            // actually sets the window's minimum size. Whereas the 'default size' is
            // just the current size of the window, except when the window is in full
            // screen, in which case the 'default size' is the size that the window
            // should return to when it leaves full screen.
            defaultSize = newValue
        }
    }

    /// Makes a mapped window take its default size now, smaller or larger.
    ///
    /// Setting the default size of a mapped window only queues a resize, and on
    /// Windows that resize can grow the window but never shrink it: GDK's win32
    /// `request_layout` records the HWND's current size as the configured size,
    /// and `compute_toplevel_size` then answers `MAX(minimum, configured)`, so
    /// the smaller default GTK asks for is discarded (gdksurface-win32.c, GTK
    /// 4.22). Presenting the toplevel computes the size with no configured size,
    /// so it is the one path that applies a smaller default. On a window that
    /// is neither minimized, maximized nor fullscreen, `gtk_window_unminimize`
    /// presents it with the base layout and nothing else: GDK's show returns
    /// early for a visible window, so it is not raised or activated.
    ///
    /// 讓已顯示的視窗立刻採用它的 default size,變小或變大皆然。對已顯示的視窗設定 default size 只會排一次
    /// resize,而在 Windows 上這次 resize 只能讓視窗變大、永遠縮不回去:GDK win32 的 `request_layout` 把
    /// HWND 目前的大小記為 configured size,`compute_toplevel_size` 接著回答 `MAX(minimum, configured)`,
    /// GTK 要求的較小 default 就被丟掉了(gdksurface-win32.c,GTK 4.22)。present toplevel 時計算尺寸不帶
    /// configured size,所以它是唯一會套用較小 default 的路徑。視窗既未最小化、最大化也未全螢幕時,
    /// `gtk_window_unminimize` 只會以基本 layout present 它，別無其他:GDK 的 show 對可見視窗直接返回，
    /// 因此不會把它抬到前面或啟用它。
    public func applyDefaultSizeNow() {
        guard gtk_widget_get_mapped(widgetPointer).toBool(), !isMaximized, !isFullscreen,
            let native = gtk_widget_get_native(widgetPointer),
            let surface = gtk_native_get_surface(native),
            gdk_toplevel_get_state(surface).rawValue & GDK_TOPLEVEL_STATE_MINIMIZED.rawValue == 0
        else { return }
        gtk_window_unminimize(castedPointer())
    }

    public func setMinimumSize(to minimumSize: Size) {
        gtk_widget_set_size_request(
            castedPointer(),
            gint(minimumSize.width),
            gint(minimumSize.height)
        )
    }

    /// Holds the child and a bar under it, once there has been one. 裝著 child 與其下的列；有過這種列之後才存在。
    private var contentBox: UnsafeMutablePointer<GtkWidget>?
    private var bottomBar: UnsafeMutablePointer<GtkWidget>?

    /// Puts `bar` under the child, across the window, or takes the last one away. ``child`` stays what it was.
    /// 把 `bar` 橫跨視窗放在 child 之下，或移除上一條。``child`` 不變。
    public func setBottomBar(_ bar: UnsafeMutablePointer<GtkWidget>?) {
        if let bottomBar, let contentBox {
            gtk_box_remove(contentBox.cast(), bottomBar)
        }
        bottomBar = bar
        guard let bar else { return }
        if contentBox == nil {
            let box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0)!
            if let child {
                g_object_ref(child.widgetPointer)
                gtk_window_set_child(castedPointer(), nil)
                gtk_widget_set_vexpand(child.widgetPointer, 1)
                gtk_box_append(box.cast(), child.widgetPointer)
                g_object_unref(child.widgetPointer)
            }
            contentBox = box
            gtk_window_set_child(castedPointer(), box)
        }
        gtk_box_append(contentBox!.cast(), bar)
    }

    /// The height the bar under the child takes; 0 without one. child 之下的列所佔的高度；沒有時為 0。
    public var bottomBarHeight: Int {
        guard let bottomBar else { return 0 }
        var natural: gint = 0
        gtk_widget_measure(bottomBar, GTK_ORIENTATION_VERTICAL, -1, nil, &natural, nil, nil)
        return Int(natural)
    }

    public func setChild(_ child: Widget) {
        self.child?.parentWidget = nil
        let oldChild = self.child
        self.child = child
        if let contentBox {
            if let oldChild {
                gtk_box_remove(contentBox.cast(), oldChild.widgetPointer)
            }
            gtk_widget_set_vexpand(child.widgetPointer, 1)
            gtk_box_prepend(contentBox.cast(), child.widgetPointer)
        } else {
            gtk_window_set_child(castedPointer(), child.widgetPointer)
        }
        child.parentWidget = self
    }

    public func removeChild() {
        gtk_window_set_child(castedPointer(), nil)
        contentBox = nil
        bottomBar = nil
        child?.parentWidget = nil
        child = nil
    }

    public func getChild() -> Widget? {
        return child
    }

    /// Gives the window a titlebar widget of our own, so its height becomes
    /// measurable before the window is mapped.
    ///
    /// This exists because of what ``titlebarNaturalHeight`` cannot answer.
    /// `gtk_window_get_titlebar` returns NULL until something calls
    /// `gtk_window_set_titlebar`, and GTK's own default decoration is not a
    /// widget anyone can query -- so the height that
    /// `gtk_window_set_default_size` will silently spend is unknowable, and the
    /// window opens 39px short and corrects on the second layout pass. See
    /// `bugs/Gtk4-bugs.md` section 5.
    ///
    /// This DOES add decoration. On P16 asking for 900x600, GTK's own decoration
    /// costs **39px** and a `GtkHeaderBar` installed here measures **47**, so the
    /// window becomes 8px taller: the cost is permanent chrome on every window,
    /// paid to fix a shortfall of similar size. (The `Gtk-CRITICAL: Allocation
    /// width too small` warnings seen alongside it are not caused by it; a
    /// default run prints the same eight.)
    ///
    /// NOT called by default. Owning the titlebar means owning its appearance,
    /// and that is a visible change to every window this backend opens; it is a
    /// decision rather than a patch. Wired to `SCUI_DEBUG_DECORATION=2` so the
    /// question can be measured before it is decided.
    ///
    /// 為視窗裝上一個我們自己的 titlebar widget，使其高度在視窗 map 之前即可量測。
    ///
    /// 它之所以存在，是因為 ``titlebarNaturalHeight`` 回答不了的那件事。在有東西呼叫
    /// `gtk_window_set_titlebar` 之前，`gtk_window_get_titlebar` 一律回傳 NULL，而 GTK 自己的
    /// 預設裝飾並不是任何人能查詢的 widget——於是 `gtk_window_set_default_size` 將會默默花掉的
    /// 那段高度無從得知，視窗因而少開 39px，並在第二次版面計算時修正。見
    /// `bugs/Gtk4-bugs.md` 第 5 節。
    ///
    /// 這**確實是**加上裝飾:在 P16 要求 900x600 的情況下,GTK 自身的裝飾為 **39px**,而此處裝上的
    /// `GtkHeaderBar` 量得 **47**——視窗因此高了 8px。代價是每一個視窗上永久多出的裝飾，用來換掉
    /// 一個尺寸相近的短少。
    ///
    /// **預設不會被呼叫。** 接管 titlebar 等於接管它的外觀，那是對本 backend 所開之每一個視窗的
    /// 可見改動；它是一項決策，不是一個補丁。此處接到 `SCUI_DEBUG_DECORATION=2`，好讓這個問題
    /// 能在被決定之前先被量測。
    public func installMeasurableTitlebar() {
        gtk_window_set_titlebar(castedPointer(), gtk_header_bar_new())
        if !minimizable || showsIcon {
            applyDecorationLayout()
        }
    }

    /// Replaces the titlebar with a `GtkHeaderBar` holding the given widgets,
    /// or restores GTK's own decoration when both lists are empty.
    ///
    /// This lives here rather than in `GtkBackend` because every raw GTK call in
    /// this project does. `castedPointer()` is internal to this module, and the
    /// access error a call from `GtkBackend` gets is the compiler pointing at the
    /// layering, not an obstacle to work around with a wider access level.
    ///
    /// Restoring is `nil`, not an empty header bar. An empty bar would still be
    /// a titlebar: it keeps its height (47px measured, against GTK's own 39 --
    /// see ``installMeasurableTitlebar()``) and shows an empty strip.
    ///
    /// 以一個裝著給定 widget 的 `GtkHeaderBar` 取代 titlebar；當兩份清單皆為空時，則恢復 GTK 自己的
    /// 裝飾。
    ///
    /// 它放在這裡而不是 `GtkBackend`，因為本專案所有的原始 GTK 呼叫都放在這裡。`castedPointer()`
    /// 對本模組而言是 internal；從 `GtkBackend` 呼叫它時的存取錯誤，是編譯器在指出分層，而不是一個
    /// 「把存取層級放寬就能繞過」的障礙。
    ///
    /// 恢復時傳的是 `nil`，而不是一個空的 header bar。空的 bar 仍然是一個 titlebar：它保有自己的高度
    /// （實測 47px，相對於 GTK 自身的 39——見 ``installMeasurableTitlebar()``），並顯示成一條空白橫條。
    public func setHeaderBar(
        leading: [UnsafeMutablePointer<GtkWidget>],
        trailing: [UnsafeMutablePointer<GtkWidget>]
    ) {
        guard !leading.isEmpty || !trailing.isEmpty else {
            gtk_window_set_titlebar(castedPointer(), nil)
            return
        }

        let headerBar = gtk_header_bar_new()

        // `GtkHeaderBar` is an opaque type in the generated bindings while
        // `gtk_header_bar_new` returns a `GtkWidget *`, so each pack call needs
        // the cast even though it is the same object.
        // 在產生的綁定中 `GtkHeaderBar` 是 opaque 型別，而 `gtk_header_bar_new` 回傳的是
        // `GtkWidget *`，因此即使指的是同一個物件，每次 pack 呼叫都需要這個轉換。
        let bar = OpaquePointer(headerBar)

        // `parentWidget` is assigned, not just packed, and that assignment is
        // what makes the buttons work. This wrapper connects its GTK signals in
        // ``Widget/didMoveToParent()``, which only runs from `parentWidget`'s
        // `didSet`; packing the raw pointer alone bypasses it, so
        // `Button.clicked` is stored and the "clicked" signal is never
        // connected. The buttons then draw and highlight correctly and do
        // nothing when pressed, with no error (P53's counters stayed at 0).
        //
        // The reference is weak, so this does not keep the button alive --
        // `GtkBackend.toolbarRows` does, and that is why it exists.
        //
        // 此處是「指派 `parentWidget`」而非只是 pack，而正是那個指派讓按鈕能運作。本 wrapper 是在
        // ``Widget/didMoveToParent()`` 中連接 GTK 訊號的，而該方法只會由 `parentWidget` 的 `didSet`
        // 觸發；只 pack 原始指標會繞過它，於是 `Button.clicked` 只是被存了起來，「clicked」訊號從未
        // 被連接。按鈕仍會畫得正確、滑過去也有高亮，按下去卻毫無反應，且沒有任何錯誤(P53 的計數器停在 0)。
        //
        // 該參照是 weak 的，因此這並不會讓按鈕存活——存活是靠 `GtkBackend.toolbarRows`，那也正是
        // 它存在的理由。
        for widget in leading {
            gtk_header_bar_pack_start(bar, widget)
        }
        for widget in trailing {
            gtk_header_bar_pack_end(bar, widget)
        }

        // GtkBackend's rows (GtkToolbarRow) hold the buttons. GtkBackend 的列(GtkToolbarRow)持有按鈕。

        gtk_window_set_titlebar(castedPointer(), headerBar)
        if !minimizable || showsIcon {
            applyDecorationLayout()
        }
    }

    /// Every direct child of the window widget, with its type name and the
    /// height it measures at, BEFORE anything is presented.
    ///
    /// `gtk_window_get_titlebar` answers only for a titlebar this program
    /// installed with `gtk_window_set_titlebar`. Under client-side decorations
    /// -- which is what GTK4 uses on Windows -- GTK builds its own titlebar and
    /// that call returns NULL, so `titlebarNaturalHeight` is nil and the
    /// allowance computed from it is zero. The decoration is still a widget; it
    /// is just one this program did not create. Walking the children finds it
    /// without taking the decoration over, as ``installMeasurableTitlebar()``
    /// would.
    ///
    /// Returns type name and natural height per child, in tree order.
    ///
    /// 視窗 widget 的**每一個直接子項**,連同它的型別名稱與量得的高度,**在任何東西被 present
    /// 之前**取得。
    ///
    /// `gtk_window_get_titlebar` 只會回答「由本程式以 `gtk_window_set_titlebar` 裝上的」那一條
    /// titlebar。在 client-side decorations 之下——那正是 GTK4 於 Windows 所採用的方式——GTK 會
    /// 建立**它自己的** titlebar,而該呼叫回傳 NULL,於是 `titlebarNaturalHeight` 為 nil、
    /// 由它算出的 allowance 為零。**那條裝飾仍然是一個 widget,只是不是本程式建立的那一個。**
    /// 遍歷子項就能找到它,而**不必接管裝飾**(那是 ``installMeasurableTitlebar()`` 的做法)。
    /// Writes ``minimizable`` into every header bar among the window's
    /// children -- one set with `gtk_window_set_titlebar` and the one GTK
    /// builds for itself at realize alike -- as the `gtk-decoration-layout`
    /// setting without `minimize`, or as `nil` (follow the setting) when the
    /// window may be minimized. Run again whenever the titlebar is replaced
    /// and on realize, because a bar made afterwards starts from the setting.
    ///
    /// 把 ``minimizable`` 寫入視窗子元件中的每一條 header bar——以 `gtk_window_set_titlebar` 設定的，與 GTK
    /// 在 realize 時自己建立的皆然——值為去掉 `minimize` 的 `gtk-decoration-layout` 設定；視窗可最小化時則為
    /// `nil`(依循設定)。每次替換 titlebar 時與 realize 時都會再執行，因為之後才建立的 bar 會從設定開始。
    public func applyDecorationLayout() {
        var layout: String?
        if !minimizable || showsIcon {
            // GTK's own default when the setting is unset.
            // 設定未設時採用 GTK 自己的預設值。
            let setting = Settings.default?.decorationLayout ?? "menu:minimize,maximize,close"
            var sides = setting.split(separator: ":", omittingEmptySubsequences: false)
                .map { side in
                    side.split(separator: ",").map(String.init).filter { minimizable || $0 != "minimize" }
                }
            // The icon leads the left side, unless the setting already shows it.
            // 圖示放在左側最前面，除非設定已經顯示它。
            if showsIcon && !sides.contains(where: { $0.contains("icon") }) {
                sides[0].insert("icon", at: 0)
            }
            layout = sides.map { $0.joined(separator: ",") }.joined(separator: ":")
        }
        var child = gtk_widget_get_first_child(castedPointer())
        while let current = child {
            if g_type_check_instance_is_a(
                UnsafeMutablePointer(OpaquePointer(current)), gtk_header_bar_get_type()) != 0
            {
                gtk_header_bar_set_decoration_layout(OpaquePointer(current), layout)
            }
            child = gtk_widget_get_next_sibling(current)
        }
    }
    public var childMeasurements: [(typeName: String, naturalHeight: Int)] {
        var results: [(String, Int)] = []
        var child = gtk_widget_get_first_child(castedPointer())
        while let current = child {
            // `G_OBJECT_TYPE_NAME` is a C macro and Swift cannot see it, so the
            // type is read out of the GTypeInstance by hand. `g_type_name` is a
            // real function and is reachable.
            // `G_OBJECT_TYPE_NAME` 是一個 C 巨集,Swift 看不到它,因此此處手動從 GTypeInstance
            // 讀出型別。`g_type_name` 是真正的函式,構得著。
            let instance = UnsafeRawPointer(current)
                .assumingMemoryBound(to: GTypeInstance.self)
            let gtype = instance.pointee.g_class.pointee.g_type
            let typeName = String(cString: g_type_name(gtype))
            var minimum: gint = 0
            var natural: gint = 0
            var minimumBaseline: gint = 0
            var naturalBaseline: gint = 0
            gtk_widget_measure(
                current,
                GTK_ORIENTATION_VERTICAL,
                -1,
                &minimum,
                &natural,
                &minimumBaseline,
                &naturalBaseline
            )
            results.append((typeName, Int(natural)))
            child = gtk_widget_get_next_sibling(current)
        }
        return results
    }

    /// Measures the header bar GTK builds for itself, on a window that is
    /// realized and never presented.
    ///
    /// Returns `nil` when no `GtkHeaderBar` is among the children, which is the
    /// honest answer for a platform or theme that decorates some other way --
    /// and is reported rather than silently treated as zero, because a zero
    /// allowance and an unmeasurable one produce the same wrong window.
    ///
    /// 在一個「realize 過、但從不 present」的視窗上,量測 GTK 為它自己建立的那條 header bar。
    ///
    /// 當子節點中沒有任何 `GtkHeaderBar` 時回傳 `nil`——對於一個以其他方式繪製裝飾的平台或佈景主題,
    /// 那才是誠實的答案;而且它會被**回報**、而不是默默當成零,因為「allowance 為零」與
    /// 「allowance 量不到」會產生同一個錯誤的視窗。
    private static func probeGtkOwnDecorationHeight() -> Int? {
        guard
            let host = gtk_window_new().map({
                UnsafeMutableRawPointer($0).assumingMemoryBound(to: GtkWindow.self)
            })
        else { return nil }
        defer { gtk_window_destroy(host) }

        // No `gtk_window_set_titlebar`. That call is exactly what the other
        // probes do and exactly why they measure 47: it replaces GTK's own
        // decoration with ours before anything is measured.
        // **此處不呼叫 `gtk_window_set_titlebar`。** 那個呼叫正是其他探針所做的事,也正是它們量到 47
        // 的原因:它在任何量測發生之前,就把 GTK 自己的裝飾換成了我們的。
        let hostWidget = UnsafeMutableRawPointer(host)
            .assumingMemoryBound(to: GtkWidget.self)
        gtk_widget_realize(hostWidget)

        var child = gtk_widget_get_first_child(hostWidget)
        while let current = child {
            let instance = UnsafeRawPointer(current)
                .assumingMemoryBound(to: GTypeInstance.self)
            let typeName = String(cString: g_type_name(instance.pointee.g_class.pointee.g_type))
            if typeName == "GtkHeaderBar" {
                var minimum: gint = 0
                var natural: gint = 0
                var minimumBaseline: gint = 0
                var naturalBaseline: gint = 0
                gtk_widget_measure(
                    current,
                    GTK_ORIENTATION_VERTICAL,
                    -1,
                    &minimum,
                    &natural,
                    &minimumBaseline,
                    &naturalBaseline
                )
                return Int(minimum)
            }
            child = gtk_widget_get_next_sibling(current)
        }
        return nil
    }

    public enum HeaderBarProbeKind {
        case bare
        case withTitlebarClass
        case insideAWindow
        /// GTK's OWN decoration, not one we installed.
        ///
        /// **The other three all measure a `GtkHeaderBar` this code created, and
        /// that is why they all report 47 while the real window's header lays
        /// out at 39.** `.insideAWindow` calls `gtk_window_set_titlebar`, so it
        /// measures our header bar inside a window rather than the window's own.
        ///
        /// GTK's default decoration IS a `GtkHeaderBar` -- the after-map probe
        /// finds one among the window's children -- but
        /// `gtk_window_get_titlebar` returns NULL for it, because that getter
        /// only answers for a CUSTOM titlebar. Walking the children is what
        /// reaches it, which `childMeasurements` already does after the window
        /// is mapped. This does the same walk on a throwaway window that is
        /// realized and never presented.
        ///
        /// GTK **自己的**裝飾,而不是我們安裝上去的那一條。
        ///
        /// **其餘三種量的都是這段程式碼自己建立的 `GtkHeaderBar`,而那正是它們全都回報 47、
        /// 真實視窗的 header 卻排版成 39 的原因。** `.insideAWindow` 呼叫了
        /// `gtk_window_set_titlebar`,因此它量的是「放在視窗裡的我們的 header bar」,不是視窗自己的。
        ///
        /// GTK 的預設裝飾**就是**一個 `GtkHeaderBar`——map 之後的探針正是在視窗的子節點中找到它的
        /// ——但 `gtk_window_get_titlebar` 對它回傳 NULL,因為那個 getter 只回答**自訂**的 titlebar。
        /// 走訪子節點才構得著它,而 `childMeasurements` 在視窗被 map 之後做的就是這件事。
        /// 此處是在一個「realize 過、但從不 present」的用完即棄視窗上做同樣的走訪。
        case gtkOwnDecoration
    }

    /// The height a client-side-decoration header bar takes, measured before
    /// the window that will carry it is presented.
    ///
    /// **Why this exists.** #79: an app asking for 620x420 gets 620x381 of
    /// content, the missing 39 being the header bar, because
    /// `gtk_window_set_default_size` sizes the WINDOW and under CSD the header
    /// is inside it. The obvious fix -- add the header's height to the request
    /// -- needs that height before the first `present`, and the window cannot
    /// give it: measured 2026-09-10, the window's children are `GtkBox=0`
    /// before present and `GtkCustomRootWidget=341 GtkHeaderBar=39` after map.
    /// GTK does not build the header until the window is realised, so there is
    /// nothing to ask on that window.
    ///
    /// **Only ``HeaderBarProbeKind/gtkOwnDecoration`` predicts the layout.** A
    /// `GtkHeaderBar` this code builds has a natural height of 47, not the 39
    /// GTK's own header lays out at (measured 2026-09-10), in each of the other
    /// kinds. They stay as parameters so the variants can be compared in one run:
    ///
    /// - `.bare` — `gtk_header_bar_new()` and nothing else.
    /// - `.withTitlebarClass` — plus the `titlebar` CSS class, which is what
    ///   `gtk_window_set_titlebar` adds. A header bar's height comes from the
    ///   theme, and the theme selects on that class.
    /// - `.insideAWindow` — put in a real (never presented) `GtkWindow` via
    ///   `set_titlebar`, which gives it the full CSS node path the real one has.
    /// - `.gtkOwnDecoration` — GTK's own header bar, found among the children of
    ///   a realized, never-presented window. This is the one the backend uses.
    ///
    /// Returns nil if the widget cannot be created at all, so a caller can tell
    /// "no decoration" from "measured zero".
    ///
    /// 一條 client-side-decoration header bar 所佔的高度,在將要帶著它的視窗 present 之前量得。
    ///
    /// **它為何存在。** #79:一個要求 620x420 的 app 拿到的是 620x381 的內容,少掉的 39 就是
    /// header bar——因為 `gtk_window_set_default_size` 設定的是**視窗**,而在 CSD 之下 header
    /// 位於視窗**之內**。顯而易見的修法(把 header 的高度加進請求)需要在第一次 `present`
    /// **之前**取得該高度,而該視窗給不出來:2026-09-10 實測,視窗的子項在 present 前是 `GtkBox=0`、
    /// 在 map 後是 `GtkCustomRootWidget=341 GtkHeaderBar=39`。**GTK 在視窗 realize 之前根本不會
    /// 建立那條 header**,因此在那個視窗上沒有東西可問。
    ///
    /// **只有 ``HeaderBarProbeKind/gtkOwnDecoration`` 能預測版面。** 在其餘每一種 kind 中,這段程式碼
    /// 自己建立的 `GtkHeaderBar` 的 natural 高度都是 47,而不是 GTK 自己的 header 所排版的 39
    /// (2026-09-10 實測)。它們仍保留為參數,好讓各變體能在同一次執行中互相對照:
    ///
    /// - `.bare`——只有 `gtk_header_bar_new()`。
    /// - `.withTitlebarClass`——再加上 `gtk_window_set_titlebar` 會加的 `titlebar` CSS class。
    ///   header bar 的高度來自主題,而主題以該 class 選取。
    /// - `.insideAWindow`——經由 `set_titlebar` 放進一個真正的(從不 present 的)`GtkWindow`,
    ///   使它擁有與真實那條相同的完整 CSS 節點路徑。
    /// - `.gtkOwnDecoration`——GTK 自己的 header bar,在一個 realize 過、從不 present 的視窗的
    ///   子節點中找到。backend 用的是這一種。
    ///
    /// 若該 widget 根本建不出來則回傳 nil,好讓呼叫端能區分「沒有裝飾」與「量到零」。
    public static func probeHeaderBarHeight(_ kind: HeaderBarProbeKind) -> Int? {
        if kind == .gtkOwnDecoration {
            return probeGtkOwnDecorationHeight()
        }
        guard let probe = gtk_header_bar_new() else { return nil }
        // Sink the floating reference so the widget is owned here, then release
        // it. Without the sink, `g_object_unref` on a floating reference warns.
        // 先 sink 掉那個 floating reference,讓此處持有該 widget,再釋放它。
        // 少了這次 sink,對一個 floating reference 呼叫 `g_object_unref` 會發出警告。
        g_object_ref_sink(probe)
        defer { g_object_unref(probe) }

        var host: UnsafeMutablePointer<GtkWindow>?
        switch kind {
            case .gtkOwnDecoration:
                // Returned at the top of this function; it measures a child of
                // a window rather than the `probe` header bar built above, so it
                // cannot share this body. Listed because Swift requires the
                // switch to be exhaustive, and listing it is better than a
                // `default` that would silently swallow a future kind.
                // 已在本函式開頭返回;它量的是某個視窗的子節點,而非上方建立的那條 `probe` header bar,
                // 因此無法共用這段主體。此處列出是因為 Swift 要求 switch 必須窮舉,而明確列出
                // 勝過用一個 `default`——後者會默默吞掉未來新增的種類。
                break
            case .bare:
                break
            case .withTitlebarClass:
                gtk_widget_add_css_class(probe, "titlebar")
            case .insideAWindow:
                // Never presented, so it costs no window on screen. It is
                // destroyed at the end, and the probe goes with it -- which is
                // why the unref above is balanced by the ref_sink and not by a
                // second release here.
                // 從不 present,因此螢幕上不會多出任何視窗。它會在最後被銷毀,而那條 probe 也
                // 隨之而去——這也正是上方那次 unref 由 ref_sink 配對、而非在此處再釋放一次的原因。
                // `gtk_window_new` returns a GtkWidget*; the titlebar and
                // destroy calls both want GtkWindow*. Rebinding through a raw
                // pointer is the same widening every other cast in this file
                // does, and GTK guarantees the layout because GtkWindow starts
                // with its GtkWidget.
                // `gtk_window_new` 回傳的是 GtkWidget*,而 titlebar 與 destroy 兩個呼叫要的都是
                // GtkWindow*。經由 raw pointer 重新繫結,與本檔中其他每一次轉型是同一種放寬,
                // 而 GTK 保證了記憶體佈局,因為 GtkWindow 的開頭就是它的 GtkWidget。
                host = gtk_window_new().map {
                    UnsafeMutableRawPointer($0).assumingMemoryBound(to: GtkWindow.self)
                }
                if let host {
                    gtk_window_set_titlebar(host, probe)
                    // Realize, do NOT present. `gtk_widget_realize` creates the
                    // surface without ever putting a window on screen.
                    //
                    // Realization is not what separates 47 from 39: this branch
                    // realizes and still reports 47.
                    //
                    // The variable is WHOSE header bar is being measured. Every
                    // kind here calls `gtk_window_set_titlebar` or measures a
                    // detached bar, so all three measure a `GtkHeaderBar` this
                    // code built -- 47 in each case. GTK's own decoration is a
                    // different instance and lays out at 39. `.gtkOwnDecoration`
                    // is the kind that reaches it, by walking a realized
                    // window's children instead of installing anything.
                    //
                    // **Realize,但不要 present。** `gtk_widget_realize` 會建立 surface,
                    // 而完全不需要讓任何視窗出現在螢幕上。
                    //
                    // 區分 47 與 39 的不是 realize:這個分支**有** realize,而它依然回報 47。
                    //
                    // 真正的變因是**被量的是誰的 header bar**。此處每一種 kind 不是呼叫
                    // `gtk_window_set_titlebar`、就是量一條游離的 bar,因此三者量到的都是
                    // **這段程式碼自己建立的** `GtkHeaderBar`——每次都是 47。GTK 自己的裝飾是另一個
                    // 實例,排版成 39。`.gtkOwnDecoration` 才是構得著它的那一種:它走訪一個 realize 過的
                    // 視窗的子節點,而不安裝任何東西。
                    gtk_widget_realize(
                        UnsafeMutableRawPointer(host)
                            .assumingMemoryBound(to: GtkWidget.self)
                    )
                }
        }
        defer {
            if let host {
                gtk_window_destroy(host)
            }
        }

        var minimum: gint = 0
        var natural: gint = 0
        var minimumBaseline: gint = 0
        var naturalBaseline: gint = 0
        gtk_widget_measure(
            probe,
            GTK_ORIENTATION_VERTICAL,
            -1,
            &minimum,
            &natural,
            &minimumBaseline,
            &naturalBaseline
        )
        // MINIMUM, not natural. Measured 2026-09-10 across three variants and
        // with the host window realized: natural is 47 every time, and the
        // header GTK actually lays out is 39. Adding 47 overshot by exactly 8
        // (`shortfall 0x-8`), which is 47 - 39. GTK gives its own header bar the
        // minimum, not the natural, so the minimum is the number that predicts
        // the layout.
        //
        // The natural is still measured, above, because asking for both costs
        // nothing and a future theme that lays the header out at its natural
        // height would show up as a fresh non-zero shortfall rather than as
        // silence.
        //
        // **取 minimum,不是 natural。** 2026-09-10 在三種變體之下、且 host 視窗已 realize 的
        // 情況下實測:natural **每次都是 47**,而 GTK 實際排版出來的 header 是 **39**。
        // 加 47 恰好超出 8(`shortfall 0x-8`),而 8 正是 47 − 39。**GTK 給它自己的 header bar
        // 的是 minimum、不是 natural**,因此 minimum 才是能預測版面的那個數字。
        //
        // 上方仍然把 natural 一併量了出來,因為兩個一起問不花任何代價;而若日後有某個主題改以
        // natural 高度來排版 header,那會表現為一個**全新的非零 shortfall**,而不是一片沉默。
        return Int(minimum)
    }

    /// The natural height of this window's titlebar widget, or nil when it has
    /// none.
    ///
    /// The point of asking is that `gtk_widget_measure` answers WITHOUT a size
    /// allocation, so a caller can know what the decoration will cost before the
    /// window is mapped -- which is the only way to size a window correctly on
    /// the first layout pass rather than correcting it on the second.
    ///
    /// nil is a real answer, not a failure: `gtk_window_get_titlebar` returns
    /// NULL when nothing has called `gtk_window_set_titlebar`, and GTK then
    /// draws whatever decoration the platform gives. There is no widget to
    /// measure in that case and the caller has to fall back to measuring after
    /// the fact.
    ///
    /// 本視窗 titlebar widget 的自然高度；若沒有 titlebar 則為 nil。
    ///
    /// 之所以問這件事，是因為 `gtk_widget_measure` **不需要 size allocation** 就能回答，
    /// 因此呼叫端可以在視窗被 map 之前就知道裝飾的成本——而那是「第一次版面計算就把視窗開對」
    /// 的唯一途徑，否則就只能在第二次計算時修正。
    ///
    /// nil 是一個真正的答案，不是失敗：未曾呼叫 `gtk_window_set_titlebar` 時
    /// `gtk_window_get_titlebar` 會回傳 NULL，此時 GTK 畫的是平台給的裝飾。那種情況下沒有
    /// widget 可量，呼叫端只能退回事後量測。
    public var titlebarNaturalHeight: Int? {
        guard let titlebar = gtk_window_get_titlebar(castedPointer()) else {
            return nil
        }
        var minimum: gint = 0
        var natural: gint = 0
        var minimumBaseline: gint = 0
        var naturalBaseline: gint = 0
        gtk_widget_measure(
            titlebar,
            GTK_ORIENTATION_VERTICAL,
            -1,
            &minimum,
            &natural,
            &minimumBaseline,
            &naturalBaseline
        )
        return Int(natural)
    }

    public func present() {
        gtk_window_present(castedPointer())
    }

    public func close() {
        gtk_window_close(castedPointer())
    }

    public func setEscapeKeyPressedHandler(to handler: (() -> Void)?) {
        escapeKeyPressed = handler

        guard escapeKeyEventController == nil else { return }

        let keyEventController = EventControllerKey()
        keyEventController.keyPressed = { [weak self] _, keyval, _, _ in
            // Returning true stops the key propagating, which is the point of
            // handling it; otherwise Escape would be handled here *and* passed on
            // to everything below. Anything else returns false so it carries on
            // as normal.
            // 回傳 true 會停止該按鍵繼續傳播，而這正是「處理它」的意義；否則 Escape 會在此被處理，
            // 同時仍被往下傳給其他所有元件。其餘按鍵回傳 false，使其照常繼續傳播。
            guard keyval == GDK_KEY_Escape else { return false }
            self?.escapeKeyPressed?()
            return true
        }
        escapeKeyEventController = keyEventController
        addEventController(keyEventController)
    }

    open override func registerSignals() {
        // `close-request` returns gboolean, so it goes through the returning
        // form: the void form left the return register to whatever the ABI held,
        // which GTK read as "handled" or not at random.
        // `close-request` 回傳 gboolean,因此走有回傳值的形式:void 形式讓回傳暫存器維持 ABI 剩下的內容，
        // GTK 便隨機地把它讀成「已處理」或「未處理」。
        let closeRequestHandler:
            @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> gboolean = {
                _, data in
                ReturningSignalBox0<gboolean>.run(data)
            }
        addReturningSignal(name: "close-request", handler: gCallback(closeRequestHandler)) {
            [weak self] () -> gboolean in
            guard let self, let onCloseRequest = self.onCloseRequest else {
                return false.toGBoolean()
            }
            return onCloseRequest(self).toGBoolean()
        }
        // GTK builds its own header bar at realize when the window has none
        // set, so `minimizable` is applied again once that bar exists.
        // 視窗沒有設定 header bar 時,GTK 會在 realize 時建立自己的那條，所以那條存在之後再套用一次 `minimizable`。
        addSignal(name: "realize") { [weak self] () in
            guard let self, !self.minimizable || self.showsIcon else { return }
            self.applyDecorationLayout()
        }
        addSignal(name: "destroy") { [weak self] () in
            guard let self else { return }
            self.onDestroy?(self)
        }
        addNotificationSignal(name: "notify::scale-factor") { [weak self] in
            guard let self else { return }
            self.onScaleFactorChange?(self)
        }
    }

    private var escapeKeyEventController: EventControllerKey?
    /// Runs on `close-request`. Its result is the signal's `gboolean`: `true`
    /// means "handled -- do not close", so GTK leaves the window alone (the
    /// handler has already destroyed it, or refuses the close); `false` lets
    /// GTK's default close go ahead. With no handler the close goes ahead.
    ///
    /// 在 `close-request` 時執行。其結果就是該 signal 的 `gboolean`:`true` 表示「已處理——不要關閉」,
    /// GTK 便不動這個視窗(handler 已經摧毀它，或拒絕這次關閉);`false` 讓 GTK 預設的關閉照常進行。
    /// 沒有 handler 時關閉照常進行。
    public var onCloseRequest: ((Window) -> Bool)?
    public var onDestroy: ((Window) -> Void)?

    /// Fires when GTK changes the scale factor it lays this window out at.
    ///
    /// The property rather than a display or monitor signal: GTK's scale factor
    /// is the buffer scale it actually used, an integer by design, not the
    /// fraction a display advertises. Watching the display would fire on changes
    /// GTK did not act on and miss the moment it did.
    ///
    /// Public because a backend cannot reach `addSignal`, which is internal to
    /// this module -- registering the signal has to happen in here.
    ///
    /// 當 GTK 改變它為此視窗排版所用的 scale factor 時觸發。
    ///
    /// 監聽的是該屬性，而非顯示器或螢幕的訊號：GTK 的 scale factor 是它實際使用的 buffer
    /// scale，依設計為整數，而非顯示器所宣稱的小數。改為監聽顯示器，會在 GTK 並未據以動作的變化
    /// 上觸發，卻錯過它真正動作的那一刻。
    ///
    /// 之所以公開，是因為 backend 取用不到對本模組為 internal 的 `addSignal`——註冊訊號這件事
    /// 必須發生在這裡。
    public var onScaleFactorChange: ((Window) -> Void)?
    public var escapeKeyPressed: (() -> Void)?
}

final class ValueBox<T> {
    let value: T
    init(value: T) {
        self.value = value
    }
}
