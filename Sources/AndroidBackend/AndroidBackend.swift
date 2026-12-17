import Android
import DebugFeatures
import Foundation
import InputEvent
@_spi(Backends) import SwiftCrossUI
import AndroidKit
import AndroidGraphics
import AndroidBackendShim
import Mutex
import DequeModule

// Many force tries are required for the Android backend but we don't really want them
// anywhere else so just disable the lint rule at a file level.
// swiftlint:disable force_try

func log(_ message: String) {
    android_log(Int32(ANDROID_LOG_DEBUG.rawValue), "swift", message)
}

/// A valid AndroidBackend shim must call this to begin execution of the app.
/// Once initial setup and rendering is done, this function returns control
/// back to the JVM (by returning).
@MainActor
@_cdecl("AndroidBackend_entrypoint")
public func entrypoint(_ env: UnsafeMutablePointer<JNIEnv?>, _ object: jobject) {
    AndroidBackend.env = env
    // Measurement hooks for perf-compare.yml (AndroidBackendShim/perf.c). The JNI call
    // counter exists only in SCUI_JNI_COUNT=1 builds and does nothing otherwise; the
    // first-frame line is logged when the debug features are compiled in (SCUI_DEBUG).
    // perf-compare.yml 的量測掛鉤(AndroidBackendShim/perf.c)。JNI 呼叫計數器只存在於 SCUI_JNI_COUNT=1 的建置，
    // 其他建置中什麼都不做;第一幀那一行在編入 debug 功能(SCUI_DEBUG)時才記錄。
    android_jni_count_install(UnsafeMutableRawPointer(env))
    if DebugFeatures.isCompiledIn {
        android_perf_entrypoint_begin()
    }

    let holder = JavaObjectHolder(object: object, environment: env)
    AndroidBackend.activity = Activity(javaHolder: holder)
    // The app's name for everything that reads processName -- a window's default
    // title, the app menu, an app's own text. The process here is app_process64, the
    // zygote's executable, so P92 listed "Hide app_process64" while its menu read P92
    // (2026-10-21). The application's label is the name the launcher shows.
    // 讓所有讀 processName 的地方——視窗的預設標題、app 選單、app 自己的文字——拿到 app 的名稱。這裡的行程是
    // zygote 的執行檔 app_process64,所以 P92 列出「Hide app_process64」,選單卻寫 P92(2026-10-21)。
    // application 的 label 才是啟動器顯示的名稱。
    if let label = AndroidBackend.activity.getApplicationInfo()?
        .loadLabel(AndroidBackend.activity.getPackageManager())?.toString(), !label.isEmpty
    {
        ProcessInfo.processInfo.processName = label
    }
    // Every MainActivity.onCreate lands here and runs the app again, so its
    // first window belongs in THIS activity. The flag is a static and outlived
    // the previous run: when the system recreated the activity -- a theme
    // overlay applied shortly after boot does, and configChanges cannot cover
    // an assets change -- the rerun's main window took a token, opened as a
    // ScuiWindowActivity beside a blank MainActivity, and P83 showed an empty
    // screen (API 36 emulator, 2026-10-09; reproduced by toggling
    // `cmd overlay enable com.android.internal.display.cutout.emulation.corner`).
    // 每次 MainActivity.onCreate 都會來到這裡、重新執行 app,所以它的第一個視窗屬於**這個** activity。
    // 這個旗標是 static,活過了上一次執行：系統重建 activity 時(開機後不久套用主題覆蓋層就會，而 configChanges
    // 涵蓋不了 assets 變更),重跑的主視窗拿到 token,變成空白 MainActivity 旁的 ScuiWindowActivity,P83 一片空白。
    AndroidBackend.didCreateMainWindow = false
    // The same for every static that holds the previous activity's state: the
    // configuration listener was installed on the old activity, so the rerun
    // must install one on this one; the measuring TextView, the scroll hosts and
    // the windows belong to the old activity's views.
    // 所有保存上一個 activity 狀態的 static 都一樣：設定變更監聽器裝在舊的 activity 上，所以重跑時必須在這一個上
    // 再裝一個;量測用的 TextView、各個 scroll host 與各個視窗都屬於舊 activity 的 view。
    AndroidBackend.didInstallConfigurationListener = false
    AndroidBackend.measuringTextView = nil
    AndroidBackend.scrollHosts = []
    AndroidBackend.windows = []

    // Source: https://phatbl.at/2019/01/08/intercepting-stdout-in-swift.html
    func makeMessageHandler(priority: UInt32) -> @Sendable (FileHandle) -> Void {
        @Sendable
        nonisolated func forward(_ fileHandle: FileHandle) {
            let data = fileHandle.availableData
            guard let string = String(data: data, encoding: .utf8) else {
                return
            }

            android_log(
                Int32(priority),
                "Swift",
                string
            )
        }
        return forward
    }

    AndroidBackend.stdoutPipe.fileHandleForReading.readabilityHandler =
        makeMessageHandler(priority: ANDROID_LOG_INFO.rawValue)

    AndroidBackend.stderrPipe.fileHandleForReading.readabilityHandler =
        makeMessageHandler(priority: ANDROID_LOG_ERROR.rawValue)

    dup2(
        AndroidBackend.stdoutPipe.fileHandleForWriting.fileDescriptor,
        FileHandle.standardOutput.fileDescriptor
    )

    dup2(
        AndroidBackend.stderrPipe.fileHandleForWriting.fileDescriptor,
        FileHandle.standardError.fileDescriptor
    )

    // Line-buffered stdout, or `print` reaches logcat only in 4 KB instalments
    // -- and an app ended with `am force-stop` never flushes. Done in
    // `AndroidBackendShim`: `stdout` and `stderr` are mutable C globals and
    // Swift 6 refuses to reference one. The full reasoning is in `impl.c`.
    // 設為行緩衝，否則 `print` 只會以 4 KB 為單位分批抵達 logcat——而以 `am force-stop` 終結的 app
    // 永遠不會沖出緩衝。在 `AndroidBackendShim` 中完成:`stdout` 與 `stderr` 是可變的 C 全域變數,
    // 而 Swift 6 拒絕引用其中任何一個。完整的推理寫在 `impl.c` 裡。
    android_configure_stdio()

    // Arguments from the launching intent rather than none at all: everything
    // downstream reads `CommandLine.arguments`, so without them `--debug` and
    // `-actionfile` never arrive on Android. See `AndroidBackend+Arguments.swift`.
    //
    // 引數取自啟動它的 intent，而非完全沒有引數：下游的一切都讀取 `CommandLine.arguments`，
    // 少了它們，`--debug` 與 `-actionfile` 在 Android 上永遠送不到。詳見 `AndroidBackend+Arguments.swift`。
    // Registered before `main`, so a replay scheduled by the first window has a
    // synthesiser to find. See `AndroidSynthesiser`.
    // 在 `main` 之前註冊，使「由第一個視窗排定的重放」找得到 synthesiser。詳見 `AndroidSynthesiser`。
    SynthesiserRegistry.register { layoutScale in
        AndroidSynthesiser(layoutScale: layoutScale)
    }

    let arguments = AndroidLaunchArguments.read(from: AndroidBackend.activity)
    AndroidLaunchArguments.withArgv(arguments) { argc, argv in
        main(argc, argv)
    }
    if DebugFeatures.isCompiledIn {
        android_perf_entrypoint_returned(UnsafeMutableRawPointer(env))
    }
}

extension App {
    public typealias Backend = AndroidBackend

    public var backend: AndroidBackend {
        AndroidBackend()
    }
}

/// These two are written out rather than declared with `@Entry`, and the public
/// surface is identical either way.
///
/// **`@Entry` emits `static let defaultValue`, and under Swift 6 an immutable
/// global of a NON-SENDABLE type is still an error** -- `Activity` is a Java
/// object handle and `UnsafeMutablePointer<JNIEnv?>` is a pointer, so neither
/// can be `Sendable`. Teaching the macro to add `nonisolated(unsafe)` was the
/// obvious move and is the wrong one: it would silence the same diagnostic for
/// every entry in the package, including the ones where it is reporting a real
/// problem. The exception belongs where the exception is.
///
/// **Why the assertion is true here.** Both are set once, from
/// `AndroidBackend`'s own start-up on the Android main thread, before any view
/// exists to read them, and never written again. The JNI environment pointer is
/// thread-local by JNI's own rules, which is why nothing else may pick it up
/// and carry it elsewhere -- that restriction predates this annotation and is
/// not created by it.
///
/// 這兩個是手寫的、而不是用 `@Entry` 宣告的;兩種寫法的公開介面完全相同。
///
/// **`@Entry` 產生的是 `static let defaultValue`,而在 Swift 6 底下,一個「非 Sendable 型別」的
/// 不可變全域仍然是錯誤**——`Activity` 是一個 Java 物件 handle,`UnsafeMutablePointer<JNIEnv?>` 是
/// 一個指標,兩者都不可能是 `Sendable`。「教那個 macro 加上 `nonisolated(unsafe)`」是最直覺的做法,
/// 而它是錯的:那會讓整個套件裡**每一個** entry 的同一個診斷都被消音,包括那些它確實在回報真問題的
/// 地方。例外應該待在例外所在之處。
///
/// **為何這個斷言在此處為真。** 兩者都只被設定一次,由 `AndroidBackend` 自己的啟動流程在 Android
/// 主執行緒上設定,時點早於任何 view 存在而能讀它們,之後不再被寫入。那個 JNI environment 指標依
/// JNI 自身的規則就是 thread-local 的,這正是「別的東西不得撿走它並帶到他處」的原因——那個限制早於
/// 這個標註存在,不是它造成的。
private struct __Key_androidActivity: EnvironmentKey {
    // `Value` written out rather than inferred: an implicitly-unwrapped
    // `Activity!` is `Optional<Activity>` wearing different sugar, and the
    // inference through it does not reach the associated type.
    // `Value` 明寫而非交由推論:一個隱式解包的 `Activity!` 只是 `Optional<Activity>` 換了一層語法糖,
    // 而穿過它的推論到不了那個 associated type。
    typealias Value = AndroidKit.Activity?
    nonisolated(unsafe) static let defaultValue: AndroidKit.Activity? = nil
}

