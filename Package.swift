// swift-tools-version:6.0

import CompilerPluginSupport
import Foundation
import PackageDescription

// ## Compile-time environment options
//
// - SCUI_DEFAULT_BACKEND : Sets the backend used by DefaultBackend
// - SCUI_LIBRARY_TYPE : Can be set to `static`, `dynamic` or `auto`, and defaults
//     to `auto`. Use this to control the linking mode of all library products
//     exposed by this package.
// - SCUI_HOT_RELOADING/SWIFT_BUNDLER_HOT_RELOADING : Enables hot reloading
//     support code if `1`. If not present then the output of the #hotReloadable and
//     @HotReloadable gets compiled out.
// - SCUI_BENCHMARK_VIZ : If `1`, LayoutPerformanceBenchmark gets compiled in
//     visualization mode instead of benchmarking mode. It will use DefaultBackend
//     to visualize a benchmark layout of your choosing (chosen at runtime via stdin).
// - SCUI_ANDROID : If `1`, includes AndroidBackend and AndroidBackendShim in the
//     package. Set it alongside `--swift-sdk <android-triple>` when cross-compiling
//     for Android. It is off by default because AndroidBackendShim is a C target
//     that includes <android/log.h>, which only the Android NDK provides: leaving
//     it in the package makes every non-Android build fail while scanning it.
// - SCUI_HOST_BACKENDS_ONLY : If `1`, drops the backends that cannot compile for
//     the host from the package -- which backends those are depends on the host.
//     For running the test suite; see the note beside the flag below.

let invokedByXcode: Bool
#if os(macOS)
    import Darwin

    let ppid = getppid()
    let PROC_PIDPATHINFO_MAXSIZE = 4096
    let pathBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: PROC_PIDPATHINFO_MAXSIZE)
    proc_pidpath(ppid, UnsafeMutableRawPointer(pathBuffer), UInt32(PROC_PIDPATHINFO_MAXSIZE))
    let parentProcessPath = String(cString: pathBuffer)
    let parentProcessName = URL(fileURLWithPath: parentProcessPath).lastPathComponent
    invokedByXcode = parentProcessName == "xcodebuild" || parentProcessName == "Xcode"
#else
    invokedByXcode = false
#endif

let env = ProcessInfo.processInfo.environment
let androidBackendSupported: Bool
#if compiler(>=6.2)
    // A manifest can't observe the target platform: when SwiftPM compiles it, the
    // arguments hold only -fileno/-context and the environment exposes just a host
    // SDKROOT, so `--swift-sdk aarch64-unknown-linux-android31` is invisible here.
    // Android targets are therefore opt-in. Including them unconditionally breaks
    // every other platform, because AndroidBackendShim is a C target including
    // <android/log.h>, and the build system scans C targets it will never link.
    //
    // xcodebuild can't handle non-Apple platform conditional dependencies for some weird
    // reason, so we have to remove AndroidBackend when we detect that we're being built
    // by xcodebuild.
    androidBackendSupported = !invokedByXcode && env["SCUI_ANDROID"] == "1"
#else
    androidBackendSupported = false
#endif

// `swift test` builds every target in the package, not just the test bundle and
// what it imports, so a target that cannot compile for the host stops the suite
// before a single test runs. Every host has some: WinUIBackend pulls in
// swift-winui, whose CWinRT needs the Windows SDK's <wtypesbase.h>; UIKitBackend
// imports UIKit; AppKitBackend imports AppKit; and GtkCHelpers includes
// <gtk/gtk.h>, which a bare `swift test` on Windows has no paths for. None of
// those headers is ours to supply -- they belong to the Windows SDK, to Apple's
// SDKs and to GTK -- so none of it is fixable by adding a file to this repo.
//
// Conditioning their *dependencies* on a platform does not help -- that was
// tried, and the note on the WinUIBackend target below records why. What does
// help is not declaring the targets at all, which is what this gate does.
//
// It is opt-in, like SCUI_ANDROID above, and for the same reason: a gate that
// changes the manifest by default would change it for Windows, Linux, CI and
// the iOS build too, all of which need these targets. Set it only for a host
// test run:
//
//   macOS    SCUI_HOST_BACKENDS_ONLY=1 swift test -Xcc -I$(brew --prefix)/include
//   Linux    SCUI_HOST_BACKENDS_ONLY=1 swift test
//   Windows  SCUI_HOST_BACKENDS_ONLY=1 swift test --scratch-path C:\scui-ht
//
// testapp/install_tool_mac.zsh prints the macOS command and explains its -Xcc
// flag. The Windows one needs a scratch path of its own for a reason unrelated
// to this gate: a -gtk4 build leaves GtkBackend in SwiftPM's incremental state,
// and the next default build in that same tree fails with `missing required
// modules: 'CGtk', 'GtkCHelpers'`. testapp/compile.zsh documents that and gives
// each backend its own tree for the same reason. Keep the path short -- an
// absolute --scratch-path deep under AppData came back as
// `\\?\C:\?\C:\Users\...` and every input file failed to open.
//
// `swift test` 會建置套件中的每一個 target，而非僅測試 bundle 及其 import 的部分，
// 因此只要有一個 target 無法為主機平台編譯，整個測試套件在任何測試執行之前就會中止。
// 每個主機都有這樣的 target：WinUIBackend 會引入 swift-winui，其 CWinRT 需要 Windows SDK
// 的 <wtypesbase.h>；UIKitBackend import UIKit；AppKitBackend import AppKit；而 GtkCHelpers
// include 了 <gtk/gtk.h>，未經設定的 Windows `swift test` 並沒有其路徑。這些標頭都不是我們
// 該提供的——它們分別屬於 Windows SDK、Apple 的 SDK 與 GTK——因此都不是在本 repo 新增檔案
// 所能解決的。
//
// 為其「依賴項」加上平台條件並無幫助——這已試過，下方 WinUIBackend target 處的註解記錄了
// 原因。真正有效的是根本不宣告這些 target，而這正是本開關的作用。
//
// 它採用 opt-in，與上方的 SCUI_ANDROID 相同，理由也相同：預設就改變 manifest 會連
// Windows、Linux、CI 與 iOS 建置一併改變，而那些場合都需要這些 target。僅在主機端執行
// 測試時設定它（三個平台的指令見上）。testapp/install_tool_mac.zsh 會印出 macOS 的指令並
// 說明其 -Xcc 旗標。Windows 之所以需要自己的 scratch path，理由與本開關無關：-gtk4 的建置
// 會在 SwiftPM 的增量狀態中留下 GtkBackend，同一個目錄樹中的下一次預設建置便會以
// `missing required modules: 'CGtk', 'GtkCHelpers'` 失敗；testapp/compile.zsh 記錄了此事，
// 並基於同一理由讓每個 backend 各用一棵目錄樹。路徑請保持簡短——曾以 AppData 下的深層絕對
// 路徑作為 --scratch-path，結果回傳成 `\\?\C:\?\C:\Users\...`，每個輸入檔都無法開啟。
let hostBackendsOnly = env["SCUI_HOST_BACKENDS_ONLY"] == "1"

