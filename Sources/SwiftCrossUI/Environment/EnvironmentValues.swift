import Foundation

/// The environment used when constructing scenes and views. Each scene or view
/// gets to modify the environment before passing it on to its children, which
/// is the basis of many view modifiers.
public struct EnvironmentValues {
    /// A font resolution context derived from the current environment.
    ///
    /// Essentially just a subset of the environment.
    @MainActor
    public var fontResolutionContext: Font.Context {
        Font.Context(
            overlay: fontOverlay,
            deviceClass: backend.deviceClass,
            textSizeSetting: textSizeSetting,
            resolveTextStyle: { backend.resolveTextStyle($0) }
        )
    }

    /// The current font resolved to a form suitable for rendering.
    ///
    /// Just a helper method for our own backends. We haven't made this public
    /// because it would be weird to have two pretty equivalent ways of resolving
    /// fonts.
    @MainActor
    @_spi(Backends) public var resolvedFont: Font.Resolved {
        var resolved = font.resolve(in: fontResolutionContext)
        // minimumScaleFactor(_:): the scale Text chose to fit. / Text 為了放得下而選擇的倍率。
        if textScale != 1 {
            resolved.pointSize *= textScale
            resolved.lineHeight *= textScale
        }
        return resolved
    }

    /// The suggested foreground color for backends to use.
    ///
    /// Backends don't neccessarily have to obey this when
    /// ``EnvironmentValues/foregroundColor`` is `nil`.
    ///
    /// When it is `nil`, prefer reading ``EnvironmentValues/foregroundColor``
    /// directly and falling back to the platform's own label color:
    /// `NSColor.labelColor`, `UIColor.label`, the GTK theme's `color`, WinUI's
    /// `TextFillColorPrimary`. Those carry secondary, disabled and
    /// high-contrast variants that this property cannot express, because
    /// ``ColorScheme/defaultForegroundColor`` is plain black or white.
    ///
    /// The trap is that this property is never `nil`, so it collapses "the
    /// application asked for a color" and "the application asked for nothing"
    /// into one value, and obeying it unconditionally is the path of least
    /// resistance. `UIKitBackend.attributedString` shows the shape to copy: it
    /// reads the optional and supplies a platform color when there is none.
    public var suggestedForegroundColor: Color {
        foregroundColor ?? colorScheme.defaultForegroundColor
    }

    /// Called by view graph nodes when they resize due to an internal state
    /// change and end up changing size.
    ///
    /// Each view graph node sets its own handler when passing the environment
    /// on to its children, setting up a bottom-up update chain up which resize
    /// events can propagate.
    @_spi(Backends) public var onResize: @MainActor (_ newSize: ViewSize) -> Void

    /// Called by a view graph node when a state change alters something the
    /// WINDOW draws -- the navigation title, or the toolbar -- without altering
    /// the view's size.
    ///
    /// **A state change that does not resize anything never triggers a window
    /// layout pass, so chrome applied only there goes stale.**
    /// `.navigationTitle(someState)` would write the title once, at launch, and
    /// every later value would be computed, stored in the preferences and never
    /// read: measured 2026-09-10 with P50, whose own body showed "TITLE B" while
    /// the title bar still said "TITLE A" in the same screenshot. Nothing fails --
    /// `bottomUpUpdate` recomputes the layout, sees the same size, and commits
    /// without telling anyone above it that a preference has changed.
    ///
    /// Separate from ``onResize`` rather than folded into it, because the two
    /// have different costs and different triggers: a resize is rare and
    /// re-lays-out the window, while this fires only when the chrome signature
    /// actually differs, which for most state changes is never.
    ///
    /// 當某次狀態改變更動了**視窗**所繪製的東西——navigation title 或工具列——但沒有改變該 view 的
    /// 尺寸時，由 view graph 節點呼叫。
    ///
    /// **一個不改變尺寸的狀態改變不會觸發視窗的版面計算，因此只在那裡套用的視窗外框會停滯。**
    /// `.navigationTitle(某個狀態)` 會只在啟動時寫入一次標題，其後每一個值都被算出來、被存進
    /// preference,然後從未被讀取:2026-09-10 以 P50 實測正是如此，同一張截圖裡它自己的內容顯示
    /// 「TITLE B」,而標題列仍是「TITLE A」。沒有任何東西失敗——`bottomUpUpdate` 重算版面、看到
    /// 尺寸相同、於是提交，而沒有告訴它上方的任何人「有一項 preference 改變了」。
    ///
    /// 與 ``onResize`` 分開而不是併入其中，因為兩者的成本與觸發條件都不同：resize 罕見且會讓整個視窗
    /// 重新排版，而這一個只在外框簽章真的不同時才觸發，對多數狀態改變而言那是從不。
    /// **Named for what it does, not for the one thing that first needed it.**
    /// `GeometryReader` needs the same thing as the window chrome, for a
    /// different reason: it learns its own position from the backend, and a
    /// position is only known after the pass that placed it. A chrome-specific
    /// name would make that second caller look like a misuse.
    ///
    /// **以它所做的事命名，而不是以「第一個需要它的東西」命名。** `GeometryReader` 出於與視窗外框
    /// 不同的理由需要同一件事：它從 backend 得知自己的位置，而位置要到「放置它的那一輪」之後才會存在。
    /// 「外框專用」的名字會讓這第二個呼叫端看起來像是在誤用它。
    @_spi(Backends) public var requestWindowUpdate: @MainActor () -> Void

    /// Backing storage for extensible subscript
    private var values: [ObjectIdentifier: Any]

    /// An internal environment value used to control whether layout caching is
    /// enabled or not.
    ///
    /// This is set to `true` when computing non-final layouts. E.g. when a stack
    /// computes the minimum and maximum sizes of its children, it should enable
    /// layout caching because those updates are guaranteed to be non-final. The
    /// reason that we can't cache on non-final updates is that the last layout
    /// proposal received by each view must be its intended final proposal.
    var allowLayoutCaching: Bool = false

    /// Whether this layout pass re-lays out without re-evaluating any `body`.
    ///
    /// Set for the pass a child's resize starts, and by the window when its
    /// content resized. Nothing above the child changed -- the child's own node
    /// already applied its new state in a full update -- so every node on the path
    /// lays out the body it computed last time instead of evaluating `body` again.
    ///
    /// Evaluating it again was not harmless. It BUILT every view below: an
    /// ancestor's `VStack { Child() }` constructs `Child`, runs each wrapper's
    /// initial-value expression, and hands the node a new struct -- which is how
    /// P45's inline `@ObservedObject` model was constructed 8 times in one run and
    /// SoftPCB-UI saw one @State default's initialiser run 28 times (2026-09-28).
    /// SwiftUI re-evaluates only the body whose dependencies changed.
    ///
    /// A pass flag: nodes pass it down for the pass and never store it, so a
    /// node's own later update evaluates its body as it must.
    ///
    /// 這一趟排版是否在**不**重新求值任何 `body` 的情況下重新排版。由子節點改變尺寸所發起的那一趟會設定它,
    /// 視窗在內容改變尺寸時也會。子節點之上什麼都沒變——子節點自己的節點已在一次完整更新中套用了新狀態——所以
    /// 路徑上每個節點都排版它上次算出的 body,而不是再求值一次。再求值一次並非無害:它會**建出**底下每一個 view——
    /// 祖先的 `VStack { Child() }` 會建構 `Child`、再跑每個 wrapper 的初始值運算式、把新的 struct 交給節點——
    /// P45 的內嵌 `@ObservedObject` model 就是這樣在一次執行中被建構了 8 次,SoftPCB-UI 也看到一個 @State
    /// 預設值的初始化跑了 28 次(2026-09-28)。SwiftUI 只重新求值依賴有變的那個 body。這是一個只屬於該趟的旗標:
    /// 節點會往下傳,但從不存下它,所以節點之後自己的更新仍會照規矩求值 body。
    var reusesBodies: Bool = false