private struct __Key_jniEnv: EnvironmentKey {
    nonisolated(unsafe) static let defaultValue: UnsafeMutablePointer<JNIEnv?>? = nil
}

extension EnvironmentValues {
    public var androidActivity: AndroidKit.Activity! {
        get { self[__Key_androidActivity.self] }
        set { self[__Key_androidActivity.self] = newValue }
    }

    public var jniEnv: UnsafeMutablePointer<JNIEnv?>? {
        get { self[__Key_jniEnv.self] }
        set { self[__Key_jniEnv.self] = newValue }
    }
}

public final class AndroidBackend: BaseAppBackend {
    /// One SwiftCrossUI window. The first is the activity the app started in;
    /// each later one has a `token` and becomes a `ScuiWindowActivity` of its
    /// own when shown (Kotlin/ScuiWindowActivity.kt).
    /// 一個 SwiftCrossUI 視窗。第一個是 app 啟動時的 activity;之後的每一個都有 `token`,顯示時成為自己的
    /// `ScuiWindowActivity`(Kotlin/ScuiWindowActivity.kt)。
    public final class Window {
        var content: Widget?
        /// `nil` for the first window. 第一個視窗為 `nil`。
        let token: String?
        /// The stack `setChild` built: toolbar rows go here. `setChild` 建的 stack:工具列在這裡。
        var rootStack: AndroidKit.LinearLayout?
        var title = ""
        var closeHandler: (() -> Void)?
        var resizeHandler: ((SIMD2<Int>) -> Void)?
        var environmentChangeHandler: (@MainActor () -> Void)?
        var isOpen = false
        /// What a later window's activity takes as its content. 之後的視窗的 activity 所採用的內容。
        var contentRoot: AndroidKit.View?
        /// The size the app asked for (`.defaultSize`), and the root scroll host
        /// whose mode decides whether it is used -- see `size(ofWindow:)`.
        /// App 要求的尺寸(`.defaultSize`),以及其模式決定是否採用它的 root scroll host——見 `size(ofWindow:)`。
        var defaultSize: SIMD2<Int>?
        var scrollHost: RootScrollHost?
        /// The limits `setSizeLimits` gave and the size `setSize` asked for before
        /// the window opened: a later window's launch bounds (see `show`).
        /// `setSizeLimits` 給的限制，以及視窗開啟前 `setSize` 要求的尺寸：後續視窗的啟動邊界(見 `show`)。
        var minimumSize: SIMD2<Int>?
        var maximumSize: SIMD2<Int>?
        var requestedSize: SIMD2<Int>?

        init(token: String?) {
            self.token = token
        }
    }

    public typealias Widget = AndroidKit.View

    /// The frame clock's handler; the clock itself is in AndroidBackendShim.
    /// frame clock 的 handler;時鐘本身在 AndroidBackendShim 裡。
    @MainActor static var currentFrameClockHandler: (@MainActor (Double) -> Void)?

    static let stdoutPipe = Pipe()
    static let stderrPipe = Pipe()

    // A placeholder, like `deviceClass` below, and it has to agree with that
    // one: the real list is chosen in `computeRootEnvironment`, and until then
    // this is what a caller sees. `deviceClass` places itself at `.phone`, so
    // this holds the phone list; a read that happens while this value is still
    // the placeholder would otherwise trip `DatePickerStyleModifier`'s
    // assertion (P41).
    //
    // 一個佔位值，與下方的 `deviceClass` 相同，而且必須與它一致：真正的清單是在
    // `computeRootEnvironment` 中選定的，在那之前呼叫端看到的就是這個值。`deviceClass` 把自己置於
    // `.phone`，因此此處持有的是 phone 的清單；否則一次發生在本值仍是佔位值時的讀取，會觸發
    // `DatePickerStyleModifier` 的 assert(P41)。
    // Computed in `init()` rather than left constant: `.floating` needs an
    // overlay permission the user grants in Settings, and a list that claimed
    // it on a device where they said no would be a promise this backend cannot
    // keep. `EnvironmentValues` captures the list once and before
    // `computeRootEnvironment`, which is why `init()` and not there.
    //
    // 在 `init()` 中計算，而非保持為常數：`.floating` 需要一項由使用者在「設定」中授予的 overlay
    // 權限，而在使用者拒絕的裝置上仍宣稱擁有它的清單，會是這個 backend 兌現不了的承諾。
    // `EnvironmentValues` 只擷取該清單一次，且早於 `computeRootEnvironment`，這正是它放在 `init()`
    // 而不放在那裡的原因。
    let _supportedWindowLevels = Mutex<[WindowLevel]>([.automatic, .normal])

    private let _supportedDatePickerStyles = Mutex<[BackendDatePickerStyle]>(
        [.automatic, .compact, .graphical, .wheel]
    )

    public nonisolated var supportedDatePickerStyles: [BackendDatePickerStyle] {
        _supportedDatePickerStyles.withLock { copy $0 }
    }

    // .phone is a placeholder value -- the real value is set in `computeRootEnvironment`.
    public private(set) var deviceClass = DeviceClass.phone

    public let defaultPaddingAmount = 10
    // True: a window after the first is an activity of its own
    // (ScuiWindowActivity.kt) -- a separate task in Recents on a phone, beside
    // the first in split screen on a tablet.
    // 為 true:第一個之後的視窗是自己的 activity(ScuiWindowActivity.kt)——在手機上是「最近使用」
    // 中的獨立工作，在平板上可在分割畫面中並排。
    public let supportsMultipleWindows = true
    // True, and false would not be a statement about Android.
    // `WindowReference` reads this flag before it does anything: false makes it
    // discard `preferredColorScheme` entirely, so `.colorScheme(.dark)` would be
    // accepted by the API, recorded by the app and then dropped upstream of
    // every line of this backend (P15's status line would read "Requested: dark
    // Resolved: light").
    //
    // `resolveAdaptiveColor` switches on `environment.colorScheme`
    // (AndroidBackend+Colors.swift) and so do the sheets; what the flag needs
    // beside it is a window background -- see `updateWindow`.
    //
    // 為 true,而 false 並不會是對 Android 的陳述。`WindowReference` 會在做任何事之前先讀這個旗標：
    // false 會讓它把 `preferredColorScheme` 整個丟棄，於是 `.colorScheme(.dark)` 會被 API 接受、被 app
    // 記錄，然後在抵達本 backend 的任何一行程式碼之前就被丟掉(P15 的狀態列會寫著
    // 「Requested: dark   Resolved: light」)。
    //
    // `resolveAdaptiveColor` 會對 `environment.colorScheme` 做 switch(AndroidBackend+Colors.swift),
    // sheet 也是；這個旗標旁邊還需要的，是與之相配的視窗背景——見 `updateWindow`。
    public let canOverrideWindowColorScheme = true
    public let restoresWindowFrames = false

    static var fileDialogCallback: (([Foundation.URL]) -> Void)?
    static var folderDialogCallback: ((Foundation.URL?) -> Void)?
    /// The content:// URI the save dialog created, or nil when it was cancelled.
    static var saveDialogCallback: ((String?) -> Void)?
    /// The one window's close handler; see `close(window:)`.
    static var closeHandler: (() -> Void)?
    /// Whether the first window -- the launch activity's -- has been created.
    /// 第一個視窗(啟動 activity 的那個)是否已建立。
    nonisolated(unsafe) static var didCreateMainWindow = false

    /// A reference used to keep the tickler alive.
    var tickler: MainRunLoopTickler?

    /// The JNI environment pointer. Set by ``entrypoint``.
    static var env: UnsafeMutablePointer<JNIEnv?>!
    /// The main activity. Set by ``entrypoint``.
    static var activity: Activity!

    /// The vertical LinearLayout that is the window's content view.
    ///
    /// `setChild(ofWindow:to:)` builds it; `setToolbar(ofWindow:to:)` is the
    /// only other thing that touches it. Held here rather than on `Window`
    /// because it is the Activity's content view and there is one Activity.
    ///
    /// 那個作為視窗 content view 的垂直 LinearLayout。
    ///
    /// 由 `setChild(ofWindow:to:)` 建立;唯一另一個會碰它的是 `setToolbar(ofWindow:to:)`。放在此處
    /// 而非 `Window` 上,因為它是該 Activity 的 content view,而 Activity 只有一個。
    nonisolated(unsafe) static var rootStack: AndroidKit.LinearLayout?

    /// The same view as ``rootStack``, kept at its own type so `setApplicationMenu` can hand it
    /// the shortcut table without casting back.
    /// 與 ``rootStack`` 是同一個 view,以它自己的型別另存一份,好讓 `setApplicationMenu` 不必再轉型
    /// 就能把快捷鍵表交給它。
    nonisolated(unsafe) static var shortcutHost: ShortcutHostLayout?

    /// The app-menu shortcut listener, kept so the content view can be given it whichever order
    /// the two arrive in.
    ///
    /// `setApplicationMenu` and the window's content view are created by different passes and
    /// neither is reliably first: on the opening pass the menu is set before there is a content
    /// view, and on a later rebuild the content view is already there. Storing it means both
    /// orders end with the same thing attached, instead of one of them silently ending with none.
    ///
    /// app 選單的快捷鍵 listener,存起來,好讓 content view 不論兩者以哪個順序抵達都能拿到它。
    ///
    /// `setApplicationMenu` 與視窗的 content view 是由不同的階段建立的,而兩者都不保證先到:
    /// 開場那一輪是「選單先設、還沒有 content view」,而之後的重建則是 content view 已經在了。
    /// 存起來,兩種順序就都以「同一個東西被掛上」收尾,而不是其中一種靜默地什麼都沒掛。
    nonisolated(unsafe) static var applicationShortcutListener: SwiftUnhandledKeyListener?

    var helpers: AndroidBackendHelpers

    static let maxLocaleCacheSize = 25
    var localeCache = Deque<(Foundation.Locale, AndroidKit.Locale)>()