var defaultBackendDependencies: [Target.Dependency]
if let backend = env["SCUI_DEFAULT_BACKEND"] {
    defaultBackendDependencies = [.target(name: backend)]
} else {
    // With no #if here, Windows and Linux dependencies are also compiled when building for
    // UIKit platforms.
    #if os(macOS)
        // No hostBackendsOnly guard here, or in the branch below. A dependency
        // on a target the manifest has removed is a hard error, but the removal
        // at the bottom of this file now sweeps every dependency list for
        // mentions of what it dropped. Guarding a site by hand is what this
        // used to do, and the site beside this one never got the guard.
        // 此處與下方分支都不再有 hostBackendsOnly 防護。依賴一個已被 manifest 移除的 target
        // 確實會直接報錯，但本檔結尾的移除邏輯現在會掃過每一份 dependency 清單，清除其所移除
        // 者的所有提及。逐處手動防護正是此處原本的做法，而緊鄰的另一個分支從未被加上防護。
        defaultBackendDependencies = [
            .target(name: "AppKitBackend", condition: .when(platforms: [.macOS])),
            .target(
                name: "UIKitBackend",
                condition: .when(platforms: [.iOS, .tvOS, .macCatalyst, .visionOS])
            ),
        ]
    #elseif os(Windows)
        // Split from the Linux branch on 2026-10-12, for the reason the macOS
        // branch above is an #if: a platform condition does not keep a
        // dependency from being COMPILED. Swift 6.4's default build system,
        // swiftbuild, built GtkBackend's C target for a WinUI app on Windows --
        // `gtk_helpers.h: fatal error: 'gtk/gtk.h' file not found`, three times,
        // then "Build failed" -- where 6.3.3's native build system had pruned
        // it. A -gtk4 build names its backend through SCUI_DEFAULT_BACKEND and
        // never reaches this branch.
        // 2026-10-12 自 Linux 分支拆出，理由與上方 macOS 分支用 #if 相同：平台條件並不會讓一個相依 target
        // 免於被**編譯**。Swift 6.4 的預設建置系統 swiftbuild 在 Windows 上為 WinUI app 編了 GtkBackend 的
        // C target——`gtk_helpers.h: fatal error: 'gtk/gtk.h' file not found` 三次，接著「Build failed」——
        // 而 6.3.3 的 native 建置系統會把它剪掉。-gtk4 建置經由 SCUI_DEFAULT_BACKEND 指定 backend,不會走到此分支。
        defaultBackendDependencies = [
            .target(name: "WinUIBackend", condition: .when(platforms: [.windows])),
        ]
    #else
        defaultBackendDependencies = [
            .target(name: "GtkBackend", condition: .when(platforms: [.linux])),
        ]
    #endif

    if androidBackendSupported {
        defaultBackendDependencies += [
            .target(
                name: "AndroidBackend",
                condition: .when(platforms: [.android])
            ),
        ]
    }
}

let hotReloadingEnabled: Bool
#if os(Windows)
    hotReloadingEnabled = false
#else
    hotReloadingEnabled =
        env["SWIFT_BUNDLER_HOT_RELOADING"] == "1"
            || env["SCUI_HOT_RELOADING"] == "1"
#endif

var swiftSettings: [SwiftSetting] = []
if hotReloadingEnabled {
    swiftSettings += [
        .define("HOT_RELOADING_ENABLED")
    ]
}

// SCUI_DEBUG decides whether a binary can be debugged and driven at all: the
// `--debug` flag, the diagnostic messages, and action-file replay.
//
// Off by default, and off means absent rather than disabled. See
// Sources/DebugFeatures/README.md -- the size saving is the lesser reason; the
// point is that a shipped application should not carry a way to synthesise
// clicks and keystrokes into whatever window is in front of it.
//
// SCUI_DEBUG 決定一個執行檔究竟能否被除錯與驅動：`--debug` 旗標、診斷訊息，以及動作檔重放。
//
// 預設為關閉，而「關閉」意味著「不存在」而非「已停用」。詳見
// Sources/DebugFeatures/README.md——體積是次要理由；重點在於，已出貨的應用程式不應該攜帶一套
// 「向當下位於前方的任何視窗合成點擊與按鍵」的手段。
let debugFeaturesEnabled = env["SCUI_DEBUG"] == "1" || env["SCUI_DEBUG"] == "true"
var debugSwiftSettings: [SwiftSetting] = swiftSettings
if debugFeaturesEnabled {
    debugSwiftSettings += [.define("SCUI_DEBUG")]
}

var libraryType: Product.Library.LibraryType?
switch env["SCUI_LIBRARY_TYPE"] {
    case "static":
        libraryType = .static
    case "dynamic":
        libraryType = .dynamic
    case "auto":
        libraryType = nil
    case .some:
        print("Invalid SCUI_LIBRARY_TYPE, expected static, dynamic, or auto")
        libraryType = nil
    case nil:
        if hotReloadingEnabled {
            libraryType = .dynamic
        } else {
            libraryType = nil
        }
}

// When SCUI_BENCHMARK_VIZ is present, we include the DefaultBackend to allow
// viewing of each benchmark test case with an actual backend.
let additionalLayoutPerformanceBenchmarkDependencies: [Target.Dependency]
let layoutPerformanceSwiftSettings: [SwiftSetting]
if env["SCUI_BENCHMARK_VIZ"] == "1" {
    additionalLayoutPerformanceBenchmarkDependencies = ["DefaultBackend"]
    layoutPerformanceSwiftSettings = [.define("BENCHMARK_VIZ")]
} else {
    additionalLayoutPerformanceBenchmarkDependencies = []
    layoutPerformanceSwiftSettings = []
}