    /// Set on the children a stack lays out again at commit, when it was
    /// proposed no perpendicular size (`LayoutSystem.shouldRedistributeSpaceOnCommit`),
    /// and cleared by each child before its own subtree. That redistribution
    /// lets a flexible child take the space the stack's final size leaves it; a
    /// child already that size has none to take, so its node keeps its current
    /// layout instead of laying its whole subtree out again. Measured
    /// 2026-11-13 in P116 (10 rows of 6 cells in a ScrollView), per page turn on
    /// WinUI: the redistribution was 223-245 ms of a 267-319 ms commit.
    ///
    /// stack 在沒有被提議垂直方向尺寸時(`LayoutSystem.shouldRedistributeSpaceOnCommit`),會在 commit 時把子元件再排一次;
    /// 這個旗標設在那些子元件上，每個子元件在處理自己的子樹之前會把它清掉。那次重新分配是讓有彈性的子元件拿到 stack 最終尺寸
    /// 留給它的空間；已經是那個尺寸的子元件沒有空間可拿，所以它的節點沿用目前的排版，而不是把整棵子樹再排一次。2026-11-13 於
    /// P116(ScrollView 中 10 列 × 6 格)量得,WinUI 上每次翻頁的 commit 為 267-319 ms,其中重新分配占 223-245 ms。
    var isStackRedistribution: Bool = false

    /// Where a view's default layout records the body it evaluated, for its node
    /// to keep. Owned by one view type; see `View.resolvedBody(_:)`.
    /// 預設排版記下它求值過的 body 的地方,供它的節點保存。只屬於一個 view 型別;見 `View.resolvedBody(_:)`。
    var bodyCapture: BodyCapture?

    /// The body a node kept, handed to its own view's default layout or commit
    /// instead of evaluating `body`. Owned by one view type.
    /// 節點保存的 body,交給它自己的 view 的預設排版或 commit,取代求值 `body`。只屬於一個 view 型別。
    var cachedBody: CachedBody?

    /// Removes the body-cache values, before an environment is passed below the
    /// view they were meant for. `reusesBodies` stays: it is for the whole pass.
    /// 在 environment 往它們所屬 view 之下傳之前,移除 body 快取的值。`reusesBodies` 保留:它屬於整趟。
    func withoutBodyCache() -> EnvironmentValues {
        var copy = self
        copy.bodyCapture = nil
        copy.cachedBody = nil
        return copy
    }

    /// Backing storage for observable subscript
    private var observableObjects: [ObjectIdentifier: any ObservableObject]

    /// Backing storage for `@Observable` objects, keyed by type like ``observableObjects``.
    /// `@Observable` 物件的儲存，與 ``observableObjects`` 一樣以型別為鍵。
    private var observationObjects: [ObjectIdentifier: AnyObject]

    /// Gets an environment value given an environment key's metatype.
    ///
    /// - Parameter key: The type of the key.
    /// - Returns: The environment value associated with `key`, or the key's
    ///   default value if it hasn't been set in the environment yet.
    public subscript<T: EnvironmentKey>(_ key: T.Type) -> T.Value {
        get {
            values[ObjectIdentifier(T.self), default: T.defaultValue] as! T.Value
        }
        set {
            values[ObjectIdentifier(T.self)] = newValue
        }
    }

    public subscript<T: ObservableObject>(observable key: T.Type) -> T? {
        get {
            guard let value = observableObjects[ObjectIdentifier(T.self)] as? T? else {
                let message =
                    "EnvironmentValues type mismatch: value for key '\(T.self).self' doesn't match expected type '\(T.self)'"
                logger.critical("\(message)")
                fatalError(message)
            }
            return value
        }
        set {
            observableObjects[ObjectIdentifier(T.self)] = newValue
        }
    }

    /// The `@Observable` object stored for `type`, for ``Environment``, whose `Value` is
    /// not constrained to classes. / 為 `type` 儲存的 `@Observable` 物件，供 `Value` 不限於 class 的 ``Environment`` 使用。
    func observedObject(ofType type: Any.Type) -> AnyObject? {
        observationObjects[ObjectIdentifier(type)]
    }

    /// The `@Observable` object of type `T` placed with `.environment(_:)`, if any.
    /// 以 `.environment(_:)` 放入、型別為 `T` 的 `@Observable` 物件(若有)。
    public subscript<T: AnyObject>(observed key: T.Type) -> T? {
        get {
            observationObjects[ObjectIdentifier(T.self)] as? T
        }
        set {
            observationObjects[ObjectIdentifier(T.self)] = newValue
        }
    }

    /// Brings the current window forward.
    ///
    /// This is not guaranteed to always bring the window to the top (due
    /// to focus stealing prevention).
    @MainActor
    func bringWindowForward() {
        func activate<Backend: BaseAppBackend>(with backend: Backend) {
            backend.activate(window: window as! Backend.Window)
        }
        activate(with: backend)
    }

    /// The backend in use.
    ///
    /// Mustn't change throughout the app's lifecycle.
    ///
    /// **`@_spi(Backends)` rather than internal, so that a test app can reach
    /// the RUNNING backend.** Without it, P64 -- which measures the frame clock
    /// directly -- would have to construct a fresh `DefaultBackend()`, and a
    /// second backend instance is a guess about which state is per-instance and
    /// which is per-process. The SPI removes the guess.
    ///
    /// 使用中的 backend。
    ///
    /// 在整個 app 生命週期中不得改變。
    ///
    /// **標為 `@_spi(Backends)` 而非 internal，好讓測試 app 能取得**執行中**的那個 backend。**
    /// 少了它，直接量測 frame clock 的 P64 就得自行建構一個全新的 `DefaultBackend()`;而「另建一個
    /// backend 實例」是在猜哪些狀態是逐實例、哪些是逐行程的。SPI 讓那個猜測不必存在。
    @_spi(Backends) public let backend: any BaseAppBackend

    /// Presents an 'Open file' dialog fit for selecting a single file.
    ///
    /// Displays as a modal for the current window, or the entire app if
    /// accessed outside of a scene's view graph (in which case the backend
    /// can decide whether to make it an app modal, a standalone window, or a
    /// modal for a window of its choosing).
    ///
    /// - Important: GtkBackend and WinUIBackend will only
    ///   enable _either_ files or directories for selection, but won't
    ///   enable both types in a single dialog.
    @MainActor
    @available(tvOS, unavailable, message: "tvOS does not provide file system access")
    public var chooseFile: PresentSingleFileOpenDialogAction {
        PresentSingleFileOpenDialogAction(
            backend: backend,
            window: MainActorBox(value: window)
        )
    }

    /// Presents an 'Open file' dialog that allows selecting more than one item.
    ///
    /// A sibling of ``chooseFile`` rather than a flag on it: the two return
    /// different types, `URL?` and `[URL]?`, and one function cannot do both
    /// without making every existing caller unwrap an array of one. Nothing new
    /// reaches the backends -- `OpenDialogOptions` has always carried
    /// `allowMultipleSelections` and `showOpenDialog` has always returned
    /// `[URL]`.
    ///
    /// 呈現一個「允許選取多個項目」的開啟對話框。
    ///
    /// 它是 ``chooseFile`` 的兄弟，而不是它身上的一個旗標：兩者回傳的型別不同（`URL?` 與 `[URL]?`），
    /// 而一個函式無法同時做到兩者，除非讓每一個既有呼叫端去拆一個只有一個元素的陣列。此處沒有任何新
    /// 東西送到 backend——`OpenDialogOptions` 一直帶著 `allowMultipleSelections`，而
    /// `showOpenDialog` 一直回傳 `[URL]`。
    @MainActor
    @available(tvOS, unavailable, message: "tvOS does not provide file system access")
    public var chooseFiles: PresentMultipleFileOpenDialogAction {
        PresentMultipleFileOpenDialogAction(
            backend: backend,
            window: MainActorBox(value: window)
        )
    }

