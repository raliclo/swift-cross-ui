import Foundation
/// Holds the view graph and window handle for a single window.
@MainActor
final class WindowReference<SceneType: WindowingScene> {
    /// Tracking of the `@Observable` models the scene's content reads; see ``ModelObserver``.
    /// 場景內容所讀之 `@Observable` 模型的追蹤；見 ``ModelObserver``。
    let modelObservation = ModelObservation()
    /// The scene.
    private var scene: SceneType
    /// The view graph of the window's root view.
    /// The view graph of the window's root view, wrapped in ``SettingsHost``.
    ///
    /// The wrapper is what lets a ``Settings`` scene be shown as a sheet on a
    /// backend that cannot open a second window. On backends that can, it adds
    /// one node and no behaviour -- see ``SettingsHost``.
    /// 這個視窗 root view 的 view graph，外面包了一層 ``SettingsHost``。
    ///
    /// 那一層正是「讓 ``Settings`` scene 能在開不出第二個視窗的 backend 上以 sheet 呈現」的東西。
    /// 在開得出視窗的 backend 上，它只多一個節點、不改變任何行為——見 ``SettingsHost``。
    private let viewGraph: ViewGraph<SettingsHost<SceneType.Content>>
    /// The window being rendered in.
    let window: Any
    /// `false` after the first scene update.
    private var isFirstUpdate = true
    /// The cached window size. Nil on first run or after a window is resized.
    private var cachedWindowSize: SIMD2<Int>?
    /// The horizontal size class the window last laid its bodies out at.
    /// 視窗上次排版其 body 時所用的水平尺寸類別。
    private var bodiesSizeClass: UserInterfaceSizeClass?
    /// The environment most recently provided by this node's parent scene.
    private var parentEnvironment: EnvironmentValues
    /// The container used to center the root view in the window.
    private let containerWidget: AnyWidget
    /// The window's preferred color scheme, cached from the last update.
    private var preferredColorScheme: ColorScheme?
    /// The window levels already reported as unsupported for this window.
    ///
    /// Keyed by level rather than a plain flag so a scene that later asks for a
    /// *different* unsupported level still says so.
    private var reportedUnsupportedWindowLevels: Set<WindowLevel> = []
    /// The window level last requested by the environment.
    ///
    /// Starts as `nil` rather than `.automatic` so that the first update does
    /// apply, which is what puts a scene declaring `.floating` in front at
    /// launch. After that unchanged non-floating levels are not handed over
    /// again, because `.automatic` and `.normal` can map to a platform-level
    /// "not topmost" call that would undo temporary external pins.
    private var lastRequestedWindowLevel: WindowLevel?
    /// The icon last handed to the backend; see ``Scene/windowIcon(_:)``.
    /// 最後交給 backend 的圖示；見 ``Scene/windowIcon(_:)``。
    private var appliedWindowIcon: URL?
    private var reportedUnsupportedWindowIcon = false
    /// The title last handed to the backend, whatever its source.
    ///
    /// Cached so an unchanged title is not re-applied on every layout pass.
    /// That is not merely an optimisation on GTK: `gtk_window_set_title`
    /// notifies `notify::title` unconditionally, and this method runs on every
    /// resize, so an uncached write turns a drag of the window edge into a
    /// stream of title changes for anything listening.
    ///
    /// Starts `nil` rather than `scene.title` so that the first update always
    /// applies. `init` sets the scene title directly and does not populate
    /// this, so `nil` is honest about what the backend has been told.
    ///
    /// 最近一次交給 backend 的標題，不論其來源為何。
    ///
    /// 之所以快取，是為了避免在每一次版面計算中重複套用未變更的標題。這在 GTK 上不只是最佳化：
    /// `gtk_window_set_title` 會無條件送出 `notify::title`，而本方法在每次縮放時都會執行，因此
    /// 未經快取的寫入會把「拖曳視窗邊緣」變成一連串的標題變更，任何監聽者都會收到。
    ///
    /// 初值為 `nil` 而非 `scene.title`，以確保第一次更新必定套用。`init` 會直接設定 scene 的標題
    /// 而不填入此欄位，因此 `nil` 如實反映了「backend 已被告知的內容」。
    private var lastAppliedWindowTitle: String?

    /// How far the content is moved up to show a text input the keyboard covers
    /// and no scroll view could bring into view.
    /// 為了顯示被鍵盤遮住、且沒有 scroll view 能捲入的文字輸入，內容被上移的距離。
    private var keyboardPan = 0
    /// Where the content sits without ``keyboardPan``. 沒有 ``keyboardPan`` 時內容的位置。
    private var contentPosition = SIMD2<Int>.zero
    private var hasScheduledReveal = false
    private var revealsAfterUpdate = false
    /// The height the content was last laid out in. 內容上次排版所用的高度。
    private var visibleHeight = 0

    /// What was last handed to the backend, so an unchanged toolbar is not
    /// rebuilt on every layout pass. `ToolbarItem`'s `==` ignores the action
    /// closure, which has no identity to compare -- see its note.
    /// 上一次交給 backend 的內容,如此未變更的工具列便不會在每次版面計算時被重建。`ToolbarItem`
    /// 的 `==` 會忽略 action closure,因為它沒有可比較的身分——見其說明。
    private var lastAppliedNavigationTitle: String??

    private var lastAppliedToolbar: [ToolbarItem] = []
    private var isStatusBarHidden = false

