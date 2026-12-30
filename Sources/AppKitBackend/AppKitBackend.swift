import AppKit
import Metal
import DebugFeatures

@_spi(Backends) import SwiftCrossUI

#if SCUI_DEBUG
    import InputEvent
#endif

extension App {
    public typealias Backend = AppKitBackend

    public var backend: AppKitBackend {
        AppKitBackend()
    }
}

public final class AppKitBackend: FullAppBackend, BackendFeatures.WindowLevels, BackendFeatures.AlertMessages {
    public typealias Window = NSCustomWindow
    public typealias Widget = NSView
    public typealias Alert = NSAlert

    public let defaultTableRowContentHeight = 20
    public let defaultTableCellVerticalPadding = 4
    public let defaultPaddingAmount = 10
    public let requiresToggleSwitchSpacer = false
    public let requiresImageUpdateOnScaleFactorChange = false
    public let supportsMultipleWindows = true
    public let deviceClass = DeviceClass.desktop
    public let supportedDatePickerStyles: [BackendDatePickerStyle] = [
        .automatic, .graphical, .compact,
    ]
    /// NSDatePicker's `.clockAndCalendar` draws a clock face for a time, so `.clock` is the native picker here.
    /// NSDatePicker 的 `.clockAndCalendar` 為時間畫鐘面，所以 `.clock` 在這裡就是原生選擇器。
    public let nativeTimePresentation: TimePickerPresentation? = .clock
    public let supportedPickerStyles: [BackendPickerStyle] = [
        .menu,
        .segmented,
        .radioGroup,
        // Drawn by `WheelPicker`. 由 `WheelPicker` 繪製。
        .wheel,
    ]
    public let canOverrideWindowColorScheme = true
    public let restoresWindowFrames = true

    var borderedButtonPadding: SIMD2<Int>?

    /// The Metal device chosen by `-GPU N`, and the observer that hears about a
    /// GPU being unplugged. See `AppKitBackend+GraphicsAdapters.swift`.
    /// 由 `-GPU N` 所選定的 Metal 裝置，以及那個「聽取 GPU 被拔除」的 observer。
    /// 見 `AppKitBackend+GraphicsAdapters.swift`。
    var metalDevice: (any MTLDevice)?
    var metalDeviceObserver: NSObjectProtocol?
    var adapterRemovedHandler: (() -> Void)? {
        get { Self.currentAdapterRemovedHandler }
        set { Self.currentAdapterRemovedHandler = newValue }
    }
    @MainActor static var currentAdapterRemovedHandler: (() -> Void)?

    /// The one frame clock, and the handler it feeds.
    ///
    /// Instance storage for the link and the timer, and a TYPE property for the
    /// handler, because a `CADisplayLink`'s target must be an `NSObject` and the
    /// backend is not one. There is exactly one clock per process, so a type
    /// property loses nothing.
    ///
    /// 那唯一一個 frame clock，以及它所餵養的 handler。
    ///
    /// link 與 timer 是實例屬性，handler 則是**型別**屬性——因為 `CADisplayLink` 的 target 必須是
    /// 一個 `NSObject`，而這個 backend 不是。每個行程恰好只有一個時鐘，因此改用型別屬性不損失任何東西。
    /// Held as `Any` because `CADisplayLink` is macOS 14+ and this type is not.
    /// 以 `Any` 持有，因為 `CADisplayLink` 是 macOS 14+ 而這個型別不是。
    var frameClockLink: Any?
    var frameClockTimer: Timer?
    var frameClockHandler: (@MainActor (Double) -> Void)? {
        get { Self.currentFrameClockHandler }
        set { Self.currentFrameClockHandler = newValue }
    }
    @MainActor static var currentFrameClockHandler: (@MainActor (Double) -> Void)?

    /// A text field kept only to measure with, configured exactly like the ones
    /// ``createTextView`` hands out.
    ///
    /// **It exists because `boundingRect` and `NSTextField` disagree, and the
    /// disagreement is one-directional.** Measured on 2026-09-10, system font 12:
    /// "Row 99: eager VStack child" is 155.3 pt by `boundingRect` and 159.3 pt by
    /// the field that draws it -- and the same 4 pt gap appeared on every string
    /// tried, at every size. Sizing a container from the smaller number cuts the
    /// last glyph off its widest child, which is exactly what P34's two-digit rows
    /// showed: rows 0 to 9 ended at x=316 and every row from 10 up stopped dead at
    /// x=319, mid-"d".
    ///
    /// Asking the drawing widget itself is the only version of this that cannot
    /// drift: whatever the field decides it needs, that is the number.
    ///
    /// 一個只為了量測而存在的文字欄位，其設定與 ``createTextView`` 交出去的那些完全相同。
    ///
    /// **它之所以存在，是因為 `boundingRect` 與 `NSTextField` 不一致，而且不一致的方向是固定的。**
    /// 2026-09-10 量測，系統字型 12：「Row 99: eager VStack child」以 `boundingRect` 是 155.3 pt，
    /// 以真正畫它的那個欄位則是 159.3 pt——而所試過的每一個字串、每一個字級都出現同樣的 4 pt 差。
    /// 依較小的那個數字決定容器寬度，會把它最寬的子元件的最後一個字形切掉；而那正是 P34 兩位數的列
    /// 所呈現的樣子：第 0 至 9 列止於 x=316，第 10 列以後每一列都硬生生停在 x=319，切在「d」的中間。
    ///
    /// 去問那個負責繪製的 widget 本身，是這件事唯一不會漂移的做法：它說它需要多少，那就是多少。
    private lazy var textMeasurementField: NSTextField = {
        let field = NSTextField(wrappingLabelWithString: "")
        field.allowsEditingTextAttributes = true
        field.isSelectable = false
        field.cell?.truncatesLastVisibleLine = true
        return field
    }()

    public var scrollBarWidth: Int {
        // We assume that all scrollers have their controlSize set to `.regular` by default.
        // The internet seems to indicate that this is true regardless of any system wide
        // preferences etc.
        if NSScroller.preferredScrollerStyle == .overlay {
            0
        } else {
            Int(
                NSScroller.scrollerWidth(
                    for: .regular,
                    scrollerStyle: NSScroller.preferredScrollerStyle
                ).rounded(.awayFromZero)
            )
        }
    }

    private let appDelegate = NSCustomApplicationDelegate()

    /// See currentAppPhase(). The phase last given to the root environment, so an activation
    /// notification that does not change it does not refresh every window. / 見 currentAppPhase()。最後交給根環境的 phase,
    /// 讓沒有改變它的啟用通知不會更新每一個視窗。
    var appHasBeenActive = false
    var reportedAppPhase: AppPhase?

    /// See `AppKitBackend+TextSize.swift`. / 見 `AppKitBackend+TextSize.swift`。
    let textSize = MacTextSize()

    // Depending on the calendar, era is either necessary or must be omitted. Making the wrong
    // choice for the current calendar means the cursor position is reset after every keystroke. I
    // know of no simple way to tell whether NSDatePicker requires or forbids eras for a given
    // calendar, so in lieu of that I have hardcoded the calendar identifiers.
    private let calendarsRequiringEra: Set<Calendar.Identifier> = [
        .buddhist,
        .coptic,
        .ethiopicAmeteAlem,
        .ethiopicAmeteMihret,
        .indian,
        .islamic,
        .islamicCivil,
        .islamicTabular,
        .islamicUmmAlQura,
        .japanese,
        .persian,
        .republicOfChina,
    ]

    public init() {
        NSApplication.shared.delegate = appDelegate
    }

    public func runMainLoop(_ callback: @escaping @MainActor () -> Void) {
        // Immediately set up the default menus so that the Window menu can populate
        // correctly.
        MenuBar.setUpMenuBar(extraMenus: [])

        // Inside a pool of its own: this runs before NSApplication.run, so nothing else
        // drains what the first window's build and layout autorelease, and the main thread's
        // default pool never drains. Every view touched then stayed alive: P119 found the
        // first split views' containers at a retain count of 64 against 3 for later ones,
        // never released (2026-11-19).
        // 放在自己的 pool 裡：這段在 NSApplication.run 之前執行，第一個視窗建置與排版時 autorelease 的物件沒有別人
        // 清掉，而主執行緒預設的 pool 永遠不會清空。當時碰過的每個 view 都一直活著:P119 發現最早的分割視圖容器 retain
        // 計數是 64，後來的只有 3，而且從未被釋放(2026-11-19)。
        autoreleasepool { callback() }
        NSApplication.shared.activate(ignoringOtherApps: true)
        NSApplication.shared.run()
    }

    public func createWindow(withDefaultSize defaultSize: SIMD2<Int>?, id: String) -> Window {
        // For bundled apps, the default activation policy is `regular`, but for unbundled
        // apps without an Info.plist the default is `prohibited` -- i.e. the app can't
        // create windows. We override that here.
        NSApplication.shared.setActivationPolicy(.regular)

        let window = NSCustomWindow(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: CGFloat(defaultSize?.x ?? 0),
                height: CGFloat(defaultSize?.y ?? 0)
            ),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: true
        )
        window.delegate = window.customDelegate
        window.windowController?.shouldCascadeWindows = false

        // NB: If this isn't set, AppKit will crash within -[NSApplication run]
        // the *second* time `openWindow` is called. I have absolutely no idea
        // why.
        window.isReleasedWhenClosed = false

        // For some strange reason, AppKit is refusing to restore the window's
        // persisted size, so for now we just fetch the persisted state ourselves
        // to parse out the window size and manually apply it to the restored window.
        let savedSize: SIMD2<Int>?
        if let state = UserDefaults.standard.string(forKey: "NSWindow Frame \(id)") {
            // Format: window.x window.y window.w window.h screen.x screen.y screen.w screen.h
            //   E.g. "10 25 100 100 0 0 3440 1440"
            let parts = state.split(separator: " ")
            if parts.count == 8 {
                let widthString = parts[2]
                let heightString = parts[3]
                if let width = Int(widthString), let height = Int(heightString) {
                    savedSize = SIMD2(width, height)
                } else {
                    savedSize = nil
                }
            } else {
                savedSize = nil
            }
        } else {
            savedSize = nil

            // Note that window.center doesn't actually center the window. It centers
            // it horizontally, but its vertical location is chosen by AppKit to be
            // "pleasing" (based off the golden ratio apparently?)
            window.center()
        }

        _ = window.setFrameAutosaveName(id)

        if let savedSize {
            var frame = window.frame
            frame.origin.y -= CGFloat(savedSize.y) - frame.size.height
            frame.size = CGSize(width: savedSize.x, height: savedSize.y)

            // If we set the window bigger than its target screen, then AppKit crashes,
            // so we limit the restored window size to the size of the target screen.
            if let screenFrame = window.screen?.visibleFrame {
                frame.size.width = min(frame.size.width, screenFrame.size.width)
                frame.size.height = min(frame.size.height, screenFrame.size.height)
            }

            window.setFrame(frame, display: true, animate: false)
        }

        // **An action-file run opens at a fixed place and size** (2026-11-14, the
        // user's rule for every platform, so CI replays start alike): the app's
        // default size, not a size saved by an earlier run, with the top-left at
        // `DebugFeatures.replayWindowOffset` from the visible frame's top-left corner,
        // as GtkBackend and WinUIBackend place theirs. Placed before it is shown.
        // **動作檔執行時，視窗開在固定的位置與大小**(2026-11-14,使用者對每個平台的規則，讓 CI 的重放起點一致):
        // 用 app 的預設大小，而不是先前執行存下的大小；左上角在可見區域左上角往內 `DebugFeatures.replayWindowOffset`,
        // 與 GtkBackend、WinUIBackend 相同。在顯示之前擺好。
        if DebugFeatures.replaysActionFile, let screen = window.screen ?? NSScreen.main {
            if let defaultSize {
                window.setContentSize(NSSize(width: defaultSize.x, height: defaultSize.y))
            }
            let visible = screen.visibleFrame
            window.setFrameTopLeftPoint(
                NSPoint(
                    x: visible.minX + CGFloat(DebugFeatures.replayWindowOffset.x),
                    y: visible.maxY - CGFloat(DebugFeatures.replayWindowOffset.y)
                )
            )
        }