    public init() {
        helpers = AndroidBackendHelpers(environment: Self.env)

        // Before anything reads `supportedDatePickerStyles`. See the note on
        // `resolveDeviceClass`.
        // 在任何東西讀取 `supportedDatePickerStyles` 之前。見 `resolveDeviceClass` 的說明。
        resolveDeviceClass()

        _supportedWindowLevels.withLock { levels in
            levels =
                helpers.canFloat(Self.activity)
                    ? [.automatic, .normal, .floating]
                    : [.automatic, .normal]
        }

        let fragmentActivity = Self.activity.as(FragmentActivity.self)!

        let filesCallback = FilesActivityCallback(environment: Self.env)
        let filesAction = SwiftAction(environment: Self.env) {
            let urls = filesCallback.getUrlStrings()
            // A string Foundation cannot parse is logged and left out, not fatal:
            // one odd URI from a document provider must not end the app.
            // Foundation 解析不了的字串會被記錄並略過，而不是中止：文件提供者給的一個怪 URI 不該結束 app。
            AndroidBackend.fileDialogCallback?(urls.compactMap {
                guard let url = Foundation.URL(string: $0) else {
                    log("file dialog: could not convert Uri to Foundation.URL, skipped: \($0)")
                    return nil
                }
                return url
            })
            AndroidBackend.fileDialogCallback = nil
        }
        filesCallback.setAction(filesAction)

        let folderCallback = FolderActivityCallback(environment: Self.env)
        let folderAction = SwiftAction(environment: Self.env) {
            let url = folderCallback.getUrlString()?.toString()
            // As above; the handler gets nil, the same as a cancelled dialog.
            // 同上;handler 收到 nil,與取消對話框相同。
            AndroidBackend.folderDialogCallback?(url.flatMap {
                guard let url = Foundation.URL(string: $0) else {
                    log("folder dialog: could not convert Uri to Foundation.URL: \($0)")
                    return nil
                }
                return url
            })
            AndroidBackend.folderDialogCallback = nil
        }
        folderCallback.setAction(folderAction)

        helpers.registerActivityResults(fragmentActivity, filesCallback, folderCallback)

        let saveCallback = FolderActivityCallback(environment: Self.env)
        let saveAction = SwiftAction(environment: Self.env) {
            let uri = saveCallback.getUrlString()?.toString()
            AndroidBackend.saveDialogCallback?(uri)
            AndroidBackend.saveDialogCallback = nil
        }
        saveCallback.setAction(saveAction)
        helpers.registerSaveResult(fragmentActivity, saveCallback)

        // The generic launchers (SwiftActivityResults.kt), registered at the same point as the
        // three above: registerForActivityResult is refused once the activity has started.
        // 通用的 launcher(SwiftActivityResults.kt),與上面三個在同一時間點註冊:activity 啟動後
        // registerForActivityResult 就會被拒絕。
        try! JavaClass<SwiftActivityResults>(environment: Self.env).register(fragmentActivity)
    }

    public convenience init(delegate: any ActivityDelegate) {
        self.init()

        let delegateObject = SwiftObject(delegate, environment: Self.env)
        let castedActivity = Self.activity.as(FragmentActivity.self)!

        // ActivityListener.init connects it to the Activity, which keeps it alive without Swift
        // needing to keep any references to it.
        _ = ActivityListener(castedActivity, delegateObject, environment: Self.env)

        delegate.onCreate(of: castedActivity, env: Self.env)
    }

    public func runMainLoop(
        _ callback: @escaping @MainActor () -> Void
    ) {
        // Main-queue work runs when it is enqueued, not at the tickler's next
        // 50 ms tick -- see `android_attach_main_queue_to_looper` in
        // AndroidBackendShim. The tickler stays: Foundation `Timer`s on
        // RunLoop.main still need the run loop itself to be run.
        // 主佇列的工作在被排入時就執行，而不是等 tickler 下一次 50 ms 的 tick——見
        // AndroidBackendShim 的 `android_attach_main_queue_to_looper`。tickler 保留:RunLoop.main
        // 上的 Foundation `Timer` 仍需要 run loop 本身被執行。
        let attached = android_attach_main_queue_to_looper()
        if attached != 0 {
            logger.warning(
                "main dispatch queue not attached to the Looper; main-actor work waits for the 50 ms tick",
                metadata: ["status": "\(attached)"]
            )
        }

        let tickler = MainRunLoopTickler(environment: Self.env)
        tickler.start()
        self.tickler = tickler

        // We just fall through to return control to Java when we're done
        // setting up the initial view hierarchy.
        callback()
    }

    public func createWindow(withDefaultSize defaultSize: SIMD2<Int>?, id: String) -> Window {
        // The first window is the activity the app started in; every later one
        // gets a token and its own activity when shown.
        // 第一個視窗是 app 啟動時的 activity;之後每一個都拿到 token,顯示時有自己的 activity。
        defer { Self.didCreateMainWindow = true }
        let window = Window(token: Self.didCreateMainWindow ? UUID().uuidString : nil)
        window.defaultSize = defaultSize
        return window
    }

    public func updateWindow(_ window: Window, environment: EnvironmentValues) {
        // The same hook AppKitBackend uses for `window.appearance` and
        // GtkBackend for its theme override: the one place a backend is handed
        // the environment for a window rather than for a widget. See
        // `canOverrideWindowColorScheme` above for why the flag has to be true
        // for anything to reach here, and `setWindowBackground` in AndroidBackendHelpers.kt for
        // which colour and why it is not a literal.
        //
        // 與 AppKitBackend 用來設定 `window.appearance`、GtkBackend 用來覆寫主題的是同一個 hook：
        // 那是 backend 唯一一處拿到「某個視窗的」environment 而非「某個 widget 的」environment。
        // 為何那個旗標必須為 true 才會有東西抵達這裡，見上方的 `canOverrideWindowColorScheme`；至於用哪個顏色、
        // 以及為何不用字面值，見 AndroidBackendHelpers.kt 的 `setWindowBackground`。
        if let activity = activity(of: window) {
            helpers.setWindowBackground(activity, environment.colorScheme == .dark)
            window.scrollHost?.setChromeDark(environment.colorScheme == .dark)
        }
        updateInsets(ofWindow: window)
    }

    public func setSizeLimits(
        ofWindow window: Window,
        minimum: SIMD2<Int>,
        maximum: SIMD2<Int>?
    ) {
        // Kept for a later window's launch bounds (see `show`), which the system
        // honours in free-form mode. A window already open has no runtime limit
        // to set: the only minimum Android knows is the manifest's
        // `<layout android:minWidth android:minHeight>`, read when the activity
        // starts. The framework already lays content out at no less than the
        // minimum, and the root scroll host scrolls what does not fit.
        // 保存下來，給後續視窗的啟動邊界用(見 `show`),系統在自由視窗模式下會採用。已開啟的視窗沒有可在執行期設定的限制：
        // Android 唯一知道的最小尺寸是 manifest 的 `<layout android:minWidth android:minHeight>`,在 activity 啟動時讀取。
        // 框架本來就不會以小於最小尺寸的大小排版內容，放不下的部分由 root scroll host 捲動。
        window.minimumSize = minimum
        window.maximumSize = maximum
    }

    public func setTitle(ofWindow window: Window, to title: String) {
        // The window's title, not `.navigationTitle` (that is a row in the
        // root stack, AndroidBackend+Toolbar.swift): the activity title and the
        // Recents label, which is where an Android user sees a window's title.
        // 視窗的標題，不是 `.navigationTitle`(那是 root stack 中的一列，見 AndroidBackend+Toolbar.swift):
        // 也就是 activity 標題與「最近使用」中的標籤——Android 使用者看到視窗標題的地方。
        window.title = title
        if let token = window.token {
            helpers.setTitleOfWindow(token, title)
        } else {
            helpers.setWindowTitle(Self.activity, title)
        }
    }