    /// Presents a 'Save file' dialog fit for selecting a save destination.
    ///
    /// Displays as a modal for the current window, or the entire app if
    /// accessed outside of a scene's view graph (in which case the backend
    /// can decide whether to make it an app modal, a standalone window, or a
    /// window of its choosing).
    @MainActor
    public var chooseFileSaveDestination: PresentFileSaveDialogAction {
        PresentFileSaveDialogAction(
            backend: backend,
            window: MainActorBox(value: window)
        )
    }

    /// Presents an alert for the current window, or the entire app if accessed
    /// outside of a scene's view graph (in which case the backend can decide
    /// whether to make it an app modal, a standalone window, or a modal for a
    /// window of its choosing).
    @MainActor
    public var presentAlert: PresentAlertAction {
        PresentAlertAction(environment: self)
    }

    /// Opens a URL with the default application.
    ///
    /// May present an application picker if multiple applications are registered
    /// for the given URL protocol.
    ///
    /// `nil` on platforms that don't support opening external URLS (none at the
    /// moment).
    @MainActor
    public var openURL: OpenURLAction {
        get {
            let system = OpenURLAction(backend: backend)
            return customOpenURL?.resolved(fallingBackTo: system) ?? system
        }
        set {
            customOpenURL = newValue
        }
    }

    /// Opens a window with the specified ID.
    @MainActor
    public var openWindow: OpenWindowAction {
        OpenWindowAction(environment: self)
    }

    /// Closes the enclosing window.
    @MainActor
    public var dismissWindow: DismissWindowAction {
        DismissWindowAction(
            backend: backend,
            window: MainActorBox(value: window),
            document: openedDocument.wrappedValue
        )
    }

    /// Reveals a file in the system's file manager.
    ///
    /// This opens the file's enclosing directory and highlights the file.
    ///
    /// `nil` on platforms that don't support revealing files, e.g. iOS.
    @MainActor
    public var revealFile: RevealFileAction? {
        RevealFileAction(backend: backend)
    }

    /// Whether the backend can have multiple windows open at once. Mobile
    /// backends generally can't.
    @MainActor
    public var supportsMultipleWindows: Bool {
        backend.supportsMultipleWindows
    }

    /// The display styles supported by ``DatePicker``.
    ///
    /// In backend vocabulary, because that is what a backend can answer for.
    /// A style written outside this module is not in this list and does not
    /// need to be: it draws itself out of ordinary views, so
    /// ``DatePickerStyle/isSupported(backend:)`` defaults to `true` for it.
    ///
    /// 以 backend 的詞彙表達，因為那才是 backend 答得出來的東西。在本模組之外撰寫的 style 不會
    /// 出現在此清單中，也不需要出現：它是以一般的 view 自行繪製的，因此
    /// ``DatePickerStyle/isSupported(backend:)`` 對它預設回傳 `true`。
    public let supportedDatePickerStyles: [BackendDatePickerStyle]

    /// The window levels the current backend can actually place a window at.
    ///
    /// Asking is only necessary for an app that wants to do something different
    /// where a level is unavailable. Simply setting one is safe: an unsupported
    /// level falls back to ``WindowLevel/normal`` and is logged. See
    /// ``Scene/windowLevel(_:)``.
    public let supportedWindowLevels: [WindowLevel]

    /// Checks whether a picker style is supported by the current backend.
    @MainActor
    public var isPickerStyleSupported: PickerSupportedAction {
        PickerSupportedAction(backend: backend)
    }

    /// Creates the default environment.
    ///
    /// - Parameters:
    ///   - backend: The app's backend.
    @_spi(Backends) public init<Backend: BaseAppBackend>(backend: Backend) {
        self.backend = backend

        // The animation driver needs a frame clock and has no other way to find
        // one: it is started from inside `@State`'s setter, which knows nothing
        // about backends. This runs when the app's root environment is built,
        // which is once and before any view exists.
        // 動畫 driver 需要一個 frame clock，而它沒有別的途徑可以找到:它是從 `@State` 的 setter 內部
        // 啟動的，而那裡對 backend 一無所知。這一行在 app 的根環境被建立時執行——那只發生一次，
        // 而且在任何 view 存在之前。
        AnimationDriver.shared.backend = backend

        onResize = { _ in }
        requestWindowUpdate = {}
        values = [:]
        observableObjects = [:]
        observationObjects = [:]

        if let backend = backend as? any BackendFeatures.DatePickers {
            self.supportedDatePickerStyles = backend.supportedDatePickerStyles
        } else {
            self.supportedDatePickerStyles = [.automatic]
        }

        // A backend that does not conform still supports `.normal`: an ordinary
        // window is what it produces without being asked. Only `.floating`
        // needs an implementation.
        // 未實作此協定的 backend 仍然支援 `.normal`：不特別要求時，它產生的本來就是一般視窗。
        // 只有 `.floating` 才需要實作。
        if let backend = backend as? any BackendFeatures.WindowLevels {
            self.supportedWindowLevels = backend.supportedWindowLevels
        } else {
            self.supportedWindowLevels = [.automatic, .normal]
        }
    }

    /// Returns a copy of the environment with the specified property set to the
    /// provided new value.
    ///
    /// - Parameters:
    ///   - keyPath: A key path to the property to set.
    ///   - newValue: The new value of the property.
    /// - Returns: A copy of the environment with the specified property set to
    ///   `newValue`.
    public func with<T>(_ keyPath: WritableKeyPath<Self, T>, _ newValue: T) -> Self {
        var environment = self
        environment[keyPath: keyPath] = newValue
        return environment
    }
}

extension EnvironmentValues {
    /// The app storage provider to use for `@AppStorage` property wrappers.
    @Entry public var appStorageProvider: any AppStorageProvider = DefaultAppStorageProvider()

    /// The current stack orientation.
    ///
    /// Inherited by ``ForEach`` and ``Group`` so that they can be used without
    /// affecting layout.
    @Entry public var layoutOrientation: Orientation = .vertical

    /// The current stack alignment.
    ///
    /// Inherited by ``ForEach`` and ``Group`` so that they can be used without
    /// affecting layout.
    @Entry public var layoutAlignment: StackAlignment = .center

    /// Whether to use the ZStack StackLayout variants.
    @Entry public var usesZStackLayout: Bool = false

    /// The alignment of content inside a ``ZStack``.
    /// Only gets used when ``usesZStackLayout`` is `true`.
    @Entry public var zStackContentAlignment: Alignment = .center

    /// The current stack spacing.
    ///
    /// Inherited by ``ForEach`` and ``Group`` so that they can be used without
    /// affecting layout.
    @Entry public var layoutSpacing: Int = 10