        return window
    }

    public func updateWindow(_ window: Window, environment: EnvironmentValues) {
        window.appearance = environment.colorScheme.nsAppearance
    }

    public func size(ofWindow window: Window) -> SIMD2<Int> {
        let contentRect = window.contentRect(forFrameRect: window.frame)
        return SIMD2(
            Int(contentRect.width.rounded(.towardZero)),
            Int((contentRect.height - window.bottomBarHeight).rounded(.towardZero))
        )
    }

    /// The screen's visible frame (without the menu bar and the Dock) from the
    /// window's top-left corner, as a content size. AppKit's y grows upwards,
    /// so the room runs from the window's top edge down to the visible
    /// frame's bottom. Written 2026-10-29 on Windows and not compiled there.
    /// 螢幕的可見範圍(扣掉選單列與 Dock)從視窗左上角起算，換成內容尺寸。AppKit 的 y 向上增加，所以空間是從視窗上緣
    /// 到可見範圍的下緣。2026-10-29 在 Windows 上寫成，未在那裡編譯。
    public func maximumSizeOnScreen(ofWindow window: Window) -> SIMD2<Int>? {
        guard let screen = window.screen ?? NSScreen.main else { return nil }
        let visible = screen.visibleFrame
        let left = min(max(window.frame.minX, visible.minX), visible.maxX)
        let top = max(min(window.frame.maxY, visible.maxY), visible.minY)
        let room = NSRect(
            x: left, y: visible.minY, width: visible.maxX - left, height: top - visible.minY
        )
        let content = window.contentRect(forFrameRect: room)
        return SIMD2(
            Int(content.width.rounded(.towardZero)),
            Int((content.height - window.bottomBarHeight).rounded(.towardZero))
        )
    }

    public func isWindowProgrammaticallyResizable(_ window: Window) -> Bool {
        !window.styleMask.contains(.fullScreen)
    }

    public func setSize(ofWindow window: Window, to newSize: SIMD2<Int>) {
        // `setContentSize` keeps the bottom-left corner, so a height change moves the
        // top edge. An action-file run keeps the top-left where createWindow put it,
        // because the file's coordinates are measured from there.
        // `setContentSize` 保留左下角，高度改變時上緣會移動。動作檔執行時保留 createWindow 擺好的左上角，
        // 因為檔案的座標是從那裡量的。
        let topLeft = NSPoint(x: window.frame.minX, y: window.frame.maxY)
        window.setContentSize(
            NSSize(width: CGFloat(newSize.x), height: CGFloat(newSize.y) + window.bottomBarHeight)
        )
        if DebugFeatures.replaysActionFile {
            window.setFrameTopLeftPoint(topLeft)
        }
    }

    public func setSizeLimits(
        ofWindow window: Window,
        minimum minimumSize: SIMD2<Int>,
        maximum maximumSize: SIMD2<Int>?
    ) {
        window.contentMinSize = CGSize(
            width: CGFloat(minimumSize.x), height: CGFloat(minimumSize.y) + window.bottomBarHeight
        )
        window.contentMaxSize =
            if let maximumSize {
                CGSize(width: CGFloat(maximumSize.x), height: CGFloat(maximumSize.y) + window.bottomBarHeight)
            } else {
                CGSize(width: Double.infinity, height: .infinity)
            }
    }

    public func setResizeHandler(
        ofWindow window: Window,
        to action: @escaping (SIMD2<Int>) -> Void
    ) {
        window.customDelegate.setResizeHandler(action)
    }

    public func setTitle(ofWindow window: Window, to title: String) {
        window.title = title
    }

    public func setBehaviors(
        ofWindow window: Window,
        closable: Bool,
        minimizable: Bool,
        resizable: Bool
    ) {
        if closable {
            window.styleMask.insert(.closable)
        } else {
            window.styleMask.remove(.closable)
        }

        if minimizable {
            window.styleMask.insert(.miniaturizable)
        } else {
            window.styleMask.remove(.miniaturizable)
        }

        if resizable {
            window.styleMask.insert(.resizable)
        } else {
            window.styleMask.remove(.resizable)
        }
    }

    /// Every level: `NSWindow.level` is the whole feature on macOS.
    ///
    /// Unlike Wayland, which refuses to let a client raise itself above another
    /// application, the window server honours a floating level from any app, so
    /// there is no platform on which this backend runs that has to answer with a
    /// shorter list.
    public let supportedWindowLevels: [WindowLevel] = [.automatic, .normal, .floating]

    public func setLevel(ofWindow window: Window, to level: WindowLevel) {
        // `.floating` is the only level that is not the default, and only levels
        // listed above ever reach here.
        window.level = level == .floating ? .floating : .normal
    }

    public func setChild(ofWindow window: Window, to child: Widget) {
        window.mainChild = child
        window.installContent()
    }

    public func show(window: Window) {
        window.makeKeyAndOrderFront(nil)

        #if SCUI_DEBUG
            // Only ever fires for the first window, and only when -actionfile
            // was passed. See InputEvent's ActionFileReplay.
            // 僅對第一個視窗生效，且僅在有傳入 -actionfile 時。詳見 InputEvent 的 ActionFileReplay。
            // `taplabel`: the first shown button or text field with that text in the
            // key window, as the middle of it from the content view's top-left.
            // `taplabel`:key 視窗中第一個顯示中、文字相同的按鈕或文字欄位，以它的中心相對於 content view 左上角表示。
            ActionFileReplay.locateLabel = { label in
                DispatchQueue.main.sync {
                    MainActor.assumeIsolated {
                        let window =
                            NSApp.keyWindow ?? NSApp.mainWindow
                            ?? NSApp.windows.first { $0.isVisible }
                        guard let content = window?.contentView else { return nil }
                        @MainActor func find(_ view: NSView) -> NSView? {
                            if view.isHidden { return nil }
                            if let button = view as? NSButton, button.title == label || button.toolTip == label {
                                return button
                            }
                            if let field = view as? NSTextField, field.stringValue == label {
                                return field
                            }
                            for subview in view.subviews.reversed() {
                                if let found = find(subview) { return found }
                            }
                            return nil
                        }
                        guard let found = find(content) else { return nil }
                        let frame = found.convert(found.bounds, to: content)
                        let y = content.isFlipped ? frame.midY : content.bounds.height - frame.midY
                        return (x: Double(frame.midX), y: Double(y))
                    }
                }
            }
            ActionFileReplay.replayIfRequested()

        #endif
    }

    public func activate(window: Window) {
        window.makeKeyAndOrderFront(nil)
    }

    public func setApplicationMenu(
        _ submenus: [ResolvedMenu.Submenu],
        environment: EnvironmentValues
    ) {
        MenuBar.setUpMenuBar(extraMenus: submenus.map {
            Self.renderSubmenu($0, environment: environment)
        })
    }

    public func close(window: Window) {
        window.close()
    }

    public func setCloseHandler(
        ofWindow window: Window,
        to action: @escaping () -> Void
    ) {
        window.customDelegate.setCloseHandler(action)
    }

    /// Installs a synchronous close-veto callback. AppKit calls this before
    /// `windowWillClose`, allowing applications to ask for confirmation first.
    public func setShouldCloseHandler(
        ofWindow window: Window,
        to action: @escaping () -> Bool
    ) {
        window.customDelegate.setShouldCloseHandler(action)
    }

    public func openExternalURL(_ url: URL) throws {
        NSWorkspace.shared.open(url)
    }

    public func revealFile(_ url: URL) throws {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    static func renderMenuItem(
        _ item: ResolvedMenu.Item,
        environment: EnvironmentValues
    ) -> NSMenuItem {
        switch item {
            case .button(let label, let action):
                // The shortcut arrives in the ENVIRONMENT, on the same line as
                // `isEnabled` and for the same reason -- see
                // `EnvironmentValues.keyboardShortcut`. The environment is what
                // GTK and WinUI read too, and two mechanisms for one feature is
                // worse than either.
                //
                // Custom subclass is used to keep strong reference to action
                // wrapper.
                //
                // The key equivalent goes in LOWERCASED, with Shift carried by
                // the modifier mask alone. **An uppercase `keyEquivalent`
                // already means Shift to AppKit**, so passing "E" for
                // `.keyboardShortcut("e", modifiers: [.command, .shift])` would
                // ask for Shift twice and the item would answer to neither
                // Cmd-E nor Cmd-Shift-E reliably.
                //
                // 快捷鍵是從 **environment** 來的,與 `isEnabled` 在同一行、基於同一個理由——見
                // `EnvironmentValues.keyboardShortcut`。GTK 與 WinUI 讀的也是 environment,而「一個功能
                // 兩套機制」比其中任何一套都糟。
                //
                // key equivalent 以**小寫**放入,Shift 單獨由 modifier mask 承載。**對 AppKit 來說,
                // 大寫的 `keyEquivalent` 本身就意謂 Shift**,因此為
                // `.keyboardShortcut("e", modifiers: [.command, .shift])` 傳入 "E",等於要了兩次
                // Shift,而該項目對 Cmd-E 與 Cmd-Shift-E 都不會穩定回應。
                let shortcut = environment.keyboardShortcut
                let renderedItem = NSCustomMenuItem(
                    title: label,
                    action: nil,
                    keyEquivalent: shortcut.map { String($0.key.character).lowercased() } ?? ""
                )
                if let shortcut {
                    renderedItem.keyEquivalentModifierMask = Self.modifierMask(for: shortcut)
                }
                if let action, environment.isEnabled {
                    let wrappedAction = Action(action)
                    renderedItem.actionWrapper = wrappedAction
                    renderedItem.action = #selector(wrappedAction.run)
                    renderedItem.target = wrappedAction
                }
                return renderedItem
            case .toggle(let label, let value, let onChange):
                // Custom subclass is used to keep strong reference to action
                // wrapper.
                let renderedItem = NSCustomMenuItem(
                    title: label,
                    action: nil,
                    keyEquivalent: ""
                )
                renderedItem.isOn = value

                if environment.isEnabled {
                    let wrappedAction = Action {
                        onChange(!renderedItem.isOn)
                    }
                    renderedItem.actionWrapper = wrappedAction
                    renderedItem.action = #selector(wrappedAction.run)
                    renderedItem.target = wrappedAction
                }

                return renderedItem
            case .separator:
                return NSCustomMenuItem.separator()
            case .submenu(let submenu):
                return renderSubmenu(submenu, environment: environment)
            case .modifiedEnvironment(let item, let modification):
                return renderMenuItem(
                    item,
                    environment: modification(environment)
                )
        }
    }

    static func renderSubmenu(
        _ submenu: ResolvedMenu.Submenu,
        environment: EnvironmentValues
    ) -> NSMenuItem {
        let renderedMenu = NSMenu()
        renderedMenu.items = submenu.content.items.map {
            Self.renderMenuItem($0, environment: environment)
        }

        let menuItem = NSMenuItem()
        menuItem.title = submenu.label
        menuItem.submenu = renderedMenu
        return menuItem
    }

    public func runInMainThread(action: @escaping @MainActor () -> Void) {
        DispatchQueue.main.async {
            action()
        }
    }

    /// The app phase: active until the app has been active once, then NSApplication's own. Real
    /// SwiftUI reports .active at launch and no change after (measured 2026-11-10, launched from
    /// Terminal, which never makes the app active); reading isActive alone gave .inactive throughout.
    /// app phase:在 App 成為過作用中之前是 active,之後依 NSApplication 本身。SwiftUI 啟動時回報 .active,之後不變
    /// (2026-11-10 實測，從 Terminal 啟動，App 從未成為作用中);只讀 isActive 則一直是 .inactive。
    func currentAppPhase() -> AppPhase {
        let (phase, beenActive) = Self.phase(active: NSApplication.shared.isActive, beenActive: appHasBeenActive)
        appHasBeenActive = beenActive
        return phase
    }

    /// The rule, apart from AppKit so it can be tested: active while `active`, or while it never
    /// has been; otherwise inactive. Returns the phase and whether it has now been active. Used for
    /// the app (isActive) and for each window (isKeyWindow).
    /// 規則本身，與 AppKit 分開以便測試：`active` 時，或從未 active 過時為 active,否則 inactive。回傳 phase
    /// 與現在是否已 active 過。App(isActive)與每個視窗(isKeyWindow)都用它。
    nonisolated static func phase(active: Bool, beenActive: Bool) -> (AppPhase, Bool) {
        let been = beenActive || active
        return (active || !been ? .active : .inactive, been)
    }

    /// The scene phase a window reports now, by the same rule `computeWindowEnvironment`
    /// applies. 視窗此刻回報的 scene phase,規則與 `computeWindowEnvironment` 相同。
    @MainActor
    static func scenePhase(of window: NSCustomWindow) -> ScenePhase {
        phase(active: window.isKeyWindow, beenActive: window.hasBeenKey).0 == .active ? .active : .inactive
    }

    public func computeRootEnvironment(defaultEnvironment: EnvironmentValues) -> EnvironmentValues {
        let isDark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        let phase = currentAppPhase()
        reportedAppPhase = phase
        return
            defaultEnvironment
                .with(\.colorScheme, isDark ? .dark : .light)
                .with(\.appPhase, phase)
                .followingTextSize(of: self)
    }
}

extension AppKitBackend {
    public func setRootEnvironmentChangeHandler(
        to action: @escaping @Sendable @MainActor () -> Void
    ) {
        DistributedNotificationCenter.default.addObserver(
            forName: .AppleInterfaceThemeChangedNotification,
            object: nil,
            queue: OperationQueue.main
        ) { _ in
            Task { @MainActor in
                action()
            }
        }

        // Accessibility > Display > Text size. / 「輔助使用 > 顯示器 > 文字大小」。
        textSize.observe(action)

        // This doesn't strictly affect the root environment, but it does require us
        // to re-compute the app's layout, and this is how backends should trigger top
        // level updates. AppKit posts it to the app's own notification center: an
        // app launched with a mouse attached starts out reporting the overlay style
        // and switches to legacy a moment later, and a distributed observer never
        // heard it, so layouts kept a scroll bar width of 0 and P8's strip had its
        // labels under the 15 point scroller (2026-10-19).
        // 這並不直接影響根環境，但需要重新計算 app 的版面，而這就是 backend 觸發頂層更新的方式。AppKit 把它發在 app
        // 自己的 notification center:接上滑鼠時啟動的 app 一開始回報 overlay 樣式，稍後才改成 legacy,而 distributed
        // observer 從來收不到，所以版面一直用寬度 0 的捲軸,P8 那條水平內容的標籤因此在 15 點的捲軸底下(2026-10-19)。
        NotificationCenter.default.addObserver(
            forName: NSScroller.preferredScrollerStyleDidChangeNotification,
            object: nil,
            queue: OperationQueue.main
        ) { _ in
            // Self.scrollBarWidth has changed
            Task { @MainActor in
                action()
            }
        }

        NotificationCenter.default.addObserver(
            forName: .NSSystemTimeZoneDidChange,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                action()
            }
        }