    public func setChild(ofWindow window: Window, to child: Widget) {
        let container = createContainer()
        insert(child, into: container, at: 0)

        // Hosted in a scroll view rather than set as the content view directly.
        // See `AndroidRootScrollHost` for what this is for and for the
        // measurement behind it.
        // 放進捲動視圖中，而不是直接設為 content view。此舉的用途與其背後的量測，見
        // `AndroidRootScrollHost`。
        //
        // `allowsRootScrollControl`, not `isEnabled`. `isEnabled` also requires
        // `--debug` on the command line, and it is the same distinction
        // UIKitBackend draws: this flag does not switch diagnostics on, it makes
        // an existing piece of interface visible, and a release build is exactly
        // where you cannot rebuild to see it.
        //
        // 使用 `allowsRootScrollControl` 而非 `isEnabled`。`isEnabled` 還要求命令列上有 `--debug`，
        // 而此處的區別與 UIKitBackend 所劃的是同一個：這個旗標並不開啟任何診斷功能，它只是讓一個既有的
        // 介面元件變為可見；而 release 建置恰恰是「無法靠重新建置來看見它」的那種建置。
        // A vertical stack, so `.toolbar` has somewhere to put a bar without
        // overlapping the content. The scroll host takes weight 1 and the
        // toolbar, when there is one, sits above it at its natural height.
        //
        // The stack exists even with no toolbar. Building it only on demand
        // would mean replacing the content view after the window is already up,
        // and Android's `setContentView` on a live window discards the view
        // tree it replaces -- every widget the app had built would be recreated
        // the first time a `.toolbar` appeared, losing scroll position and
        // in-flight text. One always-present LinearLayout costs one view.
        //
        // 一個垂直堆疊,好讓 `.toolbar` 有地方擺放一條列而不與內容重疊。scroll host 取 weight 1,
        // 而工具列(存在時)以其自然高度位於其上。
        //
        // 即使沒有工具列,這個堆疊也一樣存在。若改為按需建立,就意味著要在視窗已經顯示之後替換
        // content view,而 Android 的 `setContentView` 在活著的視窗上會丟棄它所替換掉的整棵 view
        // 樹——app 已建好的每一個 widget 都會在第一次出現 `.toolbar` 時被重建,捲動位置與輸入到
        // 一半的文字也隨之消失。一個恆常存在的 LinearLayout 只值一個 view。
        // `ShortcutHostLayout`, not a plain `LinearLayout`, and the difference is one override.
        // It offers an unconsumed key to the app's shortcut table after the whole hierarchy has
        // declined it -- the same moment an unhandled-key listener would, one level lower, which
        // is the level an action file can reach. Its own header carries why that matters.
        // 用 `ShortcutHostLayout` 而不是一個普通的 `LinearLayout`,差別只有一個覆寫。它會在整個階層都
        // 拒絕一個按鍵之後,把它交給 app 的快捷鍵表——與 unhandled-key listener 同一個時刻,只是低一層,
        // 而那一層正是動作檔抵達得了的。為什麼這件事重要,寫在它自己的檔頭。
        let stack = ShortcutHostLayout(context: Self.activity, environment: Self.env)
        stack.setOrientation(try! JavaClass<AndroidKit.LinearLayout>().VERTICAL)
        let matchParentDimension = try! JavaClass<AndroidKit.ViewGroup.LayoutParams>().MATCH_PARENT
        stack.addView(
            AndroidRootScrollHost.wrap(
                container,
                activity: Self.activity,
                environment: Self.env,
                showModeControl: DebugFeatures.allowsRootScrollControl,
                onHost: { host in
                    window.scrollHost = host
                    Self.scrollHosts.append(host)
                    self.applyMenuButton(to: host)
                }
            ),
            AndroidKit.LinearLayout.LayoutParams(
                matchParentDimension,
                0,
                1,
                environment: Self.env
            )
            .as(AndroidKit.ViewGroup.LayoutParams.self)
        )
        window.rootStack = stack.as(AndroidKit.LinearLayout.self)
        stack.setShortcutListener(Self.applicationShortcutListener)
        window.content = container
        // The rows above the content change where the content starts; lay out again.
        // 內容上方的各列會改變內容的起點；重新排版。
        stack.setOnChromeChange(
            SwiftAction(environment: Self.env) { [weak self, weak window] in
                guard let self, let window else { return }
                self.updateInsets(ofWindow: window)
                window.resizeHandler?(self.size(ofWindow: window))
            }
        )
        // The mode control changes what size the window reports; lay out again.
        // 模式切換控制項會改變視窗回報的尺寸;重新排版。
        window.scrollHost?.setOnModeChange(
            SwiftAction(environment: Self.env) { [weak self, weak window] in
                guard let self, let window else { return }
                self.updateInsets(ofWindow: window)
                window.resizeHandler?(self.size(ofWindow: window))
            }
        )
        if window.token != nil {
            // A later window: its activity takes `stack` when `show` starts it.
            // 之後的視窗:`show` 啟動它的 activity 時，該 activity 會接手 `stack`。
            window.contentRoot = stack.as(AndroidKit.View.self)
            updateInsets(ofWindow: window)
            return
        }
        Self.activity.setContentView(stack)
        Self.rootStack = stack.as(AndroidKit.LinearLayout.self)
        Self.shortcutHost = stack
        stack.setShortcutListener(Self.applicationShortcutListener)
        window.content = container
        updateInsets(ofWindow: window)
    }

    func hasNavigationTitle(_ window: Window) -> Bool {
        guard let stack = window.rootStack ?? Self.rootStack else { return false }
        return Self.navigationTitleView(in: stack) != nil
    }

    func updateInsets(ofWindow window: Window) {
        guard let container = window.content else {
            logger.warning("Attempted to update insets of window without content")
            return
        }

        let matchParent = try! JavaClass<AndroidKit.ViewGroup.LayoutParams>().MATCH_PARENT

        let insetsActivity = activity(of: window) ?? Self.activity
        let leftInset = Int(helpers.getSafeAreaLeftInset(insetsActivity))
        // A row above the content -- title, toolbar or refresh -- carries the status-bar
        // inset in the stack; the content adds it only when it is alone there.
        // 內容上方有任何一列(標題、工具列或 refresh)時，狀態列的內縮由堆疊負責；只有內容獨自在那裡時才由內容自己加。
        let hasChrome =
            (window.rootStack ?? Self.rootStack)?.as(ShortcutHostLayout.self)?.hasTopChrome()
                ?? false
        let topInset =
            hasChrome ? 0 : Int(helpers.getSafeAreaTopInset(insetsActivity))
        let fullWindowSize = SIMD2(Int(matchParent), Int(matchParent))
        setSize(of: container, to: fullWindowSize)
        setPosition(ofChildAt: 0, in: container, to: SIMD2(leftInset, topInset))

        let safeWindowSize = size(ofWindow: window)
        let child = container.as(CustomContainer.self)!.getChildAt(0)!
        setSize(of: child, to: safeWindowSize)
    }

    public func size(ofWindow window: Window) -> SIMD2<Int> {
        // actualView lays an app out at the size it asked for, as on a desktop,
        // not at the phone's: a layout that depends on the screen width is not
        // the app's actual view, and iOS (411 dp vs 440 pt) wrapped differently
        // (2026-10-09). Test builds only -- where the mode control exists; a
        // shipped app sizes to the screen, as SwiftUI ignores defaultSize on a
        // phone. rwdView keeps the screen size and scales.
        // actualView 以 app 要求的尺寸排版，如同在桌面上，而不是以手機的尺寸：依螢幕寬度而定的版面不是 app 的實際樣子，
        // 而且 iOS(411 dp 對 440 pt)換行位置不同(2026-10-09)。只在有模式切換控制項的測試建置中;正式的 app 依螢幕
        // 排版，如同 SwiftUI 在手機上忽略 defaultSize。rwdView 維持螢幕尺寸並縮放。
        if DebugFeatures.allowsRootScrollControl,
           let defaultSize = window.defaultSize,
           (window.scrollHost?.getModeIndex() ?? 0) == 0
        {
            return SIMD2(
                defaultSize.x,
                max(defaultSize.y, Int(window.scrollHost?.getFillHeight() ?? 0))
            )
        }
        // A later window before its activity exists measures as the first: the
        // same screen, and the activity will report its own size once it runs.
        // 之後的視窗在其 activity 存在前，以第一個視窗的尺寸量測：同一個螢幕，activity 一跑起來就會回報自己的尺寸。
        let sizeActivity = activity(of: window) ?? Self.activity
        let width = Int(helpers.getSafeWindowWidth(sizeActivity))
        // Less the rows above the content -- title, toolbar, refresh -- measured at
        // this width rather than a fixed figure: the title's bar was taken as 44 and
        // a toolbar row not at all. 扣掉內容上方的各列(標題、工具列、refresh),以目前寬度量出而不是固定數字：
        // 原本標題列一律當成 44,工具列則完全沒扣。
        let chrome = (window.rootStack ?? Self.rootStack)?.as(ShortcutHostLayout.self)?
            .chromeHeightDp() ?? 0
        let height = Int(helpers.getSafeWindowHeight(sizeActivity)) - Int(chrome)
        return SIMD2(Int(width), Int(height))
    }

    /// `nil`: the activity's window is sized by the system to the screen or the
    /// split, so there is no default size to cap.
    /// `nil`:activity 的視窗由系統依螢幕或分割畫面決定大小，沒有要封頂的預設尺寸。
    public func maximumSizeOnScreen(ofWindow window: Window) -> SIMD2<Int>? {
        nil
    }

    public func isWindowProgrammaticallyResizable(_ window: Window) -> Bool {
        false
    }

    public func setSize(ofWindow window: Window, to newSize: SIMD2<Int>) {
        // A later window that has not opened takes the size as its launch bounds
        // (see `show`). An open window cannot be resized by the app: the public
        // API (android-36 stubs, read with javap on 2026-11-03) has no call that
        // resizes a task -- ActivityManager.AppTask offers finishAndRemoveTask,
        // getTaskInfo, moveToFront, setExcludeFromRecents and startActivity, and
        // ActivityOptions.setLaunchBounds applies at launch only. That is what
        // `isWindowProgrammaticallyResizable` tells the framework.
        // 尚未開啟的後續視窗把這個尺寸當成啟動邊界(見 `show`)。已開啟的視窗無法由 app 改變大小：公開 API(android-36
        // stubs,2026-11-03 以 javap 讀取)沒有任何改變工作大小的呼叫——ActivityManager.AppTask 只有 finishAndRemoveTask、
        // getTaskInfo、moveToFront、setExcludeFromRecents 與 startActivity,而 ActivityOptions.setLaunchBounds 只在啟動時
        // 有效。`isWindowProgrammaticallyResizable` 就是這樣告訴框架的。
        if window.token != nil, !window.isOpen {
            window.requestedSize = newSize
            return
        }
        log("setSize(ofWindow:): an open Android window cannot be resized by the app; left to the system")
    }

    public func setResizeHandler(
        ofWindow window: Window,
        to action: @escaping (_ newSize: SIMD2<Int>) -> Void
    ) {
        // Rotation and anything else that changes the window's size -- see
        // AndroidBackend+ConfigurationChanges.swift.
        // 旋轉與其他改變視窗大小的事——見 AndroidBackend+ConfigurationChanges.swift。
        window.resizeHandler = action
        register(window)
        installConfigurationListener()
    }

    public func show(window: Window) {
        log("Show window")

        if let token = window.token {
            guard !window.isOpen, let root = window.contentRoot else { return }
            window.isOpen = true
            // The size it asked for, within its limits, as launch bounds: honoured
            // where windows are free-form, ignored by the system elsewhere.
            // 它要求的尺寸(在其限制之內)作為啟動邊界：視窗為自由形式時會被採用，其他情況由系統忽略。
            let launchSize = (window.requestedSize ?? window.defaultSize).map { size in
                var size = size
                if let minimum = window.minimumSize { size = pointwiseMax(size, minimum) }
                if let maximum = window.maximumSize { size = pointwiseMin(size, maximum) }
                return size
            }
            helpers.openWindow(
                Self.activity,
                token,
                window.title,
                root,
                Int32(clamping: launchSize?.x ?? 0),
                Int32(clamping: launchSize?.y ?? 0),
                SwiftAction(environment: Self.env) { [weak window] in
                    guard let window else { return }
                    window.isOpen = false
                    let handler = window.closeHandler
                    window.closeHandler = nil
                    handler?()
                },
                SwiftAction(environment: Self.env) { [weak self, weak window] in
                    guard let self, let window else { return }
                    self.updateInsets(ofWindow: window)
                    window.resizeHandler?(self.size(ofWindow: window))
                }
            )
            return
        }

        #if SCUI_DEBUG
            // Only ever fires for the first window, and only when -actionfile
            // was passed. See InputEvent's ActionFileReplay. AppKitBackend and
            // WinUIBackend do the same thing in the same place.
            // 僅對第一個視窗生效，且僅在有傳入 -actionfile 時。詳見 InputEvent 的 ActionFileReplay。
            // AppKitBackend 與 WinUIBackend 在同一個位置做同一件事。
            ActionFileReplay.replayIfRequested()
        #endif
    }