    /// The columns a ``LazyVGrid`` resolved, for whoever arranges the cells.
    ///
    /// Set by ``LazyVGrid`` and cleared by ``VStack``, ``HStack`` and ``ZStack``,
    /// for the same reason ``layoutOverlapsChildren`` is: ``ForEach`` builds a
    /// real container and has to be told how its parent arranges things. A grid
    /// whose content is a `ForEach` sees one child, and arranging one child in a
    /// grid produces a single column -- which looks like a grid with the wrong
    /// column count rather than like a grid that never ran. See
    /// ``GridLayoutPlan``.
    ///
    /// 某個 ``LazyVGrid`` 所解析出來的欄位,供真正排列儲存格的一方使用。
    ///
    /// 由 ``LazyVGrid`` 設定,並由 ``VStack``、``HStack`` 與 ``ZStack`` 清除,理由與
    /// ``layoutOverlapsChildren`` 相同:``ForEach`` 會建立一個真正的容器,因此必須被告知其父層是
    /// 怎麼排列的。一個「內容是 `ForEach`」的格線只看得到一個子節點,而把一個子節點排進格線會產生
    /// 單一欄——那看起來像是「欄數算錯的格線」,而不像是「從未執行的格線」。見 ``GridLayoutPlan``。
    @Entry public var layoutGridPlan: GridLayoutPlan? = nil

    /// Whether the text in a ``Table`` can be selected and copied.
    ///
    /// Off by default, and set with ``View/tableTextSelection(_:)``. Selection
    /// changes how a table behaves under the pointer and the keyboard, so a
    /// read-only table should not acquire it because another table wanted it.
    @Entry public var tableTextSelection: Bool = false

    /// The current font.
    @Entry public var font: Font = .body

    /// A font overlay storing font modifications.
    ///
    /// If these conflict with the font's internal overlay, these win out.
    ///
    /// We keep this separate overlay for modifiers because we want modifiers to
    /// be persisted even if the developer sets a custom font further down the
    /// view hierarchy.
    @Entry internal var fontOverlay = Font.Overlay()

    /// How lines should be aligned relative to each other when line wrapped.
    @Entry public var multilineTextAlignment: HorizontalAlignment = .leading

    /// Whether to override the case of displayed ``Text`` views.
    ///
    /// `nil` displays the text without any case changes.
    @Entry public var textCase: Text.Case?

    /// The current color scheme of the current view scope.
    @Entry public var colorScheme: ColorScheme = .light

    /// The foreground color.
    ///
    /// `nil` means that the default foreground color of the current color scheme
    /// should be used.
    @Entry public var foregroundColor: Color?

    /// A style that is not a flat colour (a gradient), set by
    /// ``View/foregroundStyle(_:)-generic``. Text and shapes without a fill
    /// are painted with it instead of ``foregroundColor``; `nil` means the
    /// foreground colour.
    /// 由 ``View/foregroundStyle(_:)-generic`` 設定、不是平面色的樣式(漸層)。文字與沒有填色的形狀以它取代
    /// ``foregroundColor`` 來上色;`nil` 表示用前景色。
    @Entry public var foregroundShapeStyle: (any ShapeStyle)?

    /// The gradient a text view is painted with, handed to a backend's
    /// `updateTextView`: its points are unit points of the text view's bounds
    /// and its radii points, as for a shape and as in SwiftUI. `nil` paints the
    /// text in ``foregroundColor``. Set by `Text` from
    /// ``foregroundShapeStyle``, and each frame while it tweens.
    /// 交給 backend `updateTextView` 的文字漸層：點是文字 view 外框的單位座標，半徑以點為單位，與形狀及 SwiftUI 相同。
    /// `nil` 時文字以 ``foregroundColor`` 上色。由 `Text` 依 ``foregroundShapeStyle`` 設定，補間時每一幀設定。
    @Entry public var textGradient: ResolvedFillStyle?

    /// Called when a text field gets submitted (usually due to the user
    /// pressing Enter/Return).
    @Entry public var onSubmit: (@MainActor @Sendable () -> Void)?

    /// The action a scroll container should run when the user pulls to refresh.
    ///
    /// In the environment rather than on ``ScrollView`` because `.refreshable`
    /// is applied to whatever is inside the scroll view, exactly as SwiftUI
    /// spells it -- `List { ... }.refreshable { ... }` puts the modifier on the
    /// list, and the container that has to grow the control is its ancestor.
    ///
    /// Unlike ``onSubmit`` it does NOT chain. Two nested `.refreshable`s in
    /// SwiftUI give the inner scroll view the inner action, not both; a scroll
    /// view running an ancestor's refresh as well would refresh things the user
    /// cannot see.
    ///
    /// scroll container 在使用者下拉重新整理時應執行的動作。
    ///
    /// 放在 environment 而非 ``ScrollView`` 上,因為 `.refreshable` 是套用在捲動視圖**內部**的東西上,
    /// 這與 SwiftUI 的寫法完全一致——`List { ... }.refreshable { ... }` 是把 modifier 加在 list 上,
    /// 而必須長出那個控制項的容器是它的祖先。
    ///
    /// 與 ``onSubmit`` 不同,它**不**串接。SwiftUI 中兩層巢狀的 `.refreshable` 會讓內層捲動視圖取得
    /// 內層的動作,而不是兩者都執行;一個連祖先的 refresh 也一併執行的捲動視圖,會去重新整理使用者
    /// 看不到的東西。
    @Entry public var onRefresh: (@MainActor @Sendable () -> Void)?

    /// Where ``View/id(_:)`` registers and ``ScrollViewProxy`` looks.
    ///
    /// `nil` outside a ``ScrollViewReader``, which is why `.id(_:)` costs
    /// nothing when nobody is going to scroll to it: the modifier checks this
    /// and returns.
    ///
    /// ``View/id(_:)`` 登記之處,也是 ``ScrollViewProxy`` 查找之處。
    ///
    /// 在 ``ScrollViewReader`` 之外為 `nil`,而那正是「當沒有人打算捲向它時,`.id(_:)` 不花任何成本」
    /// 的原因:該 modifier 會檢查這個值然後直接返回。
    @Entry public var scrollAnchors: ScrollAnchorRegistry?

    /// The innermost ScrollView's geometry, which `scrollTransition` and
    /// `onScrollVisibilityChange` read; `nil` outside a ScrollView.
    /// 最內層 ScrollView 的幾何，供 `scrollTransition` 與 `onScrollVisibilityChange` 讀取;不在
    /// ScrollView 內時為 `nil`。
    @Entry internal var scrollGeometryHub: ScrollGeometryHub? = nil

    /// `onScrollGeometryChange` registrations waiting for the ScrollView they
    /// were applied to; each ScrollView takes them and clears them for its content.
    /// 等待其所套用之 ScrollView 的 `onScrollGeometryChange` 登記;每個 ScrollView 取走它們，並為自己的
    /// 內容清空。
    @Entry internal var scrollGeometryObservers: [ScrollGeometryObserver] = []

    /// The animation an `.animation(_:value:)` above gives the effect modifiers
    /// below it, when its value changed in this update. See EffectAnimation.swift.
    /// 上方的 `.animation(_:value:)` 在本次更新值改變時，交給下方效果 modifier 的動畫。見 EffectAnimation.swift。
    @Entry internal var effectAnimationOverride: EffectTransaction? = nil

    /// The label effect modifiers report under to `EffectAnimationDiagnostics`.
    /// 效果 modifier 向 `EffectAnimationDiagnostics` 回報時使用的標籤。
    @Entry internal var effectDiagnosticsLabel: String? = nil

    /// The scale factor of the current window.
    @Entry public var windowScaleFactor: Double = 1

    /// The type of input that text fields represent.
    ///
    /// This affects autocomplete suggestions, and on devices with no physical keyboard, which
    /// on-screen keyboard to use.
    ///
    /// - Warning: Do not use this in place of validation, even if you only plan on supporting
    ///   mobile devices, as this does not restrict copy-paste and many mobile devices support
    ///   Bluetooth keyboards.
    @Entry public var textContentType: TextContentType = .text