    /// This window's stable id, as handed to ``createWindow(withDefaultSize:id:)``.
    /// 這個視窗穩定的 id，與交給 ``createWindow(withDefaultSize:id:)`` 的是同一個。
    private let sceneID: String

    /// - Parameters:
    ///   - closeHandler: The action to perform when the window is closed. Should
    ///     dispose of the scene's reference to this `WindowReference`.
    ///   - id: A unique id to use when restoring the window's frame from disk (if present).
    init<Backend: BaseAppBackend>(
        scene: SceneType,
        backend: Backend,
        environment: EnvironmentValues,
        onClose closeHandler: @escaping @Sendable @MainActor () -> Void,
        id: String
    ) {
        self.scene = scene
        // Held, because the id has to reach the view tree on every update and
        // not only on the first one. It already identified this window to the
        // backend for frame restoration; ``SceneStorage`` needs the same string
        // for the same reason -- it is the one name that survives the window
        // being closed and reopened.
        // 保留下來，因為這個 id 必須在**每一次**更新時抵達 view 樹，而不是只在第一次。它原本就已經
        // 是這個視窗對 backend 的身分（用於還原視窗框）；``SceneStorage`` 需要同一個字串，理由也相同
        // ——那是「視窗被關掉又重開」之後仍然存在的唯一名字。
        self.sceneID = id
        let window = backend.createWindow(
            withDefaultSize: environment.defaultWindowSize,
            id: id
        )

        // Through computeWindowEnvironment, as every later update is: without
        // it the first body -- and its onAppear -- read `scenePhase` and
        // `windowScaleFactor` as placeholders rather than the backend's values
        // (on GTK, onAppear read `.inactive` while the window was opening).
        // 與之後每次更新一樣經過 computeWindowEnvironment:少了它，第一次的 body——以及它的 onAppear——讀到的
        // `scenePhase` 與 `windowScaleFactor` 是占位值而非 backend 的值(GTK 上視窗開啟時 onAppear 讀到 `.inactive`)。
        viewGraph = ViewGraph(
            for: SettingsHost(content: scene.content()),
            backend: backend,
            environment: backend.computeWindowEnvironment(
                window: window,
                rootEnvironment: environment.with(\.window, window).with(\.sceneID, id)
            )
        )
        let rootWidget = viewGraph.rootNode.concreteNode(for: Backend.self).widget

        let container = backend.createContainer()
        backend.insert(rootWidget, into: container, at: 0)
        self.containerWidget = AnyWidget(container)

        backend.setChild(ofWindow: window, to: container)
        backend.setTitle(ofWindow: window, to: scene.title)

        self.window = window
        parentEnvironment = environment

        if let backend = backend as? any BackendFeatures.WindowClosing {
            func setCloseHandler<NewBackend: BackendFeatures.WindowClosing>(backend: NewBackend) {
                backend.setCloseHandler(ofWindow: window as! NewBackend.Window, to: closeHandler)
            }
            setCloseHandler(backend: backend)
        }

        backend.setResizeHandler(ofWindow: window) { [weak self] newSize in
            guard let self else { return }
            self.update(
                self.scene,
                proposedWindowSize: newSize,
                needsWindowSizeCommit: false,
                backend: backend,
                environment: self.parentEnvironment,
                windowSizeIsFinal: !backend.isWindowProgrammaticallyResizable(window)
            )
        }

        if let keyboardBackend = backend as? any BackendFeatures.KeyboardAvoidance {
            installKeyboardAvoidance(keyboardBackend, layoutBackend: backend)
        }

        backend.setWindowEnvironmentChangeHandler(of: window) { [weak self] in
            guard let self else { return }
            self.update(
                self.scene,
                proposedWindowSize: backend.size(ofWindow: window),
                needsWindowSizeCommit: false,
                backend: backend,
                environment: self.parentEnvironment,
                windowSizeIsFinal: !backend.isWindowProgrammaticallyResizable(window)
            )
        }
    }

    /// Says once that a window level could not be honoured, and why it matters.
    ///
    /// A warning rather than a crash. A window level is a hint with a working
    /// fallback -- the window still opens, and everything in it still works --
    /// unlike a missing widget, which leaves nothing to show. But not silence
    /// either: a `.floating` window that is not floating looks like the app
    /// ignoring its own code, and the platform reason is not guessable from the
    /// outside.
    ///
    /// 針對「某個 window level 無法被實現」發出一次說明，並指出其重要性。
    ///
    /// 採警告而非崩潰。window level 是一個帶有可用退路的提示——視窗照樣開啟，其中的一切照樣運作
    /// ——這與「缺少某個 widget」不同，後者根本無物可顯示。但也不採靜默：一個並未浮動的 `.floating`
    /// 視窗，看起來就像 app 忽略了自己的程式碼，而平台層面的原因從外部是猜不出來的。
    private func warnAboutWindowLevelOnce(_ level: WindowLevel, backend: Any.Type) {
        guard reportedUnsupportedWindowLevels.insert(level).inserted else { return }
        logger.warning(
            """
            window level \(String(describing: level)) is not supported by \
            \(String(describing: backend)) on this platform; using .normal
            """
        )
    }