        // For updating views that rely on `appPhase`
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                if self.currentAppPhase() != self.reportedAppPhase { action() }
            }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                if self.currentAppPhase() != self.reportedAppPhase { action() }
            }
        }
    }

    public func computeWindowEnvironment(
        window: Window,
        rootEnvironment: EnvironmentValues
    ) -> EnvironmentValues {
        window.lastBackingScaleFactor = window.backingScaleFactor
        let (windowPhase, beenKey) = Self.phase(active: window.isKeyWindow, beenActive: window.hasBeenKey)
        window.hasBeenKey = beenKey

        let scenePhase: ScenePhase = windowPhase == .active ? .active : .inactive
        window.reportedScenePhase = scenePhase

        return rootEnvironment
            .with(\.windowScaleFactor, window.backingScaleFactor)
            .with(\.scenePhase, scenePhase)
    }

    public func setWindowEnvironmentChangeHandler(
        of window: Window,
        to action: @escaping @Sendable @MainActor () -> Void
    ) {
        // One set of observers per window: the tokens are kept on the window,
        // the previous set is removed when the handler is replaced, and
        // `windowWillClose` removes the last. The blocks hold the window weakly,
        // so a closed window is not kept alive by NotificationCenter.
        // 每個視窗一組 observer:token 保存在視窗上，替換 handler 時移除前一組，`windowWillClose`
        // 移除最後一組。block 以 weak 持有視窗，因此關閉的視窗不會被 NotificationCenter 留住。
        window.removeEnvironmentObservers()

        // For updating window scale factor
        // 用於更新視窗縮放倍率
        let backing = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeBackingPropertiesNotification,
            object: window,
            queue: .main
        ) { [weak window] _ in
            Task { @MainActor in
                guard let window else { return }
                let backingScaleFactorChanged =
                    window.lastBackingScaleFactor != window.backingScaleFactor

                if backingScaleFactorChanged {
                    action()
                }
            }
        }

        // For updating views that rely on `scenePhase`. Only this window's key
        // changes: its scene phase is read from its own `isKeyWindow`, so
        // another window becoming key has nothing to tell it -- and when focus
        // moves between two windows, each receives its own notification.
        // 用於更新依賴 `scenePhase` 的 view。只看本視窗的 key 變化：它的 scene phase 讀的是它自己的
        // `isKeyWindow`,別的視窗成為 key 對它沒有要說的——焦點在兩個視窗間移動時，兩者各自收到自己的通知。
        // Only when the phase this window reports changes (as GtkBackend and WinUIBackend
        // check, 96a63717): every call is a full update of the window. The first
        // didBecomeKey at launch changes nothing -- the phase reads active until the window
        // has been key -- and calling through anyway re-evaluated P2's root body three
        // more times at launch (5 -> 8, 2026-11-12).
        // 只在本視窗回報的 phase 改變時呼叫(與 GtkBackend、WinUIBackend 相同，96a63717):每次呼叫都是整個視窗的完整
        // 更新。啟動時第一次 didBecomeKey 什麼都沒改變——成為 key 之前 phase 就讀作 active——照樣呼叫時，P2 的 root
        // body 在啟動時多求值了三次(5 -> 8,2026-11-12)。
        let becameKey = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: window,
            queue: .main
        ) { [weak window] _ in
            Task { @MainActor in
                guard let window else { return }
                // Keep `hasBeenKey` current even when nothing is laid out, or a later
                // resign would read the phase as still active (never been key).
                // 即使不排版也更新 `hasBeenKey`,否則之後失去 key 時會把 phase 讀成仍是 active(從未成為 key)。
                window.hasBeenKey = window.hasBeenKey || window.isKeyWindow
                if Self.scenePhase(of: window) != window.reportedScenePhase { action() }
            }
        }
        let resignedKey = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: window,
            queue: .main
        ) { [weak window] _ in
            Task { @MainActor in
                guard let window else { return }
                // Keep `hasBeenKey` current even when nothing is laid out, or a later
                // resign would read the phase as still active (never been key).
                // 即使不排版也更新 `hasBeenKey`,否則之後失去 key 時會把 phase 讀成仍是 active(從未成為 key)。
                window.hasBeenKey = window.hasBeenKey || window.isKeyWindow
                if Self.scenePhase(of: window) != window.reportedScenePhase { action() }
            }
        }

        window.environmentObservers = [backing, becameKey, resignedKey]
    }

    public func setIncomingURLHandler(to action: @escaping (URL) -> Void) {
        appDelegate.onOpenURLs = { urls in
            for url in urls {
                action(url)
            }
        }
    }

    public func show(widget: Widget) {}

    public func createContainer() -> Widget {
        let container = AppKitHitTestingContainer()
        container.translatesAutoresizingMaskIntoConstraints = false

        // Explicitly not clipping: on a modern macOS SDK `NSView.clipsToBounds`
        // defaults to true, so without this every container would be a clipped
        // container and the two would be indistinguishable. A dump of a running
        // app showed 199 of 199 `AppKitHitTestingContainer`s with
        // `clipsToBounds == true`, none of them asked to be; P44's control cell,
        // which must let an oversized child spill, came out the frame's size on
        // macOS while iOS and Android both spilled.
        //
        // 明確地不裁切：在現代的 macOS SDK 上，`NSView.clipsToBounds` 預設是 true,少了這一步，這個
        // backend 所建立的每一個容器都會是「已裁切的容器」，兩者無從區分。傾印執行中 app 的 view tree 時,
        // 199 個 `AppKitHitTestingContainer` 中有 199 個回報 `clipsToBounds == true`,而它們都沒有被要求
        // 這麼做;P44 那個「必須讓過大的子元件溢出」的對照格，在 macOS 上量得等於 frame 的尺寸，而
        // iOS 與 Android 都會溢出。
        container.clipsToBounds = false
        container.layer?.masksToBounds = false
        return container
    }

    public func removeAllChildren(of container: Widget) {
        container.subviews = []
    }

    public func insert(_ child: Widget, into container: Widget, at index: Int) {
        container.subviews.insert(child, at: index)
        child.translatesAutoresizingMaskIntoConstraints = false
    }

    public func swap(childAt firstIndex: Int, withChildAt secondIndex: Int, in container: NSView) {
        assert(
            container.subviews.indices.contains(firstIndex)
                && container.subviews.indices.contains(secondIndex),
            """
            attempted to swap container child out of bounds; container count \
            = \(container.subviews.count); firstIndex = \(firstIndex); \
            secondIndex = \(secondIndex)
            """
        )

        container.subviews.swapAt(firstIndex, secondIndex)
    }

    public func setPosition(ofChildAt index: Int, in container: Widget, to position: SIMD2<Int>) {
        assert(
            container.subviews.indices.contains(index),
            """
            attempted to set position of non-existent container child; container \
            count = \(container.subviews.count); index = \(index); position = \
            \(position)
            """
        )

        let child = container.subviews[index]

        var foundConstraint = false
        for constraint in container.constraints {
            if constraint.firstAnchor === child.leftAnchor
                && constraint.secondAnchor === container.leftAnchor
            {
                constraint.constant = CGFloat(position.x)
                foundConstraint = true
                break
            }
        }

        if !foundConstraint {
            let constraint = child.leftAnchor.constraint(
                equalTo: container.leftAnchor,
                constant: CGFloat(position.x)
            )
            constraint.isActive = true
        }

        foundConstraint = false
        for constraint in container.constraints {
            if constraint.firstAnchor === child.topAnchor
                && constraint.secondAnchor === container.topAnchor
            {
                constraint.constant = CGFloat(position.y)
                foundConstraint = true
                break
            }
        }

        if !foundConstraint {
            child.topAnchor.constraint(
                equalTo: container.topAnchor,
                constant: CGFloat(position.y)
            ).isActive = true
        }
    }

    public func remove(childAt index: Int, from container: Widget) {
        container.subviews.remove(at: index)
    }

    public func createColorableRectangle() -> Widget {
        let widget = NSView()
        widget.wantsLayer = true
        return widget
    }

    public func setColor(ofColorableRectangle widget: Widget, to color: Color.Resolved) {
        widget.layer?.backgroundColor = color.nsColor.cgColor
    }

    public func createCornerRadiusContainer(wrapping child: Widget) -> Widget {
        child
    }

    public func setCornerRadius(of widget: Widget, to radius: Int) {
        widget.clipsToBounds = true
        widget.wantsLayer = true
        widget.layer?.cornerRadius = CGFloat(radius)
    }

    public func naturalSize(of widget: Widget) -> SIMD2<Int> {
        if let spinner = widget.subviews.first as? NSProgressIndicator,
           spinner.style == .spinning
        {
            let size = spinner.intrinsicContentSize
            return SIMD2(
                Int(size.width),
                Int(size.height)
            )
        }
        let size = widget.intrinsicContentSize
        return SIMD2(
            Int(size.width),
            Int(size.height)
        )
    }

    public func setSize(of widget: Widget, to size: SIMD2<Int>) {
        setSize(of: widget, to: ProposedViewSize(ViewSize(Double(size.x), Double(size.y))))
    }

    func setSize(of widget: Widget, to proposedSize: ProposedViewSize) {
        var foundConstraint = false
        for constraint in widget.constraints where isSizeConstraint(constraint, of: widget, .width) {
            if let proposedWidth = proposedSize.width {
                constraint.constant = CGFloat(proposedWidth)
                constraint.isActive = true
            } else {
                constraint.isActive = false
            }
            foundConstraint = true
            break
        }

        if !foundConstraint, let proposedWidth = proposedSize.width {
            widget.widthAnchor.constraint(equalToConstant: proposedWidth).isActive = true
        }

        foundConstraint = false
        for constraint in widget.constraints where isSizeConstraint(constraint, of: widget, .height) {
            if let proposedHeight = proposedSize.height {
                constraint.constant = CGFloat(proposedHeight)
                constraint.isActive = true
            } else {
                constraint.isActive = false
            }
            foundConstraint = true
            break
        }

        if !foundConstraint, let proposedHeight = proposedSize.height {
            widget.heightAnchor.constraint(equalToConstant: proposedHeight).isActive = true
        }
    }

    /// Whether `constraint` is one `setSize` made: `widget.<attribute> == constant`,
    /// a plain `NSLayoutConstraint` with no second item.
    ///
    /// Matching the first anchor alone took AppKit's own constraints too. Once a
    /// layout pass has run, an NSScrollView holds autoresizing constraints for its
    /// clip view, and the search took one of those for the scroll view's width and
    /// wrote the size into it: P8's vertical ScrollViews came out 520 wide and 0
    /// high and drew nothing. A GeometryReader is what made it happen, because its
    /// `originInWindow` runs `layoutSubtreeIfNeeded` before those scroll views were
    /// first sized, so the clip view's constraints already existed; any
    /// GeometryReader in a window blanked every vertical ScrollView in it
    /// (2026-10-18).
    ///
    /// `constraint` 是否為 `setSize` 自己建立的那一條:`widget.<attribute> == 常數`,一條沒有第二個
    /// item 的一般 `NSLayoutConstraint`。
    ///
    /// 只比對第一個 anchor,會連 AppKit 自己的 constraint 也一併取走。排版跑過一次之後,NSScrollView 會持有
    /// 其 clip view 的 autoresizing constraint,而搜尋把其中一條當成捲動視圖的寬度、把尺寸寫了進去:P8 的
    /// 垂直 ScrollView 變成 520 寬、0 高，什麼也沒畫。促成此事的是 GeometryReader:它的 `originInWindow`
    /// 在那些捲動視圖第一次被設定尺寸之前就執行了 `layoutSubtreeIfNeeded`,所以 clip view 的 constraint
    /// 已經存在;視窗裡只要有任何 GeometryReader,其中每一個垂直 ScrollView 都是空白(2026-10-18)。
    private func isSizeConstraint(
        _ constraint: NSLayoutConstraint,
        of widget: NSView,
        _ attribute: NSLayoutConstraint.Attribute
    ) -> Bool {
        type(of: constraint) == NSLayoutConstraint.self
            && constraint.firstItem === widget
            && constraint.firstAttribute == attribute
            && constraint.secondItem == nil
            && constraint.relation == .equal
    }

    public func createTooltipContainer(wrapping child: NSView) -> NSView {
        child
    }

    public func updateTooltipContainer(_ widget: NSView, tooltip: String) {
        widget.toolTip = tooltip
    }

    public func size(
        of text: String,
        whenDisplayedIn widget: Widget,
        proposedWidth: Int?,
        proposedHeight: Int?,
        environment: EnvironmentValues
    ) -> SIMD2<Int> {
        let proposedSize = NSSize(
            width: proposedWidth.map(Double.init) ?? .greatestFiniteMagnitude,
            height: proposedHeight.map(Double.init) ?? .greatestFiniteMagnitude
        )

        // Ask the kind of widget that will draw this text how much room it needs,
        // rather than asking the string. `NSTextField` reports 4 pt more than
        // `NSString.boundingRect` for the same string, font and attributes, and a
        // container sized from the smaller number clips its widest child.
        //
        // Only for `NSTextField`. A `TextEditor` is an `NSTextView` with zero
        // container inset and no fragment padding, which is a different metric,
        // and swapping it for one measured here without measuring it there would
        // be trading a known gap for an unknown one.
        //
        // 去問「將要畫出這段文字的那一種 widget」需要多少空間，而不是去問那個字串。對同一個字串、
        // 字型與屬性，`NSTextField` 回報的數字比 `NSString.boundingRect` 多 4 pt，而依較小者訂寬的
        // 容器會切掉它最寬的子元件。
        //
        // 僅限 `NSTextField`。`TextEditor` 是一個 container inset 為零、fragment padding 為零的
        // `NSTextView`，那是另一套度量；在沒有於該處量測的情況下就換過去，等於拿一個已知的落差去換
        // 一個未知的落差。
        // Measured once per attributed string and proposal: AppKitTextSizes.
        // 每個帶屬性字串與提議尺寸只量一次:AppKitTextSizes。
        let isField = widget is NSTextField
        let attributes = isField ? nil : Self.attributes(forTextIn: environment)
        let attributed =
            attributes.map { NSAttributedString(string: text, attributes: $0) }
            ?? Self.attributedString(for: text, in: environment)
        let key = AppKitTextSizes.Key(
            string: attributed, width: proposedWidth, height: proposedHeight, method: isField ? 1 : 0)
        let measured = AppKitTextSizes.size(key) {
            if let attributes {
                return NSString(string: text).boundingRect(
                    with: proposedSize,
                    options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                    attributes: attributes
                ).size
            }
            let field = textMeasurementField
            field.attributedStringValue = attributed
            return field.cell!.cellSize(forBounds: NSRect(origin: .zero, size: proposedSize))
        }
        let rect = NSRect(origin: .zero, size: measured)

        var height = rect.size.height

        if let lineLimitSettings = environment.lineLimitSettings {
            let limitedHeight =
                Double(max(lineLimitSettings.limit, 1)) * environment.resolvedFont.lineHeight

            if limitedHeight < height || lineLimitSettings.reservesSpace {
                height = limitedHeight
            }
        }

        return SIMD2(
            Int(rect.size.width.rounded(.awayFromZero)),
            Int(height.rounded(.awayFromZero))
        )
    }

    public func createTextView() -> Widget {
        let field = NSCustomTextField(wrappingLabelWithString: "")
        // Somewhat unintuitively, this changes the behaviour of the text field even
        // though it's not editable. It prevents the text from resetting to default
        // styles when clicked (yeah that happens...)
        field.allowsEditingTextAttributes = true
        field.isSelectable = false
        field.cell?.truncatesLastVisibleLine = true
        return field
    }

    public func updateTextView(
        _ textView: Widget,
        content: String,
        environment: EnvironmentValues
    ) {
        let field = textView as! NSTextField
        // A gradient paints through the glyphs, so they are drawn opaque
        // (NSCustomTextField.draw). / 漸層透過字形上色，所以字形以不透明色繪製(NSCustomTextField.draw)。
        let gradient = environment.textGradient
        if let custom = field as? NSCustomTextField {
            custom.gradientEnvironment = environment
            custom.textGradient = gradient
        }
        let textEnvironment = gradient == nil ? environment : environment.with(\.foregroundColor, .black)
        field.attributedStringValue = Self.attributedString(for: content, in: textEnvironment)
        if field.isSelectable && !environment.isTextSelectionEnabled {
            field.abortEditing()
        }
        field.isSelectable = environment.isTextSelectionEnabled
    }

    public func createSwitch() -> Widget {
        return NSSwitch()
    }

    public func updateSwitch(
        _ toggleSwitch: Widget,
        environment: EnvironmentValues,
        onChange: @escaping (Bool) -> Void
    ) {
        let toggleSwitch = toggleSwitch as! NSSwitch
        toggleSwitch.isEnabled = environment.isEnabled
        // The on track in the tint. 開啟時的軌道用 tint。
        applyTint(of: environment, to: toggleSwitch)
        toggleSwitch.onAction = { toggleSwitch in
            let toggleSwitch = toggleSwitch as! NSSwitch
            onChange(toggleSwitch.state == .on)
        }
    }

    public func setState(ofSwitch toggleSwitch: Widget, to state: Bool) {
        let toggleSwitch = toggleSwitch as! NSSwitch
        toggleSwitch.state = state ? .on : .off
    }

    public func createToggle() -> Widget {
        let toggle = NSCustomToggleButton()
        toggle.setButtonType(.pushOnPushOff)
        return toggle
    }

    public func updateToggle(
        _ toggle: Widget,
        label: String,
        environment: EnvironmentValues,
        onChange: @escaping (Bool) -> Void
    ) {
        let toggle = toggle as! NSCustomToggleButton
        toggle.attributedTitle = Self.attributedString(
            for: label,
            in: environment.with(\.multilineTextAlignment, .center)
        )
        // toggleColor, else the tint, else the platform's on bezel.
        // toggleColor,否則 tint,否則平台的開啟外框。
        toggle.onStateBezelColor = (environment.toggleColor ?? environment.tint)?
            .resolve(in: environment).nsColor
        // Re-applied here, not only in `setState`, so that a toggle whose colour
        // changes while it is already on repaints. `setState` is called when the
        // VALUE changes; this is called when anything else does.
        // 此處也重新套用、而不只在 `setState` 中，好讓「已經是開啟狀態、而顏色被改變」的 toggle 重繪。
        // `setState` 是在**值**改變時被呼叫；而這裡是在其他任何東西改變時被呼叫。
        if toggle.state == .on {
            toggle.bezelColor = toggle.effectiveOnStateBezelColor
        }
        toggle.isEnabled = environment.isEnabled
        toggle.onAction = { toggle in
            let toggle = toggle as! NSButton
            onChange(toggle.state == .on)
        }
    }

    public func setState(ofToggle toggle: Widget, to state: Bool) {
        let toggle = toggle as! NSCustomToggleButton
        toggle.state = state ? .on : .off
        toggle.bezelColor = state ? toggle.effectiveOnStateBezelColor : nil
    }

}

extension AppKitBackend {
    public func createCheckbox() -> Widget {
        NSButton(checkboxWithTitle: "", target: nil, action: nil)
    }

    public func updateCheckbox(
        _ checkbox: Widget,
        environment: EnvironmentValues,
        onChange: @escaping (Bool) -> Void
    ) {
        let checkbox = checkbox as! NSButton
        checkbox.isEnabled = environment.isEnabled
        // The checked box in the tint. 勾選的方塊用 tint。
        applyTint(of: environment, to: checkbox)
        checkbox.onAction = { toggle in
            let checkbox = toggle as! NSButton
            onChange(checkbox.state == .on)
        }
    }

    public func setState(ofCheckbox checkbox: Widget, to state: Bool) {
        let toggle = checkbox as! NSButton
        toggle.state = state ? .on : .off
    }

    public func createSlider() -> Widget {
        return NSCustomSlider()
    }

    public func updateSlider(
        _ slider: Widget,
        minimum: Double,
        maximum: Double,
        decimalPlaces: Int,
        environment: EnvironmentValues,
        onChange: @escaping (Double) -> Void,
        onEditingChanged: @escaping (Bool) -> Void
    ) {
        let slider = slider as! NSCustomSlider
        slider.minValue = minimum
        slider.maxValue = maximum
        slider.onAction = { [weak slider] control in
            let control = control as! NSCustomSlider
            // Rounded to `decimalPlaces` before it is reported, as UIKit and
            // Android do (GTK sets `digits`).
            // 回報前先依 `decimalPlaces` 四捨五入，與 UIKit、Android 相同(GTK 設定 `digits`)。
            let places = Double(max(0, min(decimalPlaces, 17)))
            onChange(
                (control.doubleValue * pow(10.0, places)).rounded(.toNearestOrEven)
                    / pow(10.0, places)
            )

            // The event that caused this action, which AppKit leaves on
            // `NSApp.currentEvent` for exactly this kind of question.
            //
            // **`NSSlider` has no began/ended callback**, unlike UIKit's control
            // events or Android's `onStartTrackingTouch`. It sends one action
            // per change and the phase lives in the event: a drag begins with
            // `.leftMouseDown`, continues with `.leftMouseDragged` and ends with
            // `.leftMouseUp`. Keyboard and programmatic changes arrive with no
            // mouse event at all, and correctly report no editing session --
            // SwiftUI's `onEditingChanged` describes a drag, not a value.
            //
            // The flag is held on the slider rather than in this closure,
            // because `updateSlider` runs again on every view update and a
            // closure-local `var` would be replaced mid-drag -- the release
            // would then find `false` and report nothing.
            //
            // 造成這次 action 的事件，AppKit 正是為了這類問題而把它留在 `NSApp.currentEvent` 上。
            //
            // **`NSSlider` 沒有 began／ended 回呼**，這一點與 UIKit 的控制事件或 Android 的
            // `onStartTrackingTouch` 不同。它每次變更送出一個 action，而「處於哪個階段」存在於那個
            // 事件裡：一次拖曳以 `.leftMouseDown` 開始、以 `.leftMouseDragged` 持續、以
            // `.leftMouseUp` 結束。鍵盤與程式化的變更則根本不帶滑鼠事件，於是正確地回報「沒有編輯
            // 階段」——SwiftUI 的 `onEditingChanged` 描述的是一次拖曳，不是一個數值。
            //
            // 那個旗標存放在 slider 上而非這個 closure 裡，因為 `updateSlider` 會在每一次 view 更新時
            // 再跑一遍，而一個 closure 區域變數會在拖曳途中被換掉——放開時便會讀到 `false`，什麼也不
            // 回報。
            guard let slider else { return }
            switch NSApp.currentEvent?.type {
                case .leftMouseDown, .leftMouseDragged:
                    if !slider.isEditingValue {
                        slider.isEditingValue = true
                        onEditingChanged(true)
                    }
                case .leftMouseUp:
                    if slider.isEditingValue {
                        slider.isEditingValue = false
                        onEditingChanged(false)
                    }
                default:
                    break
            }
        }
        slider.isEnabled = environment.isEnabled
        // The filled track in the tint. 已填滿的軌道用 tint。
        applyTint(of: environment, to: slider)
    }

    public func setValue(ofSlider slider: Widget, to value: Double) {
        let slider = slider as! NSSlider
        slider.doubleValue = value
    }

    public func createPicker(style: BackendPickerStyle) -> Widget {
        switch style {
            case .menu:
                return NSPopUpButton()
            case .segmented:
                return NSSegmentedControl()
            case .radioGroup:
                return RadioGroup()
            case .wheel:
                return WheelPicker()
        }
    }

    public func updatePicker(
        _ picker: Widget,
        options: [String],
        environment: EnvironmentValues,
        onChange: @escaping (Int?) -> Void
    ) {
        if let picker = picker as? NSPopUpButton {
            picker.isEnabled = environment.isEnabled

            let menu = picker.menu!

            for (item, option) in zip(menu.items, options) {
                item.attributedTitle = Self.attributedString(for: option, in: environment)
            }

            if menu.numberOfItems < options.count {
                for i in menu.numberOfItems..<options.count {
                    let item = NSMenuItem()
                    item.attributedTitle = Self.attributedString(for: options[i], in: environment)
                    menu.addItem(item)
                }
            } else {
                for i in (options.count..<menu.numberOfItems).reversed() {
                    menu.removeItem(at: i)
                }
            }

            picker.onAction = { picker in
                let picker = picker as! NSPopUpButton
                onChange(picker.indexOfSelectedItem)
            }
            picker.bezelStyle = .regularSquare
        } else if let picker = picker as? NSSegmentedControl {
            picker.isEnabled = environment.isEnabled
            // The selected segment in the tint where AppKit draws it in the accent.
            // AppKit 以強調色繪製選取區段時，改用 tint。
            applyTint(of: environment, to: picker)
            picker.segmentCount = options.count
            for (i, option) in options.enumerated() {
                picker.setLabel(option, forSegment: i)
            }
            picker.onAction = { picker in
                let picker = picker as! NSSegmentedControl
                let selectedIndex = picker.selectedSegment
                onChange(selectedIndex == -1 ? nil : selectedIndex)
            }
        } else if let picker = picker as? RadioGroup {
            picker.update(options: options, environment: environment)
            picker.onChange = onChange
        } else if let picker = picker as? WheelPicker {
            picker.update(options: options, environment: environment)
            picker.onChange = onChange
        }
    }

    public func setSelectedOption(ofPicker picker: Widget, to selectedOption: Int?) {
        if let picker = picker as? NSPopUpButton {
            if let index = selectedOption {
                picker.selectItem(at: index)
            } else {
                picker.select(nil)
            }
        } else if let picker = picker as? NSSegmentedControl {
            picker.selectedSegment = selectedOption ?? -1
        } else if let picker = picker as? RadioGroup {
            picker.setSelectedIndex(to: selectedOption)
        } else if let picker = picker as? WheelPicker {
            picker.setSelectedIndex(to: selectedOption)
        }
    }

    public func createScrollContainer(for child: Widget) -> Widget {
        let scrollView = NSScrollView()
        // Top-anchored, so a taller window shows more below rather than hiding the top.
        // 錨定在頂端，因此視窗加高時會在下方多顯示內容，而不是藏住頂端。
        scrollView.contentView = FlippedClipView()

        let clipView = scrollView.contentView
        let documentView = NSStackView()
        documentView.orientation = .vertical
        documentView.alignment = .leading
        documentView.translatesAutoresizingMaskIntoConstraints = false
        documentView.addView(child, in: .top)
        scrollView.documentView = documentView

        scrollView.drawsBackground = false

        documentView.topAnchor.constraint(equalTo: clipView.topAnchor).isActive = true
        documentView.leftAnchor.constraint(equalTo: clipView.leftAnchor).isActive = true
        documentView.heightAnchor.constraint(greaterThanOrEqualTo: clipView.heightAnchor)
            .isActive = true
        documentView.widthAnchor.constraint(greaterThanOrEqualTo: clipView.widthAnchor)
            .isActive = true

        return scrollView
    }

