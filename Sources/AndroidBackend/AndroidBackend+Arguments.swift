import AndroidApp
import AndroidContent
import Foundation
import SwiftJava
@_spi(Backends) import SwiftCrossUI

/// The stdlib setter `CommandLine.arguments = ...` used to call, reached by its
/// symbol because the Swift declaration is gone.
///
/// **The obsoletion is a COMPILE-TIME gate, not a removal.** `swift 6.0`
/// obsoleted the setter, and the symbol is still exported by the runtime --
/// verified against the Android SDK this package builds with:
///
///     nm -D libswiftCore.so | grep 11CommandLineO9arguments
///     $ss11CommandLineO9argumentsSaySSGvsZ  ->  static CommandLine.arguments.setter
///
/// **`__owned` is the part that has to be right.** A Swift function parameter is
/// passed `@guaranteed` by default; a property setter takes its value
/// `@owned`. Declared without it the array would be released once too few and
/// leak, or once too many and crash -- and neither shows up as a build error.
/// It is spelled here rather than left to the default for exactly that reason.
///
/// **WHAT THIS BUYS, so the risk is weighed against something.** Without it
/// `AndroidBackend` cannot move to Swift 6, because a language mode is per
/// TARGET and this one statement is the only thing in the target that Swift 6
/// rejects. The alternative tried first -- a one-file target still on v5 --
/// builds under `swift build` and vanishes under `swift build --product`, which
/// is what swift-bundler runs.
///
/// **WHAT IT COSTS.** A hand-written mangled symbol is not covered by any
/// source-compatibility promise. If a future runtime drops it the link fails,
/// which is loud; if the calling convention ever changes it does not, which is
/// not. P70 and P57 are the check: both take launch flags, and a flag that
/// stops arriving is visible on screen.
///
/// `CommandLine.arguments = ...` 過去所呼叫的那個標準函式庫 setter;因為 Swift 宣告已不存在,改以
/// **符號**抵達它。
///
/// **那個廢除是一道編譯期的閘門,不是移除。** Swift 6.0 廢除了該 setter,而 runtime 仍然匯出那個符號
/// ——這是在本套件建置所用的 Android SDK 上**查證**過的(指令與輸出見上)。
///
/// **`__owned` 是非對不可的那一部分。** Swift 函式參數預設以 `@guaranteed` 傳遞;而一個 property
/// setter 取得它的值是 `@owned`。少了它,那個陣列會少釋放一次而洩漏、或多釋放一次而崩潰——而兩者都
/// **不會**表現為建置錯誤。此處明寫而不依賴預設,正是為了這個理由。
///
/// **它換到什麼,好讓風險有東西可以權衡。** 少了它,`AndroidBackend` 無法遷到 Swift 6,因為語言模式
/// 是以 **target** 為單位的,而這一個陳述句是整個 target 裡唯一被 Swift 6 拒絕的東西。先前試過的替代
/// 方案——一個仍停留在 v5 的單檔 target——在 `swift build` 下建得起來,而在 `swift build --product`
/// 下消失,後者正是 swift-bundler 所執行的。
///
/// **它的代價。** 一個手寫的 mangled 符號不受任何原始碼相容性承諾保護。若未來的 runtime 拿掉它,連結
/// 會失敗——那很大聲;若呼叫慣例哪天改變,則不會——那不大聲。P70 與 P57 就是那道檢查:兩者都吃啟動
/// 旗標,而一個「送不到的旗標」在畫面上看得見。
@_silgen_name("$ss11CommandLineO9argumentsSaySSGvsZ")
private func setCommandLineArguments(_ arguments: __owned [String])