    /// The way that scrollable content interacts with the software keyboard.
    @Entry public var scrollDismissesKeyboardMode: ScrollDismissesKeyboardMode = .automatic

    /// The style of list to use.
    @Entry public var listStyle: any ListStyle = .automatic

    /// The same style, already resolved to something a backend understands.
    ///
    /// The same split as ``backendDatePickerStyle`` and for the same reason:
    /// `updateSelectableListView` receives the environment rather than the
    /// view, so this is where a backend can reach a value from its own
    /// vocabulary.
    ///
    /// 與 ``backendDatePickerStyle`` 相同的拆分，理由也相同：`updateSelectableListView` 收到的是
    /// environment 而非 view，因此此處便是 backend 能取到「出自其自身詞彙之值」的地方。
    @_spi(Backends)
    @Entry public var backendListStyle: BackendListStyle = .default

    /// The role of the button currently being updated, if it has one.
    ///
    /// Carried through the environment rather than added to
    /// ``BackendFeatures/Controls/updateButton(_:label:environment:action:)``
    /// so that adding it does not break every backend at once. A backend that
    /// ignores it draws an ordinary button, which is the correct degradation:
    /// the action still works and only the warning colour is missing.
    ///
    /// Set by ``Button`` on the environment it hands the backend, not inherited
    /// from an ancestor -- a role belongs to one button, unlike a style.
    ///
    /// 目前正在更新的按鈕之 role（若有）。
    ///
    /// 透過 environment 傳遞，而非加入
    /// ``BackendFeatures/Controls/updateButton(_:label:environment:action:)``，如此新增它就不會
    /// 一次弄壞所有 backend。忽略它的 backend 會畫出一般按鈕，而那正是正確的降級方式：動作照常
    /// 運作，缺少的只是警示色。
    ///
    /// 此值由 ``Button`` 設定於它交給 backend 的 environment 上，而非自祖先繼承而來——role 屬於
    /// 單一按鈕，這一點與 style 不同。
    @_spi(Backends)
    @Entry public var buttonRole: ButtonRole?

    /// The style of toggle to use.
    @Entry public var toggleStyle: any ToggleStyle = .button

    /// The size of controls in this part of the hierarchy. Set with
    /// ``View/controlSize(_:)``; `.regular` unless an ancestor set it.
    ///
    /// 此階層中控制項的尺寸。以 ``View/controlSize(_:)`` 設定；祖先沒有設定時為 `.regular`。
    @Entry public var controlSize: ControlSize = .regular

    /// The style of text field to use. Set with ``View/textFieldStyle(_:)``.
    ///
    /// Read by ``TextField``, which routes its body through the style, as
    /// ``Toggle`` does through ``toggleStyle``. A backend cannot read this --
    /// it is an `any TextFieldStyle` and may hold a type this module has never
    /// heard of -- so the built-in path resolves it to
    /// ``backendTextFieldStyle`` on its way down.
    ///
    /// 文字輸入框所使用的樣式，以 ``View/textFieldStyle(_:)`` 設定。
    ///
    /// 由 ``TextField`` 讀取，它會將自己的 body 交由該 style 繪製，正如 ``Toggle`` 之於
    /// ``toggleStyle``。backend 讀不懂此值——它是 `any TextFieldStyle`，其中可能放著一個本模組從未
    /// 聽過的型別——因此內建路徑會在往下傳遞的途中，把它解析成 ``backendTextFieldStyle``。
    @Entry public var textFieldStyle: any TextFieldStyle = .automatic

    /// The same style, already resolved to something a backend understands.
    ///
    /// The same split as ``backendListStyle`` and ``backendDatePickerStyle``,
    /// and for the same reason: `updateTextField` receives the environment
    /// rather than the view, so this is where a backend can reach a value from
    /// its own vocabulary. Putting the shape here rather than in that signature
    /// also means adding text field styles did not have to touch a method seven
    /// backends implement.
    ///
    /// Unlike those two, this is **not** written by the modifier. It is set by
    /// ``_BuiltinTextFieldImplementation`` on the environment it hands the
    /// backend, and only there -- see that type for the reasoning. The
    /// consequence is that its value is `.automatic` everywhere except at the
    /// moment a built-in text field is being committed, which is exactly the
    /// set of places that should read it.
    ///
    /// 與 ``backendListStyle``、``backendDatePickerStyle`` 相同的拆分，理由也相同：
    /// `updateTextField` 收到的是 environment 而非 view，因此此處便是 backend 能取到「出自其自身
    /// 詞彙之值」的地方。把外形放在這裡而不是放進該簽章，也意味著新增文字輸入框樣式，不必去動一個
    /// 有七個 backend 實作的方法。
    ///
    /// 與那兩者不同的是，此值**並非**由 modifier 寫入，而是由
    /// ``_BuiltinTextFieldImplementation`` 設定於它交給 backend 的 environment 上，且僅止於此
    /// ——理由見該型別。其結果是：除了「內建文字輸入框正在被 commit」的那一刻之外，它在任何地方都
    /// 是 `.automatic`，而那正好就是應該讀取它的地方所構成的集合。
    @_spi(Backends)
    @Entry public var backendTextFieldStyle: BackendTextFieldStyle = .automatic

    /// The style ``ProgressView`` uses. Set with
    /// ``View/progressViewStyle(_:)``.
    /// ``ProgressView`` 所使用的樣式。以 ``View/progressViewStyle(_:)`` 設定。
    @Entry public var progressViewStyle: any ProgressViewStyle = .automatic

    /// What the ``ProgressView``'s initialiser chose, for
    /// ``ProgressViewStyle/automatic`` to hand back unchanged.
    ///
    /// Internal, and in the environment rather than a parameter, because a
    /// custom style's `makeView` has no business receiving it -- it builds its
    /// own view and the default is meaningless to it.
    ///
    /// ``ProgressView`` 的建構式所做的選擇，供 ``ProgressViewStyle/automatic`` 原樣交還。
    ///
    /// 設為 internal，且放在 environment 而非參數中，因為自訂樣式的 `makeView` 沒有理由收到它
    /// ——它建構的是自己的 view，那個預設值對它毫無意義。
    @Entry internal var progressViewDefaultKind: _ProgressIndicatorKind = .spinner

    /// Whether the spinner `ProgressView(_:)` builds may resize.
    /// `ProgressView(_:)` 所建構的轉圈是否可以縮放。
    @Entry internal var progressSpinnerIsResizable: Bool = false

    /// The style of label to use.
    ///
    /// There is no `backendLabelStyle` beside this one, unlike
    /// ``backendListStyle`` and ``backendDatePickerStyle``. Those exist because
    /// a backend receives the environment and needs a value from its own
    /// vocabulary; a label style never reaches a backend at all, since ``Label``
    /// is composed entirely out of other views.
    ///
    /// 此處沒有與之並列的 `backendLabelStyle`，這一點與 ``backendListStyle``、
    /// ``backendDatePickerStyle`` 不同。那兩者的存在，是因為 backend 收到的是 environment，需要一個
    /// 出自其自身詞彙的值；而 label style 根本不會抵達任何 backend，因為 ``Label`` 完全是由其他
    /// view 組合而成的。
    @Entry public var labelStyle: any LabelStyle = .automatic

    /// The active background color of button-style toggles.
    @Entry public var toggleColor: Color?