    public func updateScrollContainer(
        _ scrollView: Widget,
        environment: EnvironmentValues,
        bounceHorizontally: Bool,
        bounceVertically: Bool,
        hasHorizontalScrollBar: Bool,
        hasVerticalScrollBar: Bool
    ) {
        let scrollView = scrollView as! NSScrollView
        scrollView.hasVerticalScroller = hasVerticalScrollBar
        scrollView.hasHorizontalScroller = hasHorizontalScrollBar
        scrollView.verticalScrollElasticity = bounceVertically ? .allowed : .none
        scrollView.horizontalScrollElasticity = bounceHorizontally ? .allowed : .none
    }

    public func createSelectableListView() -> Widget {
        let scrollView = NSDisabledScrollView()
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = false

        let listView = NSCustomTableView()
        listView.delegate = listView.customDelegate
        listView.dataSource = listView.customDelegate
        listView.allowsColumnSelection = false
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("list-column"))
        listView.customDelegate.columnCount = 1
        listView.customDelegate.columnIndices = [
            ObjectIdentifier(column): 0
        ]
        listView.customDelegate.allowSelections = true
        listView.backgroundColor = .clear
        listView.headerView = nil
        listView.addTableColumn(column)
        if #available(macOS 11.0, *) {
            listView.style = .plain
        }

        scrollView.documentView = listView
        listView.enclosingScrollView?.drawsBackground = false
        return scrollView
    }

    public func updateSelectableListView(
        _ selectableListView: Widget,
        environment: EnvironmentValues
    ) {
        let scrollView = selectableListView as! NSDisabledScrollView
        let listView = scrollView.documentView! as! NSCustomTableView
        listView.isEnabled = environment.isEnabled
        // `.sidebar` is AppKit's source list: inset rounded rows and the sidebar
        // selection, as Finder and Mail draw theirs. Set only on change, since a
        // style change makes the table re-tile every row.
        // `.sidebar` 即 AppKit 的 source list:內縮的圓角列與側邊欄的選取樣式，如 Finder 與 Mail。只在改變時設定，
        // 因為改樣式會讓表格重新排每一列。
        if #available(macOS 11.0, *) {
            let style: NSTableView.Style =
                environment.backendListStyle == .sidebar ? .sourceList : .plain
            if listView.style != style {
                listView.style = style
            }
        }
    }

    public func baseItemPadding(
        ofSelectableListView listView: Widget
    ) -> SwiftCrossUI.EdgeInsets {
        // TODO: Figure out if there's a way to compute this more directly. At
        //   the moment these are just figures from empirical observations.
        SwiftCrossUI.EdgeInsets(top: 0, bottom: 0, leading: 8, trailing: 8)
    }

    public func minimumRowSize(ofSelectableListView listView: Widget) -> SIMD2<Int> {
        .zero
    }

    public func setItems(
        ofSelectableListView listView: Widget,
        to items: [Widget],
        withRowHeights rowHeights: [Int]
    ) {
        // NOTE: This implementation works under the assumption that items that
        //   share an index in the new `items` and the previous `items` also
        //   share a widget. This assumption lets us conclude that the only new
        //   widgets are those added to the end of the list when the row count
        //   increases, and the only widgets removed are those removed from the
        //   end of the list when the row count decreases. These assumptions
        //   allow us to avoid calling reloadData, which is too heavy handed for
        //   what we want to do. reloadData also clobbers the selected row index,
        //   and workarounds that I tried didn't appear to have any effect.
        //
        //   I believe that the assumption is technically possible to break if
        //   a list view's data source changes state multiple times within a
        //   single view layout cycle, but we can deal with that when we get to it.
        //
        //   Eventually once List supports identity, we'll want to update the
        //   SelectableListViews API to provide a list of row operations instead
        //   of an entirely new array of widgets every time, which should allow us
        //   to resolve any worries that arise from the assumptions that we
        //   currently have to make.

        let table = (listView as! NSScrollView).documentView! as! NSCustomTableView

        let previousRowCount = table.customDelegate.rowCount
        let previousRowHeights = table.customDelegate.rowHeights
        table.customDelegate.rowCount = items.count
        table.customDelegate.widgets = items
        table.customDelegate.rowHeights = rowHeights

        if rowHeights != previousRowHeights {
            // Use an animation group to disable the default animation for row
            // height changes
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0

                table.noteHeightOfRows(
                    withIndexesChanged: IndexSet(0..<min(previousRowCount, items.count))
                )
            }
        }

        if items.count != previousRowCount {
            table.noteNumberOfRowsChanged()
        }
    }

    public func setSelectionHandler(
        forSelectableListView listView: Widget,
        to action: @escaping (_ selectedIndex: Int) -> Void
    ) {
        let listView = (listView as! NSScrollView).documentView! as! NSCustomTableView
        listView.customDelegate.selectionHandler = action
    }

    public func setSelectedItem(ofSelectableListView listView: Widget, toItemAt index: Int?) {
        let listView = (listView as! NSScrollView).documentView! as! NSCustomTableView

        // We want to process row selections asynchronously, because previous calls to
        // data reloading related NSTableView methods generally don't take effect
        // immediately, and they often clear the selected row. Putting this in an async
        // block appears to resolve some unselection issues we were facing that were
        // caused by setItems(ofSelectableListView:to:withRowHeights:)
        DispatchQueue.main.async {
            listView.selectRowIndexes(
                IndexSet([index].compactMap { $0 }),
                byExtendingSelection: false
            )
        }
    }

    public func createSplitView(leadingChild: Widget, trailingChild: Widget) -> Widget {
        let splitView = NSCustomSplitView()
        let leadingChildWithEffect = NSVisualEffectView()
        leadingChildWithEffect.blendingMode = .behindWindow
        leadingChildWithEffect.material = .sidebar
        leadingChildWithEffect.addSubview(leadingChild)
        leadingChild.widthAnchor.constraint(equalTo: leadingChildWithEffect.widthAnchor)
            .isActive = true
        leadingChild.heightAnchor.constraint(equalTo: leadingChildWithEffect.heightAnchor)
            .isActive = true
        leadingChild.topAnchor.constraint(equalTo: leadingChildWithEffect.topAnchor)
            .isActive = true
        leadingChild.leadingAnchor.constraint(equalTo: leadingChildWithEffect.leadingAnchor)
            .isActive = true
        leadingChild.translatesAutoresizingMaskIntoConstraints = false
        leadingChildWithEffect.translatesAutoresizingMaskIntoConstraints = false

        splitView.addArrangedSubview(leadingChildWithEffect)
        splitView.addArrangedSubview(trailingChild)
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        let defaultLeadingWidth = 200
        splitView.setPosition(CGFloat(defaultLeadingWidth), ofDividerAt: 0)
        splitView.adjustSubviews()

        let delegate = NSSplitViewResizingDelegate()
        delegate.leadingWidth = defaultLeadingWidth
        splitView.delegate = delegate
        splitView.resizingDelegate = delegate
        return splitView
    }

    public func setResizeHandler(
        ofSplitView splitView: Widget,
        to action: @escaping () -> Void
    ) {
        let splitView = splitView as! NSCustomSplitView
        splitView.resizingDelegate?.setResizeHandler {
            action()
        }
    }

    public func sidebarWidth(ofSplitView splitView: Widget) -> Int {
        let splitView = splitView as! NSCustomSplitView
        return splitView.resizingDelegate!.leadingWidth
    }

    public func setSidebarWidthBounds(
        ofSplitView splitView: Widget,
        minimum minimumWidth: Int,
        maximum maximumWidth: Int
    ) {
        let splitView = splitView as! NSCustomSplitView
        splitView.resizingDelegate!.minimumLeadingWidth = minimumWidth
        splitView.resizingDelegate!.maximumLeadingWidth = maximumWidth
    }

    public func createImageView() -> Widget {
        let imageView = NSImageView()
        imageView.imageScaling = .scaleAxesIndependently
        return imageView
    }

    public func updateImageView(
        _ imageView: Widget,
        rgbaData: [UInt8],
        width: Int,
        height: Int,
        targetWidth: Int,
        targetHeight: Int,
        dataHasChanged: Bool,
        environment: EnvironmentValues
    ) {
        guard dataHasChanged else {
            return
        }

        let imageView = imageView as! NSImageView
        var rgbaData = ImagePixels.premultiplied(rgbaData)  // premultipliedLast below / 下方為預乘
        let context = CGContext(
            data: &rgbaData,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 4 * width,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        let cgImage = context!.makeImage()!

        imageView.image = NSImage(cgImage: cgImage, size: NSSize(width: width, height: height))
    }

    public func createTable() -> Widget {
        let scrollView = NSScrollView()
        let table = NSCustomTableView()
        table.delegate = table.customDelegate
        table.dataSource = table.customDelegate
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = CGFloat(
            defaultTableRowContentHeight + 2 * defaultTableCellVerticalPadding
        )
        // No autoresizing and no spacing: the widths come from `Table`, through
        // setColumnWidths. See `columnWidthSpecification`.
        // 不自動調整、沒有間距：欄寬來自 `Table`,經由 setColumnWidths。見 `columnWidthSpecification`。
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.intercellSpacing = NSSize(width: 0, height: table.intercellSpacing.height)
        // Full width, not the inset style macOS 11 picks by default: the inset
        // adds 16 pt each side, which made P26's table 904 pt wide in an 872 pt
        // view and pushed the last column 32 pt past the edge.
        // 全寬，而不是 macOS 11 預設的 inset 樣式:inset 每邊加 16 pt,使 P26 的表格在 872 pt 的 view 中
        // 變成 904 pt 寬，把最後一欄推出邊緣 32 pt。
        if #available(macOS 11.0, *) {
            table.style = .fullWidth
        }
        table.allowsColumnSelection = false
        scrollView.documentView = table
        return scrollView
    }

}

extension AppKitBackend {
    public func setColumnWidths(ofTable table: Widget, to widths: [Double?]) {
        let table = (table as! NSScrollView).documentView as! NSCustomTableView
        table.columnWidthSpecification = widths
    }

    public func headerHeight(ofTable table: Widget) -> Int {
        // The header NSTableView itself drew, as tall as AppKit made it.
        // NSTableView 自己畫的標題列，高度由 AppKit 決定。
        let table = (table as! NSScrollView).documentView as! NSCustomTableView
        return Int((table.headerView?.frame.height ?? 0).rounded(.up))
    }

    public func setRowCount(ofTable table: Widget, to rowCount: Int) {
        let table = (table as! NSScrollView).documentView as! NSCustomTableView
        table.customDelegate.rowCount = rowCount
    }

    public func setColumnLabels(
        ofTable table: Widget,
        to labels: [String],
        environment: EnvironmentValues
    ) {
        let table = (table as! NSScrollView).documentView as! NSCustomTableView
        var columnIndices: [ObjectIdentifier: Int] = [:]
        let columns = labels.enumerated().map { (i, label) in
            let column = NSTableColumn(
                identifier: NSUserInterfaceItemIdentifier("Column \(i)")
            )
            column.headerCell = NSTableHeaderCell()
            column.headerCell.attributedStringValue = Self.attributedString(
                for: label,
                in: environment
            )
            columnIndices[ObjectIdentifier(column)] = i
            return column
        }
        table.customDelegate.columnIndices = columnIndices
        // Guarded, because removing a column removes its sort descriptor and
        // `NSTableView` announces that as a sort change -- one this table
        // performed on itself, on every commit. See the note on
        // `isApplyingFrameworkChange`.
        // 加上防護,因為移除一欄會連帶移除它的 sort descriptor,而 `NSTableView` 會把那宣告成一次
        // 排序變更——一次由這個表格對它自己做出、而且每一次 commit 都發生的變更。
        // 見 `isApplyingFrameworkChange` 上的說明。
        table.customDelegate.isApplyingFrameworkChange = true
        for column in table.tableColumns {
            table.removeTableColumn(column)
        }
        table.customDelegate.columnCount = labels.count
        for column in columns {
            table.addTableColumn(column)
        }
        table.customDelegate.isApplyingFrameworkChange = false
    }

    public func setCells(
        ofTable table: Widget,
        to cells: [Widget],
        withRowHeights rowHeights: [Int]
    ) {
        let table = (table as! NSScrollView).documentView as! NSCustomTableView
        table.customDelegate.widgets = cells
        table.customDelegate.rowHeights = rowHeights
        table.reloadData()
    }

    internal static func attributedString(
        for text: String,
        in environment: EnvironmentValues
    ) -> NSAttributedString {
        NSAttributedString(
            string: text,
            attributes: attributes(forTextIn: environment)
        )
    }

    private static func attributes(
        forTextIn environment: EnvironmentValues
    ) -> [NSAttributedString.Key: Any] {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment =
            switch environment.multilineTextAlignment {
                case .leading:
                    .left
                case .center:
                    .center
                case .trailing:
                    .right
            }

        let resolvedFont = environment.resolvedFont

        // This is definitely what these properties were intended for
        paragraphStyle.minimumLineHeight = CGFloat(resolvedFont.lineHeight + abs(environment.baselineOffset))
        paragraphStyle.maximumLineHeight = CGFloat(resolvedFont.lineHeight + abs(environment.baselineOffset))
        paragraphStyle.lineSpacing = CGFloat(environment.lineSpacing)

        var attributes: [NSAttributedString.Key: Any] = [
            .foregroundColor: Self.resolvedForegroundColor(environment),
            .font: font(for: resolvedFont),
            .paragraphStyle: paragraphStyle,
        ]
        // underline(_:), strikethrough(_:), kerning(_:), tracking(_:) and baselineOffset(_:).
        // Tracking wins over kerning, as in SwiftUI. Measured text goes through here too,
        // so the size reported for a view includes all of them.
        // underline(_:)、strikethrough(_:)、kerning(_:)、tracking(_:) 與 baselineOffset(_:)。
        // 與 SwiftUI 相同,tracking 優先於 kerning。量測文字也經過這裡，因此回報的尺寸包含這些設定。
        if let underline = environment.underlineStyle {
            attributes[.underlineStyle] = Self.lineStyleMask(underline.pattern)
            if let color = underline.color {
                attributes[.underlineColor] = color.resolve(in: environment).nsColor
            }
        }
        if let strikethrough = environment.strikethroughStyle {
            attributes[.strikethroughStyle] = Self.lineStyleMask(strikethrough.pattern)
            if let color = strikethrough.color {
                attributes[.strikethroughColor] = color.resolve(in: environment).nsColor
            }
        }
        if environment.tracking != 0 {
            attributes[.tracking] = CGFloat(environment.tracking)
        } else if environment.kerning != 0 {
            attributes[.kern] = CGFloat(environment.kerning)
        }
        // baselineOffset(_:): every line is made |offset| taller, and TextKit puts the
        // extra height above the text, so lowering needs nothing more; raising also
        // lifts the glyphs by the offset. Either way the view grows by the offset, as
        // padding does on WinUI and Android and a Pango rise on GTK.
        // baselineOffset(_:):每一行加高 |offset|,而 TextKit 把多出的高度放在文字上方，因此下移不需要其他
        // 處理；上移則再把字形抬高 offset。兩種情況下 view 都會變高 offset,與 WinUI、Android 的 padding 及
        // GTK 的 Pango rise 相同。
        if environment.baselineOffset > 0 {
            attributes[.baselineOffset] = CGFloat(environment.baselineOffset)
        }
        return attributes
    }

    /// The `NSUnderlineStyle` bits for a line drawn in `pattern`; AppKit uses the
    /// same bits for underlines and strikethroughs.
    /// 以 `pattern` 畫線時的 `NSUnderlineStyle` 位元;AppKit 的底線與刪除線使用同一組位元。
    static func lineStyleMask(_ pattern: Text.LineStyle.Pattern) -> Int {
        let dashes: NSUnderlineStyle =
            switch pattern {
                case .solid: []
                case .dot: .patternDot
                case .dash: .patternDash
                case .dashDot: .patternDashDot
                case .dashDotDot: .patternDashDotDot
            }
        return NSUnderlineStyle.single.union(dashes).rawValue
    }

    /// The colour to paint with: what the application asked for, or the
    /// platform's own label colour when it asked for nothing.
    ///
    /// **Not `environment.suggestedForegroundColor`.** That property is never
    /// `nil` -- it is `foregroundColor ?? colorScheme.defaultForegroundColor` --
    /// so obeying it unconditionally collapses "the application chose a colour"
    /// and "the application chose nothing" into one value, and the second case
    /// then paints plain black or white. Its own documentation says so and
    /// names `UIKitBackend.attributedString` as the shape to copy; this is that
    /// shape.
    ///
    /// What plain white costs, measured on P55 in dark mode: 47,539 pixels of
    /// (255, 255, 255) where `NSColor.labelColor` is white at 85%. The number
    /// is the visible part. The part that does not show in one screenshot is
    /// that `labelColor` carries secondary, disabled and increased-contrast
    /// variants, and a hardcoded white has none of them -- so an app that
    /// never sets a foreground colour ignores the user's accessibility
    /// settings and nothing reports it.
    ///
    /// 要拿來繪製的顏色:應用程式所要求的顏色,或在它什麼都沒要求時,該平台自己的 label 色。
    ///
    /// **不是 `environment.suggestedForegroundColor`。** 那個屬性永遠不會是 `nil`——它是
    /// `foregroundColor ?? colorScheme.defaultForegroundColor`——因此無條件照用它,等於把
    /// 「應用程式選了一個顏色」與「應用程式什麼都沒選」壓成同一個值,而後者接著會畫成純黑或純白。
    /// 它自己的文件就是這麼說的,並指名 `UIKitBackend.attributedString` 是該仿效的形狀;此處就是那個形狀。
    ///
    /// 純白的代價,在 P55 的深色模式下實測:47,539 個 (255, 255, 255) 像素,而 `NSColor.labelColor`
    /// 是 85% 的白。那個數字是看得見的部分。單一張截圖看不見的部分是:`labelColor` 帶有次要、停用與
    /// 「提高對比」等變體,而一個寫死的白色一個都沒有——因此一支從不設定前景色的 app 會忽略使用者的
    /// 無障礙設定,而且沒有任何東西會回報這件事。
    static func resolvedForegroundColor(_ environment: EnvironmentValues) -> NSColor {
        if let chosen = environment.foregroundColor {
            return chosen.resolve(in: environment).nsColor
        }
        // Disabled goes to the platform's own disabled colour, and this half is
        // the reported symptom rather than a refinement of it: a disabled
        // control stayed as bright as an enabled one, because the colour was
        // decided without consulting `isEnabled` at all.
        //
        // `Buttons.swift` already dims a BORDERED button's label on desktop,
        // which is why buttons looked right and text fields, date pickers and
        // checkboxes did not. Only the default path is dimmed here: an
        // application that chose a colour keeps it, because overriding an
        // explicit choice is a different decision from filling in a missing one.
        //
        // 停用狀態走該平台自己的 disabled 顏色,而這一半正是被回報的症狀本身、不是它的補強:一個被停用
        // 的控制項與啟用中的一樣亮,因為決定顏色時根本沒有查看過 `isEnabled`。
        //
        // `Buttons.swift` 已經會在桌面上把**bordered**按鈕的標籤調暗,而這正是為什麼按鈕看起來是對的、
        // 而文字欄位、日期選擇器與核取方塊不是。此處只調暗預設路徑:選了顏色的應用程式會保留它,
        // 因為「覆寫一個明確的選擇」與「補上一個缺失的值」是兩個不同的決定。
        return environment.isEnabled ? .labelColor : .disabledControlTextColor
    }