    func update<Backend: BaseAppBackend>(
        _ newScene: SceneType?,
        backend: Backend,
        environment: EnvironmentValues
    ) {
        guard let window = window as? Backend.Window else {
            fatalError("Scene updated with a backend incompatible with the window it was given")
        }

        let isProgramaticallyResizable =
            backend.isWindowProgrammaticallyResizable(window)

        let proposedWindowSize: SIMD2<Int>
        let usedDefaultSize: Bool
        if isFirstUpdate && isProgramaticallyResizable && !backend.restoresWindowFrames,
            let defaultSize = environment.defaultWindowSize
        {
            // The default size is a request, not a promise to run off the
            // screen: capped at the room the window has there (2026-10-29).
            // 預設尺寸是請求，不是保證可以超出螢幕：以視窗在螢幕上的空間為上限(2026-10-29)。
            let screen = backend.maximumSizeOnScreen(ofWindow: window)
            proposedWindowSize = screen.map { pointwiseMin(defaultSize, $0) }
                ?? defaultSize
            usedDefaultSize = true
        } else {
            proposedWindowSize = cachedWindowSize ?? backend.size(ofWindow: window)
            usedDefaultSize = false
        }

        update(
            newScene,
            proposedWindowSize: proposedWindowSize,
            needsWindowSizeCommit: usedDefaultSize,
            backend: backend,
            environment: environment,
            windowSizeIsFinal: !isProgramaticallyResizable
        )
    }