/// Command-line arguments for a platform that has no command line.
///
/// Without this, `entrypoint` would call `main` with no arguments at all.
/// Everything downstream reads `CommandLine.arguments`, so on Android
/// `--debug` would never be seen, ``DebugFeatures/isEnabled`` would always be
/// false, and `-actionfile` could not be delivered even though every other
/// platform honours it: an option that is accepted and does nothing.
///
/// An Android activity is started with an `Intent`, and an intent carries
/// extras. `adb shell am start ... --es scui_args "--debug -actionfile /data/local/tmp/x.actions"`
/// puts a string there, and this turns that string into argv before `main` runs,
/// so nothing downstream needs to know Android is different.
///
/// **The string is split into words with shell quoting** (`LaunchArgumentWords`).
/// It used to be split on every space, so `--title "Dr Lin"` arrived as two
/// arguments and scripts wrote `+` for the space. Now single quotes, double
/// quotes and backslashes work as in sh, and an unquoted string splits exactly
/// as it always did, so the existing scripts are unchanged.
///
/// 給一個沒有命令列的平台的命令列引數。
///
/// 少了它，`entrypoint` 呼叫 `main` 時完全沒有任何引數。而下游的一切都讀取 `CommandLine.arguments`，
/// 因此在 Android 上 `--debug` 永遠不會被看見、``DebugFeatures/isEnabled`` 恆為 false，而
/// `-actionfile` 即使其他每個平台都遵守它，仍然無法送達——一個被接受卻什麼都不做的選項。
///
/// Android 的 activity 是由 `Intent` 啟動的，而 intent 可攜帶 extra。
/// `adb shell am start ... --es scui_args "--debug -actionfile /data/local/tmp/x.actions"` 會在其中放進一個
/// 字串，本檔則在 `main` 執行之前把該字串轉成 argv，使下游完全不需要知道 Android 有何不同。
///
/// **字串以 shell 的引號規則切成詞**(`LaunchArgumentWords`)。以前遇到空白就切，所以 `--title "Dr Lin"`
/// 會變成兩個參數，腳本只好用 `+` 代替空白。現在單引號、雙引號與反斜線都照 sh 的規則運作，而不含引號的
/// 字串切法和以前完全一樣，既有腳本不受影響。
extension Activity {
    /// Not in AndroidKit's generated `Activity`, so it is bound here.
    /// AndroidKit 產生的 `Activity` 中沒有這個方法，因此在此處綁定。
    @JavaMethod
    func getIntent() -> Intent!

    /// Whether this activity's window is the one taking input.
    ///
    /// False while a popup is showing -- a Spinner dropdown, a `PopupMenu` --
    /// because those are separate windows. `AndroidSynthesiser` uses it to say
    /// so rather than dispatch into nothing.
    ///
    /// 本 activity 的視窗是否為正在接收輸入的那一個。
    ///
    /// 當某個彈出視窗顯示中時為 false——Spinner 的下拉、`PopupMenu`——因為那些是獨立的視窗。
    /// `AndroidSynthesiser` 以它來如實說明，而不是把事件投遞到空無一物之中。
    @JavaMethod
    func hasWindowFocus() -> Bool
}

enum AndroidLaunchArguments {
    /// The intent extra the harness writes. Namespaced, because an extra key is
    /// global to the intent and a plain name like `args` would collide with
    /// anything else that had the same idea.
    /// harness 所寫入的 intent extra。加上命名空間，因為 extra 的鍵在 intent 中是全域的，
    /// 而 `args` 這種樸素名稱會與任何有相同想法的東西相撞。
    static let extraKey = "scui_args"