    public func activate(window: Window) {
        // The window's task to the front: ActivityManager.AppTask.moveToFront,
        // which needs no permission for the app's own tasks. A later window that
        // has not started has no task yet, and `show` opens it in front anyway.
        // 把視窗的工作移到最前面:ActivityManager.AppTask.moveToFront,對 app 自己的工作不需要權限。尚未啟動的
        // 後續視窗還沒有工作，而 `show` 本來就會把它開在最前面。
        guard let activity = activity(of: window) else { return }
        if !helpers.activateWindow(activity) {
            log("activate(window:): the window's task was not found; left where it is")
        }
    }

    /// The activity a window lives in: the app's for the first window, the
    /// window's own `ScuiWindowActivity` for a later one once it has started,
    /// `nil` before that.
    /// 視窗所在的 activity:第一個視窗是 app 的 activity,之後的視窗在啟動後是它自己的 `ScuiWindowActivity`,
    /// 啟動前為 `nil`。
    /// The activity to present over for a window, or the first activity when
    /// there is none (no window given, or a later window not started yet).
    /// Sheets, alerts and file dialogs use it, so a presentation from a later
    /// window appears over that window.
    /// 為某個視窗做呈現時所用的 activity;沒有時(未指定視窗、或之後的視窗尚未啟動)用第一個 activity。sheet、alert
    /// 與檔案對話框都用它，讓來自之後視窗的呈現出現在那個視窗上。
    func presentingActivity(for window: Window?) -> Activity {
        window.flatMap { activity(of: $0) } ?? Self.activity
    }

    func activity(of window: Window) -> Activity? {
        guard let token = window.token else { return Self.activity }
        return helpers.windowActivity(token)
    }

    // `setApplicationMenu` is in `AndroidBackend+ApplicationMenus.swift`.
    // `setApplicationMenu` 位於 `AndroidBackend+ApplicationMenus.swift`。

    // `setIncomingURLHandler` is in `AndroidBackend+IncomingURLs.swift`.
    // `setIncomingURLHandler` 位於 `AndroidBackend+IncomingURLs.swift`。

    public func runInMainThread(action: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            action()
        }
    }

    /// Reads the device class and the styles that follow from it.
    ///
    /// Called from `init()` and not only from `computeRootEnvironment`, because
    /// `EnvironmentValues.init(backend:)` captures `supportedDatePickerStyles`
    /// once and runs before `computeRootEnvironment` does. An app that checks
    /// the environment before asking -- which is what P11 and P41 do -- would
    /// otherwise be handed the placeholder list.
    ///
    /// Measured 2026-09-04 on a Wear OS 5 emulator: P41 asked for `.graphical`
    /// because the environment still said it was available, and
    /// `DatePickerStyleModifier` then refused it against the real list and
    /// ended the process. The app's check and the modifier's check were reading
    /// two different answers.
    ///
    /// 讀取 device class，以及由它決定的那些樣式。
    ///
    /// 從 `init()` 呼叫，而不只是從 `computeRootEnvironment` 呼叫，因為
    /// `EnvironmentValues.init(backend:)` 只會擷取一次 `supportedDatePickerStyles`，而它的執行早於
    /// `computeRootEnvironment`。一支「先檢查 environment 再索取」的 app——P11 與 P41 都是如此
    /// ——否則拿到的會是佔位清單。
    ///
    /// 2026-09-04 於 Wear OS 5 emulator 上實測：P41 索取了 `.graphical`，因為 environment 仍說它
    /// 可用；而 `DatePickerStyleModifier` 接著依真實清單拒絕了它，並終結了行程。app 的檢查與
    /// modifier 的檢查讀到的是兩個不同的答案。
    private func resolveDeviceClass() {
        _supportedDatePickerStyles.withLock { supportedDatePickerStyles in
            switch helpers.getDeviceClass(Self.activity) {
                case 0:
                    deviceClass = .desktop
                    supportedDatePickerStyles = [.automatic, .compact, .graphical, .wheel]
                // Every style a class can draw is listed, because
                // `datePickerStyle(_:)` asserts on a style the backend does not
                // list: P41 asks for `.graphical` unconditionally and would end
                // at launch, while an app that queries
                // `supportedDatePickerStyles` first, as P11 does, would be
                // quietly downgraded instead.
                //
                // Phone and tablet include `.graphical`: every window's root
                // child is hosted in `AndroidRootScrollHost`, so content wider
                // or taller than the screen is reached by scrolling rather than
                // lost, and a 350dp calendar fits a 411dp phone window anyway.
                //
                // Watch keeps `.compact` and `.wheel` and not `.graphical`,
                // measured on a Wear OS 5 emulator: it reports 320 x 640 points
                // at density 160, so the 350dp calendar does not fit. `.wheel`
                // was verified on the same device (2026-09-04): P41 draws
                // Jul/Aug/Sep beside 23/24/25 with "2025-08-24" underneath, the
                // same as on the phone. See `WheelPickerControl` in DatePickers.swift.
                //
                // 每個 device class 畫得出的 style 都要列出，因為 `datePickerStyle(_:)` 對 backend 未列出的
                // style 會觸發 assert:P41 無條件要求 `.graphical`,會在啟動時終結；而一個像 P11 那樣先查詢
                // `supportedDatePickerStyles` 的 app,得到的則是靜默降級。
                //
                // phone 與 tablet 包含 `.graphical`:每個視窗的根子元件都寄宿於 `AndroidRootScrollHost`
                // 之中，因此比螢幕更寬或更高的內容是靠捲動抵達，而不是遺失；而且一個 350dp 的日曆在 411dp
                // 寬的手機視窗中本來就放得下。
                //
                // watch 保留 `.compact` 與 `.wheel`、不含 `.graphical`,是在 Wear OS 5 emulator 上量出來的：
                // 它回報 320 x 640 點、density 160,因此 350dp 的日曆放不下。`.wheel` 在同一台裝置上驗證過
                // (2026-09-04):P41 畫出 Jul/Aug/Sep 與 23/24/25,底下是「2025-08-24」,與手機上相同。
                // 見 DatePickers.swift 的 `WheelPickerControl`。
                case 1:
                    deviceClass = .phone
                    supportedDatePickerStyles = [.automatic, .compact, .graphical, .wheel]
                case 2:
                    deviceClass = .tablet
                    supportedDatePickerStyles = [.automatic, .compact, .graphical, .wheel]
                case 3:
                    deviceClass = .tv
                    supportedDatePickerStyles = [.automatic, .compact, .graphical, .wheel]
                case 4:
                    deviceClass = .watch
                    supportedDatePickerStyles = [.automatic, .compact, .wheel]
                case let x:
                    // Logged and left at the phone placeholder rather than fatal: a
                    // device class this backend does not know yet must not stop the
                    // app at launch. 記錄下來並維持手機的佔位值，而不是中止：本 backend 還不認識的
                    // device class 不該讓 app 在啟動時就停下。
                    log("helpers.getDeviceClass returned unexpected value \(x); treated as a phone")
                    deviceClass = .phone
                    supportedDatePickerStyles = [.automatic, .compact, .graphical, .wheel]
            }
        }
    }

}

extension AndroidBackend {
    public func computeRootEnvironment(defaultEnvironment: EnvironmentValues) -> EnvironmentValues {
        var environment = defaultEnvironment

        environment.androidActivity = Self.activity
        environment.jniEnv = Self.env
        // A switch by default, as UIKitBackend sets: the platform's on/off
        // control on both phones. The core default is `.button`, which put a
        // ToggleButton where iOS draws a UISwitch -- P10's 260-wide toggle
        // showed "Transpa" on Android and a labelled switch on iOS (2026-10-09).
        // 預設為 switch,與 UIKitBackend 的設定相同：兩種手機上平台本身的開關控制項。core 的預設是 `.button`,
        // 讓 Android 在 iOS 畫 UISwitch 的地方放了 ToggleButton——P10 那個 260 寬的開關在 Android 上只顯示「Transpa」,
        // iOS 則是帶標籤的開關(2026-10-09)。
        environment.toggleStyle = .switch

        if helpers.isNightMode(Self.activity) {
            environment.colorScheme = .dark
        } else {
            environment.colorScheme = .light
        }

        environment.isCircularScreen = Self.activity
            .getResources()
            .getConfiguration()
            .isScreenRound()

        var timeZone: Foundation.TimeZone?

        if let identifier = helpers.getTimeZoneIdentifier()?.toString() {
            timeZone = Foundation.TimeZone(identifier: identifier)
        }

        // Foundation's own default as well, not only the environment's.
        //
        // `TimeZone.current` does not find the device's zone on Android --
        // that is why these two lines exist at all. But an app does not
        // only read `environment.timeZone`: a plain `DateFormatter` with no
        // zone set uses Foundation's default, and there is no way for the
        // app to know it has to override it. Measured 2026-09-03 on an
        // emulator set to Asia/Taipei: P41 formatted 1756000000 as
        // "2025-08-23" while its own date picker, which goes through
        // `environment.timeZone`, showed 24 August. Both were reading the
        // same instant. The app was not wrong; it asked Foundation and
        // Foundation did not know.
        //
        // Assigned rather than worked around for the same reason
        // `CommandLine.arguments` is in AndroidBackend+Arguments.swift: the
        // platform does not populate something every Swift program expects
        // to be populated, the backend is the one piece of code that knows
        // the real value, and the alternative is every app carrying the
        // workaround.
        //
        // 也設定 Foundation 自己的預設值，而不只是 environment 的。
        //
        // `TimeZone.current` 在 Android 上找不到裝置的時區——那正是上面這兩行存在的原因。但一支
        // app 讀取的不只是 `environment.timeZone`：一個未設定時區的普通 `DateFormatter` 用的是
        // Foundation 的預設值，而 app 沒有任何辦法知道自己必須覆寫它。2026-09-03 於設定為
        // Asia/Taipei 的 emulator 上實測：P41 把 1756000000 格式化為「2025-08-23」，而它自己的
        // 日期選擇器（走 `environment.timeZone`）顯示的是 8 月 24 日。兩者讀的是同一個瞬間。
        // 那支 app 沒有錯；它問了 Foundation，而 Foundation 不知道。
        //
        // 選擇直接指派而非繞過，理由與 AndroidBackend+Arguments.swift 中的
        // `CommandLine.arguments` 相同：平台沒有填入某個「每一支 Swift 程式都預期已被填入」的
        // 東西，而 backend 是唯一知道真實值的那段程式碼；另一種做法是讓每一支 app 各自攜帶
        // 這個變通。
        if let timeZone {
            environment.timeZone = timeZone
            NSTimeZone.default = timeZone
        }

        let (calendar, locale) = getCurrentCalendarAndLocale(timeZone: timeZone)
        environment.calendar = calendar
        environment.locale = locale

        environment
            .appStorageProvider = SharedPreferencesAppStorageProvider(activity: Self.activity)

        // The graphical DatePicker style is ginormous -- the clock and calendar individually are
        // ~350dp wide each, so when stacked next to each other they don't fit on all tablets, and
        // even just one of them doesn't fit by itself on some phones. Watch renders them a bit
        // smaller so they almost fit, but again they don't both fit at the same time.
        resolveDeviceClass()

        return environment
    }