    static func font(for font: Font.Resolved) -> NSFont {
        let size = CGFloat(font.pointSize)
        let weight = weight(for: font.weight)

        let nsFont: NSFont
        switch font.identifier.kind {
            case .system:
                switch font.design {
                    case .default:
                        nsFont = NSFont.systemFont(ofSize: size, weight: weight)
                    case .monospaced:
                        nsFont = NSFont.monospacedSystemFont(ofSize: size, weight: weight)
                }
        }

        if font.isItalic {
            return NSFontManager.shared.convert(nsFont, toHaveTrait: .italicFontMask)
        } else {
            return nsFont
        }
    }

    static func weight(for weight: Font.Weight) -> NSFont.Weight {
        switch weight {
            case .thin:
                .thin
            case .ultraLight:
                .ultraLight
            case .light:
                .light
            case .regular:
                .regular
            case .medium:
                .medium
            case .semibold:
                .semibold
            case .bold:
                .bold
            case .black:
                .black
            case .heavy:
                .heavy
        }
    }

}

extension AppKitBackend {
    public func createProgressSpinner() -> Widget {
        let container = NSView()
        let spinner = NSProgressIndicator()
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.isIndeterminate = true
        spinner.style = .spinning
        spinner.startAnimation(nil)
        container.addSubview(spinner)
        return container
    }

    public func updateProgressSpinner(
        _ widget: Widget,
        environment: EnvironmentValues
    ) {
        // On the container, which outlives the indicator that
        // `setSize(ofProgressSpinner:to:)` replaces; see AppKitBackend+Tint.swift.
        // 加在容器上，容器比 `setSize(ofProgressSpinner:to:)` 換掉的指示器活得久；見 AppKitBackend+Tint.swift。
        applySpinnerTint(of: environment, to: widget)
    }

    public func setSize(
        ofProgressSpinner widget: Widget,
        to size: SIMD2<Int>
    ) {
        guard Int(widget.frame.size.height) != size.y else { return }
        setSize(of: widget, to: size)
        let spinner = NSProgressIndicator()
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.isIndeterminate = true
        spinner.style = .spinning
        spinner.startAnimation(nil)
        spinner.widthAnchor.constraint(equalToConstant: CGFloat(size.x)).isActive = true
        spinner.heightAnchor.constraint(equalToConstant: CGFloat(size.y)).isActive = true

        widget.subviews = []
        widget.addSubview(spinner)
    }

    public func createProgressBar() -> Widget {
        let progressBar = NSProgressIndicator()
        progressBar.isIndeterminate = false
        progressBar.style = .bar
        progressBar.minValue = 0
        progressBar.maxValue = 1
        return progressBar
    }

    public func updateProgressBar(
        _ widget: Widget,
        progressFraction: Double?,
        environment: EnvironmentValues
    ) {
        let progressBar = widget as! NSProgressIndicator
        progressBar.doubleValue = progressFraction ?? 0
        progressBar.appearance = environment.colorScheme.nsAppearance

        if progressFraction == nil && !progressBar.isIndeterminate {
            // Start the indeterminate animation
            progressBar.isIndeterminate = true
            progressBar.startAnimation(nil)
        } else if progressFraction != nil && progressBar.isIndeterminate {
            // Stop the indeterminate animation
            progressBar.isIndeterminate = false
            progressBar.stopAnimation(nil)
        }
        // The fill in the tint; see AppKitBackend+Tint.swift. 填色用 tint;見 AppKitBackend+Tint.swift。
        applyTint(of: environment, to: progressBar)
    }

    public func createAlert() -> Alert {
        NSAlert()
    }

    public func updateAlert(
        _ alert: Alert,
        title: String,
        actionLabels: [String],
        environment: EnvironmentValues
    ) {
        alert.messageText = title
        for label in actionLabels {
            alert.addButton(withTitle: label)
        }
    }

    public func setMessage(ofAlert alert: Alert, to message: String) {
        alert.informativeText = message
    }

    public func showAlert(
        _ alert: Alert,
        window: Window?,
        responseHandler handleResponse: @escaping (Int) -> Void
    ) {
        let respondToAlert: (NSApplication.ModalResponse) -> Void = { response in
            guard response != .stop, response != .continue else {
                return
            }

            guard response != .abort, response != .cancel else {
                logger.warning("got abort or cancel modal response, unexpected and unhandled")
                return
            }

            let firstButton = NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            let action = response.rawValue - firstButton
            handleResponse(action)
        }

        // Escape answers a one-button alert, as it does on the other backends.
        //
        // NSAlert binds Escape only to a button titled Cancel, so an alert whose
        // sole button is OK -- the shape `.alert` gives when an app lists no
        // actions -- could not be dismissed from the keyboard at all (P31, "Open
        // alert for Escape test"). WinUI's
        // ContentDialog closes on Escape, and a single button has no other
        // meaning than "acknowledged", so Escape presses it. Alerts with more
        // than one button keep NSAlert's own rule.
        //
        // Escape 回應只有一顆按鈕的 alert,與其他 backend 一致。NSAlert 只把 Escape 綁到標題為 Cancel 的
        // 按鈕,因此唯一按鈕是 OK 的 alert——app 沒列出任何動作時 `.alert` 給的就是這個形狀——完全無法用
        // 鍵盤關閉(P31,"Open alert for Escape test")。WinUI 的 ContentDialog 按 Escape 會關閉,而單一按鈕除了
        // 「知道了」之外沒有別的意思,所以 Escape 就按下它。多於一顆按鈕的 alert 保留 NSAlert 自己的規則。
        var escapeMonitor: Any?
        if alert.buttons.count == 1 {
            escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                guard
                    // 53 is kVK_Escape; Carbon is not imported here for one constant.
                    // 53 即 kVK_Escape;不為了一個常數在此 import Carbon。
                    event.keyCode == 53,
                    event.window === alert.window,
                    let button = alert.buttons.first
                else {
                    return event
                }
                button.performClick(nil)
                return nil
            }
        }
        let completionHandler: (NSApplication.ModalResponse) -> Void = { response in
            if let monitor = escapeMonitor {
                NSEvent.removeMonitor(monitor)
                escapeMonitor = nil
            }
            respondToAlert(response)
        }

        if let window {
            // On the topmost sheet, so alerts stack rather than queue.
            //
            // `beginSheetModal(for: window)` while `window` already has a sheet
            // waits for that sheet to end. With "Show A+B+C at once" on P5 the
            // log read A dismissed, B dismissed, C dismissed -- a queue -- where
            // #675 asks for the later alert on top and the earlier one restored
            // when it closes: C, then B, then A, as UIKitBackend now does. A sheet
            // may itself carry a sheet, so the next alert goes on the last one.
            //
            // 放在最上層的 sheet 上,讓 alert 疊起來而不是排隊。`window` 已掛著 sheet 時呼叫
            // `beginSheetModal(for: window)` 會等那個 sheet 結束。P5 的 "Show A+B+C at once" 的 log 讀到
            // A、B、C 依序關閉——那是排隊——而 #675 要求後來的 alert 在上面、關掉它時還原前一個:C、B、A,
            // 與 UIKitBackend 現在的做法相同。sheet 本身可以再掛 sheet,所以下一個 alert 放在最後一個上。
            var host: NSWindow = window
            while let sheet = host.attachedSheet {
                host = sheet
            }
            alert.beginSheetModal(
                for: host,
                completionHandler: completionHandler
            )
        } else {
            let response = alert.runModal()
            completionHandler(response)
        }
    }

    public func dismissAlert(_ alert: Alert, window: Window?) {
        if let window {
            // Its own parent, which is `window` only for the first alert: a
            // stacked one hangs off the sheet below it (see `showAlert`).
            // 由它自己的父視窗結束;只有第一個 alert 的父視窗是 `window`,疊上去的那些掛在它下面那個 sheet 上
            // (見 `showAlert`)。
            (alert.window.sheetParent ?? window).endSheet(alert.window)
        } else {
            NSApplication.shared.stopModal()
        }
    }

    public func showOpenDialog(
        fileDialogOptions: FileDialogOptions,
        openDialogOptions: OpenDialogOptions,
        window: Window?,
        resultHandler handleResult: @escaping (DialogResult<[URL]>) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.message = fileDialogOptions.title
        panel.prompt = fileDialogOptions.defaultButtonLabel
        panel.directoryURL = fileDialogOptions.initialDirectory
        panel.showsHiddenFiles = fileDialogOptions.showHiddenFiles
        panel.allowsOtherFileTypes = fileDialogOptions.allowOtherContentTypes

        // Only the allowed types are selectable. `allowsOtherFileTypes` above is
        // a save-panel setting that an open panel ignores, so "others allowed"
        // means not restricting at all.
        // 只有允許的型別可以選。上方的 `allowsOtherFileTypes` 是儲存面板的設定，開啟面板不理會它，
        // 因此「允許其他型別」就是完全不限制。
        if !fileDialogOptions.allowOtherContentTypes {
            panel.allowedContentTypes = fileDialogOptions.allowedContentTypes.flatMap(\.utTypes)
        }

        panel.allowsMultipleSelection = openDialogOptions.allowMultipleSelections
        panel.canChooseFiles = openDialogOptions.allowSelectingFiles
        panel.canChooseDirectories = openDialogOptions.allowSelectingDirectories

        let handleResponse: (NSApplication.ModalResponse) -> Void = { response in
            guard response != .continue else {
                return
            }

            if response == .OK {
                handleResult(.success(panel.urls))
            } else {
                handleResult(.cancelled)
            }
        }

        if let window {
            panel.beginSheetModal(for: window, completionHandler: handleResponse)
        } else {
            let response = panel.runModal()
            handleResponse(response)
        }
    }

    public func showSaveDialog(
        fileDialogOptions: FileDialogOptions,
        saveDialogOptions: SaveDialogOptions,
        window: Window?,
        resultHandler handleResult: @escaping (DialogResult<URL>) -> Void
    ) {
        let panel = NSSavePanel()
        panel.message = fileDialogOptions.title
        panel.prompt = fileDialogOptions.defaultButtonLabel
        panel.directoryURL = fileDialogOptions.initialDirectory
        panel.showsHiddenFiles = fileDialogOptions.showHiddenFiles
        panel.allowsOtherFileTypes = fileDialogOptions.allowOtherContentTypes

        // The types the file may be saved as; `allowsOtherFileTypes` above
        // decides whether the user may type another extension.
        // 檔案可儲存成的型別；上方的 `allowsOtherFileTypes` 決定使用者能否打其他副檔名。
        panel.allowedContentTypes = fileDialogOptions.allowedContentTypes.flatMap(\.utTypes)

        panel.nameFieldLabel = saveDialogOptions.nameFieldLabel ?? panel.nameFieldLabel
        panel.nameFieldStringValue = saveDialogOptions.defaultFileName ?? ""

        let handleResponse: (NSApplication.ModalResponse) -> Void = { response in
            guard response != .continue else {
                return
            }

            if response == .OK {
                handleResult(.success(panel.url!))
            } else {
                handleResult(.cancelled)
            }
        }

        if let window {
            panel.beginSheetModal(for: window, completionHandler: handleResponse)
        } else {
            let response = panel.runModal()
            handleResponse(response)
        }
    }

    public func createDatePicker() -> NSView {
        let datePicker = CustomDatePicker()
        datePicker.delegate = datePicker.strongDelegate
        return datePicker
    }

    public func updateDatePicker(
        _ datePicker: NSView,
        environment: EnvironmentValues,
        date: Date,
        range: ClosedRange<Date>,
        components: DatePickerComponents,
        onChange: @escaping (Date) -> Void
    ) {
        let datePicker = datePicker as! CustomDatePicker

        datePicker.isEnabled = environment.isEnabled
        datePicker.textColor = Self.resolvedForegroundColor(environment)

        // If the time zone is set to autoupdatingCurrent, then the cursor position is reset after
        // every keystroke. Thanks Apple
        datePicker.timeZone =
            environment.timeZone == .autoupdatingCurrent ? .current : environment.timeZone

        // The region, as UIKitBackend and AndroidBackend take it from the environment
        // (2026-10-10); only when it differs, for the reason below.
        // 地區，與 UIKitBackend、AndroidBackend 一樣取自 environment(2026-10-10);只在不同時才設，理由見下。
        if datePicker.locale?.identifier != environment.locale.identifier {
            datePicker.locale = environment.locale
        }

        // A couple properties cause infinite update loops if we assign to them on every update, so
        // check their values first.
        if datePicker.calendar != environment.calendar {
            datePicker.calendar = environment.calendar
        }

        if datePicker.dateValue != date {
            datePicker.dateValue = date
        }

        var elementFlags: NSDatePicker.ElementFlags = []
        if components.contains(.date) {
            elementFlags.insert(.yearMonthDay)
            if calendarsRequiringEra.contains(environment.calendar.identifier) {
                elementFlags.insert(.era)
            }
        }
        if components.contains(.hourMinuteAndSecond) {
            elementFlags.insert(.hourMinuteSecond)
        } else if components.contains(.hourAndMinute) {
            elementFlags.insert(.hourMinute)
        }

        if datePicker.datePickerElements != elementFlags {
            datePicker.datePickerElements = elementFlags
        }

        datePicker.strongDelegate.onChange = onChange

        datePicker.minDate = range.lowerBound
        datePicker.maxDate = range.upperBound

        datePicker.datePickerStyle =
            switch environment.backendDatePickerStyle {
                case .automatic, .compact:
                    .textFieldAndStepper
                case .graphical:
                    .clockAndCalendar
            }
    }
}

/// An `NSSlider` that remembers whether a drag is in progress.
///
/// The flag belongs to the slider rather than to the closure that reads it,
/// because `updateSlider` runs on every view update and replaces that closure --
/// a `var` captured there would be reset mid-drag, and the release would then
/// find `false` and report nothing.
///
/// 一個「記得自己是否正在被拖曳」的 `NSSlider`。
///
/// 這個旗標屬於 slider、而不屬於讀取它的那個 closure，因為 `updateSlider` 會在每一次 view 更新時
/// 執行並替換掉那個 closure——被捕捉在那裡的 `var` 會在拖曳途中被重設，於是放開時會讀到 `false`、
/// 什麼也不回報。
final class NSCustomSlider: NSSlider {
    var isEditingValue = false
}

final class NSCustomToggleButton: NSButton {
    /// The colour the app asked for, or `nil` when it asked for none.
    /// app 所要求的顏色；未要求時為 `nil`。
    var onStateBezelColor: NSColor?

    /// The colour actually painted when this toggle is on.
    ///
    /// **`nil` must not mean "paint nothing"**: that makes the on state
    /// invisible for every app that does not set a toggle colour, which is most
    /// of them. Measured 2026-09-10 with P32: clicking the toggle changed only
    /// the text field's blinking caret, and a toggle that changes nothing
    /// visible cannot be told from one that was never clicked without comparing
    /// two captures.
    ///
    /// The accent colour rather than an invented one: it is what the user chose
    /// in System Settings and what every other control on the platform uses to
    /// say "on", so a toggle that follows it looks like the platform rather than
    /// like this framework.
    ///
    /// 這個 toggle 在「開」的狀態下實際被畫上的顏色。
    ///
    /// **`nil` 不能代表「什麼都不畫」**:那會讓「開」的狀態對每一個沒有設定 toggle 顏色的 app 都不可見,
    /// 而那是絕大多數。2026-09-10 以 P32 實測:點擊該 toggle 後只有文字欄位的游標在閃;一個看不出變化的
    /// toggle,不比較兩張擷圖就無法與一個根本沒被點到的 toggle 分辨。
    ///
    /// 採用 accent 顏色而非自行發明一個：那是使用者在系統設定中選的顏色，也是這個平台上其他每一個
    /// 控制項用來表示「開」的顏色，因此一個跟隨它的 toggle 看起來像這個平台，而不像這個框架。
    var effectiveOnStateBezelColor: NSColor {
        onStateBezelColor ?? .controlAccentColor
    }
}

final class NSCustomMenuItem: NSMenuItem {
    /// This property's only purpose is to keep a strong reference to the wrapped
    /// action so that it sticks around for long enough to be useful.
    var actionWrapper: Action?

    var isOn: Bool {
        get { state == .on }
        set { state = newValue ? .on : .off }
    }
}