    /// The accent colour of the controls in this subtree, set by
    /// ``View/tint(_:)``; `nil` means the platform's own accent.
    ///
    /// Each backend gives it to what the platform draws in its accent colour:
    /// a switch's on track, a checked checkbox, a slider's filled track, a
    /// linear progress bar's fill, an indeterminate spinner (iOS and macOS
    /// draw theirs grey; they take the tint too), and the label of a button the platform
    /// draws in the accent (a borderless button, a bordered one on a phone or
    /// tablet, and a menu picker's title there). An application colour on a
    /// label still wins, as in SwiftUI. A button-style toggle takes it where
    /// its on state is the accent, unless ``toggleColor`` is set.
    ///
    /// 這個子樹中控制項的強調色，由 ``View/tint(_:)`` 設定;`nil` 表示用平台自己的強調色。
    ///
    /// 每個 backend 把它交給平台以強調色繪製的部分：開關開啟時的軌道、勾選的核取方塊、滑桿已填滿的軌道、
    /// 線性進度條的填色、不確定進度的轉圈(iOS 與 macOS 的轉圈是灰色，同樣改用 tint),以及平台以強調色繪製標籤的按鈕(無框按鈕；手機與平板上還有有框按鈕與選單 picker 的標題)。標籤上 app 指定的顏色
    /// 仍然優先，與 SwiftUI 相同。按鈕樣式 toggle 在其開啟狀態是強調色時也用它，除非設定了 ``toggleColor``。
    @Entry public var tint: Color?

    /// Whether the text should be selectable.
    ///
    /// Set by ``View/textSelectionEnabled(_:)``.
    @Entry public var isTextSelectionEnabled: Bool = false

    /// The resizing behaviour of windows.
    ///
    /// Set by ``Window/windowResizability(_:)->Scene``.
    @Entry internal var windowResizability: WindowResizability = .automatic

    /// Whether this window's size is fixed by the system rather than by its
    /// content.
    ///
    /// **A phone's window is the screen, and that changes what a minimum size
    /// is for.** On a desktop, a view's minimum size is a request the window
    /// can meet: `WindowReference` opens a window at
    /// `max(minimumWindowSize, proposedWindowSize)`, so a wider minimum makes a
    /// wider window. On iOS and Android nothing can grow, so the same wider
    /// minimum is a promise the layout cannot keep, and the overflow is drawn
    /// off the edge of the screen.
    ///
    /// Set from ``BackendFeatures/Core/isWindowProgrammaticallyResizable(_:)``
    /// -- the same answer `WindowReference` already uses to decide whether to
    /// re-propose a clamped size -- so it is one fact read in one place, not a
    /// second guess at which platforms are phones.
    ///
    /// 這個視窗的大小是由系統決定,而不是由它的內容決定。
    ///
    /// **手機的視窗就是整個螢幕,而那改變了「最小尺寸」的意義。** 在桌面上,一個 view 的最小尺寸是
    /// 視窗滿足得了的要求:`WindowReference` 會以 `max(minimumWindowSize, proposedWindowSize)`
    /// 開啟視窗,因此較寬的最小尺寸會換來較寬的視窗。在 iOS 與 Android 上沒有任何東西能變大,
    /// 於是同一個「較寬的最小尺寸」變成版面守不住的承諾,而溢出的部分會被畫到螢幕之外。
    ///
    /// 其值來自 ``BackendFeatures/Core/isWindowProgrammaticallyResizable(_:)``
    /// ——與 `WindowReference` 判斷「要不要重新提議被夾住的尺寸」所用的是同一個答案——
    /// 因此這是「一個事實、在一個地方讀」,而不是再猜一次哪些平台是手機。
    @Entry internal var windowSizeIsFixed: Bool = false

    /// Where windows sit in the stack of windows on screen.
    ///
    /// Set by ``Scene/windowLevel(_:)``.
    @Entry internal var windowLevel: WindowLevel = .automatic

    /// The icon of windows, a PNG file.
    ///
    /// Set by ``Scene/windowIcon(_:)``.
    @Entry internal var windowIcon: URL? = nil

    /// The default launch behavior of windows.
    ///
    /// Set by ``Window/defaultLaunchBehavior(_:)->Scene``.
    @Entry internal var defaultLaunchBehavior: SceneLaunchBehavior = .automatic

    /// The default size of windows.
    ///
    /// Defaults to 900x450 on desktop and the native viewport on phones.
    /// 桌面預設為 900x450；手機未指定尺寸時採原生視口。
    ///
    /// Set by ``Window/defaultSize(width:height:)->Scene``.
    @Entry internal var defaultWindowSize: SIMD2<Int>? = {
        #if os(iOS) || os(Android)
        return nil
        #else
        return SIMD2(900, 450)
        #endif
    }()

    /// The id of the window this view is being displayed in.
    ///
    /// The same string the scene hands to ``createWindow(withDefaultSize:id:)``,
    /// which backends already use to restore a window's frame from disk. It is
    /// `nil` outside a window -- in a menu item's environment, for instance --
    /// and ``SceneStorage`` treats that as "no scope to store against" rather
    /// than inventing one, because a value stored under a guessed id would be
    /// written and never read again.
    ///
    /// 這個 view 正被顯示於其中的那個視窗的 id。
    ///
    /// 與 scene 交給 ``createWindow(withDefaultSize:id:)`` 的是同一個字串，而各 backend 本來就用它
    /// 從磁碟還原視窗的框。在視窗之外——例如某個選單項目的 environment 中——它是 `nil`，而
    /// ``SceneStorage`` 會把那視為「沒有可供存放的範圍」，而不是自行捏造一個：一個存在猜來的 id 底下
    /// 的值，會被寫進去，然後再也不會被讀到。
    @Entry internal var sceneID: String? = nil

    /// The menu ordering to use.
    @Entry public var menuOrder: MenuOrder = .automatic

    /// Backing store for ``EnvironmentValues/documentRegistry``.
    /// 與 `settingsRegistryStore` 相同的裝箱理由：`EnvironmentValues` 是值型別。
    @Entry internal var documentRegistryStore = UncheckedSendable(
        wrappedValue: DocumentRegistry()
    )

    /// Opens a new, empty document in its own window.
    /// 在自己的視窗中開啟一份新的空白文件。
    @MainActor
    public var newDocument: NewDocumentAction {
        NewDocumentAction(environment: self)
    }

    /// Opens the document at a URL in its own window.
    /// 在自己的視窗中開啟位於某個 URL 的文件。
    @MainActor
    public var openDocument: OpenDocumentAction {
        OpenDocumentAction(environment: self)
    }

    /// Saves the document this view belongs to: to the file it came from, or
    /// through the save dialog when it has none (or with `saveAs: true`).
    /// 儲存此 view 所屬的文件：存回它的來源檔，沒有來源檔(或 `saveAs: true`)時經由儲存對話框。
    @MainActor
    public var saveDocument: SaveDocumentAction {
        SaveDocumentAction(environment: self)
    }

    /// The document of the window a view is in, set by ``DocumentGroup``; `nil`
    /// outside a document window.
    /// view 所在視窗的文件，由 ``DocumentGroup`` 設定；不在文件視窗中時為 `nil`。
    @Entry internal var openedDocument: UncheckedSendable<(any AnyOpenDocument)?> =
        UncheckedSendable(wrappedValue: nil)

    /// Where the file dialogs of a view start; see ``View/fileDialogDefaultDirectory(_:)``.
    /// view 的檔案對話框從哪裡開始；見 ``View/fileDialogDefaultDirectory(_:)``。
    @Entry internal var fileDialogDefaultDirectory: URL? = nil