    /// Updates the `WindowReference`.
    /// - Parameters:
    ///   - newScene: The scene. `nil` if reusing previous scene value.
    ///   - proposedWindowSize: The proposed window size.
    ///   - needsWindowSizeCommit: Whether the proposed window size matches the
    ///     windows current size (or imminent size in the case of a window
    ///     resize). We use this parameter instead of comparing to the window's
    ///     current size to the proposed size, because some backends (such as
    ///     AppKitBackend) trigger window resize handlers *before* the underlying
    ///     window gets assigned its new size (allowing us to pre-emptively update the
    ///     window's content to match the new size).
    ///   - backend: The backend to use.
    ///   - environment: The current environment.
    ///   - windowSizeIsFinal: If true, no further resizes can/will be made. This
    ///     is true on platforms that don't support programmatic window resizing,
    ///     and when a window is full screen.
    private func update<Backend: BaseAppBackend>(
        _ newScene: SceneType?,
        proposedWindowSize: SIMD2<Int>,
        needsWindowSizeCommit: Bool,
        backend: Backend,
        environment: EnvironmentValues,
        bodiesLaidOutWith: ColorScheme? = nil,
        windowSizeIsFinal: Bool = false
    ) {
        guard let window = window as? Backend.Window else {
            fatalError("Scene updated with a backend incompatible with the window it was given")
        }

        parentEnvironment = environment

        if let newScene {
            // Don't set default size even if it has changed. We only set that once
            // at window creation since some backends don't have a concept of
            // 'default' size which would mean that setting the default size every time
            // the default size changed would resize the window (which is incorrect
            // behaviour).
            //
            // The title is deliberately *not* set here. Setting it here as well
            // would leave two writers for one property: this one, and the
            // `navigationTitle` preference applied after layout. With two writers
            // the scene title wins on any pass that carries a new scene and loses
            // on every other, so a `.navigationTitle` would appear and then be
            // overwritten by the scene's own title on the next resize. There is
            // exactly one application point, below, and `scene.title` is its
            // fallback.
            //
            // 此處刻意**不**設定標題。若在這裡也設定，同一個屬性就有了兩個寫入者：這一處，
            // 以及在版面計算之後套用的 `navigationTitle` preference。有兩個寫入者時，在任何帶有
            // 新 scene 的計算中由 scene 標題勝出，在其餘每一次計算中則落敗，因此 `.navigationTitle`
            // 會先出現、再於下一次縮放時被 scene 自己的標題覆蓋。套用點只有下方唯一一個，
            // 而 `scene.title` 是它的後備值。
            scene = newScene
        }

        var environment =
            backend.computeWindowEnvironment(
                window: window,
                rootEnvironment: environment.with(\.window, window)
                    .with(\.sceneID, sceneID)
            )
            .with(\.onResize) { [weak self] _ in
                guard let self else { return }
                self.cachedWindowSize = nil
                // The scene is NOT recomputed and the content re-lays out its kept
                // bodies (`reusesBodies`). The content resized because a node in it
                // changed, and that node already applied the change; recomputing the
                // scene would build the root view and every view below it anew on
                // each such resize (P45 on 2026-09-28: its model constructed 8 times
                // in one run).
                // 不重算 scene,內容重新排版保存的 body(`reusesBodies`)。內容改變尺寸是因為其中某個節點變了，而那個
                // 節點已經套用過；重算 scene 會在每一次這種改變時重建根 view 與其下的每一個 view(2026-09-28 的 P45:
                // 一次執行建構了 8 次 model)。
                self.update(
                    nil,
                    proposedWindowSize: backend.size(ofWindow: window),
                    needsWindowSizeCommit: false,
                    backend: backend,
                    environment: environment.with(\.reusesBodies, true),
                    // Passed as at the two sibling call sites -- the resize
                    // handler and the environment-change handler. Without it the
                    // default of `false` applies. That permits
                    // the restart below, which re-proposes `clampedWindowSize`:
                    // the content's size when offered zero width, which for a
                    // page of text is a very tall, very narrow column. On a
                    // backend that can resize, the window becomes that and all
                    // is well. On one that cannot, `setSize(ofWindow:)` does
                    // nothing and the content is then centred against a window
                    // that does not exist.
                    //
                    // Measured on the Android emulator with P12, 2026-09-03, without it.
                    // At rest the update reported proposed (411, 841) against
                    // content (350, 678). After a state change that made the
                    // content wider: proposed (411, 5558), content (409, 678),
                    // while `size(ofWindow:)` still answered 411 x 841 both
                    // times. The content was placed at y = (5558 - 678) / 2 =
                    // 2440 points -- 6405 pixels down a 2400-pixel screen -- and
                    // the window looked blank. Nine presses of a counter did not
                    // do it; the tenth, where the number needs a second digit,
                    // did.
                    //
                    // 它的兩個兄弟呼叫點——resize handler 與環境變更 handler——也都傳這個參數。
                    // 少了它就會取預設值 `false`,使下方的重啟得以執行，重新提議
                    // `clampedWindowSize`：也就是「內容在被提議寬度 0 時的尺寸」，對一個文字頁面
                    // 而言那是一根極高極窄的長條。在可調整大小的 backend 上，視窗會真的變成那樣，
                    // 一切正常；在不能調整的 backend 上，`setSize(ofWindow:)` 什麼都不做，而內容
                    // 接著就被對著一個並不存在的視窗置中。
                    //
                    // 2026-09-03 於 Android emulator 上以 P12 實測(未傳此參數時)。靜止時該次更新回報
                    // proposed (411, 841)、content (350, 678)。在一次讓內容變寬的狀態變更之後：
                    // proposed (411, 5558)、content (409, 678)，而 `size(ofWindow:)` 兩次都仍
                    // 回答 411 x 841。內容因而被放在 y = (5558 - 678) / 2 = 2440 點——在一個
                    // 2400 像素高的螢幕上往下 6405 像素——視窗看起來就是空白的。按計數器九次不會
                    // 造成它，第十次（數字需要第二位數時）會。
                    windowSizeIsFinal: !backend.isWindowProgrammaticallyResizable(window)
                )
            }
            // The same update the resize handler runs, for the case where
            // nothing resized but the window's own chrome changed.
            //
            // It goes through `update` rather than calling `setTitle` directly
            // because the title is not the only thing the content asks of the
            // window -- the toolbar is applied from the same preferences, in the
            // same block -- and a second, narrower path would have to be kept in
            // step with the first one by hand.
            //
            // 與 resize handler 所執行的是同一次更新，用於「沒有任何東西改變尺寸、但視窗自身的外框
            // 改變了」的情況。
            //
            // 它走 `update` 而不是直接呼叫 `setTitle`，因為標題並不是內容向視窗提出的唯一要求
            // ——工具列是從同一份 preference、在同一個區塊中套用的——而一條第二、較窄的路徑，
            // 日後必須靠人手與第一條保持同步。
            .with(\.requestWindowUpdate) { [weak self] in
                guard let self else { return }
                // As the resize handler above: the chrome changed, the scene did not.
                // 同上方的 resize handler:改變的是外框,不是 scene。
                self.update(
                    nil,
                    proposedWindowSize: backend.size(ofWindow: window),
                    needsWindowSizeCommit: false,
                    backend: backend,
                    environment: environment.with(\.reusesBodies, true),
                    windowSizeIsFinal: !backend.isWindowProgrammaticallyResizable(window)
                )
            }
        // **Tell the content whether its window can grow.** A minimum size is a
        // request a desktop window can meet -- this function opens one at
        // `max(minimumWindowSize, proposedWindowSize)` -- and a phone's window
        // cannot meet it at all. `Button` reads this to decide how much of
        // itself may be compressed when it is probed for a minimum; see
        // `EnvironmentValues.windowSizeIsFixed`.
        //
        // Read from the same call the `windowSizeIsFinal` arguments already use
        // at the four call sites above, so there is one answer to "can this
        // window be resized" rather than two.
        //
        // **告訴內容:它的視窗長不長得大。** 最小尺寸是桌面視窗滿足得了的要求——本函式正是以
        // `max(minimumWindowSize, proposedWindowSize)` 開啟視窗——而手機的視窗根本滿足不了。
        // `Button` 會讀這個值,以決定「當它被詢問最小尺寸時,自己有多少可以被壓縮」;
        // 見 `EnvironmentValues.windowSizeIsFixed`。
        //
        // 取自上方四個呼叫點的 `windowSizeIsFinal` 引數所用的同一個呼叫,因此「這個視窗能不能調整大小」
        // 只有一個答案,不是兩個。
        environment.windowSizeIsFixed = !backend.isWindowProgrammaticallyResizable(window)

        // The keyboard takes its space from the content, not from the window: the
        // window's own size and limits are worked out as if it were not there.
        // 鍵盤佔用的是內容的空間，而不是視窗的：視窗本身的大小與限制，都以鍵盤不存在的方式計算。
        let keyboard = keyboardSafeArea(backend: backend)
        environment.keyboardRegion = keyboard.overlap == 0
            ? nil
            : KeyboardRegion(overlap: keyboard.overlap) { [weak self] in
                self?.visibleBottomInWindow(backend: backend)
            }
        // The size class follows the window's width unless the app set one. Bodies
        // laid out at the other class are not reused: a NavigationSplitView picks its
        // columns in its body, so a resize across the line has to evaluate it again.
        // 尺寸類別跟隨視窗寬度，除非 app 自己設定了。以另一個類別排版過的 body 不重用:
        // NavigationSplitView 在 body 裡決定要顯示哪幾欄，所以跨過界線的縮放必須重新求值。
        let sizeClass =
            environment.horizontalSizeClass
            ?? UserInterfaceSizeClass.forWindowWidth(proposedWindowSize.x)
        environment.horizontalSizeClass = sizeClass
        let sizeClassChanged = sizeClass != bodiesSizeClass
        if sizeClassChanged {
            environment.reusesBodies = false
        }
        bodiesSizeClass = sizeClass

        let outerColorScheme = environment.colorScheme

        // Update environment with latest cached value before first update to
        // minimise toggling between outer color scheme and preferred color
        // scheme where possible (could confuse people when logging the color
        // scheme or debugging things)
        if let preferredColorScheme {
            environment.colorScheme = preferredColorScheme
        }

        // One window update lays its content out up to four times -- the
        // minimum, the maximum, the ideal height, and again at the size those
        // chose -- and evaluating the scene's content and every body for each
        // of them was 3 of P2's 4 root body evaluations per launch (2026-11-13). Within one
        // update nothing a body reads changes between passes except the colour
        // scheme a preferredColorScheme preference sets (`updateEnvironment`),
        // so the passes after the first lay out the bodies the first one made
        // (`reusesBodies`), and evaluate again only when the scheme changed.
        // 一次視窗更新最多排四次版——最小、最大、理想高度，再以它們決定的尺寸排一次——每次都重算 scene 的
        // content 與每個 body,佔了 P2 每次啟動 4 次 root body 中的 3 次(2026-11-13)。同一次更新裡，各趟之間 body 讀到的
        // 東西都不會變，只有 preferredColorScheme preference 設定的配色例外(`updateEnvironment`),所以第一趟
        // 之後的各趟排版第一趟產生的 body(`reusesBodies`),只有配色變了才重新求值。
        var bodiesLaidOutWith = bodiesLaidOutWith
        if sizeClassChanged {
            bodiesLaidOutWith = nil
        }
        func layoutPass(_ proposal: ProposedViewSize, caching: Bool) -> ViewLayoutResult {
            var passEnvironment = environment.with(\.allowLayoutCaching, caching)
            let reuse = bodiesLaidOutWith == environment.colorScheme
            if reuse {
                passEnvironment.reusesBodies = true
            }
            let result = viewGraph.computeLayout(
                with: reuse ? nil : newScene.map { scene in self.observe(with: backend) { SettingsHost(content: scene.content()) } },
                proposedSize: proposal,
                environment: passEnvironment
            )
            bodiesLaidOutWith = environment.colorScheme
            return result
        }
        let probingResult = layoutPass(.zero, caching: true)
        let minimumWindowSize = probingResult.size
        updateEnvironment(
            &environment,
            viewLayoutResult: probingResult,
            outerColorScheme: outerColorScheme,
            backend: backend
        )

        // With `.contentSize`, the window's maximum size is the maximum size of its
        // content. With `.contentMinSize` (and `.automatic`), there is no maximum
        // size.
        let maximumWindowSize: ViewSize?
        switch environment.windowResizability {
            case .contentSize:
                let result = layoutPass(.infinity, caching: true)
                updateEnvironment(
                    &environment,
                    viewLayoutResult: result,
                    outerColorScheme: outerColorScheme,
                    backend: backend
                )
                maximumWindowSize = result.size
            case .automatic, .contentMinSize:
                maximumWindowSize = nil
        }

        if ProcessInfo.processInfo.environment["SCUI_DEBUG_WINDOW_SIZE"] == "1" {
            try? FileHandle.standardError.write(contentsOf:
                Data(
                    ("-window: proposed \(proposedWindowSize) minimum \(minimumWindowSize.vector) "
                        + "maximum \(maximumWindowSize?.vector.description ?? "nil") "
                        + "resizability \(environment.windowResizability)\n").utf8
                )
            )
        }

        // **A window that has to grow grows to the content's ideal height, not
        // its minimum.** The minimum is measured at a zero proposal, where every
        // wrapping Text is one line, so a window opened shorter than its content
        // grew to exactly that and drew each caption as one line and an ellipsis
        // -- P44 and P51 on AppKit and GTK alike (2026-10-18). Asked at the width
        // it will have and no height, the content says how tall it is with its
        // text wrapped. A window AT its minimum counts too, as a restored frame
        // often is (P44 reopened at exactly 798). Capped at twice the requested
        // height, so content that is
        // unbounded at a nil height (a stack of lists) does not open a window
        // taller than any screen.
        //
        // **必須長大的視窗長到內容的理想高度，而不是最小高度。** 最小高度是在零提議下量的，那時每個會換行的 Text
        // 都只有一行，所以開得比內容矮的視窗剛好長到那裡，每段說明都畫成一行加刪節號——P44 與 P51,AppKit 與 GTK
        // 皆然(2026-10-18)。以它將有的寬度、不給高度去問，內容會回答文字換行後有多高。上限為要求高度的兩倍，免得
        // 在 nil 高度下沒有邊界的內容(一疊清單)開出比任何螢幕都高的視窗。
        // Capped at the room the window has on its screen as well (2026-10-29):
        // twice a request can still pass the bottom of the screen, as P41's
        // 1471 px did at 125% on 1080 lines. Never below the minimum, which the
        // `max` keeps; content too tall for the screen needs a ScrollView.
        // 也以視窗在螢幕上的空間為上限(2026-10-29):兩倍的要求仍可能超出螢幕底部，如 P41 在 125%、1080 線上的
        // 1471 px。絕不低於最小值，由外層的 `max` 保證；比螢幕還高的內容要放進 ScrollView。
        var grownHeight = minimumWindowSize.height
        if !windowSizeIsFinal, minimumWindowSize.height >= Double(proposedWindowSize.y) {
            let screenHeight = backend.maximumSizeOnScreen(ofWindow: window).map { Double($0.y) }
                ?? .infinity
            let width = max(minimumWindowSize.width, Double(proposedWindowSize.x))
            let ideal = layoutPass(ProposedViewSize(width, nil), caching: true).size.height
            if ideal.isFinite {
                grownHeight = max(
                    minimumWindowSize.height,
                    min(ideal, 2 * Double(proposedWindowSize.y), screenHeight)
                )
            }
        }

        let clampedWindowSize = ViewSize(
            min(
                maximumWindowSize?.width ?? .infinity,
                max(minimumWindowSize.width, Double(proposedWindowSize.x))
            ),
            min(
                maximumWindowSize?.height ?? .infinity,
                max(grownHeight, Double(proposedWindowSize.y))
            )
        )

        if clampedWindowSize.vector != proposedWindowSize && !windowSizeIsFinal {
            // Restart the window update if the content has caused the window to
            // change size.
            return update(
                scene,
                proposedWindowSize: clampedWindowSize.vector,
                needsWindowSizeCommit: true,
                backend: backend,
                environment: environment,
                bodiesLaidOutWith: bodiesLaidOutWith,
                windowSizeIsFinal: true
            )
        }

        // Set these even if the window isn't programmatically resizable
        // because the window may still be user resizable.
        backend.setSizeLimits(
            ofWindow: window,
            minimum: minimumWindowSize.vector,
            maximum: maximumWindowSize?.vector
        )

        let visibleSize = SIMD2(
            proposedWindowSize.x,
            max(proposedWindowSize.y - keyboard.overlap, 0)
        )
        let finalContentResult = layoutPass(ProposedViewSize(visibleSize), caching: environment.allowLayoutCaching)
        updateEnvironment(
            &environment,
            viewLayoutResult: finalContentResult,
            outerColorScheme: outerColorScheme,
            backend: backend
        )

        // Centred, but never above the window's top while the keyboard is open:
        // moving up to show a covered input is `keyboardPan`'s work.
        // 置中；但鍵盤開啟時不會高於視窗頂端：為顯示被遮住的輸入而上移，是 `keyboardPan` 的工作。
        contentPosition = (visibleSize &- finalContentResult.size.vector) / 2
        if keyboard.overlap > 0 {
            contentPosition.y = max(contentPosition.y, 0)
        }
        if !keyboard.isVisible {
            keyboardPan = 0
        }
        backend.setPosition(
            ofChildAt: 0,
            in: containerWidget.into(),
            to: contentPosition &- SIMD2(0, keyboardPan)
        )

        if needsWindowSizeCommit {
            backend.setSize(ofWindow: window, to: proposedWindowSize)
        }
        cachedWindowSize = proposedWindowSize
        visibleHeight = visibleSize.y

        // The one place a window title is applied. `View/navigationTitle(_:)`
        // sets a preference on the content; the scene's own title is what a
        // window is called when the content asks for nothing.
        //
        // `setTitle(ofWindow:to:)` is a `BackendFeatures/Core` requirement, so
        // this reaches every backend without a conformance check and without a
        // cast -- which is the whole reason the modifier was built on a
        // preference rather than on a backend protocol of its own.
        //
        // 視窗標題唯一的套用之處。`View/navigationTitle(_:)` 會在內容上設定一個 preference；
        // 而 scene 自身的標題，是在內容沒有任何要求時該視窗的名字。
        //
        // `setTitle(ofWindow:to:)` 是 `BackendFeatures/Core` 的要求，因此這行不需要 conformance
        // 檢查、也不需要轉型就能觸及每一個 backend——這正是該 modifier 建構於 preference 而非
        // 建構於自己的 backend protocol 之上的全部理由。
        let title = finalContentResult.preferences.navigationTitle ?? scene.title
        if title != lastAppliedWindowTitle {
            backend.setTitle(ofWindow: window, to: title)
            lastAppliedWindowTitle = title
        }

        // Applied the same way the title is, and beside it for the same reason:
        // both are things the CONTENT asks of the WINDOW, and the window is the
        // only place that knows both. Guarded by a conformance check rather than
        // required of every backend, because a platform without window chrome
        // has nowhere to put one.
        // 套用方式與標題相同,並置於其旁,理由也相同:兩者都是「內容向視窗提出的要求」,而視窗是
        // 唯一同時知道這兩者的地方。此處以 conformance 檢查為條件、而非要求每個 backend 都實作,
        // 因為沒有視窗外框的平台無處安放它。
        if let toolbarBackend = backend as? any BackendFeatures.Toolbars {
            func setToolbar<NewBackend: BackendFeatures.Toolbars>(backend: NewBackend) {
                let items = finalContentResult.preferences.visibleToolbarItems
                // The CONTENT's title, not `title` above. That one is
                // `navigationTitle ?? scene.title` and a backend cannot tell the
                // two apart; this one is nil when the content asked for nothing,
                // which is what lets iOS and Android decide whether a bar
                // appears at all.
                // 這是**內容**的標題,不是上方的 `title`。那一個是 `navigationTitle ?? scene.title`,
                // backend 分辨不出兩者;而這一個在內容什麼都沒要求時為 nil,那正是讓 iOS 與 Android
                // 能夠決定「那條列究竟該不該出現」的東西。
                // A hidden bar takes its title with it. 隱藏的列連同標題一起隱藏。
                let heading =
                    finalContentResult.preferences.hides(.automatic)
                    ? nil : finalContentResult.preferences.navigationTitle

                // No equality guard. `ToolbarItem`'s `==` compares `label` and
                // `systemImage` and deliberately ignores the action -- a closure
                // cannot be compared. Skipping when `items == lastAppliedToolbar`
                // would judge a toolbar whose buttons kept their labels while
                // their actions captured new data unchanged, and the backend
                // would keep the closures from the previous state: pressing
                // "Delete" would delete the row that used to be selected.
                //
                // Nothing about that fails: the labels are right, the button
                // works, and it acts on stale data.
                //
                // Avoiding a rebuild of the chrome on every update is the
                // backends' job: each compares what it already has, so this
                // call is cheap when nothing changed.
                //
                // 此處沒有相等性守衛。`ToolbarItem` 的 `==` 比較的是 `label` 與 `systemImage`,並刻意忽略
                // action——閉包無法比較。若在 `items == lastAppliedToolbar` 時跳過，一個「按鈕標籤沒變、
                // 但 action 捕捉了新資料」的工具列會被判定為未改變，而 backend 會繼續持有前一個狀態的
                // 那些閉包：按下「Delete」刪掉的，會是**先前**被選取的那一列。
                //
                // 這件事沒有任何一處會失敗：標籤是對的、按鈕能用，而它作用在過期的資料上。
                //
                // 避免每次更新都重建外框是 backend 的工作：每一個都會比較自己手上已有的東西，因此在沒有
                // 改變時這個呼叫是廉價的。
                backend.setToolbar(
                    ofWindow: window as! NewBackend.Window,
                    to: items,
                    title: heading
                )
                lastAppliedToolbar = items
                lastAppliedNavigationTitle = heading
            }
            setToolbar(backend: toolbarBackend)
        }

        if let backend = backend as? any BackendFeatures.StatusBars {
            func setStatusBar<NewBackend: BackendFeatures.StatusBars>(backend: NewBackend) {
                let hidden = finalContentResult.preferences.hides(.statusBar)
                guard hidden != isStatusBarHidden else { return }
                isStatusBarHidden = hidden
                backend.setStatusBarHidden(ofWindow: window as! NewBackend.Window, to: hidden)
            }
            setStatusBar(backend: backend)
        }

        if let backend = backend as? any BackendFeatures.WindowBehaviors {
            func setBehaviors<NewBackend: BackendFeatures.WindowBehaviors>(backend: NewBackend) {
                backend.setBehaviors(
                    ofWindow: window as! NewBackend.Window,
                    closable: finalContentResult.preferences.windowDismissBehavior?
                        .isEnabled ?? true,
                    minimizable: finalContentResult.preferences.preferredWindowMinimizeBehavior?
                        .isEnabled ?? true,
                    resizable: finalContentResult.preferences.windowResizeBehavior?
                        .isEnabled ?? true
                )
            }
            setBehaviors(backend: backend)
        }

        // Generally just used to update the window color scheme
        backend.updateWindow(window, environment: environment)

        // The icon goes on before the first show, so the window never appears
        // with the default one, and again only when the scene's icon changes.
        // 圖示在第一次顯示之前設定，視窗才不會先以預設圖示出現；之後只在 scene 的圖示改變時再設定。
        if environment.windowIcon != appliedWindowIcon {
            if let iconBackend = backend as? any BackendFeatures.WindowIcons {
                func setIcon<NewBackend: BackendFeatures.WindowIcons>(backend: NewBackend) {
                    backend.setIcon(ofWindow: window as! NewBackend.Window, to: environment.windowIcon)
                }
                setIcon(backend: iconBackend)
            } else if environment.windowIcon != nil && !reportedUnsupportedWindowIcon {
                reportedUnsupportedWindowIcon = true
                logger.warning(
                    "windowIcon is not supported by \(String(describing: Backend.self)) yet; the window keeps the default icon"
                )
            }
            appliedWindowIcon = environment.windowIcon
        }

        // Delay committing the view graph so that the View.inspectWindow(_:)
        // modifiers can be used to overwrite certain SwiftCrossUI behaviors
        viewGraph.commit()

        // Only when the keyboard or the focus moved, so that content the user has
        // scrolled away while typing stays where they put it.
        // 只在鍵盤或焦點改變時，讓使用者在輸入期間捲開的內容留在原處。
        if keyboard.isVisible, revealsAfterUpdate {
            scheduleReveal(backend: backend)
        }
        revealsAfterUpdate = false

        if isFirstUpdate {
            // Cleared before showing, not after. Showing can resize the window
            // synchronously -- AppKit constrains a frame larger than the screen
            // inside makeKeyAndOrderFront -- and the resize handler updates again;
            // with the flag still set that update showed the window again, and P103
            // recursed through windowWillResize until it ran out of memory, its
            // window never on screen (2026-10-19).
            // 在顯示之前清除，而不是之後。顯示可能同步調整視窗尺寸——AppKit 會在 makeKeyAndOrderFront 裡把比螢幕大的
            // frame 縮進螢幕——而 resize handler 會再更新一次;旗標還沒清掉時，那次更新又顯示視窗一次,P103 因此在
            // windowWillResize 裡一路遞迴到記憶體耗盡，視窗從未出現在螢幕上(2026-10-19)。
            isFirstUpdate = false
            backend.show(window: window)
        }

        // Apply after the first show, not before it. GTK's platform handle does
        // not exist until the window is realized, so applying before show and
        // remembering it as applied could silently drop an initial `.floating`
        // request. Keep reasserting `.floating`, because a
        // backend resize may replace the platform window and lose topmost
        // state. Do not reassert unchanged `.automatic` or `.normal`: on
        // Windows those can map to `HWND_NOTOPMOST`, which undoes the temporary
        // topmost pin used by `-actionfile` replays.
        if let levelBackend = backend as? any BackendFeatures.WindowLevels {
            func setLevel<NewBackend: BackendFeatures.WindowLevels>(backend: NewBackend) {
                var level = environment.windowLevel
                if !backend.supportedWindowLevels.contains(level) {
                    warnAboutWindowLevelOnce(level, backend: NewBackend.self)
                    level = .normal
                }

                let shouldApply =
                    environment.windowLevel != lastRequestedWindowLevel
                    || level == .floating

                guard shouldApply else { return }
                backend.setLevel(ofWindow: window as! NewBackend.Window, to: level)
                lastRequestedWindowLevel = environment.windowLevel
            }
            setLevel(backend: levelBackend)
        } else if environment.windowLevel != .automatic {
            warnAboutWindowLevelOnce(environment.windowLevel, backend: Backend.self)
        }
    }