// TODO: Update all controls to use this style of action passing, seems way nicer
//   than the existing associated keys based approach. And probably more efficient too.
// Source: https://stackoverflow.com/a/36983811
final class Action: NSObject {
    var action: () -> Void

    init(_ action: @escaping () -> Void) {
        self.action = action
        super.init()
    }

    @objc func run() {
        action()
    }
}

class NSCustomTableView: NSTableView {
    var customDelegate = NSCustomTableViewDelegate()

    /// The widths `Table` measured its cells at: a fixed width, or nil for a
    /// share of what the fixed columns leave. `Table` proposes each cell
    /// `(width - fixed) / flexibleCount`, so the columns have to be exactly
    /// that wide, with no spacing between them, as GtkBackend's grid is. AppKit
    /// left at its own defaults made every column about 234 pt in P23 and P26
    /// while the cells were measured at about 392 pt, so text ran into the
    /// next column and a wrapped cell lost its second line under a row height
    /// measured for one.
    ///
    /// `Table` 量測儲存格時所用的寬度：固定寬度，或 nil 代表平分固定欄剩下的空間。`Table` 給每個儲存格的
    /// 提議是 `(寬度 - 固定) / 彈性欄數`,所以欄必須正好那麼寬，欄與欄之間沒有間距，與 GtkBackend 的
    /// grid 相同。維持 AppKit 自己的預設值時,P23 與 P26 的每一欄約 234 pt,而儲存格是以約 392 pt
    /// 量測的，於是文字跑進下一欄，換行的儲存格在依一行量出的列高之下失去第二行。
    var columnWidthSpecification: [Double?] = [] {
        didSet { applyColumnWidths() }
    }

    override func tile() {
        applyColumnWidths()
        super.tile()
    }

    private func applyColumnWidths() {
        let columns = tableColumns
        guard !columns.isEmpty else { return }
        // `NSTableView` adds `intercellSpacing` to every column, 17 points for a List (a Table
        // sets it to 0), so columns that share the whole visible width make the table wider than
        // it: a List lost the right end of its selection, and its full swipes.
        // `NSTableView` 會為每一欄加上 `intercellSpacing`,List 是 17 點(Table 設為 0),所以平分整個可見寬度的欄會讓表格
        // 比可見範圍更寬:List 的選取少了右端，滑到底也不被辨識。
        let visible = enclosingScrollView?.contentSize.width ?? bounds.width
        let total = max(0, visible - intercellSpacing.width * CGFloat(columns.count))
        let widths = (0..<columns.count).map { index in
            index < columnWidthSpecification.count ? columnWidthSpecification[index] : nil
        }
        let fixed = widths.compactMap { $0 }.reduce(0, +)
        let flexibleCount = widths.filter { $0 == nil }.count
        let flexible = flexibleCount > 0 ? max(0, total - fixed) / Double(flexibleCount) : 0
        for (column, width) in zip(columns, widths) {
            let target = CGFloat(width ?? flexible)
            column.resizingMask = []
            column.minWidth = 0
            if column.width != target {
                column.width = target
            }
        }
    }
}

class NSCustomTableViewDelegate: NSObject, NSTableViewDelegate, NSTableViewDataSource {
    var widgets: [AppKitBackend.Widget] = []
    var rowHeights: [Int] = []

    /// Set instead of `widgets` when the framework hands rows over one at a
    /// time. See ``SwiftCrossUI/BackendFeatures/LazyListRows``.
    /// 當框架改為一次交出一列時，設定的是這個而不是 `widgets`。
    /// 見 ``SwiftCrossUI/BackendFeatures/LazyListRows``。
    var lazyProvider: ((Int) -> (widget: AppKitBackend.Widget, height: Int)?)?
    var estimatedRowHeight = 0
    /// Heights of rows this table has already asked for, so the scrollbar stops
    /// moving under the user once a row has been seen.
    /// 這個表格已經要過的那些列的高度——好讓某一列被看過之後，捲軸不再在使用者腳下移動。
    var knownRowHeights: [Int: Int] = [:]
    var columnIndices: [ObjectIdentifier: Int] = [:]
    var rowCount = 0
    var columnCount = 0
    var allowSelections = false
    var selectionHandler: ((Int) -> Void)?

    /// Row selection for ``SwiftCrossUI/BackendFeatures/TableSelection``, kept
    /// separate from `selectionHandler` because the two disagree about what
    /// "nothing selected" is.
    ///
    /// A selectable list's handler takes a plain `Int`: that list always has a
    /// selected item and its API cannot say otherwise. A table's binding is
    /// `Int?`, and clicking below the last row is a deselection the user
    /// performed on purpose. Reusing the list's handler would have meant either
    /// dropping that click or forcing a row number on it.
    ///
    /// 為 ``SwiftCrossUI/BackendFeatures/TableSelection`` 而設的列選取,與 `selectionHandler`
    /// 分開,因為兩者對「沒有選取」是什麼並不同意。
    ///
    /// 一個可選取清單的 handler 收的是單純的 `Int`:那個清單永遠有一個被選中的項目,它的 API
    /// 也說不出別的。表格的 binding 是 `Int?`,而點在最後一列下方,是使用者**刻意**做出的取消選取。
    /// 沿用清單那個 handler,等於要嘛丟掉那一次點擊、要嘛硬塞一個列號給它。
    var tableSelectionHandler: ((Int?) -> Void)?

    /// Column sorting for ``SwiftCrossUI/BackendFeatures/TableColumnSorting``.
    ///
    /// `isApplyingFrameworkChange` is what stops the echo. `NSTableView` calls
    /// `tableView(_:sortDescriptorsDidChange:)` for a PROGRAMMATIC change to
    /// `sortDescriptors` as well as a user's click on a header, and it cannot
    /// tell them apart.
    ///
    /// **It covers the whole of a framework call, not just `setSortOrder`.**
    /// `setColumnLabels` removes and re-adds every `NSTableColumn` on every
    /// commit, and removing the sorted column drops its descriptor -- so the
    /// table would announce an empty sort that no user had asked for. The
    /// binding goes to nil, the next commit writes it back, and P23's log reads
    /// `SORT now column 3 ascending / SORT now none / SORT now column 3
    /// ascending / SORT now none` forever; a screenshot of either end of that
    /// loop is a screenshot of a table working.
    ///
    /// 為 ``SwiftCrossUI/BackendFeatures/TableColumnSorting`` 而設的欄位排序。
    ///
    /// `isApplyingFrameworkChange` 是用來擋住回音的。`NSTableView` 對「程式對 `sortDescriptors`
    /// 的修改」與「使用者點擊標題」都會呼叫 `tableView(_:sortDescriptorsDidChange:)`,而它分不出兩者。
    ///
    /// **它涵蓋的是整個框架呼叫,不只是 `setSortOrder`。** `setColumnLabels` 每一次 commit 都會把每一個
    /// `NSTableColumn` 移除再加回去,而移除被排序的那一欄會丟掉它的 descriptor——於是表格會宣告一次
    /// 「沒有任何使用者要求過」的空排序。binding 被設為 nil、下一次 commit 又把它寫回去,P23 的 log 會是
    /// `SORT now column 3 ascending / SORT now none / SORT now column 3 ascending / SORT now none`,
    /// 永遠循環下去;那個迴圈任何一端的截圖,看起來都是一張「表格正常運作」的截圖。
    var sortHandler: ((Int) -> Void)?
    var isApplyingFrameworkChange = false

    func numberOfRows(in tableView: NSTableView) -> Int {
        return rowCount
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        // **The provider is NOT called here**, and the protocol says so
        // explicitly. `NSTableView` asks the height of every row to work out how
        // long the list is; answering by building the row would build all ten
        // thousand of them at the first layout, which is the thing being
        // avoided.
        //
        // A row that has been shown once keeps its real height, so scrolling
        // back over old rows does not move the scrollbar.
        //
        // **此處不呼叫 provider**，而協定明文如此規定。`NSTableView` 會逐列詢問高度以算出這份清單
        // 有多長;若靠建立該列來回答，第一次版面計算就會把一萬列全部建出來——正是本項所要避免的事。
        //
        // 一個已經被顯示過一次的列會保有它真正的高度，因此往回捲過舊的列時，捲軸不會移動。
        if lazyProvider != nil {
            return CGFloat(knownRowHeights[row] ?? estimatedRowHeight)
        }
        return CGFloat(rowHeights[row])
    }

    func tableView(
        _ tableView: NSTableView,
        viewFor tableColumn: NSTableColumn?,
        row: Int
    ) -> NSView? {
        guard let tableColumn else {
            logger.warning("no column provided")
            return nil
        }
        guard let columnIndex = columnIndices[ObjectIdentifier(tableColumn)] else {
            logger.warning("NSTableView asked for value of non-existent column")
            return nil
        }
        if let lazyProvider {
            guard let built = lazyProvider(row) else { return nil }
            if knownRowHeights[row] != built.height {
                knownRowHeights[row] = built.height
                // The row turned out to be a different height than was assumed.
                // Telling the table now is what keeps a list of uneven rows from
                // overlapping them; without it the row is drawn into a slot
                // sized by the estimate.
                // 這一列的實際高度與先前假設的不同。此刻告訴表格，正是「一份高度不一的清單不會把
                // 列疊在一起」的原因;少了它，該列會被畫進一個以估計值決定大小的位置。
                tableView.noteHeightOfRows(withIndexesChanged: IndexSet(integer: row))
            }
            return built.widget
        }
        return widgets[row * columnCount + columnIndex]
    }

    func tableView(
        _ tableView: NSTableView,
        selectionIndexesForProposedSelection proposedSelectionIndexes: IndexSet
    ) -> IndexSet {
        guard allowSelections else { return [] }

        // `first`, not `first!`: a table proposes an empty set every time the
        // user clicks below the last row.
        // 用 `first`,不是 `first!`:表格在使用者每一次點到最後一列下方時都會提出一個空集合。
        if let first = proposedSelectionIndexes.first {
            selectionHandler?(first)
        }
        tableSelectionHandler?(proposedSelectionIndexes.first)
        return proposedSelectionIndexes
    }

    /// Reports a header click, unless this table is the one that caused it.
    ///
    /// The descriptor's `key` is the column index written as a string, set by
    /// `setSortHandler`. Reading the index back out of the key rather than
    /// searching `tableColumns` for the descriptor's column is deliberate:
    /// `setColumnLabels` builds fresh `NSTableColumn` objects on every commit,
    /// so an identity comparison would be against objects that no longer exist.
    ///
    /// 回報一次標題點擊——除非造成它的正是這個表格自己。
    ///
    /// descriptor 的 `key` 是以字串寫下的欄位索引,由 `setSortHandler` 設定。從 key 讀回索引、
    /// 而不是在 `tableColumns` 裡搜尋該 descriptor 對應的欄位,是刻意的:`setColumnLabels` 在
    /// 每一次 commit 都會建出全新的 `NSTableColumn` 物件,因此以身分比對會是拿「已經不存在的物件」
    /// 在比。
    func tableView(
        _ tableView: NSTableView,
        sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]
    ) {
        guard !isApplyingFrameworkChange, let handler = sortHandler else { return }
        // The COLUMN only, not a direction. `NSTableView` flips `ascending`
        // itself on a second click, but the protocol asks every backend to
        // report which header was clicked and lets `TableSortOrder.toggled`
        // decide what that means -- so the framework answers identically on the
        // five platforms, four of which have no header that toggles anything.
        // Reading AppKit's own direction here would make this the one backend
        // whose toggle rule lives somewhere else.
        // 只回報**欄位**,不回報方向。`NSTableView` 會在第二次點擊時自己翻轉 `ascending`,但協定
        // 要求每一個 backend 回報「哪一個標題被點了」,再讓 `TableSortOrder.toggled` 決定那代表什麼
        // ——於是框架在五個平台上給出完全相同的答案,而其中四個平台的標題根本不會自己切換任何東西。
        // 在此讀取 AppKit 自己的方向,會讓這個 backend 成為「切換規則住在別處」的那一個。
        guard let descriptor = tableView.sortDescriptors.first,
              let key = descriptor.key,
              let column = Int(key)
        else { return }
        handler(column)
    }

    /// The actions a row reveals when swiped; `nil` for a table, which has none.
    /// 列被滑動時露出的動作；表格沒有，為 `nil`。
    var swipeActionsProvider: (@MainActor (Int, HorizontalEdge) -> SwipeActionsConfiguration?)?

    /// The identifier is what makes `NSTableView` RECYCLE these.
    /// 這個識別碼正是讓 `NSTableView` **回收**它們的東西。
    static let rowViewIdentifier = NSUserInterfaceItemIdentifier("dev.swiftcrossui.listRow")

    // MARK: Row lifetimes (BackendFeatures.LazyListRowLifetimes)

    /// Called when a row stops being displayed, so the framework can drop the
    /// view-graph node it built for it.
    ///
    /// Without this the framework keeps every node it has ever built, bounded
    /// only by ``ListViewChildren/lazyLifetimeBackstopLimit`` -- four thousand
    /// rows of nodes before anything is released. `NSTableView` recycles its own
    /// views either way, so the growth is invisible in the view hierarchy and
    /// shows up only as memory.
    ///
    /// 當某一列不再被顯示時呼叫,好讓框架丟掉它為那一列建立的 view graph 節點。
    ///
    /// 少了它,框架會保留它建過的**每一個**節點,上限只有
    /// ``ListViewChildren/lazyLifetimeBackstopLimit``——也就是四千列的節點之後才會有東西被釋放。
    /// `NSTableView` 無論如何都會回收它自己的 view,因此這種成長在 view 階層裡看不見,
    /// 只會以記憶體的形式現身。
    var lazyReleaseHandler: ((Int) -> Void)?

    /// Which row each live `NSTableRowView` is showing.
    ///
    /// **`didRemove`'s own `forRow:` cannot be trusted for this.** AppKit
    /// documents it as "the row index, or -1 if the row is no longer valid" --
    /// and "no longer valid" is exactly the case this handler exists for, so
    /// the parameter is absent precisely when it is needed. Recorded at
    /// `didAdd`, when the index is certain.
    ///
    /// 每一個活著的 `NSTableRowView` 正在顯示哪一列。
    ///
    /// **`didRemove` 自己的 `forRow:` 在這件事上不可信。** AppKit 對它的說明是「該列的索引,
    /// 或 -1——當該列已不再有效時」,而「已不再有效」正是這個 handler 存在的理由,因此那個參數
    /// 恰恰在最需要它的時候缺席。改為在 `didAdd` 時記下,那時索引是確定的。
    var rowIndexForRowView: [ObjectIdentifier: Int] = [:]

    func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int) {
        rowIndexForRowView[ObjectIdentifier(rowView)] = row
    }

    func tableView(
        _ tableView: NSTableView,
        didRemove rowView: NSTableRowView,
        forRow row: Int
    ) {
        guard let index = rowIndexForRowView.removeValue(forKey: ObjectIdentifier(rowView))
        else { return }
        guard let lazyReleaseHandler else { return }

        // **Not reported if that row is on screen again already.** A reload
        // removes and re-adds row views, and the re-add can arrive first; the
        // framework's handler drops the node for that index, so reporting a row
        // the table is still showing would leave a live row whose Swift side
        // has been released -- visible, and no longer updated by anything.
        // Asking the table what it is showing is cheaper than ordering the
        // callbacks.
        //
        // **若那一列已經又出現在畫面上,就不回報。** 一次 reload 會把 row view 移除再加回去,
        // 而「加回去」可能先抵達;框架的 handler 會丟掉該索引的節點,因此回報一個表格仍在顯示的列,
        // 會留下一個「Swift 那側已被釋放」的活著的列——它看得見,卻不再被任何東西更新。
        // 去問表格「你正在顯示什麼」,比為這些回呼排順序便宜。
        let visible = tableView.rows(in: tableView.visibleRect)
        guard !NSLocationInRange(index, visible) else { return }
        lazyReleaseHandler(index)
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        // **Asked for from the reuse queue first; without it the row views
        // leak.** `NSTableView` only recycles a view it can identify, so a
        // plain `NSTableRowView()` is created fresh for every row and kept:
        // scrolling a ten-thousand-row list took `NSTableRowView` from 30 live
        // objects to 1,745, and the process from 104 MB to 225 MB.
        //
        // **先向回收佇列索取;少了這一步,row view 會洩漏。**`NSTableView` 只會回收「它認得出來」的
        // view,因此一個普通的 `NSTableRowView()` 會為每一列重新建立、而且被留著:捲動一份一萬列的清單,
        // 會讓 `NSTableRowView` 的存活物件數從 30 變成 1,745,行程從 104 MB 變成 225 MB。
        if let recycled = tableView.makeView(
            withIdentifier: Self.rowViewIdentifier,
            owner: self
        ) as? NSTableRowView {
            return recycled
        }
        let view = NSTableRowView()
        view.identifier = Self.rowViewIdentifier
        view.wantsLayer = true
        view.layer?.cornerRadius = 5
        return view
    }
}

extension ColorScheme {
    var nsAppearance: NSAppearance? {
        switch self {
            case .light:
                return NSAppearance(named: .aqua)
            case .dark:
                return NSAppearance(named: .darkAqua)
        }
    }
}

// Source: https://gist.github.com/sindresorhus/3580ce9426fff8fafb1677341fca4815
enum AssociationPolicy {
    case assign
    case retainNonatomic
    case copyNonatomic
    case retain
    case copy

    var rawValue: objc_AssociationPolicy {
        switch self {
            case .assign:
                return .OBJC_ASSOCIATION_ASSIGN
            case .retainNonatomic:
                return .OBJC_ASSOCIATION_RETAIN_NONATOMIC
            case .copyNonatomic:
                return .OBJC_ASSOCIATION_COPY_NONATOMIC
            case .retain:
                return .OBJC_ASSOCIATION_RETAIN
            case .copy:
                return .OBJC_ASSOCIATION_COPY
        }
    }
}

// Source: https://gist.github.com/sindresorhus/3580ce9426fff8fafb1677341fca4815
@MainActor
final class ObjectAssociation<T: Any> {
    private let policy: AssociationPolicy