    public func setRootEnvironmentChangeHandler(
        to action: @escaping @Sendable @MainActor () -> Void
    ) {
        // Light/dark and the rest of the configuration -- see
        // AndroidBackend+ConfigurationChanges.swift.
        // 深淺色與其餘設定——見 AndroidBackend+ConfigurationChanges.swift。
        Self.rootEnvironmentChangeHandler = action
        installConfigurationListener()
    }

    public func computeWindowEnvironment(
        window: Window,
        rootEnvironment: EnvironmentValues
    ) -> EnvironmentValues {
        var environment = rootEnvironment
        // The first update runs before setChild (96a63717), so content can still be nil;
        // the activity is on the same display. / 第一次更新在 setChild 之前(96a63717),content 可能仍是 nil;activity 在同一個顯示器上。
        environment
            .windowScaleFactor = Double(AndroidBackend.density { (window.content?.getResources() ?? Self.activity.getResources()).getDisplayMetrics().density })
        return environment
    }

    public func setWindowEnvironmentChangeHandler(
        of window: Window,
        to action: @escaping @Sendable @MainActor () -> Void
    ) {
        // Density and font scale -- see AndroidBackend+ConfigurationChanges.swift.
        // 密度與字體縮放——見 AndroidBackend+ConfigurationChanges.swift。
        window.environmentChangeHandler = action
        register(window)
        installConfigurationListener()
    }

    public func show(widget: Widget) {}

    public func createContainer() -> Widget {
        CustomContainer(Self.activity, environment: Self.env)
            .as(AndroidKit.View.self)!
    }

    public func removeAllChildren(of container: Widget) {
        Self.childPositions.forget(container)
        let container = container.as(CustomContainer.self)!
        container.removeAllViews()
    }

    public func insert(_ child: Widget, into container: Widget, at index: Int) {
        Self.childPositions.forget(container)
        let container = container.as(CustomContainer.self)!
        container.addView(child, Int32(index))
    }

    public func setPosition(
        ofChildAt index: Int,
        in container: Widget,
        to position: SIMD2<Int>
    ) {
        // Unchanged positions cost no JNI at all -- see LastSet.
        // 沒有改變的位置完全不經過 JNI——見 LastSet。
        var known = Self.childPositions.value(for: container) ?? [:]
        if known[index] == position { return }
        known[index] = position
        Self.childPositions.set(known, for: container)
        let density = AndroidBackend.density { container.getResources().getDisplayMetrics().density }

        let container = container.as(CustomContainer.self)!
        let child = container.getChildAt(Int32(index))!

        let layoutParams = child.getLayoutParams().as(CustomContainer.LayoutParams.self)!
        let x = Self.layoutPosition(position.x, density: density)
        let y = Self.layoutPosition(position.y, density: density)
        // Nothing to do when the child is already there. `setLayoutParams`
        // calls requestLayout, so every unchanged position still cost an
        // Android layout pass: in P66's animation 94 % of these calls (5796 of
        // 6193) and 96 % of `setSize`'s were unchanged (2026-10-04).
        // 子元件已經在那裡就不做事。`setLayoutParams` 會呼叫 requestLayout,所以每一次沒有改變的位置
        // 仍然花掉一次 Android 排版:P66 的動畫中，這些呼叫有 94%(6193 次中的 5796 次)、`setSize` 有 96%
        // 是沒有改變的(2026-10-04)。
        guard layoutParams.getX() != x || layoutParams.getY() != y else { return }
        layoutParams.setX(x)
        layoutParams.setY(y)

        child.setLayoutParams(layoutParams.as(ViewGroup.LayoutParams.self))
    }

    public func remove(childAt index: Int, from container: Widget) {
        Self.childPositions.forget(container)
        let container = container.as(CustomContainer.self)!
        container.removeViewAt(Int32(index))
    }

    public func swap(childAt firstIndex: Int, withChildAt secondIndex: Int, in container: Widget) {
        Self.childPositions.forget(container)
        let container = container.as(CustomContainer.self)!
        let largerIndex = Int32(max(firstIndex, secondIndex))
        let smallerIndex = Int32(min(firstIndex, secondIndex))
        let view1 = container.getChildAt(smallerIndex)
        let view2 = container.getChildAt(largerIndex)
        container.removeViewAt(largerIndex)
        container.removeViewAt(smallerIndex)
        container.addView(view2, smallerIndex)
        container.addView(view1, largerIndex)
    }

    public func naturalSize(of widget: Widget) -> SIMD2<Int> {
        let density = AndroidBackend.density { widget.getResources().getDisplayMetrics().density }

        let measureSpecClass = try! JavaClass<AndroidKit.View.MeasureSpec>(
            environment: Self.env
        )
        widget.measure(
            measureSpecClass.UNSPECIFIED,
            measureSpecClass.UNSPECIFIED
        )
        let width = Float(widget.getMeasuredWidth()) / density
        let height = Float(widget.getMeasuredHeight()) / density
        return SIMD2(Int(width.rounded(.up)), Int(height.rounded(.up)))
    }

    public func setSize(of widget: Widget, to size: SIMD2<Int>) {
        if Self.widgetSizes.value(for: widget) == size { return }
        guard let layoutParams = widget.getLayoutParams() else { return }
        // Remembered only once it has actually been applied: with no layout
        // params yet nothing was set, and the next call must try again.
        // 只在真正套用之後才記下：還沒有 layout params 時什麼都沒設，下一次呼叫必須再試。
        Self.widgetSizes.set(size, for: widget)
        let density = AndroidBackend.density { widget.getResources().getDisplayMetrics().density }
        let width = Self.layoutLength(size.x, density: density)
        let height = Self.layoutLength(size.y, density: density)
        // Unchanged sizes skipped, for the reason `setPosition` gives.
        // 沒有改變的尺寸跳過，理由見 `setPosition`。
        guard layoutParams.width != width || layoutParams.height != height else { return }
        layoutParams.width = width
        layoutParams.height = height
        widget.setLayoutParams(layoutParams)
    }

    /// Points to pixels, except where the number is not a length.
    ///
    /// `ViewGroup.LayoutParams` overloads its width and height: `MATCH_PARENT`
    /// is `-1` and `WRAP_CONTENT` is `-2`. They are sentinels, and multiplying
    /// one by the display density turns it into the other -- at density 2.625,
    /// `Int32(Float(-1) * 2.625)` is `-2`.
    ///
    /// Without this, `updateInsets`, which asks for `MATCH_PARENT` on the root
    /// container, would set `WRAP_CONTENT` on it on every device whose density
    /// is above 1. The window still renders while the content fits, which is
    /// what makes the bug easy to miss: a `WRAP_CONTENT` container is the size
    /// of its content, and that looks identical to filling the parent until the
    /// content grows past it.
    ///
    /// Measured on the emulator, 2026-09-03, without this conversion: nine
    /// presses of P12's "Increment counter" left the page intact at 378953
    /// non-white pixels, and the tenth -- where the count needs a second digit
    /// -- emptied the window to 0. `adb shell input tap` did the same, so it
    /// was never the action-file machinery. See `bugs/bug-Android.md`.
    ///
    /// 點轉換為像素，但「那個數字不是長度」的情況除外。
    ///
    /// `ViewGroup.LayoutParams` 的 width 與 height 是多載的：`MATCH_PARENT` 是 `-1`，
    /// `WRAP_CONTENT` 是 `-2`。它們是哨兵值，而把其中一個乘上顯示密度會把它變成另一個——在密度
    /// 2.625 下，`Int32(Float(-1) * 2.625)` 就是 `-2`。
    ///
    /// 少了這一步，`updateInsets`（它為根容器要求的是 `MATCH_PARENT`）會在每一台密度大於 1 的裝置上
    /// 把它設成 `WRAP_CONTENT`。視窗在內容塞得下時照樣算繪，這正是這個錯誤容易被忽略的原因：
    /// `WRAP_CONTENT` 的容器就是其內容的大小，而在內容尚未超出之前，那看起來與「填滿父容器」完全相同。
    ///
    /// 2026-09-03 於 emulator 上、在沒有這個換算時量得：按 P12 的「Increment counter」九次，
    /// 頁面完好，非白像素 378953；而第十次——計數需要第二位數時——把視窗清空為 0。
    /// `adb shell input tap` 也一樣，因此這從來就不是動作檔機制的問題。詳見 `bugs/bug-Android.md`。
    static func layoutLength(_ points: Int, density: Float) -> Int32 {
        // Rounded up, while positions are floored (`layoutPosition`): a view then always reaches the
        // next one's left edge, so two adjacent views never leave an unpainted
        // column between them. Both truncated left one: P95's strip at density
        // 2.625 drew a light 1 px seam at 120 dp, where a view at 60 dp ended at
        // pixel 314 (157 + 157) and the next began at 315 (2026-10-16). The cost is
        // at most a 1 px overlap. The 0.001 keeps an exact product (120 x 2.625 =
        // 315) from rounding up by float error.
        // 尺寸無條件進位，位置則無條件捨去(`layoutPosition`):如此一個 view 一定能接到下一個 view 的左緣，相鄰的兩個 view 之間不會留下一欄
        // 沒畫到的像素。兩者都截斷時會留下一欄:P95 的色條在 density 2.625 下於 120 dp 處出現一條 1 px 的淺色縫，
        // 位於 60 dp 的 view 結束於第 314 像素(157 + 157),下一個從 315 開始(2026-10-16)。代價最多是 1 px 的重疊。
        // 0.001 讓剛好整除的乘積(120 x 2.625 = 315)不會因浮點誤差而進位。
        // Clamped to `Int32` rather than converted: a length past it (a maximum of
        // nearly `Int.max` times the density) trapped. 夾在 `Int32` 之內而不是直接轉換：超出的長度(接近
        // `Int.max` 的上限乘以 density)會 trap。
        points < 0
            ? Int32(clamping: points)
            : Int32(clamping: Int(min((Float(points) * density - 0.001).rounded(.up), Float(Int32.max))))
    }