    /// Where a ``DocumentGroup`` leaves "new" and "open".
    /// ``DocumentGroup`` 存放「新增」與「開啟」之處。
    internal var documentRegistry: DocumentRegistry {
        documentRegistryStore.wrappedValue
    }

    /// Backing store for ``EnvironmentValues/settingsRegistry``.
    ///
    /// Boxed the same way `openWindowFunctionsByID` is, and for the same reason:
    /// `EnvironmentValues` is a value type that gets copied down the tree, so a
    /// plain stored property would give each branch its own registry and the
    /// ``Settings`` scene would write into one that nobody reads.
    /// 與 `openWindowFunctionsByID` 採同樣的裝箱方式，理由也相同：`EnvironmentValues` 是一個會沿著
    /// 樹往下複製的值型別，因此若用普通的儲存屬性，每一條分支都會拿到自己的 registry，而 ``Settings``
    /// scene 寫進去的那一個將沒有任何人讀。
    @Entry private var settingsRegistryStore = UncheckedSendable(
        wrappedValue: SettingsRegistry()
    )

    /// Where the ``Settings`` scene leaves its content and its presenter.
    /// ``Settings`` scene 存放其內容與呈現方式之處。
    internal var settingsRegistry: SettingsRegistry {
        settingsRegistryStore.wrappedValue
    }

    /// Shows the app's ``Settings`` scene.
    ///
    /// A separate window on backends with multiple windows, a sheet over the
    /// current window on the ones without. Warns if the app declares no
    /// ``Settings`` scene, rather than doing nothing: a press that changes
    /// nothing is otherwise indistinguishable from a feature never declared.
    ///
    /// 顯示這個 app 的 ``Settings`` scene。
    ///
    /// 在有多視窗的 backend 上是一個獨立視窗，在沒有多視窗的 backend 上則是蓋在當前視窗上的 sheet。
    /// 若該 app 未宣告 ``Settings`` scene，它會發出警告而不是默不作聲：一次「什麼都沒改變」的按下，
    /// 否則會與「一項從未被宣告的功能」無從分辨。
    @MainActor
    public var openSettings: OpenSettingsAction {
        OpenSettingsAction(environment: self)
    }

    /// Backing store for ``EnvironmentValues/openWindowFunctionsByID``.
    /// Used to resolve "non-sendable type" warnings in Swift 5 and errors in Swift 6 language mode.
    @Entry private var openWindowFunctionsByIDStore = UncheckedSendable(
        wrappedValue: Box<[String: @MainActor () -> Void]>([:])
    )

    /// A mapping of window IDs to functions that open the corresponding windows.
    internal var openWindowFunctionsByID: Box<[String: @MainActor () -> Void]> {
        get {
            openWindowFunctionsByIDStore.wrappedValue
        }
        set {
            openWindowFunctionsByIDStore.wrappedValue = newValue
        }
    }

    /// The app's lifecycle phase.
    ///
    /// Unlike in SwiftUI, where the app's lifecycle phase can only be accessed
    /// by using `@Environment(\.scenePhase)` directly on the ``App`` struct, this
    /// environment value can be accessed from anywhere within the application.
    @Entry public package(set) var appPhase: AppPhase = .active

    /// The current scene's lifecycle phase.
    ///
    /// - Important: Unlike SwiftUI, this environment value cannot be accessed from
    ///   outside a scene. If you need to access the phase of the entire application,
    ///   use ``appPhase`` instead.
    public package(set) var scenePhase: ScenePhase {
        get {
            guard let phase = self[__Key_scenePhase.self] else {
                if window != nil {
                    // If there's a window but no scenePhase, we assume that the
                    // backend is actively trying to _set_ the scene phase; return
                    // a dummy value to prevent a crash.
                    // .active, not .inactive: views are evaluated before the backend first sets it, and
                    // SwiftUI reports .active at launch (measured on macOS 2026-11-10); with .inactive the
                    // first two body evaluations of a window read a phase it never had.
                    // 用 .active 而非 .inactive:view 會在 backend 第一次設定它之前就被求值，而 SwiftUI 啟動時回報
                    // .active(2026-11-10 在 macOS 實測);用 .inactive 時，一個視窗的前兩次 body 求值會讀到它從未有過的 phase。
                    return .active
                }

                fatalError(
                    """
                    'scenePhase' accessed from outside a scene (most likely \
                    with an @Environment property on the App struct); you \
                    probably meant to use 'appPhase' instead
                    """
                )
            }
            return phase
        }
        set { self[__Key_scenePhase.self] = newValue }
    }
    private struct __Key_scenePhase: EnvironmentKey {
        static let defaultValue: ScenePhase? = nil
    }

    /// Backing store for ``EnvironmentValues/window``.
    /// Used to resolve "non-sendable type" warnings in Swift 5 and errors in Swift 6 language mode.
    @Entry private var windowStore = UncheckedSendable<Any?>(wrappedValue: nil)

    /// The backend's representation of the window that the current view is
    /// in, if any.
    ///
    /// This is a very internal detail that should never get exposed to users.
    @_spi(Backends) public var window: Any? {
        get {
            windowStore.wrappedValue
        }
        set {
            windowStore.wrappedValue = newValue
        }
    }

    /// Backing store for ``EnvironmentValues/sheet``.
    /// Used to resolve "non-sendable type" warnings in Swift 5 and errors in Swift 6 language mode.
    /// Weak, because the environment is kept by widgets inside the sheet's own view
    /// tree (a representable's context, for one): a strong reference made a cycle, and
    /// no sheet was ever released. P119 found all 10 of its sheets alive on iOS and on
    /// macOS (2026-11-19). The sheet modifier holds the sheet while it is presented.
    /// 以 weak 保存，因為 environment 會被 sheet 自己視圖樹裡的元件保存(例如 representable 的 context):
    /// 強參照形成循環，沒有任何 sheet 被釋放過。P119 在 iOS 與 macOS 上發現它的 10 張 sheet 全部仍活著
    /// (2026-11-19)。sheet 呈現期間由 sheet modifier 持有。
    @Entry private var sheetStore = UncheckedSendable<WeakSheetReference?>(wrappedValue: nil)

    /// The backend's representation of the sheet that the current view is
    /// in, if any.
    ///
    /// This is a very internal detail that should never get exposed to users.
    @_spi(Backends) public var sheet: Any? {
        get {
            sheetStore.wrappedValue?.value
        }
        set {
            sheetStore.wrappedValue = newValue.map(WeakSheetReference.init)
        }
    }

    /// The current calendar that views should use when handling dates.
    @Entry public var calendar: Calendar = .current

    /// The current time zone that views should use when handling dates.
    @Entry public var timeZone: TimeZone = .current

    /// The current locale.
    @Entry public var locale: Locale = .current

    /// The display style used by ``Picker``.
    @Entry public var pickerStyle: any PickerStyle = .automatic

    /// The display style used by ``DatePicker``.
    @Entry public var datePickerStyle: any DatePickerStyle = .automatic

    /// The same style, already resolved to something a backend understands.
    ///
    /// Two entries rather than one because the two audiences want different
    /// things. An application sets and reads ``datePickerStyle``, which may hold
    /// a style this module has never heard of. A backend needs a value from its
    /// own vocabulary, and `updateDatePicker` receives the environment rather
    /// than the view, so this is where it can find one.
    ///
    /// It stays `.automatic` for a style that is not built in, which is correct:
    /// such a style never reaches the backend's date input at all, having drawn
    /// itself out of ordinary views instead.
    ///
    /// 分成兩個 entry 而非一個，因為兩邊的讀者要的東西不同。應用程式設定與讀取的是
    /// ``datePickerStyle``，其中可能放著一個本模組從未聽過的 style。而 backend 需要的是出自它自己
    /// 詞彙的值，且 `updateDatePicker` 收到的是 environment 而非 view，因此此處便是它取用之處。
    ///
    /// 對於非內建的 style，此值維持 `.automatic`，而這是正確的：那樣的 style 根本不會抵達 backend
    /// 的日期輸入元件，它是以一般的 view 自行繪製的。
    @_spi(Backends)
    @Entry public var backendDatePickerStyle: BackendDatePickerStyle = .automatic