    init(policy: AssociationPolicy = .retainNonatomic) {
        self.policy = policy
    }

    subscript(index: AnyObject) -> T? {
        get {
            // Force-cast is fine here as we want it to fail loudly if we don't use the correct type.
            // swiftlint:disable:next force_cast
            objc_getAssociatedObject(index, Unmanaged.passUnretained(self).toOpaque()) as! T?
        }
        set {
            objc_setAssociatedObject(
                index,
                Unmanaged.passUnretained(self).toOpaque(),
                newValue,
                policy.rawValue
            )
        }
    }
}

// Source: https://gist.github.com/sindresorhus/3580ce9426fff8fafb1677341fca4815
extension NSControl {
    typealias ActionClosure = ((NSControl) -> Void)
    typealias EditClosure = ((NSTextField) -> Void)

    @MainActor
    struct AssociatedKeys {
        static let onActionClosure = ObjectAssociation<ActionClosure>()
        static let onEditClosure = ObjectAssociation<EditClosure>()
    }

    @objc
    func callClosure(_ sender: NSControl) {
        onAction?(sender)
    }

    var onAction: ActionClosure? {
        get {
            return AssociatedKeys.onActionClosure[self]
        }
        set {
            AssociatedKeys.onActionClosure[self] = newValue
            action = #selector(callClosure)
            target = self
        }
    }
}

class NSCustomSplitView: NSSplitView {
    var resizingDelegate: NSSplitViewResizingDelegate?
}

class NSSplitViewResizingDelegate: NSObject, NSSplitViewDelegate {
    var resizeHandler: (() -> Void)?
    var leadingWidth = 0
    var minimumLeadingWidth = 0
    var maximumLeadingWidth = 0
    var isFirstUpdate = true
    /// Tracks whether AppKit is resizing the side bar (as opposed to the user resizing it).
    var appKitIsResizing = false

    func setResizeHandler(_ handler: @escaping () -> Void) {
        resizeHandler = handler
    }

    func splitView(_ splitView: NSSplitView, shouldAdjustSizeOfSubview view: NSView) -> Bool {
        appKitIsResizing = true
        return true
    }

    func splitViewDidResizeSubviews(_ notification: Notification) {
        appKitIsResizing = false
        let splitView = notification.object! as! NSSplitView
        let paneWidths = splitView.subviews.map(\.frame.width).map { width in
            Int(width.rounded())
        }
        let previousWidth = leadingWidth
        leadingWidth = paneWidths[0]

        // Only call the handler if the side bar has actually changed size.
        if leadingWidth != previousWidth {
            resizeHandler?()
        }
    }

    func splitView(
        _ splitView: NSSplitView,
        constrainMinCoordinate proposedMinimumPosition: CGFloat,
        ofSubviewAt dividerIndex: Int
    ) -> CGFloat {
        if dividerIndex == 0 {
            return CGFloat(minimumLeadingWidth)
        } else {
            return proposedMinimumPosition
        }
    }

    func splitView(
        _ splitView: NSSplitView,
        constrainMaxCoordinate proposedMaximumPosition: CGFloat,
        ofSubviewAt dividerIndex: Int
    ) -> CGFloat {
        if dividerIndex == 0 {
            return CGFloat(maximumLeadingWidth)
        } else {
            return proposedMaximumPosition
        }
    }

    func splitView(_ splitView: NSSplitView, resizeSubviewsWithOldSize oldSize: NSSize) {
        splitView.adjustSubviews()

        if isFirstUpdate {
            splitView.setPosition(max(200, CGFloat(minimumLeadingWidth)), ofDividerAt: 0)
            isFirstUpdate = false
        } else {
            let newWidth = splitView.subviews[0].frame.width
            // If AppKit is trying to automatically resize our side bar (e.g. because the split
            // view has changed size), only let it do so if not doing so would put out side bar
            // outside of the allowed bounds.
            if appKitIsResizing
                && leadingWidth >= minimumLeadingWidth
                && leadingWidth <= maximumLeadingWidth
            {
                splitView.setPosition(CGFloat(leadingWidth), ofDividerAt: 0)
            } else {
                // Magic! Thanks https://stackoverflow.com/a/30494691. This one line fixed all
                // of the split view resizing issues.
                splitView.setPosition(newWidth, ofDividerAt: 0)
            }
        }
    }
}

public class NSCustomWindow: NSWindow {
    /// Holds the toolbar's delegate, which `NSToolbar` does not retain.
    ///
    /// A toolbar whose delegate has been deallocated shows nothing and reports
    /// no error, so this is the difference between a toolbar and an empty strip
    /// of chrome. Held here because the window outlives the toolbar it owns.
    ///
    /// 持有工具列的 delegate,而 `NSToolbar` 不會保留它。
    ///
    /// 一個 delegate 已被釋放的工具列什麼都不顯示、也不回報任何錯誤,因此這正是「一個工具列」與
    /// 「一條空的外框」之間的差別。掛在此處,是因為視窗的生命週期長於它所擁有的工具列。
    var toolbarDelegate: ToolbarDelegate?

    /// The bar along the bottom, while there is one; see AppKitBackend+BottomBar.swift.
    /// 沿著底部的列(存在時);見 AppKitBackend+BottomBar.swift。
    var bottomBar: BottomBarView?
    /// What SwiftCrossUI put in the window, which is `contentView` only while there is no bottom bar.
    /// SwiftCrossUI 放進視窗的內容；沒有底部列時它才是 `contentView`。
    var mainChild: NSView?

    var customDelegate = Delegate()
    var persistentUndoManager = UndoManager()

    /// What Back does in this window, set by `setBackNavigationHandler`; it
    /// returns whether it went back. `nil` while nothing in the window can go
    /// back, and then Back reaches the window as if this did not exist.
    ///
    /// Back on a Mac is Command-[ -- the shortcut Finder and Safari use -- and
    /// the back button of a mouse that has one, which AppKit reports as
    /// `otherMouseDown` with `buttonNumber` 3. Command-[ is taken in
    /// `performKeyEquivalent` after the window's views have declined it;
    /// AppKit offers a key equivalent to the key window before the main menu,
    /// so a menu item bound to Command-[ gets it only while nothing can go
    /// back. The mouse button is taken in `sendEvent`, before any view sees it,
    /// and so is the trackpad's "Swipe between pages": a `.swipe` event with
    /// three fingers, a horizontal scroll handed to `trackSwipeEvent` with two.
    /// None of these is taken while a sheet is attached to the window.
    ///
    /// 此視窗中「返回」所做的事，由 `setBackNavigationHandler` 設定；它回傳是否返回了。視窗中沒有任何東西可返回時為
    /// `nil`,此時返回照常抵達視窗，如同這個屬性不存在。
    ///
    /// Mac 上的返回是 Command-[——Finder 與 Safari 所用的快捷鍵——以及有返回鍵的滑鼠上的那個鍵,AppKit 把它回報為
    /// `buttonNumber` 為 3 的 `otherMouseDown`。Command-[ 在視窗中的 view 都不接之後，於 `performKeyEquivalent` 中接下;
    /// AppKit 先把快捷鍵交給 key window、再交給主選單，因此綁到 Command-[ 的選單項目只在沒有東西可返回時才收到它。滑鼠鍵在
    /// `sendEvent` 中接下，早於任何 view 看到它；觸控板的「在頁面之間滑動」也在那裡接下：三指時是 `.swipe` 事件，雙指時是
    /// 交給 `trackSwipeEvent` 的水平捲動。視窗掛著 sheet 時，這些都不處理。
    ///
    /// `final`, so no subclass vtable names it: under Xcode's Swift 6.2 NSCustomSheet's
    /// metadata named the getter as `@MainActor @Sendable` while it was defined without
    /// them, and the test bundle failed to link (2026-10-30). 標為 `final`,讓子類別的 vtable 不必
    /// 引用它:Xcode 的 Swift 6.2 下 NSCustomSheet 的 metadata 以 `@MainActor @Sendable` 的名稱引用 getter,定義卻不含這兩者，測試 bundle 因而無法連結(2026-10-30)。
    final var backNavigationHandler: (@MainActor () -> Bool)?

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        guard event.type == .keyDown,
              event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
              event.charactersIgnoringModifiers == "[",
              attachedSheet == nil,
              let backNavigationHandler
        else { return false }
        return backNavigationHandler()
    }

    public override func sendEvent(_ event: NSEvent) {
        // Back never reaches under a sheet: the sheet is a window of its own
        // with its own handler. 返回永遠不會穿到 sheet 底下:sheet 是自己的視窗，有自己的 handler。
        if attachedSheet == nil, let backNavigationHandler {
            switch event.type {
                case .otherMouseDown where event.buttonNumber == 3:
                    if backNavigationHandler() { return }
                case .swipe where event.deltaX > 0:
                    if backNavigationHandler() { return }
                case .scrollWheel:
                    if trackBackSwipe(event) { return }
                default:
                    break
            }
        }
        super.sendEvent(event)
    }

    /// Set between a scroll gesture's `began` and its first event with a
    /// horizontal or vertical movement, while it may still become a swipe.
    /// 在一次捲動手勢的 `began` 與其第一個帶有移動量的事件之間設定，此時它仍可能變成滑動返回。
    private var scrollGestureUndecided = false

    /// The two-finger swipe between pages: a horizontal trackpad scroll with
    /// the fingers moving right, which AppKit turns into a tracked swipe with
    /// `trackSwipeEvent` while "Swipe between pages" allows scroll-based
    /// swipes (`isSwipeTrackingFromScrollEventsEnabled`). Decided on the first
    /// event of the gesture that moves; a vertical or leftward start, or a
    /// scroll view under the pointer that can still scroll that way, leaves
    /// the gesture to the scroll view. Returns whether the event was taken.
    ///
    /// 雙指在頁面間滑動：手指向右的水平觸控板捲動;「在頁面之間滑動」允許以捲動觸發時
    /// (`isSwipeTrackingFromScrollEventsEnabled`),AppKit 以 `trackSwipeEvent` 把它變成被追蹤的滑動。在手勢第一個帶有移動量
    /// 的事件上決定；垂直或向左開始，或指標下的捲動視圖仍能往那個方向捲，就把手勢留給捲動視圖。回傳事件是否被接下。
    /// `SCUI_TRACE_BACK_SWIPE=1` prints each step of the two-finger swipe
    /// decision, for a manual test on a real trackpad.
    /// `SCUI_TRACE_BACK_SWIPE=1` 印出雙指滑動判斷的每一步，供在實體觸控板上手動測試。
    private static let tracesBackSwipe = ProcessInfo.processInfo.environment["SCUI_TRACE_BACK_SWIPE"] != nil

    private static func traceBackSwipe(_ message: @autoclosure () -> String) {
        // stderr, unbuffered: a run ends with the app being killed.
        // 寫到 stderr(不經緩衝):一次執行以 app 被終止結束。
        if tracesBackSwipe { try? FileHandle.standardError.write(contentsOf: Data("SCUI-BackSwipe: \(message())\n".utf8)) }
    }

    private func trackBackSwipe(_ event: NSEvent) -> Bool {
        Self.traceBackSwipe(
            "scroll event phase=\(event.phase.rawValue) momentum=\(event.momentumPhase.rawValue)"
                + " precise=\(event.hasPreciseScrollingDeltas) dx=\(event.scrollingDeltaX) dy=\(event.scrollingDeltaY)"
        )
        if event.phase == .began { scrollGestureUndecided = true }
        guard scrollGestureUndecided, event.phase == .began || event.phase == .changed else {
            return false
        }
        let dx = event.scrollingDeltaX
        let dy = event.scrollingDeltaY
        guard dx != 0 || dy != 0 else { return false }
        scrollGestureUndecided = false
        // With natural scrolling the delta follows the fingers; without it,
        // it is reversed. 自然捲動時 delta 與手指同向；否則相反。
        let fingersDX = event.isDirectionInvertedFromDevice ? dx : -dx
        let canScrollBack = scrollViewCanScrollBack(at: event)
        Self.traceBackSwipe(
            "scroll phase=\(event.phase.rawValue) dx=\(dx) dy=\(dy) inverted=\(event.isDirectionInvertedFromDevice)"
                + " enabled=\(NSEvent.isSwipeTrackingFromScrollEventsEnabled) scrollViewCanScrollBack=\(canScrollBack)"
        )
        guard NSEvent.isSwipeTrackingFromScrollEventsEnabled,
              abs(dx) > abs(dy), fingersDX > 0, !canScrollBack
        else { return false }
        Self.traceBackSwipe("starting trackSwipeEvent")
        var wentBack = false
        event.trackSwipeEvent(
            options: [.lockDirection, .clampGestureAmount],
            dampenAmountThresholdMin: -1,
            max: 1
        ) { [weak self] amount, phase, complete, _ in
            Self.traceBackSwipe("tracking amount=\(amount) phase=\(phase.rawValue) complete=\(complete)")
            // `ended` is the fingers lifting past the threshold; `cancelled`
            // is the swipe abandoned. `ended` 是手指越過門檻後抬起;`cancelled` 是放棄滑動。
            if phase == .ended, !wentBack {
                wentBack = true
                let popped = self?.backNavigationHandler?() ?? false
                Self.traceBackSwipe("tracked swipe ended: \(popped ? "popped" : "nothing to pop")")
            }
        }
        return true
    }

    /// Whether a scroll view under the event can scroll toward its leading
    /// edge, which is where a rightward swipe of the fingers takes it.
    /// 事件下方的捲動視圖是否還能往前緣捲動——手指向右滑動正是把它往那裡帶。
    private func scrollViewCanScrollBack(at event: NSEvent) -> Bool {
        guard let contentView,
              let hit = contentView.hitTest(contentView.convert(event.locationInWindow, from: nil))
        else { return false }
        var view: NSView? = hit
        while let current = view {
            if let scrollView = current as? NSScrollView,
               scrollView.contentView.bounds.minX > 0
            {
                return true
            }
            view = current.superview
        }
        return false
    }

    /// A reference to the sheet currently presented on top of this window, if any.
    /// If the sheet itself has another sheet presented on top of it, then that doubly
    /// nested sheet gets stored as the sheet's nestedSheet, and so on.
    var nestedSheet: NSCustomSheet?

    var lastBackingScaleFactor: CGFloat?

    /// Whether this window has been key yet. Until it has, its scene phase reads active, as
    /// SwiftUI reports it at launch (measured 2026-11-10: .active, no change).
    /// 本視窗是否已成為過 key。在那之前它的 scene phase 讀作 active,與 SwiftUI 啟動時的回報相同(2026-11-10 實測:.active,不變)。
    var hasBeenKey = false

    /// The scene phase `computeWindowEnvironment` last reported for this window. The key
    /// observers compare against it, so a key change that leaves the phase as it was (the
    /// first didBecomeKey at launch: active before, active after) lays nothing out again.
    /// `computeWindowEnvironment` 上次為本視窗回報的 scene phase。key 的觀察者拿它比較，所以 phase 沒變的 key
    /// 變化(啟動時第一次 didBecomeKey:之前 active、之後也是 active)不會再排一次版。
    var reportedScenePhase: ScenePhase?

    /// The tokens of the block observers that report this window's
    /// environment changes, kept so they can be removed when the handler is
    /// replaced or the window closes.
    /// 回報此視窗環境變化的 block observer 之 token,保留下來以便在 handler 被替換或視窗關閉時移除。
    var environmentObservers: [NSObjectProtocol] = []

    func removeEnvironmentObservers() {
        for token in environmentObservers {
            NotificationCenter.default.removeObserver(token)
        }
        environmentObservers = []
    }

    /// Allows the backing scale factor to be overridden. Useful for keeping
    /// UI tests consistent across devices.
    ///
    /// Idea from https://github.com/pointfreeco/swift-snapshot-testing/pull/533
    public var backingScaleFactorOverride: CGFloat?

    public override var backingScaleFactor: CGFloat {
        backingScaleFactorOverride ?? super.backingScaleFactor
    }

    class Delegate: NSObject, NSWindowDelegate {
        var resizeHandler: ((SIMD2<Int>) -> Void)?
        var closeHandler: (() -> Void)?
        // Returning false keeps the window open; returning true lets AppKit
        // continue with its normal close sequence.
        var shouldCloseHandler: (() -> Bool)?

        func setResizeHandler(_ resizeHandler: @escaping (SIMD2<Int>) -> Void) {
            self.resizeHandler = resizeHandler
        }

        func setCloseHandler(_ closeHandler: @escaping () -> Void) {
            self.closeHandler = closeHandler
        }

        func setShouldCloseHandler(_ shouldCloseHandler: @escaping () -> Bool) {
            self.shouldCloseHandler = shouldCloseHandler
        }

        // `windowShouldClose` runs early enough to present a confirmation dialog.
        // `windowWillClose` is too late because the close decision is already made.
        func windowShouldClose(_ sender: NSWindow) -> Bool {
            shouldCloseHandler?() ?? true
        }

        func windowWillClose(_ notification: Notification) {
            closeHandler?()

            guard let window = notification.object as? NSCustomWindow else { return }

            // The block observers `setWindowEnvironmentChangeHandler` added are
            // removed by their tokens; `removeObserver(window)` would not touch
            // them, since the window was never the observer.
            // `setWindowEnvironmentChangeHandler` 加入的 block observer 要用它們的 token 移除；
            // `removeObserver(window)` 碰不到它們，因為視窗從來就不是 observer。
            window.removeEnvironmentObservers()
        }

        func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
            guard let resizeHandler else {
                return frameSize
            }

            let contentSize = sender.contentRect(
                forFrameRect: NSRect(
                    x: sender.frame.origin.x,
                    y: sender.frame.origin.y,
                    width: frameSize.width,
                    height: frameSize.height
                )
            )

            resizeHandler(
                SIMD2(
                    Int(contentSize.width.rounded(.towardZero)),
                    Int((contentSize.height - ((sender as? NSCustomWindow)?.bottomBarHeight ?? 0))
                        .rounded(.towardZero))
                )
            )

            return frameSize
        }

        func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? {
            (window as! NSCustomWindow).persistentUndoManager
        }
    }
}