    /// Points to pixels for a position, the partner of `layoutLength`.
    ///
    /// Floored, not truncated: truncation rounds toward zero, so a negative
    /// position moved right by up to a pixel (-0.4 dp and +0.4 dp both landed on
    /// pixel 0) and a view left of its container no longer met the one beside it.
    /// The 0.001 keeps an exact product from flooring down by float error, the
    /// mirror of `layoutLength`'s. Clamped to `Int32` rather than trapping.
    ///
    /// 位置由點換算為像素，與 `layoutLength` 成對。無條件捨去，而不是截斷：截斷是朝零取整，負的位置因此最多向右偏
    /// 一個像素(-0.4 dp 與 +0.4 dp 都落在第 0 像素),位於容器左側之外的 view 就接不上旁邊那一個。0.001 讓剛好
    /// 整除的乘積不會因浮點誤差而被捨去，與 `layoutLength` 的那個互為鏡像。夾在 `Int32` 之內而不是 trap。
    static func layoutPosition(_ points: Int, density: Float) -> Int32 {
        let pixels = (Float(points) * density + 0.001).rounded(.down)
        return Int32(clamping: Int(max(min(pixels, Float(Int32.max)), Float(Int32.min))))
    }

    public func createSimpleButton() -> Widget {
        let button = AndroidKit.Button(Self.activity, environment: Self.env)
        helpers.styleSimpleButton(button)
        return button
    }

    /// Converts a Swift String to a Java CharSequence.
    static func charSequence(from string: String) -> CharSequence {
        let jstring = JavaString(string, environment: Self.env)
        return jstring.as(CharSequence.self)!
    }

    public func updateSimpleButton(
        _ button: Widget,
        label: String,
        environment: EnvironmentValues,
        action: @escaping () -> Void
    ) {
        let button = button.as(AndroidKit.Button.self)!
        button.setText(Self.charSequence(from: label))
        button.setEnabled(environment.isEnabled)
        let listener = SwiftCallback.clickListener(environment: Self.env, action: action)
        button.setOnClickListener(listener)
        button.setAllCaps(false)

        // The label in the tint, as UIKit draws a plain UIButton's (Menu).
        // 標籤用 tint 色，與 UIKit 繪製單純 UIButton 的方式相同(Menu)。
        getTextStyle(from: tintedLabelEnvironment(environment)).apply(to: button)
    }

    public func createTextView() -> Widget {
        FittedTextView(activity: Self.activity, environment: Self.env).as(AndroidKit.TextView.self)!
    }

    public func updateTextView(
        _ textView: Widget,
        content: String,
        environment: EnvironmentValues
    ) {
        // In a disabled scope, the default colour at 30%, as UIKitBackend's
        // resolvedForegroundColor gives a Text: P21's disabled checkbox was labelled
        // in full black on Android and grey on iOS (2026-10-10). A colour the app
        // chose is kept. Only Text: buttons dim their own labels.
        // 在停用的範圍內，預設顏色取 30%,與 UIKitBackend 的 resolvedForegroundColor 給 Text 的相同:P21 停用的
        // checkbox 標籤在 Android 上是全黑，在 iOS 上是灰色(2026-10-10)。app 選的顏色則保留。只限 Text:按鈕自行調暗標籤。
        var environment = environment
        if !environment.isEnabled, environment.foregroundColor == nil {
            environment = environment.with(
                \.foregroundColor,
                environment.suggestedForegroundColor.opacity(0.3)
            )
        }
        // A gradient is a shader on the text paint (FittedTextView), which
        // multiplies by the text colour's alpha, so the colour is opaque.
        // 漸層是文字 paint 上的 shader(FittedTextView),會乘上文字顏色的 alpha,所以顏色是不透明的。
        let gradient = environment.textGradient
        if gradient != nil {
            environment = environment.with(\.foregroundColor, .black)
        }
        // Same text in the same style: nothing to send. setText relays the
        // text out and requests a layout even for an identical string, and
        // about half of P66's calls were identical (2026-10-04); the check is
        // on the Swift side so that it costs no JNI -- see LastSet.
        // 同樣樣式的同樣文字：不必送出。即使字串相同,setText 也會重新排版文字並要求一次排版，而 P66 的呼叫
        // 約有一半是相同的(2026-10-04);比較放在 Swift 這一側，因此不花任何 JNI——見 LastSet。
        let memo = "\(textStyleKey(for: environment))\u{1}\(content)\u{1}\(String(describing: gradient))"
        if Self.textContents.value(for: textView) == memo { return }
        Self.textContents.set(memo, for: textView)
        let widget = textView
        let textView = widget.as(AndroidKit.TextView.self)!
        let content = JavaString(content, environment: Self.env)
        textView.setText(content.as(CharSequence.self))
        getTextStyle(from: environment).apply(to: textView)
        // baselineOffset(_:) as padding, below the text to raise it and above to lower it,
        // so the view grows by that much, as on GTK and WinUI. Text views only: the
        // TextStyle above is applied to button labels too, whose padding is their own.
        // baselineOffset(_:) 以 padding 實作：上移時加在文字下方，下移時加在上方，view 因此變高這麼多，
        // 與 GTK、WinUI 相同。只用於文字 view:上面的 TextStyle 也套用在按鈕標籤上，而按鈕的 padding 屬於按鈕自己。
        let typedValue = try! JavaClass<AndroidKit.TypedValue>()
        let offsetPixels = Int32(
            typedValue.applyDimension(
                typedValue.COMPLEX_UNIT_DIP,
                Float(abs(environment.baselineOffset)),
                environment.androidActivity.getResources().getDisplayMetrics()
            ).rounded()
        )
        textView.setPadding(
            0,
            environment.baselineOffset < 0 ? offsetPixels : 0,
            0,
            environment.baselineOffset > 0 ? offsetPixels : 0
        )
        if let fitted = widget.as(FittedTextView.self) {
            applyTextGradient(gradient, to: fitted, environment: environment)
        }
    }

    /// Sets `gradient` on the text view's paint, or clears it.
    /// 把 `gradient` 設到文字 view 的 paint 上，或清除它。
    private func applyTextGradient(
        _ gradient: ResolvedFillStyle?,
        to view: FittedTextView,
        environment: EnvironmentValues
    ) {
        let stops: [SwiftCrossUI.Gradient.Stop]
        switch gradient {
            case .linearGradient(let linear, let start, let end):
                view.setGradient(false, Float(start.x), Float(start.y), Float(end.x), Float(end.y), 0, 0)
                stops = linear.stops
            case .radialGradient(let radial, let center, let startRadius, let endRadius):
                view.setGradient(
                    true, Float(center.x), Float(center.y), Float(center.x), Float(center.y),
                    Float(startRadius), Float(endRadius)
                )
                stops = radial.stops
            case .angularGradient(let angular, let center, let startAngle, let endAngle):
                view.setSweepGradient(Float(center.x), Float(center.y), Float(startAngle.degrees))
                stops = ResolvedFillStyle.angularTurnStops(angular, startAngle: startAngle, endAngle: endAngle)
            case .color, nil:
                view.clearGradient()
                return
        }
        for stop in stops {
            view.addGradientStop(stop.color.resolve(in: environment).asColorInt(), Float(stop.location))
        }
    }