    /// Whether user interaction is enabled.
    ///
    /// Set by ``View/disabled(_:)``.
    @Entry public var isEnabled: Bool = true

    /// The keyboard shortcut that activates this view, if any.
    ///
    /// Set by ``View/keyboardShortcut(_:)``.
    ///
    /// **It travels in the environment rather than in ``ResolvedMenu/Item``,
    /// and that was a decision rather than a convenience.** Every one of the
    /// five backends already threads an `EnvironmentValues` into the exact line
    /// where a shortcut has to be attached -- `gAction.enabled =
    /// environment.isEnabled` in GtkBackend, and the same shape in the other
    /// four -- because `isEnabled` is ALREADY delivered to menu items this way.
    /// Adding an associated value to `ResolvedMenu.Item.button` instead would
    /// break all five backends' `switch`es at once.
    ///
    /// **The cost of this choice, stated because it is the kind that goes
    /// quiet:** the environment is inherited, so `.keyboardShortcut` on a
    /// CONTAINER gives the shortcut to every control inside it, where SwiftUI
    /// would attach it to one control. Applying it to a `Button` is the correct
    /// use; applying it to a `VStack` is a mistake this cannot detect.
    ///
    /// 啟動這個 view 的鍵盤快捷鍵,若有的話。
    ///
    /// 由 ``View/keyboardShortcut(_:)`` 設定。
    ///
    /// **它走 environment 而不是放進 ``ResolvedMenu/Item``,這是一個決定,不是圖方便。** 五個 backend
    /// 每一個都已經把 `EnvironmentValues` 一路帶進「快捷鍵必須被掛上去」的那一行——GtkBackend 是
    /// `gAction.enabled = environment.isEnabled`,其餘四個形狀相同——因為 `isEnabled` **本來就是**
    /// 以這種方式送到 menu item 的。改成在 `ResolvedMenu.Item.button` 上增加一個關聯值,會讓五個
    /// backend 的 `switch` 同時編不過。
    ///
    /// **這個選擇的代價,寫明是因為它屬於會靜下來的那一類:** environment 是繼承的,因此把
    /// `.keyboardShortcut` 加在**容器**上,會讓它裡面的每一個控制項都拿到同一個快捷鍵,而 SwiftUI
    /// 會把它掛在單一個控制項上。加在 `Button` 上是正確用法;加在 `VStack` 上是一個此處偵測不到的錯誤。
    @Entry public var keyboardShortcut: KeyboardShortcut?

    /// The number of lines text can occupy and whether to reserve that space.
    @Entry public var lineLimitSettings: LineLimit?

    /// The maximum number of lines that text can occupy in a view.
    public var lineLimit: Int? {
        lineLimitSettings?.limit
    }

    /// Whether the current device has a circular screen. Primarily Android smart watches.
    @Entry public var isCircularScreen: Bool = false

    /// The built-in display style used by ``Button``.
    ///
    /// This is the value every backend reads, and the vocabulary it is written
    /// in -- three cases -- is the backend's, not the application's.
    ///
    /// A custom ``ButtonStyle`` does not appear here. It goes in
    /// ``customButtonStyle`` and ``Button`` overrides *this* value with `.plain`
    /// while one is in effect, so the platform stops drawing chrome underneath a
    /// style that draws its own.
    ///
    /// 由 ``Button`` 使用的內建顯示樣式。
    ///
    /// 這是每一個 backend 都會讀取的值，而它所使用的詞彙——三個 case——屬於 backend，而非應用程式。
    ///
    /// 自訂的 ``ButtonStyle`` 不會出現在此處。它放在 ``customButtonStyle``，而在其生效期間 ``Button``
    /// 會把**本值**覆寫為 `.plain`，好讓平台停止在「自行繪製的樣式」底下畫出自身外框。
    @Entry public var buttonStyle: PrimitiveButtonStyle?

    /// The application-supplied ``ButtonStyle``, if any.
    ///
    /// Type-erased because ``EnvironmentValues`` is not generic; see
    /// ``View/buttonStyle(_:)-(S)`` for the full reasoning. Stored beside
    /// ``buttonStyle`` rather than merged into it because the two are read by
    /// different code for different purposes: this one only ever reaches
    /// ``Button``, and no backend has any use for it.
    ///
    /// Optional, unlike ``labelStyle``, because there is no default conformer to
    /// fall back to. The absence of a custom style is not "the automatic custom
    /// style"; it means the platform draws the button, which is what
    /// ``buttonStyle`` describes.
    ///
    /// 應用程式提供的 ``ButtonStyle``（若有）。
    ///
    /// 之所以型別抹除，是因為 ``EnvironmentValues`` 並非泛型；完整理由見
    /// ``View/buttonStyle(_:)-(S)``。它與 ``buttonStyle`` 並列而非合而為一，是因為兩者被不同的程式碼
    /// 以不同目的讀取：本值只會抵達 ``Button``，任何 backend 都用不到它。
    ///
    /// 與 ``labelStyle`` 不同，本值是 optional，因為此處沒有可退回的預設 conformer。「沒有自訂樣式」
    /// 並不等於「採用自動的自訂樣式」；它的意思是按鈕由平台繪製，而那正是 ``buttonStyle`` 所描述的事。
    @Entry public var customButtonStyle: (any ButtonStyle)?

    /// The default button style as declared by the backend.
    @MainActor
    public var defaultButtonStyle: PrimitiveButtonStyle {
        backend.defaultButtonStyle()
    }

    /// The resolved ``PrimitiveButtonStyle``. Either ``buttonStyle``, or ``defaultButtonStyle`` if nil.
    @MainActor
    public var resolvedButtonStyle: PrimitiveButtonStyle {
        buttonStyle ?? defaultButtonStyle
    }

    /// The amount of padding that the current backend applies to the labels of buttons with the current ``PrimitiveButtonStyle``.
    @MainActor
    public var buttonPadding: SIMD2<Int> {
        backend.buttonPadding(in: self)
    }

    /// The device class of the current device.
    @MainActor
    public var deviceClass: DeviceClass { backend.deviceClass }
}

extension EnvironmentValues {
    func applyingTextTransforms(to string: String) -> String {
        var string = string

        switch textCase {
            case .lowercase: string = string.lowercased(with: locale)
            case .uppercase: string = string.uppercased(with: locale)
            case nil: break
        }

        return string
    }
}

/// A key that can be used to extend the environment with new properties.
public protocol EnvironmentKey<Value> {
    /// The type of value the key can hold.
    associatedtype Value
    /// The default value for the key.
    static var defaultValue: Value { get }
}

/// A sheet held weakly when the backend's sheet is a class, as every shipped backend's is.
/// 後端的 sheet 是 class 時(所有已發布的 backend 都是)以 weak 保存。
struct WeakSheetReference {
    private weak var object: AnyObject?
    private let other: Any?

    init(_ sheet: Any) {
        if type(of: sheet) is AnyClass {
            object = sheet as AnyObject
            other = nil
        } else {
            object = nil
            other = sheet
        }
    }

    var value: Any? {
        object ?? other
    }
}