extension Notification.Name {
    static let AppleInterfaceThemeChangedNotification = Notification.Name(
        "AppleInterfaceThemeChangedNotification"
    )
}

final class NSCustomApplicationDelegate: NSObject, NSApplicationDelegate {
    var onOpenURLs: (([URL]) -> Void)?
    /// Asked before the app ends: Command-Q, the Dock, logging out. app 結束之前會被詢問:Command-Q、Dock、登出。
    var onQuitRequest: (@MainActor (_ reply: @escaping @MainActor (Bool) -> Void) -> Void)?
    private var isAskingToQuit = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let onQuitRequest else { return .terminateNow }
        // The reply may come before this returns, and AppKit takes one reply for each `.terminateLater`.
        // 回答可能在此函式返回之前就到，而 AppKit 對每個 `.terminateLater` 只收一個回答。
        guard !isAskingToQuit else { return .terminateCancel }
        isAskingToQuit = true
        var immediate: Bool?
        var hasReturned = false
        onQuitRequest { [weak self] mayQuit in
            self?.isAskingToQuit = false
            if hasReturned { sender.reply(toApplicationShouldTerminate: mayQuit) } else { immediate = mayQuit }
        }
        hasReturned = true
        guard let immediate else { return .terminateLater }
        return immediate ? .terminateNow : .terminateCancel
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        onOpenURLs?(urls)
    }

    /// APNs answered `NSApplication.registerForRemoteNotifications()`; see
    /// AppKitBackend+RemoteNotifications.swift. / APNs 回應了註冊；見 AppKitBackend+RemoteNotifications.swift。
    func application(
        _ application: NSApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        AppKitBackend.pushRegistration.finish(.success(.apns(deviceToken: deviceToken)))
    }

    func application(
        _ application: NSApplication,
        didFailToRegisterForRemoteNotificationsWithError error: any Error
    ) {
        AppKitBackend.pushRegistration.finish(
            .failure(PushRegistrationWaiters.appleRegistrationError(error))
        )
    }

    /// A push reached the running app. Only one that arrives while the app is
    /// active goes to `.onRemoteNotification`; otherwise the OS has shown it.
    /// 推播抵達執行中的 app。只有 app 在前景時抵達的才送到 `.onRemoteNotification`;否則已由 OS 顯示。
    func application(
        _ application: NSApplication,
        didReceiveRemoteNotification userInfo: [String: Any]
    ) {
        AppKitBackend.deliverRemoteNotification(RemoteNotification(apnsUserInfo: userInfo))
    }
}

/// A scroll view with scrolling gestures disabled. Used as a dummy scroll view to
/// allow us to properly set the width of NSTableView (had some weird issues).
/// A scroll view that hands the wheel to whatever encloses it.
///
/// Correct while the framework lays a list out at the height of all its rows:
/// the list has no viewport, so scrolling it means scrolling its container.
///
/// `BackendFeatures.ScrollingLists` reverses that for backends that implement
/// it, and `setViewportHeight` re-enables the scroller. The forwarding stays
/// because `createSelectableListView` is shared with the path that has no
/// viewport -- a list on a backend that has not been converted still needs it.
///
/// 一個把滾輪交給外層的捲動視圖。
///
/// 在「框架把清單排版成所有列的總高度」的前提下,這是正確的:該清單沒有視口,因此捲動它就意味著
/// 捲動它的容器。
///
/// `BackendFeatures.ScrollingLists` 為有實作它的 backend 反轉了這件事,而 `setViewportHeight`
/// 會重新啟用捲軸。轉交行為仍然保留,因為 `createSelectableListView` 與那條沒有視口的路徑是共用的
/// ——一個位於尚未轉換之 backend 上的清單,仍然需要它。
/// A clip view with its origin at the top, as every other backend's scroll view has.
///
/// AppKit's default clip view is not flipped, so when it grows it keeps the
/// document's distance from the BOTTOM: a window made 88 points taller after the
/// first layout scrolled every ScrollView's content up by 88 points and hid its top
/// (SoftPCB-UI, 2026-11-25; reproduced with this container: 88 pt hidden with the
/// default clip, 0 with this one). Flipped, the document keeps its top in place.
/// ScrollOffsets and ScrollTo already read `clipView.isFlipped`.
///
/// 原點在頂端的 clip view,與其他每個 backend 的 scroll view 相同。
///
/// AppKit 預設的 clip view 沒有翻轉，因此它變大時維持的是文件與**底部**的距離：第一次排版後把視窗加高 88 點，
/// 每個 ScrollView 的內容都被往上捲 88 點而藏住頂端(SoftPCB-UI,2026-11-25;以此容器重現：預設 clip 藏住 88 pt,
/// 這個則為 0)。翻轉之後，文件的頂端維持不動。ScrollOffsets 與 ScrollTo 本來就讀 `clipView.isFlipped`。
final class FlippedClipView: NSClipView {
    override var isFlipped: Bool { true }
}

final class NSDisabledScrollView: NSScrollView {
    /// Set by `setViewportHeight` once this list owns its own scrolling.
    /// 一旦這個清單擁有自己的捲動,便由 `setViewportHeight` 設定。
    var ownsScrolling = false

    override func scrollWheel(with event: NSEvent) {
        if ownsScrolling {
            super.scrollWheel(with: event)
        } else {
            self.nextResponder?.scrollWheel(with: event)
        }
    }
}

final class CustomDatePicker: NSDatePicker {
    var strongDelegate = CustomDatePickerDelegate()
}

final class CustomDatePickerDelegate: NSObject, NSDatePickerCellDelegate {
    var onChange: ((Date) -> Void)?

    func datePickerCell(
        _: NSDatePickerCell,
        validateProposedDateValue proposedDateValue: AutoreleasingUnsafeMutablePointer<NSDate>,
        timeInterval _: UnsafeMutablePointer<TimeInterval>?
    ) {
        onChange?(proposedDateValue.pointee as Date)
    }
}

final class RadioGroup: NSStackView {
    private var buttons: [NSButton]
    var onChange: ((Int?) -> Void)?

    /// Rounded up, per button. `naturalSize(of:)` truncates to whole points, and a radio
    /// button laid out even half a point narrower than its title wraps it to two lines: at
    /// scale 2, "BVX3 (Custom Format)" measured 162.5 wide, got 162, and grew from 16 to 32
    /// tall in a group sized for one line, which squeezed the last radio to 2 points and
    /// made it unclickable (lzfse-ui, reported by LZFSE2-M4, 2026-12-16).
    /// 每個按鈕都無條件進位。`naturalSize(of:)` 會截成整數點，而 radio 按鈕只要比標題窄半點就會換成兩行:在
    /// scale 2 下「BVX3 (Custom Format)」量得 162.5 寬、得到 162,在只容一行的群組裡由 16 長到 32 高，把最後一個
    /// radio 擠成 2 點高而點不到(lzfse-ui,LZFSE2-M4 回報,2026-12-16)。
    override var intrinsicContentSize: NSSize {
        buttons.reduce(
            into: NSSize(width: 0.0, height: max(0.0, (spacing * Double(buttons.count - 1)).rounded(.up)))
        ) { partialResult, button in
            let buttonIntrinsicSize = button.intrinsicContentSize
            partialResult.width = max(partialResult.width, buttonIntrinsicSize.width.rounded(.up))
            partialResult.height += buttonIntrinsicSize.height.rounded(.up)
        }
    }

    init() {
        self.buttons = []
        super.init(frame: .zero)
        self.orientation = .vertical
        self.alignment = .leading
        self.setAccessibilityRole(.radioGroup)
    }

    required init?(coder: NSCoder) {
        fatalError("not used")
    }

    /// The title on one line: a title that does not fit is cut, not wrapped, so each
    /// radio keeps the height the group measured. The attributed title's paragraph style
    /// decides this -- with the button's own `lineBreakMode` or `usesSingleLineMode` set,
    /// the title still wrapped (AppKitRadioGroupTests).
    /// 標題只占一行：放不下的標題截斷而不換行，每個 radio 都保有群組量到的高度。決定這件事的是 attributed title 的
    /// 段落樣式——設了按鈕自己的 `lineBreakMode` 或 `usesSingleLineMode`,標題仍會換行(AppKitRadioGroupTests)。
    private static func oneLine(_ title: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: title)
        let whole = NSRange(location: 0, length: result.length)
        result.enumerateAttribute(.paragraphStyle, in: whole) { value, range, _ in
            let style =
                ((value as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle)
                ?? NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            result.addAttribute(.paragraphStyle, value: style, range: range)
        }
        return result
    }

    func update(options: [String], environment: EnvironmentValues) {
        for i in 0..<min(buttons.count, options.count) {
            buttons[i].attributedTitle = Self.oneLine(AppKitBackend.attributedString(
                for: options[i],
                in: environment
            ))
            buttons[i].isEnabled = environment.isEnabled
        }

        if options.count > buttons.count {
            for i in buttons.count..<options.count {
                let button = NSButton()
                button.attributedTitle = Self.oneLine(AppKitBackend.attributedString(
                    for: options[i],
                    in: environment
                ))
                button.isEnabled = environment.isEnabled
                button.target = self
                button.action = #selector(buttonClicked(sender:))
                button.tag = i
                button.setButtonType(.radio)
                addArrangedSubview(button)
                buttons.append(button)
            }
        } else {
            for i in (options.count..<buttons.count).reversed() {
                removeView(buttons[i])
                buttons.remove(at: i)
            }
        }
    }

    func setSelectedIndex(to index: Int?) {
        if let index {
            buttons[index].state = .on
        } else {
            buttons.forEach { $0.state = .off }
        }
    }

    @objc func buttonClicked(sender: NSButton) {
        onChange?(sender.tag)
    }
}

/// `.wheel` on AppKit: a short scrolling list with one row selected.
///
/// **Implemented rather than refused.** AppKit has no spinning wheel. A
/// wheel is a visible run of options that scrolls, with the chosen one marked;
/// on the Mac that is a small single-column table, which is what Mac Catalyst's
/// UIKit shows for the same style (`UITableViewPicker`).
///
/// `.wheel` 在 AppKit 上:一段會捲動的短清單,選中一列。**是實作,不是拒絕。**AppKit 沒有旋轉滾輪。
/// 滾輪就是一段看得見、會捲動、選中者被標出的選項;在 Mac 上那就是一個小的單欄表格,也正是 Mac Catalyst 的 UIKit
/// 對同一樣式顯示的東西(`UITableViewPicker`)。
final class WheelPicker: NSScrollView, NSTableViewDataSource, NSTableViewDelegate {
    private let table = NSTableView()
    private var options: [String] = []
    private var font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
    private var isUpdatingSelection = false
    var onChange: ((Int?) -> Void)?

    /// Five rows tall, as a wheel shows a few options around the chosen one.
    /// 五列高,就像滾輪在選中項周圍露出幾個選項。
    static let visibleRows = 5

    override var intrinsicContentSize: NSSize {
        let widest = options.map {
            ($0 as NSString).size(withAttributes: [.font: font]).width
        }.max() ?? 0
        return NSSize(
            width: ceil(widest) + 32,
            height: (table.rowHeight + table.intercellSpacing.height)
                * Double(Self.visibleRows) + 4
        )
    }

    init() {
        super.init(frame: .zero)
        let column = NSTableColumn(identifier: .init("option"))
        table.addTableColumn(column)
        table.headerView = nil
        table.allowsEmptySelection = true
        table.allowsMultipleSelection = false
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 22
        table.style = .plain
        documentView = table
        hasVerticalScroller = true
        borderType = .bezelBorder
        setAccessibilityRole(.list)
    }

    required init?(coder: NSCoder) {
        fatalError("not used")
    }

    func update(options: [String], environment: EnvironmentValues) {
        font = AppKitBackend.font(for: environment.resolvedFont)
        table.rowHeight = ceil(font.boundingRectForFont.height) + 4
        table.isEnabled = environment.isEnabled
        alphaValue = environment.isEnabled ? 1 : 0.5
        if options != self.options {
            self.options = options
            table.reloadData()
        }
        invalidateIntrinsicContentSize()
    }

    func setSelectedIndex(to index: Int?) {
        isUpdatingSelection = true
        defer { isUpdatingSelection = false }
        if let index, index < options.count {
            table.selectRowIndexes([index], byExtendingSelection: false)
            table.scrollRowToVisible(index)
        } else {
            table.deselectAll(nil)
        }
    }

    func numberOfRows(in _: NSTableView) -> Int {
        options.count
    }

    func tableView(_: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        let label = NSTextField(labelWithString: options[row])
        label.font = font
        return label
    }

    func tableViewSelectionDidChange(_: Notification) {
        guard !isUpdatingSelection else { return }
        onChange?(table.selectedRow >= 0 ? table.selectedRow : nil)
    }
}

extension AppKitBackend {
    /// Maps SwiftCrossUI's modifiers onto AppKit's mask.
    ///
    /// `.command` is Command here and Ctrl on three of the five backends, which
    /// is SwiftUI's own convention and is recorded on
    /// ``EventModifiers/command``. `.capsLock` and `.numericPad` have AppKit
    /// equivalents and are carried through rather than dropped, so a shortcut
    /// that names one does not silently become a different shortcut.
    /// 把 SwiftCrossUI 的 modifier 映射到 AppKit 的 mask。
    ///
    /// `.command` 在這裡是 Command,而在五個 backend 中的三個上是 Ctrl——那是 SwiftUI 自己的慣例,
    /// 記在 ``EventModifiers/command`` 上。`.capsLock` 與 `.numericPad` 在 AppKit 有對應物,因此一併
    /// 帶過去而不是丟掉;如此一個指名了它們的快捷鍵,才不會靜默地變成另一個快捷鍵。
    static func modifierMask(for shortcut: KeyboardShortcut) -> NSEvent.ModifierFlags {
        var mask: NSEvent.ModifierFlags = []
        if shortcut.modifiers.contains(.command) { mask.insert(.command) }
        if shortcut.modifiers.contains(.shift) { mask.insert(.shift) }
        if shortcut.modifiers.contains(.option) { mask.insert(.option) }
        if shortcut.modifiers.contains(.control) { mask.insert(.control) }
        if shortcut.modifiers.contains(.capsLock) { mask.insert(.capsLock) }
        if shortcut.modifiers.contains(.numericPad) { mask.insert(.numericPad) }
        return mask
    }
}

/// An `NSTextField` whose accessibility value can be replaced.
///
/// **`setAccessibilityValue(_:)` does nothing on a plain `NSTextField`, and it
/// does it silently.** Measured 2026-09-17 with P69: the call ran on every
/// commit -- twelve times, printed from inside the branch -- and `ax_dump` went
/// on reading `AXStaticText '12:30'`. A control's value comes from its cell,
/// and the view-level override never reaches the attribute.
///
/// That matters because static text is announced from its value. A
/// `.accessibilityLabel` that only sets the description leaves the words on
/// screen sitting in the attribute a reader takes for text, and AppKit then
/// keeps saying `12:30` where GTK and WinUI report the label alone.
///
/// The shape is the one ``NSCustomButton`` already uses for its label: hold the
/// override, answer with it when it is there, and defer to AppKit when it is
/// not.
///
/// 一個「無障礙值可以被替換」的 `NSTextField`。
///
/// **`setAccessibilityValue(_:)` 在一個普通的 `NSTextField` 上什麼都不做,而且是靜默地不做。**
/// 2026-09-17 以 P69 實測:那個呼叫每次 commit 都執行——從分支內印出來共十二次——而 `ax_dump` 依然
/// 讀到 `AXStaticText '12:30'`。一個 control 的值來自它的 cell,而 view 層級的覆寫抵達不了那個屬性。
///
/// 這件事要緊,是因為靜態文字是**由它的值**被宣讀的。一個只設了 description 的 `.accessibilityLabel`,
/// 會讓畫面上那串字仍留在「閱讀器讀文字時所取的那個屬性」裡——少了這個覆寫,本 backend 會
/// 仍然說著 `12:30`(GTK 與 WinUI 只回報標籤)。
///
/// 形狀與 ``NSCustomButton`` 對它的標籤所用的相同:持有覆寫值、有值時以它作答、沒有時交還給 AppKit。
public final class NSCustomTextField: NSTextField {
    /// Set by `setAccessibilityLabel(ofWidget:to:)`; `nil` restores the text.
    /// 由 `setAccessibilityLabel(ofWidget:to:)` 設定;`nil` 會把文字還原回來。
    public var accessibilityValueOverride: String?

    override public func accessibilityValue() -> String? {
        accessibilityValueOverride ?? super.accessibilityValue()
    }

    /// The gradient the text is painted with (`EnvironmentValues.textGradient`);
    /// nil draws it in its own colour.
    /// 文字所用的漸層(`EnvironmentValues.textGradient`);nil 時以文字自己的顏色繪製。
    var textGradient: ResolvedFillStyle? {
        didSet { needsDisplay = true }
    }
    var gradientEnvironment: EnvironmentValues?

    /// With a gradient, the text (drawn opaque) is the mask the gradient is
    /// painted through: drawn into a transparency layer, then the gradient
    /// over it with `sourceIn`, which keeps the gradient where the glyphs are.
    /// 有漸層時，文字(以不透明色繪製)就是漸層透過的遮罩：先畫進一個透明圖層，再以 `sourceIn` 在其上畫漸層，只留下字形所在處的漸層。
    override public func draw(_ dirtyRect: NSRect) {
        guard let textGradient, let gradientEnvironment,
            let context = NSGraphicsContext.current?.cgContext
        else {
            super.draw(dirtyRect)
            return
        }
        context.saveGState()
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        super.draw(dirtyRect)
        context.setBlendMode(.sourceIn)
        drawResolvedFill(
            textGradient, in: bounds, flipped: isFlipped, environment: gradientEnvironment, context: context
        )
        context.endTransparencyLayer()
        context.restoreGState()
    }
}