    func activate<Backend: BaseAppBackend>(backend: Backend) {
        guard let window = window as? Backend.Window else {
            fatalError("Scene updated with a backend incompatible with the window it was given")
        }

        backend.activate(window: window)
    }

    private func updateEnvironment<Backend: BaseAppBackend>(
        _ environment: inout EnvironmentValues,
        viewLayoutResult: ViewLayoutResult,
        outerColorScheme: ColorScheme,
        backend: Backend
    ) {
        preferredColorScheme = viewLayoutResult.preferences.preferredColorScheme

        // Update environment with preferred color scheme if provided
        if let preferredColorScheme, backend.canOverrideWindowColorScheme {
            environment.colorScheme = preferredColorScheme
        } else {
            // If the preferred color scheme just changed to nil, then we must
            // reset the environment's color scheme to the outer color scheme
            // provided by a higher scene or the system.
            environment.colorScheme = outerColorScheme
        }
    }
}

// MARK: The on-screen keyboard / 螢幕鍵盤

extension WindowReference {
    private func installKeyboardAvoidance<
        KeyboardBackend: BackendFeatures.KeyboardAvoidance,
        LayoutBackend: BaseAppBackend
    >(_ keyboardBackend: KeyboardBackend, layoutBackend: LayoutBackend) {
        let window = window as! KeyboardBackend.Window
        keyboardBackend.setKeyboardChangeHandler(ofWindow: window) { [weak self] in
            guard let self, !self.isFirstUpdate else { return }
            self.cachedWindowSize = nil
            self.revealsAfterUpdate = true
            self.update(nil, backend: layoutBackend, environment: self.parentEnvironment)
        }
        KeyboardInspection.readers.append { [weak self] in
            guard let self, let window = self.window as? KeyboardBackend.Window,
                let state = keyboardBackend.focusedTextInputState(inWindow: window)
            else { return nil }
            return (keyboardBackend.keyboardSafeArea(ofWindow: window), state)
        }
    }