    public func size(
        of text: String,
        whenDisplayedIn widget: Widget,
        proposedWidth: Int?,
        proposedHeight: Int?,
        environment: EnvironmentValues
    ) -> SIMD2<Int> {
        // Measured once per (text, style, proposal). This used to construct a
        // new Java TextView and apply a full text style for EVERY measurement,
        // and a Text is measured several times per layout pass; on 2026-10-04
        // this function was 50.5 % of P66's main thread during an animation.
        // The answer is a pure function of the key, so it is cached; one
        // TextView, kept, does the measuring when the key is new.
        // 依(文字、樣式、提議尺寸)只量一次。原本**每一次**量測都新建一個 Java TextView 並套用完整文字樣式,
        // 而一個 Text 每次排版會被量好幾次;2026-10-04 動畫期間本函式佔 P66 主執行緒的 50.5%。結果完全由鍵
        // 決定，所以快取;鍵是新的時候，由一個保留下來的 TextView 負責量。
        let key = "\(textStyleKey(for: environment))|\(proposedWidth ?? -1)|"
            + "\(proposedHeight ?? -1)|\(environment.lineLimitSettings.map { "\($0.limit)/\($0.reservesSpace)" } ?? "-")|\(text)"
        if let cached = Self.textSizes[key] {
            return cached
        }
        if Self.textSizes.count > 4096 {
            Self.textSizes.removeAll(keepingCapacity: true)
        }
        let widget: Widget
        if let existing = Self.measuringTextView {
            widget = existing
        } else {
            widget = createTextView()
            // Layout params, although it never joins a parent: once measured,
            // TextView.setText calls checkForRelayout, which reads
            // mLayoutParams.width -- a NullPointerException on a reused view
            // that has none (P66, 2026-10-04). A fresh view per measurement
            // never had a layout, so never got there.
            // 雖然它從不加入任何父 view,仍給它 layout params:量過一次之後,TextView.setText 會呼叫
            // checkForRelayout,讀取 mLayoutParams.width——重複使用且沒有 params 的 view 會丟出
            // NullPointerException(P66,2026-10-04)。每次量測都用新 view 時從未有過 layout,也就走不到那裡。
            widget.setLayoutParams(
                AndroidKit.ViewGroup.LayoutParams(-2, -2, environment: Self.env)
            )
            Self.measuringTextView = widget
        }
        updateTextView(widget, content: text, environment: environment)

        // 0x80000000 = View.MeasureSpec.AT_MOST
        // 0x3FFFFFFF = View.MeasureSpec.makeMeasureSpec(Int32.max, View.MeasureSpec.UNSPECIFIED)
        let widthSpec =
            if let proposedWidth {
                Int32(bitPattern: 0x80000000 |
                    UInt32(Double(proposedWidth) * environment.windowScaleFactor) & ~0x40000000)
            } else {
                0x3FFFFFFF as Int32
            }
        // Height unbounded, then cut to the whole lines the proposal has room
        // for -- at least one -- as UIKit's boundingRect with
        // truncatesLastVisibleLine does. The proposed height used to go in as a
        // bare number, which MeasureSpec reads as UNSPECIFIED, so a Text always
        // took every line it wrapped to: P17's "subject" came out 160 x 64 where
        // iOS gives 159 x 22 (2026-10-10). FittedTextView then draws only the
        // lines that fit, ending in an ellipsis.
        // 高度不設限地量，再裁成提議尺寸放得下的整行(至少一行),與 UIKit 帶 truncatesLastVisibleLine 的
        // boundingRect 相同。提議高度原本以裸數字傳入,MeasureSpec 把它讀成 UNSPECIFIED,所以 Text 永遠佔滿
        // 它換行後的每一行:P17 的 "subject" 量出 160 x 64,iOS 是 159 x 22(2026-10-10)。之後由
        // FittedTextView 只畫放得下的行，並以刪節號結尾。
        widget.measure(widthSpec, 0x3FFFFFFF as Int32)
        var width = Double(widget.getMeasuredWidth()) / environment.windowScaleFactor
        var height = Double(widget.getMeasuredHeight()) / environment.windowScaleFactor
        let measuring = widget.as(AndroidKit.TextView.self)!
        let lineHeight = Double(measuring.getLineHeight()) / environment.windowScaleFactor
        var lines = max(Int(measuring.getLineCount()), 1)
        // A wrapped Text is as wide as its widest line, as UIKit's boundingRect
        // gives it; a TextView reports the whole width it was offered. P37's
        // paragraph took all 724 dp of a 760 dp window where iOS took 702 pt, so
        // the centred column sat 11 further left than on iOS (2026-10-10).
        // 換行的 Text 與它最寬的一行一樣寬，與 UIKit 的 boundingRect 相同;TextView 回報的是給它的整個寬度。
        // P37 的段落在 760 dp 的視窗裡佔滿 724 dp,iOS 是 702 pt,所以置中的那一欄比 iOS 偏左 11(2026-10-10)。
        if lines > 1, let fitted = widget.as(FittedTextView.self) {
            let widest = Double(fitted.widestLineWidth()) / environment.windowScaleFactor
            if widest > 0 { width = min(width, widest) }
        }
        // Every line is one line height, the last included, as UIKitBackend sets
        // it (minimumLineHeight = maximumLineHeight = the font's line height). A
        // TextView leaves the spacing off its last line, so one line measured
        // 20 dp where iOS gives 22, and a readout laid over a 22 dp view showed a
        // strip of it underneath (P17).
        // 每一行都是一個行高，最後一行也是，與 UIKitBackend 的設定相同(minimumLineHeight = maximumLineHeight = 字型行高)。
        // TextView 的最後一行不帶行距，所以一行量出 20 dp,iOS 是 22;疊在 22 dp view 上的讀數底下因此露出一條(P17)。
        if lineHeight > 0 {
            if let proposedHeight, Double(lines) * lineHeight > Double(proposedHeight) {
                lines = max(1, Int((Double(proposedHeight) / lineHeight).rounded(.down)))
            }
            // `.lineLimit`, as UIKitBackend applies it. 與 UIKitBackend 相同地套用 `.lineLimit`。
            if let lineLimitSettings = environment.lineLimitSettings {
                let limit = max(lineLimitSettings.limit, 1)
                if limit < lines || lineLimitSettings.reservesSpace {
                    lines = limit
                }
            }
            height = Double(lines) * lineHeight
            // Plus the vertical padding updateTextView set for baselineOffset(_:), which a
            // height counted in lines leaves out. / 再加上 updateTextView 為 baselineOffset(_:) 設定的
            // 上下 padding,以行數計算的高度不包含它。
            height += Double(measuring.getPaddingTop() + measuring.getPaddingBottom()) / environment.windowScaleFactor
        }
        let size = SIMD2(Int(width.rounded(.up)), Int(height.rounded(.up)))
        Self.textSizes[key] = size
        return size
    }

    /// Text measurements by key -- see `size(of:whenDisplayedIn:...)`.
    /// 文字量測結果，依鍵存放——見 `size(of:whenDisplayedIn:...)`。
    @MainActor static var textSizes: [String: SIMD2<Int>] = [:]
    /// The one TextView every measurement uses.
    /// 所有量測共用的那一個 TextView。
    @MainActor static var measuringTextView: Widget?

    // `NavigationSplitView` is not an optional part of the framework -- P16 is
    // built around it -- and an unimplemented backend entry point does not
    // degrade the view, it ends the process.
    //
    // The geometry lives in `SplitHooks.swift`, which also records why this is
    // two columns side by side rather than Android's usual drawer.
    //
    // `NavigationSplitView` 不是框架中的選配部分——P16 整支 app 就是圍繞它建立的——而一個未實作的
    // backend 進入點並不會讓該 view 降級，它會終結整個行程。
    //
    // 幾何計算位於 `SplitHooks.swift`，該檔同時記錄了此處為何採用左右兩欄並排，而非 Android 慣用的
    // 抽屜式做法。
    public func createSplitView(leadingChild: Widget, trailingChild: Widget) -> Widget {
        let split = SwiftViewGroup(Self.activity, hooks: SplitHooks(), environment: Self.env)
        split.hooksObject(as: SplitHooks.self)!.setChildren(split, leading: leadingChild, trailing: trailingChild)
        return split.as(AndroidKit.View.self)!
    }

    public func setResizeHandler(
        ofSplitView splitView: Widget,
        to action: @escaping () -> Void
    ) {
        splitView.as(SwiftViewGroup.self)!.hooksObject(as: SplitHooks.self)!.setResizeHandler(
            action
        )
    }

    // Both of these cross the unit boundary. `SplitHooks` works in pixels
    // because `layoutParams` does; SwiftCrossUI works in points. An
    // unconverted pixel count would tell the layout system a 288-pixel sidebar
    // is 288 points wide, when at density 2.625 it is 110 -- the sidebar's rows
    // would be laid out for two and a half times the width they have, and cut
    // off at the divider in a way that looks like a clipping bug rather than a
    // unit bug.
    //
    // 這兩個函式都跨越了單位邊界。`SplitHooks` 以像素運作，因為 `layoutParams` 就是像素；
    // SwiftCrossUI 則以點運作。未經換算就回傳像素值，等於告訴版面系統 288 像素的側欄有 288 點寬，
    // 而在 density 2.625 下它其實是 110 點——側欄中的列會以「兩倍半於它實際擁有的寬度」來排版，
    // 並在分隔線處被切斷，看起來像裁切問題而非單位問題。
    public func sidebarWidth(ofSplitView splitView: Widget) -> Int {
        let density = AndroidBackend.density { splitView.getResources().getDisplayMetrics().density }
        let split = splitView.as(SwiftViewGroup.self)!
        let pixels = split.hooksObject(as: SplitHooks.self)!.resolvedSidebarWidth(split)
        return Int((Double(pixels) / Double(density)).rounded())
    }

    public func setSidebarWidthBounds(
        ofSplitView splitView: Widget,
        minimum minimumWidth: Int,
        maximum maximumWidth: Int
    ) {
        let density = AndroidBackend.density { splitView.getResources().getDisplayMetrics().density }

        // Clamped before the multiply. A maximum of `Int.max` means "no upper
        // bound" and is what the layout system sends when the app has not set
        // one; `Float(Int.max) * 2.625` does not fit in an `Int32` and the
        // conversion traps, which would make an unbounded sidebar -- the
        // default -- the one case that crashes.
        //
        // 在乘法之前先夾住。上限為 `Int.max` 的意思是「沒有上限」，而那正是 app 未設定上限時版面
        // 系統會送來的值；`Float(Int.max) * 2.625` 放不進 `Int32`，該轉換會 trap——那會使「未設上限
        // 的側欄」這個預設情況，成為唯一會崩潰的情況。
        let pixelLimit = Int(Int32.max)
        let split = splitView.as(SwiftViewGroup.self)!
        split.hooksObject(as: SplitHooks.self)!.setSidebarWidthBounds(
            split,
            Self.layoutLength(min(minimumWidth, pixelLimit), density: density),
            maximumWidth >= pixelLimit
                ? Int32.max
                : Self.layoutLength(maximumWidth, density: density)
        )
    }
}
// swiftlint:enable force_try