let package = Package(
    name: "swift-cross-ui",
    // Apple platforms at 27 and up (2026-11-20). Strings, not .v27, which needs tools 6.4.
    // Apple 平台最低為 27(2026-11-20)。用字串而非 .v27,後者需要 tools 6.4。
    platforms: [.macOS("27.0"), .iOS("27.0"), .tvOS("27.0"), .macCatalyst("27.0"), .visionOS("27.0")],
    products: [
        .library(name: "SwiftCrossUI", type: libraryType, targets: ["SwiftCrossUI"]),
        .library(name: "SwiftCrossUILocation", type: libraryType, targets: ["SwiftCrossUILocation"]),
        .library(name: "SwiftCrossUIMotion", type: libraryType, targets: ["SwiftCrossUIMotion"]),
        .library(name: "SwiftCrossUIPhotos", type: libraryType, targets: ["SwiftCrossUIPhotos"]),
        .library(name: "SwiftCrossUIContacts", type: libraryType, targets: ["SwiftCrossUIContacts"]),
        .library(name: "SwiftCrossUICamera", type: libraryType, targets: ["SwiftCrossUICamera"]),
        .library(
            name: "SwiftCrossUIAuthentication",
            type: libraryType,
            targets: ["SwiftCrossUIAuthentication"]
        ),
        .library(name: "AppKitBackend", type: libraryType, targets: ["AppKitBackend"]),
        .library(name: "GtkBackend", type: libraryType, targets: ["GtkBackend"]),
        .library(name: "WinUIBackend", type: libraryType, targets: ["WinUIBackend"]),
        .library(name: "DefaultBackend", type: libraryType, targets: ["DefaultBackend"]),
        .library(name: "UIKitBackend", type: libraryType, targets: ["UIKitBackend"]),
        .library(
            name: "_SwiftCrossUIPortingKit",
            type: libraryType,
            targets: ["_SwiftCrossUIPortingKit"]
        ),
        .library(name: "Gtk", type: libraryType, targets: ["Gtk"]),
        .library(name: "InputEvent", type: libraryType, targets: ["InputEvent"]),
        .library(name: "DebugFeatures", type: libraryType, targets: ["DebugFeatures"]),
        .executable(name: "GtkExample", targets: ["GtkExample"]),
        // CursesBackend, QtBackend and LVGLBackend were commented out here and
        // in the target list. Removed rather than left as text: a commented
        // declaration reads as "temporarily disabled" and invites someone to
        // uncomment it, and none of the three can be: their package
        // dependencies -- TermKit, qlift, LVGLSwift -- are not declared either,
        // so uncommenting produces an unresolvable manifest rather than a
        // build.
        //
        // Their source directories are still in Sources/ and are untouched by
        // this. Deleting them is a separate decision.
    ],
    dependencies: [
        .package(
            url: "https://github.com/CoreOffice/XMLCoder",
            from: "0.17.1"
        ),
        .package(
            url: "https://github.com/swiftlang/swift-docc-plugin",
            from: "1.0.0"
        ),
        .package(
            url: "https://github.com/swiftlang/swift-syntax.git",
            "601.0.0"..<"604.0.0"
        ),
        .package(
            url: "https://github.com/stackotter/swift-macro-toolkit",
            .upToNextMinor(from: "0.9.0")
        ),
        .package(
            url: "https://github.com/stackotter/swift-image-formats",
            .upToNextMinor(from: "0.5.0")
        ),
        // swift-winui is our fork (raliclo/swift-winui, branch develop) as a
        // submodule, on Windows App SDK 2.6.5 since 2026-11-05. Regenerate with
        // Vendor/swift-winui/Support/generate-bindings.zsh.
        // Since 2026-11-14 it is a URL plus revision, not a path: a path dependency
        // only resolves inside this tree, so projects pinning swift-cross-ui by
        // revision (SoftPCB-UI) failed to build. The revision must equal the
        // submodule's HEAD; testapp/compile.zsh takes this line and warns when the
        // two differ. For local submodule edits to count, push them to the fork and
        // update the revision here.
        // Draft text, wrong (corrected 2026-11-06): "the 1.5 bindings need the 1.5
        // Main/DDLM runtime packages, which this machine no longer has after the
        // 2.x runtime install". That was never verified; 1.1-1.8 and 2.2-2.6.5 are
        // all installed. The real failure was a stale 1.5 bootstrap DLL in
        // testapp/output/swift-winui_CWinAppSDK.resources, which is searched
        // before .bundle, so a 2.6.5 build asked for Runtime 2.6 through the 1.5 DLL.
        // The correction above overreached too (checked later on 2026-11-06): "1.1-1.8
        // are installed" holds for the framework packages only. Get-AppxPackage lists
        // Microsoft.WindowsAppRuntime.1.5 5001.373 (framework) and no Main.1.5 or
        // DDLM 1.5, and a P80-WinUI.exe built 10-30, run with the 1.5 bootstrap DLL,
        // shows "requires the Windows App Runtime Version 1.5". So 1.5 builds really
        // cannot run here now; when and why those packages went is not verified.
        // swift-winui 改用我們的 fork（raliclo/swift-winui 的 develop 分支）作為
        // submodule，自 2026-11-05 起使用 Windows App SDK 2.6.5。用
        // Vendor/swift-winui/Support/generate-bindings.zsh 重新產生。
        // 草稿的錯誤說法（2026-11-06 更正）：「1.5 的 bindings 需要 1.5 的 Main/DDLM
        // runtime 套件，而安裝 2.x runtime 之後這台機器已經沒有了」。這從未驗證過；
        // 1.1–1.8 與 2.2–2.6.5 都有安裝。真正的失敗是
        // testapp/output/swift-winui_CWinAppSDK.resources 裡殘留的 1.5 bootstrap DLL，
        // 它比 .bundle 先被搜尋，於是 2.6.5 的建置經由 1.5 的 DLL 要求 Runtime 2.6。
        // 上面的「更正」也說過頭了（2026-11-06 稍後查證）：「1.1–1.8 都有安裝」只對 framework
        // 套件成立。Get-AppxPackage 只列出 Microsoft.WindowsAppRuntime.1.5 5001.373（framework），
        // 沒有 Main.1.5 或 DDLM 1.5；而 10-30 建置、搭配 1.5 bootstrap DLL 的 P80-WinUI.exe 會跳出
        // 「requires the Windows App Runtime Version 1.5」。所以 1.5 的建置目前確實無法在這台機器上執行；
        // 它們何時、為何被移除則未查證。
        // Pinned to a revision, the commit at the head of the fork's develop branch (also tagged
        // v0.2.4). Not branch: "develop" (the user, 2026-12-09): SoftPCB-UI and LoraExp pin
        // swift-cross-ui by revision, and a branch here would let a fresh resolve of that same
        // revision take a newer swift-winui. When the fork's develop moves, update this line
        // and the submodule together.
        // 釘在 revision,也就是 fork 的 develop 分支當前的 commit(也標了 v0.2.4)。不用 branch: "develop"
        // (使用者，2026-12-09):SoftPCB-UI 與 LoraExp 以 revision 釘住 swift-cross-ui,這裡若用分支，同一個 revision 重新解析時會拿到較新的 swift-winui。fork 的 develop 前進時，這行與 submodule 一起更新。
        .package(url: "https://github.com/raliclo/swift-winui.git", revision: "7607ae887875e0b170f71a7ccbb1f47284e32738"),
        .package(
            url: "https://github.com/stackotter/swift-benchmark",
            .upToNextMinor(from: "0.2.0")
        ),
        .package(
            url: "https://github.com/swhitty/swift-mutex",
            .upToNextMinor(from: "0.0.6")
        ),
        .package(
            url: "https://github.com/apple/swift-collections",
            .upToNextMajor(from: "1.5.0")
        ),
        // .package(
        //     url: "https://github.com/stackotter/TermKit",
        //     revision: "163afa64f1257a0c026cc83ed8bc47a5f8fc9704"
        // ),
        // .package(
        //     url: "https://github.com/PADL/LVGLSwift",
        //     revision: "19c19a942153b50d61486faf1d0d45daf79e7be5"
        // ),
        // .package(
        //     url: "https://github.com/Longhanks/qlift",
        //     revision: "ddab1f1ecc113ad4f8e05d2999c2734cdf706210"
        // ),
    ],
    targets: [
        .target(
            name: "SwiftCrossUI",
            dependencies: [
                "SwiftCrossUIMacrosPlugin",
                "SwiftCrossUIMetadataSupport",
                // Haptics and the share UI of Windows, for WinUIBackend and GtkBackend alike.
                // Windows 的觸覺與分享 UI,WinUIBackend 與 GtkBackend 都用。
                .target(name: "WindowsDeviceServices", condition: .when(platforms: [.windows])),
                .product(name: "ImageFormats", package: "swift-image-formats"),
                .product(name: "Logging", package: "swift-log"),
                .product(name: "Mutex", package: "swift-mutex"),

                // Unconditional, unlike the InputEvent dependencies below, and
                // that is the point of the split. DebugFeatures is a leaf module
                // with no dependencies of its own; what `SCUI_DEBUG` changes is
                // what is inside it, not whether it is linked. So SwiftCrossUI
                // reads `DebugFeatures.isEnabled` -- a `static let` that a build
                // without the define initialises to `false` and the optimiser
                // folds away -- instead of testing `#if SCUI_DEBUG`, which would
                // require adding `debugSwiftSettings` to this target and is easy
                // to get wrong silently: `#if` on an undefined flag is not an
                // error, it is a branch that quietly never compiles.
                //
                // 與下方的 InputEvent 依賴不同，此處是無條件的，而這正是兩者分開的理由。
                // DebugFeatures 是沒有任何自身依賴的葉節點模組；`SCUI_DEBUG` 改變的是它的內容，
                // 而非它是否被連結。因此 SwiftCrossUI 讀取 `DebugFeatures.isEnabled`——一個在
                // 未定義該旗標的建置中初始化為 `false`、並被最佳化器摺除的 `static let`——而不是
                // 測試 `#if SCUI_DEBUG`；後者需要為本 target 加上 `debugSwiftSettings`，且很容易
                // 靜默出錯：對未定義的旗標使用 `#if` 並不會報錯，只會安靜地永遠不編譯那個分支。
                "DebugFeatures",

                // SwiftSyntax used to be linked into this target as a
                // workaround for a macOS linker and plugin-build problem that
                // appeared when AndroidBackend was added. Upstream deleted it in
                // 5cf989fb ("no longer necessary", fixes #753) and this branch
                // takes that.
                //
                // What it replaces here was narrower: the dependency was dropped
                // only when building for Android, because there it cost 15 MB
                // and bought nothing -- measured 2026-09-05 on P43, 79,105
                // SwiftSyntax symbols out of the binary and the APK from 169 MB
                // to 154. Upstream's removal is the same saving on every
                // platform, so the conditional is now dead and goes with it.
                //
                // The Android measurement is kept because the number is the
                // evidence that this line was ever costing anything, and because
                // the first attempt at removing it looked like it changed
                // nothing -- that was llbuild's cached build plan rather than the
                // edit, and `debug.yaml` and `build.db` have to go with it. That
                // trap is still live for anyone touching this file.
                //
                // SwiftSyntax 過去被連結進本 target,作為「加入 AndroidBackend 之後,macOS 上出現的
                // 連結器與 plugin 建置問題」的變通。upstream 已於 5cf989fb 將它刪除(「不再需要」,
                // fixes #753),本分支採用之。
                //
                // 它所取代的做法較為狹窄:過去只在為 Android 建置時才移除該依賴,因為在那裡它要價
                // 15 MB 而什麼也沒換到——2026-09-05 於 P43 上實測,執行檔少了 79,105 個 SwiftSyntax
                // 符號、APK 由 169 MB 降到 154。upstream 的移除在每一個平台上都帶來同樣的節省,
                // 因此那個條件式現在是死碼,一併移除。
                //
                // 保留 Android 那個量測值,因為那個數字正是「這一行確實有代價」的證據;也因為第一次
                // 嘗試移除它時看起來毫無改變——那是 llbuild 快取的建置計畫、不是那次編輯造成的,
                // `debug.yaml` 與 `build.db` 必須一併刪除。這個陷阱對任何要動這個檔案的人仍然有效。
            ],
            exclude: [
                "Builders/ViewBuilder.swift.gyb",
                "Builders/SceneBuilder.swift.gyb",
                "Builders/TableRowBuilder.swift.gyb",
                "Views/TupleView.swift.gyb",
                "Views/TupleViewChildren.swift.gyb",
                "Views/TableRowContent.swift.gyb",
                "Scenes/TupleScene.swift.gyb",
            ],
            swiftSettings: [.enableUpcomingFeature("StrictConcurrency")]
        ),
        .target(
            name: "_SwiftCrossUIPortingKit",
            dependencies: ["SwiftCrossUI"]
        ),
        .testTarget(
            name: "InputEventTests",
            dependencies: ["InputEvent"]
        ),
        .testTarget(
            name: "SwiftCrossUITests",
            dependencies: [
                "SwiftCrossUI",
                "SwiftCrossUILocation",
                "SwiftCrossUIAuthentication",
                "SwiftCrossUIMotion",
                "SwiftCrossUIPhotos",
                "SwiftCrossUIContacts",
                "SwiftCrossUICamera",
                "DummyBackend",
                "SwiftCrossUIMacrosPlugin",
                .product(name: "SwiftSyntaxMacrosTestSupport", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
                .target(name: "AppKitBackend", condition: .when(platforms: [.macOS])),
                // GtkImageAlphaTests: how GDK reads updateImageView's bytes. macOS
                // and Linux only -- both already need GTK for this package
                // (testapp/install_tool_mac.zsh); a Windows host may not have it.
                // GtkImageAlphaTests:GDK 如何讀 updateImageView 的位元組。只限 macOS 與 Linux——
                // 兩者本來就需要 GTK 才能建置本套件；Windows 主機未必有。
                .target(name: "GtkBackend", condition: .when(platforms: [.macOS, .linux])),
                // Decodes the SVG golden PNGs. / 解碼 SVG 黃金參考 PNG。
                .product(name: "ImageFormats", package: "swift-image-formats"),
            ],
            // SVG sources and reference PNGs, read by path from SVGTests.
            // SVG 原始檔與參考 PNG,由 SVGTests 依路徑讀取。
            exclude: ["SVGFixtures"]
        ),
        // Location and authentication are modules of their own because linking Core Location or
        // LocalAuthentication costs an app a purpose string (Apple QA1937). In the core, or behind a
        // backend's conformance, they were in every app, used or not: ld keeps Objective-C classes and
        // witness tables. test_support/check_unused_services.zsh checks it.
        // 位置與驗證各自成為模組，因為連結 Core Location 或 LocalAuthentication 會讓 app 必須提供用途說明(Apple QA1937)。
        // 放在核心或 backend 的 conformance 之後時，不論有沒有用到，每個 app 都含有它們:ld 會保留 Objective-C 類別與
        // witness table。由 test_support/check_unused_services.zsh 檢查。
        .target(
            name: "SwiftCrossUILocation",
            dependencies: ["SwiftCrossUI", .product(name: "Logging", package: "swift-log")]
        ),
        .target(
            name: "SwiftCrossUIAuthentication",
            dependencies: ["SwiftCrossUI", .product(name: "Logging", package: "swift-log")]
        ),
        // Its own module, so that Core Motion is linked into an app that reads the sensors and no other.
        // 自成一個模組，讓 Core Motion 只連結進會讀取感測器的 app。
        .target(
            name: "SwiftCrossUIMotion",
            dependencies: ["SwiftCrossUI", .product(name: "Logging", package: "swift-log")]
        ),
        // The photo and contact pickers likewise, for PhotosUI, Contacts and ContactsUI.
        // 照片與聯絡人選擇器亦然，為的是 PhotosUI、Contacts 與 ContactsUI。
        .target(
            name: "SwiftCrossUIPhotos",
            dependencies: ["SwiftCrossUI", .product(name: "Logging", package: "swift-log")]
        ),
        .target(name: "SwiftCrossUIContacts", dependencies: ["SwiftCrossUI"]),
        // Its own module for the same reason: AVFoundation's camera classes need a purpose string.
        // 同樣的理由自成一個模組:AVFoundation 的相機類別需要用途說明。
        .target(
            name: "SwiftCrossUICamera",
            dependencies: ["SwiftCrossUI", .product(name: "ImageFormats", package: "swift-image-formats")]
        ),
        .target(name: "SwiftCrossUIMetadataSupport"),
        // Windows services called through the WinRT C ABI. Every file is empty elsewhere.
        // 經由 WinRT C ABI 呼叫的 Windows 服務。在其他平台上每個檔案都是空的。
        .target(
            name: "WindowsDeviceServices",
            linkerSettings: [
                .linkedLibrary("user32", .when(platforms: [.windows])),
                .linkedLibrary("ole32", .when(platforms: [.windows])),
                .linkedLibrary("advapi32", .when(platforms: [.windows])),
                .linkedLibrary("credui", .when(platforms: [.windows])),
                .linkedLibrary("shell32", .when(platforms: [.windows])),
                .linkedLibrary("uuid", .when(platforms: [.windows])),
            ]
        ),
        .target(
            name: "DefaultBackend",
            dependencies: defaultBackendDependencies
        ),
        // InputEvent only when the debug features are on, exactly as
        // GtkBackend does below and for the same reason -- see the note there.
        // AppKitBackend gained the dependency when -actionfile learned to
        // replay on macOS.
        // 僅在 debug 功能開啟時才依賴 InputEvent，與下方 GtkBackend 的做法及理由完全相同——見該處
        // 的說明。AppKitBackend 是在 -actionfile 學會於 macOS 上重放時取得此依賴的。
        // The Metal renderer behind `BackendFeatures.Mesh3DViews`, shared by
        // AppKitBackend and UIKitBackend (M10).
        //
        // Declared for every host rather than conditioned on Apple platforms,
        // because SwiftPM cannot make a target conditional -- only a DEPENDENCY
        // on one. Its single source file is wrapped in `#if canImport(MetalKit)`,
        // so on Linux and Windows it compiles to an empty module, which costs a
        // build nothing and keeps `swift test` on those hosts from stopping at a
        // dependency it cannot resolve. Only the two Apple backends name it.
        //
        // `BackendFeatures.Mesh3DViews` 背後的 Metal renderer，由 AppKitBackend 與 UIKitBackend
        // 共用（M10）。
        //
        // 它對所有主機都宣告，而不是以 Apple 平台為條件——因為 SwiftPM 無法讓 target 帶條件，
        // 只能讓「對 target 的**依賴**」帶條件。它唯一的原始檔整份包在 `#if canImport(MetalKit)`
        // 之內，因此在 Linux 與 Windows 上它編出一個空模組：對建置毫無成本，也讓那些主機上的
        // `swift test` 不會停在一個無法解析的依賴上。只有那兩個 Apple backend 指名它。
        .target(
            name: "SwiftCrossUIMetal",
            dependencies: ["SwiftCrossUI"],
            swiftSettings: debugSwiftSettings
        ),
        .target(
            name: "AppKitBackend",
            dependencies: ["SwiftCrossUI", "SwiftCrossUIMetal", "NotificationProviders"]
                + (debugFeaturesEnabled ? ["InputEvent"] : []),
            swiftSettings: debugSwiftSettings
        ),
        .target(
            name: "GtkBackend",
            // InputEvent only when the debug features are on. Dropping the
            // dependency rather than only the code is the whole reason this
            // lives in the manifest: SwiftPM cannot make a target conditional,
            // but the manifest is Swift, so the list is built from the
            // environment and a release build does not link the module at all.
            // 僅在 debug 功能開啟時才依賴 InputEvent。「連依賴一起移除」而非「只移除程式碼」，
            // 正是此邏輯必須位於 manifest 中的全部理由：SwiftPM 無法讓 target 帶條件，但 manifest
            // 本身就是 Swift，因此該清單可由環境變數建構，release 建置根本不會連結該模組。
            dependencies: ["SwiftCrossUI", "Gtk", "CGtk", "DebugFeatures", "NotificationProviders", "WindowsPush", "CWindowsInputPane", "CWindowsAccessibility"]
                + (debugFeaturesEnabled ? ["InputEvent"] : []),
            swiftSettings: debugSwiftSettings
        ),
        .systemLibrary(
            name: "CGtk",
            pkgConfig: "gtk4",
            providers: [
                .brew(["gtk4"]),
                .apt(["libgtk-4-dev clang"]),
            ]
        ),
        .target(
            name: "Gtk",
            dependencies: ["CGtk", "GtkCHelpers"],
            exclude: ["LICENSE.md"]
        ),
        .executableTarget(
            name: "GtkExample",
            dependencies: ["Gtk"],
            resources: [.copy("GTK.png")]
        ),
        // Gtk helpers that we've implemented in C because they'd be difficult
        // or impossible to recreate in Swift
        .target(
            name: "GtkCHelpers",
            dependencies: ["CGtk"],
            // libepoxy, for the NV12 shader in gtk_nv12_gl.c. Not a new
            // dependency: GTK 4 already links it for its own renderer, so it is
            // present wherever GTK is. It is named explicitly because gtk4.pc
            // lists it as a private requirement, which pkg-config does not put
            // into --libs for a dynamically linked consumer.
            // libepoxy，供 gtk_nv12_gl.c 中的 NV12 shader 使用。這並非新的依賴：GTK 4 本身
            // 就為其算繪器連結它，因此凡有 GTK 之處必有它。此處明確指名，是因為 gtk4.pc 將
            // 它列為 private requirement，而 pkg-config 不會把這類項目放進動態連結消費者的
            // --libs 中。
            linkerSettings: [
                .linkedLibrary("epoxy"),
                // dwmapi, for the dark title bar in gtk_titlebar_theme.c. Windows
                // only, and not a new dependency there either -- it ships with the
                // OS and every windowed app already loads it through the shell.
                // dwmapi，供 gtk_titlebar_theme.c 中的深色標題列使用。僅限 Windows，且在該處也不是
                // 新的相依：它隨作業系統提供，任何具視窗的 app 都已透過 shell 載入它。
                .linkedLibrary("dwmapi", .when(platforms: [.windows])),
                // X11, for _NET_WM_STATE_ABOVE in gtk_window_level.c. Linux only; GTK 4 built
                // with its X11 backend already loads it. / X11,供 gtk_window_level.c 的 _NET_WM_STATE_ABOVE 使用。僅限 Linux。
                .linkedLibrary("X11", .when(platforms: [.linux])),
                // fontconfig, to add Windows' Segoe UI files under WSL (gtk_wsl_fonts.c). Pango
                // already loads it on Linux. / fontconfig,供 WSL 下加入 Windows 的 Segoe UI 檔(gtk_wsl_fonts.c)。Linux 上 Pango 已載入它。
                .linkedLibrary("fontconfig", .when(platforms: [.linux])),
            ]
        ),
        // Synthesised input, driven from a CSV file. Depends on nothing in this
        // package: it takes a window origin and a size and posts events, which
        // keeps it testable without a running app and stops backend concepts
        // leaking into it.
        //
        // README.md and plan/ are excluded because SwiftPM treats unrecognised
        // files in a target directory as resources and warns about them.
        .target(
            name: "InputEvent",
            exclude: ["README.md", "plan"]
        ),
        .target(
            name: "DebugFeatures",
            exclude: ["README.md"],
            swiftSettings: debugSwiftSettings
        ),
        .executableTarget(
            name: "GtkCodeGen",
            dependencies: [
                "XMLCoder",
                .product(name: "SwiftSyntaxBuilder", package: "swift-syntax"),
            ],
            exclude: ["GirFiles"]
        ),
        // The only backend of the five that had never been given the debug
        // define, checked back through every commit that touched
        // `debugSwiftSettings`: GtkBackend and DebugFeatures from 2026-08-21,
        // AppKitBackend and WinUIBackend from 08-26, SwiftCrossUI from 08-27,
        // AndroidBackend from 09-02. Each of those added a backend and left this
        // one out; it was never removed.
        //
        // The cost was silent, which is the point. This file already records why
        // `DebugFeatures.isEnabled` is preferred over `#if SCUI_DEBUG` -- an `#if`
        // on an undefined flag is not an error, it is a branch that quietly never
        // compiles -- and that is exactly what happened here on 2026-09-08: a
        // diagnostic added to `RootScrollHost` built cleanly, ran, and printed
        // nothing, costing a rebuild and a simulator run before the cause was
        // looked for in the manifest rather than in the code.
        //
        // 五個 backend 中唯一從未被賦予 debug 定義的一個。回溯每一次動到 `debugSwiftSettings` 的
        // commit:2026-08-21 的 GtkBackend 與 DebugFeatures、08-26 的 AppKitBackend 與
        // WinUIBackend、08-27 的 SwiftCrossUI、09-02 的 AndroidBackend。其中每一次都加入一個
        // backend、而每一次都漏掉這一個;它從來不是被移除的。
        //
        // 它的代價是靜默的,而那正是重點。本檔已經記載了為何偏好 `DebugFeatures.isEnabled` 而非
        // `#if SCUI_DEBUG`——對未定義的旗標使用 `#if` 不會報錯,只會安靜地永遠不編譯那個分支——
        // 而 2026-09-08 這裡發生的正是那件事:一段加進 `RootScrollHost` 的診斷編得乾乾淨淨、跑起來、
        // 什麼都沒印,在有人去翻 manifest 而非翻程式碼之前,已經花掉一次重建與一次模擬器執行。
        .target(
            name: "UIKitBackend",
            dependencies: ["SwiftCrossUI", "SwiftCrossUIMetal", "NotificationProviders"],
            swiftSettings: debugSwiftSettings
        ),
        .target(
            name: "WinUIBackend",
            dependencies: [
                "SwiftCrossUI",
                "NotificationProviders",
                "WindowsPush",
                "WinUIInterop",
                "CWindowsInputPane", "CWindowsAccessibility",
                // Added 2026-09-09 so this backend can say when a platform call
                // failed, instead of swallowing it with `try?`. GtkBackend has
                // had it since diagnostics were introduced; this is task #48
                // ("diagnostics reach UIKit and WinUI") moving, not finished.
                // A leaf module with no dependencies of its own, and `SCUI_DEBUG`
                // changes its CONTENTS rather than whether it is linked, so this
                // costs a release build nothing.
                // 於 2026-09-09 加入，好讓這個 backend 能夠說出「某次平台呼叫失敗了」，而不是用
                // `try?` 把它吞掉。GtkBackend 自診斷機制引入以來就有它；這是任務 #48（「診斷要送進
                // UIKit 與 WinUI」）在前進，尚未完成。它是一個本身沒有任何依賴的葉節點模組，而
                // `SCUI_DEBUG` 改變的是它的**內容**、而非它是否被連結，因此這對 release 建置不增加成本。
                "DebugFeatures",
                // Conditioning these on Windows was tried and did not help:
                // `swift test` builds every target in the package, so
                // WinUIBackend itself is compiled on Linux and swift-winui is
                // pulled in whatever the dependency conditions say. Tests run
                // on Windows instead. Left unconditional rather than carrying a
                // change that only looks like it does something.
                .product(name: "WinUI", package: "swift-winui"),
                // CoreWebView2.PermissionRequested for webViewMediaCapture (2026-12-19).
                // 供 webViewMediaCapture 使用 CoreWebView2.PermissionRequested(2026-12-19)。
                .product(name: "WebView2Core", package: "swift-winui"),
                .product(name: "UWP", package: "swift-winui"),
                .product(name: "CWinRT", package: "swift-winui"),
                .product(name: "WinAppSDK", package: "swift-winui"),
                .product(name: "WindowsFoundation", package: "swift-winui"),
                .product(name: "Mutex", package: "swift-mutex"),
            ] + (debugFeaturesEnabled ? ["InputEvent"] : []),
            swiftSettings: debugSwiftSettings,
            linkerSettings: [
                .linkedLibrary("d3d11", .when(platforms: [.windows])),
                .linkedLibrary("dxgi", .when(platforms: [.windows])),
            ]
        ),
        .target(
            name: "WinUIInterop",
            dependencies: [],
            // Direct2D, DirectWrite and WIC for SVG text (svg_text_mask.cpp); all
            // three ship with Windows. / 供 SVG 文字(svg_text_mask.cpp)使用的 Direct2D、DirectWrite 與 WIC,三者都隨 Windows 提供。
            linkerSettings: [
                .linkedLibrary("d2d1", .when(platforms: [.windows])),
                .linkedLibrary("dwrite", .when(platforms: [.windows])),
                .linkedLibrary("windowscodecs", .when(platforms: [.windows])),
                // D3D11 and DXGI for the composition graphics device (composition_surface.cpp).
                // 供 composition graphics device(composition_surface.cpp)使用的 D3D11 與 DXGI。
                .linkedLibrary("d3d11", .when(platforms: [.windows])),
                .linkedLibrary("dxgi", .when(platforms: [.windows])),
                // RoGetActivationFactory and strings for RichEditBox (rich_edit.cpp).
                // 供 RichEditBox(rich_edit.cpp)使用的 RoGetActivationFactory 與字串。
                .linkedLibrary("runtimeobject", .when(platforms: [.windows])),
            ]
        ),
        .target(name: "DummyBackend", dependencies: ["SwiftCrossUI"]),
        // WNS for both backends on Windows (remote push, ajni-push): the Swift provider and,
        // under it, the Windows App SDK PushNotificationManager over the raw WinRT ABI in C.
        // Both are empty off Windows, so GtkBackend on Linux and macOS links nothing new.
        // Windows 上兩個 backend 的 WNS(遠端推播,ajni-push):Swift provider,以及其下以 C 直接走 WinRT ABI 的
        // Windows App SDK PushNotificationManager。非 Windows 平台兩者皆為空，所以 Linux 與 macOS 上的 GtkBackend 不多連結任何東西。
        .target(name: "WindowsPush", dependencies: ["SwiftCrossUI", "CWindowsPush"]),
        .target(
            name: "CWindowsPush",
            linkerSettings: [
                .linkedLibrary("runtimeobject", .when(platforms: [.windows])),
                .linkedLibrary("ole32", .when(platforms: [.windows])),
            ]
        ),
        // Per-OS notification providers, shared by both backends on one OS (testapp/plan/plan-android-jni.md
        // section 6): UNUserNotificationCenter for AppKit, UIKit and GTK on macOS; Windows toasts for WinUI
        // and GTK on Windows. Linux (GTK only) and Android (one backend) keep theirs in the backend.
        // 各 OS 的通知 provider,由同一 OS 上的兩個 backend 共用:macOS 上 AppKit、UIKit 與 GTK 用
        // UNUserNotificationCenter;Windows 上 WinUI 與 GTK 用 Windows toast。Linux(只有 GTK)與 Android(一個 backend)放在 backend 裡。
        .target(
            name: "NotificationProviders",
            dependencies: ["SwiftCrossUI", "CWindowsNotifications"]
        ),
        // The touch keyboard's place on Windows (InputPane), for WinUIBackend and GtkBackend; empty off Windows.
        // Windows 上觸控鍵盤的位置(InputPane),供 WinUIBackend 與 GtkBackend 使用;非 Windows 平台為空。
        .target(
            name: "CWindowsInputPane",
            linkerSettings: [
                .linkedLibrary("runtimeobject", .when(platforms: [.windows])),
                .linkedLibrary("user32", .when(platforms: [.windows])),
            ]
        ),
        // UI Automation for WinUIBackend and GtkBackend on Windows; empty off Windows.
        // Windows 上供 WinUIBackend 與 GtkBackend 使用的 UI Automation;非 Windows 平台為空。
        .target(
            name: "CWindowsAccessibility",
            linkerSettings: [
                .linkedLibrary("uiautomationcore", .when(platforms: [.windows])),
                .linkedLibrary("runtimeobject", .when(platforms: [.windows])),
                .linkedLibrary("ole32", .when(platforms: [.windows])),
                .linkedLibrary("oleaut32", .when(platforms: [.windows])),
                .linkedLibrary("user32", .when(platforms: [.windows])),
            ]
        ),
        // Windows.UI.Notifications through WRL behind a C interface; empty off Windows.
        // 經由 WRL、以 C 介面包裝的 Windows.UI.Notifications;非 Windows 平台為空。
        .target(
            name: "CWindowsNotifications",
            linkerSettings: [
                .linkedLibrary("runtimeobject", .when(platforms: [.windows])),
                .linkedLibrary("ole32", .when(platforms: [.windows])),
                .linkedLibrary("shell32", .when(platforms: [.windows])),
                .linkedLibrary("advapi32", .when(platforms: [.windows])),
            ]
        ),

        .executableTarget(
            name: "LayoutPerformanceBenchmark",
            dependencies: [
                .product(name: "Benchmark", package: "swift-benchmark"),
                "SwiftCrossUI",
                "DummyBackend",
            ] + additionalLayoutPerformanceBenchmarkDependencies,
            path: "Benchmarks/LayoutPerformanceBenchmark",
            swiftSettings: layoutPerformanceSwiftSettings
        ),
        .macro(
            name: "SwiftCrossUIMacrosPlugin",
            dependencies: [
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
                .product(name: "MacroToolkit", package: "swift-macro-toolkit"),
            ],
            swiftSettings: swiftSettings
        ),

    ]
)

// Newer versions of swift-log only support Swift >=6.1, and SwiftPM doesn't
// seem to want to use the tools-version of the package during resolution
// (even though I could swear it has in the past), so we have to change the
// version requirement based on compiler version.
#if compiler(<6.1)
    package.dependencies.append(
        .package(
            url: "https://github.com/apple/swift-log.git",
            .upToNextMinor(from: "1.6.4")
        )
    )
#else
    package.dependencies.append(
        .package(
            url: "https://github.com/apple/swift-log.git",
            from: "1.6.4"
        )
    )
#endif

// Declared unconditionally, unlike the Android targets below. SwiftPM prunes
// Package.resolved to the dependencies the manifest actually reaches, so gating
// these too made the lockfile depend on SCUI_ANDROID: resolving without it
// dropped nine Android pins (24 -> 15), and resolving with it put them back.
// Every ordinary build rewrote the file. Keeping the declarations here costs an
// unused dependency on non-Android hosts and keeps the lockfile stable.
package.dependencies += [
    .package(
        url: "https://github.com/moreSwift/AndroidKit",
        .upToNextMinor(from: "0.8.1")
    ),
    // Held below 2.1.1. AndroidKit 0.8.1 asks for swift-android-native "from: 2.0.0", and
    // 2.1.1 and 2.1.2 (2026-12-20) add an AndroidMedia target, which AndroidKit also declares:
    // every Android build that resolved afresh failed with "multiple packages (androidkit,
    // swift-android-native) declare targets with a conflicting name: AndroidMedia" (CI runs
    // 50908052774, 50908148106, 50908163479). Here it holds this package and its Package.resolved.
    // The test apps resolve their own package, and SwiftPM drops a dependency that none of a
    // dependency's targets uses, so testapp/compile.zsh copies this line, which must stay on one
    // line, into their manifest for Android (CI run 50917141200 still resolved 2.1.2 without it).
    // Lift it once AndroidKit stops declaring AndroidMedia itself.
    // 限制在 2.1.1 以下。AndroidKit 0.8.1 要求「from: 2.0.0」,而 2.1.1、2.1.2(2026-12-20)新增了 AndroidKit 也宣告的
    // AndroidMedia target。測試 app 自行解析套件，且 SwiftPM 會略過依賴套件中沒有 target 使用的依賴，所以 compile.zsh
    // 會把這一行(必須維持單行)抄進 Android 測試 app 的 manifest。等 AndroidKit 不再自己宣告 AndroidMedia 再解除。
    .package(url: "https://github.com/swift-android-sdk/swift-android-native.git", "2.0.1"..<"2.1.1"),
    // Pinned by revision to raliclo/swift-java branch ajni-method-id-cache
    // (503008e9, one commit on the fork's 0.5.1 tag e04c0ed6). It caches class
    // refs, method IDs and field IDs; before it every call looked its method up
    // by name (P96's first frame on Android, 2026-10-24). AndroidKit, SwiftJavaLang
    // and SwiftKotlin still name stackotter's URL; the identity is the same, so SwiftPM
    // builds this one for all of them and warns "Conflicting identity" once for each.
    // 以 revision 鎖定 raliclo/swift-java 的 ajni-method-id-cache 分支(503008e9,fork 0.5.1 標籤 e04c0ed6 之上一個提交)。
    // 它快取 class 參照、method ID 與 field ID;在此之前每個呼叫都以名稱查找方法(P96 在 Android 上的第一幀,2026-10-24)。
    // AndroidKit、SwiftJavaLang 與 SwiftKotlin 仍指向 stackotter 的網址；套件識別相同，所以 SwiftPM 讓它們全都使用這一份，並各警告一次
    // 「Conflicting identity」。
    .package(
        url: "https://github.com/raliclo/swift-java",
        revision: "503008e90bbe71682b2fc4250cd8756ea53ac82c"
    ),
]

// Add AndroidBackend if the Swift version is new enough and we're not using xcodebuild
if androidBackendSupported {
    package.products.append(
        .library(name: "AndroidBackend", type: libraryType, targets: ["AndroidBackend"])
    )

    package.targets += [
        .target(
            name: "AndroidBackend",
            dependencies: [
                "SwiftCrossUI",
                "AndroidBackendShim",
                // For AndroidSynthesiser, which is registered with InputEvent's
                // SynthesiserRegistry so `-actionfile` works here. InputEvent
                // cannot build it itself: an Android touch is posted into a view
                // hierarchy owned by this module's Activity, and InputEvent has
                // no dependencies at all by design.
                // 供 AndroidSynthesiser 使用；它會註冊到 InputEvent 的 SynthesiserRegistry，
                // 使 `-actionfile` 在此處可用。InputEvent 無法自行建構它：Android 的觸控事件是
                // 投遞進一個由本模組的 Activity 所擁有的 view 階層，而 InputEvent 依設計沒有任何
                // 依賴。
                "InputEvent",
                .product(name: "Mutex", package: "swift-mutex"),
                .product(name: "DequeModule", package: "swift-collections"),

                // These two dependencies have to be marked as only included on Android
                // (even though this target is only used on Android) because SwiftPM requires
                // every library product to only include dependencies matching the package's
                // minimum platform requirements (even when not compiling said product)
                .product(
                    name: "AndroidKit",
                    package: "AndroidKit",
                    condition: .when(platforms: [.android])
                ),
                .product(
                    name: "SwiftJavaStatic",
                    package: "swift-java",
                    condition: .when(platforms: [.android])
                ),
            ],
            exclude: ["Kotlin", "KotlinFirebase", "KotlinHandoff"],
            // `debugSwiftSettings`, as AppKitBackend and GtkBackend have.
            //
            // Without it `#if SCUI_DEBUG` is never true in this target, so the
            // `ActionFileReplay.replayIfRequested()` call in `show(window:)`
            // was compiled out. Measured: the flag arrived, CommandLine.arguments
            // held it, the replay code was linked into libP12.so, "Show window"
            // was logged, and nothing replayed -- because the one line that
            // starts a replay was not in the build. A gate that is written and
            // never true is the same failure as an option that is parsed and
            // dropped.
            //
            // 加上 `debugSwiftSettings`，與 AppKitBackend、GtkBackend 相同。
            //
            // 少了它，`#if SCUI_DEBUG` 在本 target 中永遠不為真，因此 `show(window:)` 中的
            // `ActionFileReplay.replayIfRequested()` 呼叫被編譯掉了。實測：旗標送達了、
            // CommandLine.arguments 也持有它、重放程式碼也連結進了 libP12.so、"Show window" 也記錄了，
            // 而什麼都沒重放——因為「啟動重放的那一行」根本不在這個建置裡。一個寫了卻永不為真的閘門，
            // 與一個被解析後丟掉的選項，是同一種失敗。
            swiftSettings: debugSwiftSettings
        ),
        // SCUI_JNI_COUNT=1 compiles in perf.c's JNI call counter, for perf-compare.yml
        // (testapp/plan/plan-android-jni.md, section 4). Read when the manifest is evaluated,
        // as SCUI_DEBUG is; compile.zsh drops the cached manifests when either changes.
        // SCUI_JNI_COUNT=1 時編入 perf.c 的 JNI 呼叫計數器，供 perf-compare.yml 使用(plan-android-jni.md 第 4 節)。
        // 與 SCUI_DEBUG 一樣在求值 manifest 時讀取;兩者任一改變時 compile.zsh 會清掉快取的 manifest。
        .target(
            name: "AndroidBackendShim",
            cSettings: env["SCUI_JNI_COUNT"] == "1" ? [.define("SCUI_JNI_COUNT")] : []
        ),
    ]
}

// Remove the backends this host cannot compile. See SCUI_HOST_BACKENDS_ONLY at
// the top of this file for what this is for and why it is opt-in.
//
// Done here rather than by editing the literals above because `Package` is a
// class whose members are mutable, and the AndroidBackend block directly above
// already establishes that shape -- the arrays are built once and adjusted
// afterwards. The package *dependencies* are deliberately left in place: they
// are what Package.resolved is computed from, and dropping them here would make
// the resolved file drift between a normal build and a host test run. Nothing
// is built from a dependency no target names.
//
// 移除本主機無法編譯的 backend。用途與為何採 opt-in，見本檔開頭的 SCUI_HOST_BACKENDS_ONLY。
//
// 於此處處理而非直接修改上方的字面陣列，是因為 `Package` 是類別且其成員可變，而正上方的
// AndroidBackend 區塊已確立此種寫法——陣列先建好，之後再調整。套件層級的 dependencies 則
// 刻意保留：Package.resolved 是由它們計算而來，在此移除會使該檔在一般建置與主機測試執行
// 之間產生漂移。沒有任何 target 指名的 dependency 不會被建置。
if hostBackendsOnly {
    // Which targets the host cannot compile, per host. This used to be the
    // macOS answer written as a constant, which is why the flag worked there
    // and nowhere else. On Linux it left AppKitBackend in the package, and
    // `import AppKit` is unguarded. On Windows it removed WinUIBackend -- the
    // one backend that host actually builds -- while leaving GtkCHelpers to
    // look for <gtk/gtk.h>, which is where a Windows `swift test` stops.
    //
    // Neither of those headers is ours to supply. <wtypesbase.h> comes with the
    // Windows SDK and <gtk/gtk.h> with GTK 4; vendoring either would mean
    // shipping someone else's SDK, and a lone header would not compile anyway.
    // The fix is to not build the target on a host that cannot.
    //
    // 本主機無法編譯的 target，依主機而定。此處原本寫死的是 macOS 的答案，這正是該旗標只在
    // macOS 有效的原因。在 Linux 上它會把 AppKitBackend 留在套件中，而其 `import AppKit`
    // 並無條件防護；在 Windows 上它移除的是 WinUIBackend——該主機唯一真正會建置的 backend
    // ——卻留下 GtkCHelpers 去尋找 <gtk/gtk.h>，而 Windows 上的 `swift test` 正是停在該處。
    //
    // 這兩個標頭都不是我們該提供的：<wtypesbase.h> 隨 Windows SDK 發布、<gtk/gtk.h> 隨 GTK 4
    // 發布，內建任一個都等同散布他人的 SDK，而且單獨一個標頭本來也無法編譯。正確的做法是
    // 不要在無法編譯它的主機上建置該 target。
    #if os(macOS)
        let unbuildableOnHost: Set<String> = ["WinUIBackend", "UIKitBackend"]
    #elseif os(Windows)
        // GTK can be installed on Windows and testapp/compile.zsh -gtk4 does
        // exactly that, so these are not unbuildable in principle -- they are
        // unbuildable for a bare `swift test`, which sets none of the pkg-config
        // and -Xcc paths that build needs. Dropping them is what this flag is
        // for: the host backend here is WinUIBackend.
        //
        // GTK 在 Windows 上是可以安裝的，testapp/compile.zsh -gtk4 正是在做這件事，因此這些
        // target 並非原理上無法建置——它們是對「未經設定的 `swift test`」而言無法建置，因為
        // 該指令不會設定建置所需的 pkg-config 與 -Xcc 路徑。移除它們正是此旗標的用途：此處的
        // 主機 backend 是 WinUIBackend。
        let unbuildableOnHost: Set<String> = [
            "AppKitBackend",
            "UIKitBackend",
            "GtkBackend",
            "Gtk",
            "GtkExample",
            "GtkCHelpers",
            "CGtk",
        ]
    #else
        let unbuildableOnHost: Set<String> = [
            "AppKitBackend",
            "UIKitBackend",
            "WinUIBackend",
        ]
    #endif

    package.targets.removeAll { unbuildableOnHost.contains($0.name) }
    package.products.removeAll { unbuildableOnHost.contains($0.name) }

    // Then drop every dependency naming one of them, wherever it appears.
    //
    // A dependency on a target the manifest does not declare is a hard error,
    // so removing a target means finding its every mention. That was done by
    // hand, at one site, guarded by `if !hostBackendsOnly` -- and the guard was
    // written into the macOS branch of defaultBackendDependencies and not the
    // branch beside it, so on Linux the flag failed with "Source files for
    // target WinUIBackend should be located under 'Sources/WinUIBackend'". A
    // sweep cannot miss a site the way a hand-written guard can, and it is why
    // no such guard is needed above.
    //
    // 接著移除任何指名這些 target 的 dependency，無論它出現在何處。
    //
    // 依賴一個 manifest 未宣告的 target 會直接報錯，因此移除 target 就必須找出它的每一處提及。
    // 該工作原本是手動完成的，只處理了一個位置，以 `if !hostBackendsOnly` 防護——而該防護寫在
    // defaultBackendDependencies 的 macOS 分支中，卻沒有寫進緊鄰的另一個分支，於是在 Linux 上
    // 此旗標會以「Source files for target WinUIBackend should be located under
    // 'Sources/WinUIBackend'」失敗。全面掃過一遍不會像手寫防護那樣漏掉某處，這也是上方不再
    // 需要任何此類防護的原因。
    for target in package.targets {
        target.dependencies.removeAll { dependency in
            switch dependency {
                case .targetItem(let name, _), .byNameItem(let name, _):
                    return unbuildableOnHost.contains(name)
                default:
                    return false
            }
        }
    }
}

// Swift 6 language mode on every target: the default of this manifest's tools-version 6.0.
// Until 2026-12-10 every target was pinned to v5 here and lifted one at a time through a
// `migratedToSwift6` list, with a check that caught typos in it. The last six -- the two test
// targets, LayoutPerformanceBenchmark, GtkCodeGen, GtkExample and _SwiftCrossUIPortingKit --
// were lifted that day and the pin was removed, so a new target starts on Swift 6. The removed
// code and its notes, including how AndroidBackend got past `CommandLine.arguments`, are in
// `git log -S migratedToSwift6 -- Package.swift`.
//
// 所有 target 都使用 Swift 6 語言模式，也就是本 manifest 的 tools-version 6.0 的預設。
// 2026-12-10 之前，這裡把每個 target 都釘在 v5,再經由 `migratedToSwift6` 清單逐一解除，並有一道檢查抓清單裡的
// 打錯字。最後六個(兩個測試 target、LayoutPerformanceBenchmark、GtkCodeGen、GtkExample 與
// _SwiftCrossUIPortingKit)於當天解除，釘選也一併移除，因此新的 target 一開始就是 Swift 6。被移除的程式碼與
// 說明(包括 AndroidBackend 如何越過 `CommandLine.arguments`)可用 `git log -S migratedToSwift6 -- Package.swift` 查到。