    private func keyboardSafeArea<Backend: BaseAppBackend>(backend: Backend) -> KeyboardSafeArea {
        @MainActor
        func ask<B: BackendFeatures.KeyboardAvoidance>(_ backend: B) -> KeyboardSafeArea {
            backend.keyboardSafeArea(ofWindow: window as! B.Window)
        }
        guard let backend = backend as? any BackendFeatures.KeyboardAvoidance else { return .none }
        return ask(backend)
    }

    /// Where the visible content ends, in the coordinates of ``BackendFeatures/WidgetGeometry``.
    /// 可見內容的終點，以 ``BackendFeatures/WidgetGeometry`` 的座標表示。
    private func visibleBottomInWindow<Backend: BaseAppBackend>(backend: Backend) -> Int? {
        GeometryReader<EmptyView>.originInWindow(
            of: containerWidget.into() as Backend.Widget,
            backend: backend
        ).map { $0.y + visibleHeight }
    }

    /// Brings the focused text input into view once this update's layout is in place.
    /// 在這次更新的排版就位之後，把取得焦點的文字輸入帶入可見範圍。
    private func scheduleReveal<Backend: BaseAppBackend>(backend: Backend) {
        guard !hasScheduledReveal,
            let keyboardBackend = backend as? any BackendFeatures.KeyboardAvoidance
        else { return }
        hasScheduledReveal = true
        backend.runInMainThread { [weak self] in
            self?.hasScheduledReveal = false
            self?.reveal(keyboardBackend, layoutBackend: backend)
        }
    }

    private func reveal<
        KeyboardBackend: BackendFeatures.KeyboardAvoidance,
        LayoutBackend: BaseAppBackend
    >(_ keyboardBackend: KeyboardBackend, layoutBackend: LayoutBackend) {
        let window = window as! KeyboardBackend.Window
        let rise = keyboardBackend.revealFocusedTextInput(inWindow: window)
        let pan = rise.map { max(keyboardPan + $0, 0) } ?? 0
        guard pan != keyboardPan else { return }
        keyboardPan = pan
        layoutBackend.setPosition(
            ofChildAt: 0,
            in: containerWidget.into(),
            to: contentPosition &- SIMD2(0, pan)
        )
    }
}

extension WindowReference: ModelObserver {
    /// A model property the scene's content read changed: update the window.
    /// 場景內容讀過的模型屬性改變了：更新視窗。
    func viewModelDidChange<Backend: BaseAppBackend>(backend: Backend) {
        update(scene, backend: backend, environment: parentEnvironment)
    }
}