    /// argv for `main`, with the executable name first.
    ///
    /// `argv[0]` is conventionally the program, and code that skips it -- as
    /// argument parsers do -- would otherwise eat the first real flag.
    ///
    /// 給 `main` 的 argv，第一項為執行檔名稱。
    ///
    /// `argv[0]` 依慣例是程式本身，而會跳過它的程式碼——引數解析器就是如此——否則會吃掉第一個
    /// 真正的旗標。
    static func read(from activity: Activity?) -> [String] {
        var arguments = ["SwiftCrossUIApp"]

        guard
            let activity,
            let intent = activity.getIntent(),
            let raw = intent.getStringExtra(extraKey) as String?,
            !raw.isEmpty
        else {
            return arguments
        }

        arguments.append(contentsOf: LaunchArgumentWords.split(raw))

        // Logged unconditionally, because "did the flag arrive" is exactly the
        // question this file exists to answer and it cannot be asked any other
        // way: an Android app has no console, and a flag that failed to arrive
        // looks identical to a flag that arrived and did nothing. `adb shell am
        // start` will happily mangle the extra -- an unquoted value is
        // re-split by the device's shell, and `am` then reads `-actionfile` as
        // `-a ctionfile` -- and the only evidence is this line.
        //
        // 無條件記錄，因為「那個旗標到底有沒有送達」正是本檔存在所要回答的問題，而它沒有別的方式
        // 可問：Android app 沒有主控台，而「沒送達的旗標」與「送達了卻什麼都沒做的旗標」看起來
        // 完全一樣。`adb shell am start` 很樂意把那個 extra 弄壞——未加引號的值會被裝置端的 shell
        // 重新斷詞，接著 `am` 就把 `-actionfile` 讀成 `-a ctionfile`——而唯一的證據就是這一行。
        // Assigned, not just handed to `main`.
        //
        // `CommandLine.arguments` does not come from the argv `main` was called
        // with. On Android the Swift runtime captures argc/argv at real process
        // entry -- the JVM's, whose command line is the package name -- and
        // `main` here is called later, from JNI, with an argv this file built.
        // So passing argv alone left `CommandLine.arguments` reading
        // "dev.swiftcrossui.testapp.p12" and every flag invisible. Measured:
        // the launch-argument line below printed the flags, the replay never
        // started, and the built library contained the replay code all along.
        //
        // `CommandLine.arguments` is a stored `static var` in the standard
        // library, so it can be replaced. argv is still passed to `main` for
        // anything that reads argv directly.
        //
        // 直接指派，而不只是交給 `main`。
        //
        // `CommandLine.arguments` 並非來自呼叫 `main` 時所帶的 argv。在 Android 上，Swift runtime
        // 是在「真正的行程進入點」捕捉 argc/argv 的——也就是 JVM 的，其命令列是套件名稱——而此處的
        // `main` 是稍後由 JNI 呼叫、帶著本檔所建構的 argv。因此只傳 argv 會讓
        // `CommandLine.arguments` 讀到 "dev.swiftcrossui.testapp.p12"，所有旗標都不可見。實測：
        // 下方那行 launch argument 印出了旗標、重放卻從未開始，而已建置的函式庫自始就含有重放程式碼。
        //
        // `CommandLine.arguments` 在標準函式庫中是一個已儲存的 `static var`，因此可以被取代。argv
        // 仍然會傳給 `main`，供任何直接讀取 argv 的東西使用。
        setCommandLineArguments(arguments)

        log("launch arguments: \(arguments.dropFirst().joined(separator: " "))")
        log("CommandLine.arguments: \(CommandLine.arguments.joined(separator: " "))")

        return arguments
    }

    /// Hands the strings to `main` as a C `argv`.
    ///
    /// Deliberately never freed. `main` does not return until the process ends,
    /// and `CommandLine.arguments` reads through this pointer for the life of
    /// the app, so freeing it would be freeing something still in use.
    ///
    /// 以 C 的 `argv` 形式把這些字串交給 `main`。
    ///
    /// 刻意不釋放。`main` 在行程結束前不會返回，而 `CommandLine.arguments` 在 app 的整個生命週期中
    /// 都透過這個指標讀取，因此釋放它等於釋放一個仍在使用中的東西。
    static func withArgv<Result>(
        _ arguments: [String],
        _ body: (Int32, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Result
    ) -> Result {
        let argv = UnsafeMutableBufferPointer<UnsafeMutablePointer<CChar>?>.allocate(
            capacity: arguments.count + 1
        )
        for (index, argument) in arguments.enumerated() {
            argv[index] = strdup(argument)
        }
        argv[arguments.count] = nil
        return body(Int32(arguments.count), argv.baseAddress)
    }
}
