import Android
import AndroidApp
import AndroidOS
import AndroidView
import Foundation
import InputEvent
import Synchronization
import SwiftJava

// `AndroidKit` is deliberately not imported here, and neither is
// `AndroidGraphics`. AndroidKit re-exports the whole set, which brings in
// `android.graphics.Point` -- ambiguous against this file's `Point` -- and
// `android.view.InputEvent`, whose name shadows the MODULE `InputEvent` so that
// `InputEvent.Point` resolves to a member of the Java class and fails. Naming
// the three submodules that are actually used avoids both.
//
// 此處刻意不 import `AndroidKit`，也不 import `AndroidGraphics`。AndroidKit 會轉出整組模組，
// 其中帶進 `android.graphics.Point`——與本檔的 `Point` 產生歧義——以及 `android.view.InputEvent`，
// 後者的名稱會遮蔽 `InputEvent` 這個**模組**，使 `InputEvent.Point` 被解析為該 Java 類別的成員
// 而失敗。改為指名實際用到的三個子模組，可同時避開這兩者。

@_spi(Backends) import SwiftCrossUI

/// Spelled out because this file deliberately imports submodules rather than `AndroidKit`, and
/// because a bare `KeyEvent` next to this module's `Key` invites exactly the confusion the import
/// comment above is about.
/// 明寫出來,因為本檔刻意 import 各子模組而非 `AndroidKit`;也因為一個光禿禿的 `KeyEvent` 擺在本模組的
/// `Key` 旁邊,正好會招來上方那段 import 註解所談的那種混淆。
private typealias AndroidKeyEvent = AndroidView.KeyEvent

/// Replaying an action file on Android, by posting touches into the app's own
/// activity.
///
/// The other three synthesisers reach a system API directly -- `SendInput`,
/// XTEST through a subprocess, AppKit -- and `InputEvent` builds them itself.
/// Android's events go into a view hierarchy owned by an `Activity`, and the
/// activity belongs to this module, which already depends on `InputEvent`. So
/// this registers itself through ``SynthesiserRegistry`` rather than being
/// constructed there.
///
/// **In-process, like AppKit's and unlike the other two.** `Activity.dispatchTouchEvent`
/// delivers to this app's own window. Nothing here can drive another
/// application, which is the failure `SendInput` and XTEST can have and cannot
/// report.
///
/// **Keys.** ``Key`` maps to `KeyEvent`'s keycodes, with the held modifiers
/// tracked so that a `keydown` for shift reaches the next row as a meta state.
/// The keys Android genuinely has no code for -- F13 through F20 -- are refused
/// BY NAME rather than the whole verb being refused, so a file that uses F5
/// works and a file that uses F13 is told which row is the problem.
///
/// 在 Android 上重放動作檔——把觸控事件投遞進 app 自己的 activity。
///
/// 另外三個 synthesiser 各自直接取用一個系統 API——`SendInput`、經由子行程的 XTEST、AppKit
/// ——而 `InputEvent` 有能力自行建構它們。Android 的事件則要進入一個由 `Activity` 所擁有的 view
/// 階層，而該 activity 屬於本模組，而本模組本就依賴 `InputEvent`。因此此處透過
/// ``SynthesiserRegistry`` 自行註冊，而不是在那邊被建構。
///
/// **在行程內，與 AppKit 相同、與另外兩者不同。** `Activity.dispatchTouchEvent` 只會投遞到本 app
/// 自己的視窗。此處的任何東西都無法驅動另一個應用程式——而那正是 `SendInput` 與 XTEST 可能發生、
/// 且無法回報的失敗。
///
/// **按鍵。** ``Key`` 對到 `KeyEvent` 的 keycode,並追蹤被按住的修飾鍵,好讓一列 shift 的 `keydown`
/// 能以 meta state 的形式抵達下一列。Android 確實沒有對應碼的那些鍵——F13 到 F20——是**逐一具名**拒絕的,
/// 而不是整個動作一起拒絕;因此用到 F5 的檔案能跑,用到 F13 的檔案會被告知是哪一列有問題。
final class AndroidSynthesiser: Synthesiser, @unchecked Sendable {
    /// Points to pixels.
    ///
    /// An action file is written in points so it survives being replayed at a
    /// different display density; `MotionEvent` takes pixels. This is the one
    /// conversion between them and it happens at the last moment, as it does in
    /// the other three.
    ///
    /// 點轉換為像素。
    ///
    /// 動作檔以「點」書寫，如此才能在不同的顯示密度下重放；而 `MotionEvent` 接受的是像素。此處是
    /// 兩者之間唯一的換算，且與另外三者相同，發生在最後一刻。
    private let density: Double

    /// The last position a `move` row named, so a `click` with no coordinates
    /// has somewhere to land.
    ///
    /// A `click` row may omit its point, meaning "where the pointer already
    /// is". Android has no pointer that persists between events -- every
    /// `MotionEvent` carries its own coordinates -- so the position a file
    /// implies has to be remembered here.
    ///
    /// 上一個 `move` 列所指名的位置，好讓沒有座標的 `click` 有地方可落下。
    ///
    /// `click` 列可以省略座標，意思是「指標目前所在之處」。Android 沒有「在事件之間持續存在的
    /// 指標」——每一個 `MotionEvent` 都自帶座標——因此「檔案所隱含的那個位置」必須在此處記住。
    private var lastPoint: (x: Double, y: Double) = (0, 0)

    init(layoutScale: Double?) {
        if let layoutScale, layoutScale > 0 {
            density = layoutScale
        } else {
            // The activity's own density, not the display's. It is what the
            // backend laid the widgets out against, and where the two differ it
            // is the toolkit's number that a coordinate means -- the lesson
            // `WindowGeometry.scale` records from the Windows GTK 4 case.
            // 使用 activity 自身的密度，而非顯示器的。那是 backend 排版 widget 時所依據的數字；
            // 而在兩者不同之處，座標所依據的是 toolkit 的那一個——這正是 `WindowGeometry.scale`
            // 從 Windows 上 GTK 4 的案例所記下的教訓。
            // Read on the main thread, because the activity is main-actor
            // state. A synthesiser is built off the main thread -- the replay
            // runs there -- so this is the one hop `init` needs.
            // 在主執行緒上讀取，因為該 activity 屬於 main actor 的狀態。synthesiser 是在主執行緒
            // 之外被建構的——重放本就在那裡執行——因此這是 `init` 唯一需要的一次跳轉。
            density = Self.onMainThread {
                guard let activity = AndroidBackend.activity else { return 1.0 }
                guard let metrics = activity.getResources()?.getDisplayMetrics() else { return 1.0 }
                return Double(metrics.density)
            }
        }
    }

    /// Whether the root host was seen to come to rest; see `currentWindowGeometry`.
    /// 是否已看到 root 宿主不再移動;見 `currentWindowGeometry`。
    private var settled = false

    /// The window a `focus` row named, by token; `nil` is the first window, where
    /// every file starts. Each later window is an activity of its own, so a file
    /// that opens one has a second place to press; without `focus`, P81's
    /// `taplabel sheet` would press window A's button with window B in front.
    /// `focus` 列所指名的視窗(以 token 記);`nil` 是第一個視窗，每個檔案都從那裡開始。之後的每個視窗都是自己的
    /// activity,所以開了第二個視窗的檔案有第二個地方可按；少了 `focus`,P81 的 `taplabel sheet` 會在 window B
    /// 位於前景時按到 window A 的按鈕。
    private var focusedToken: String?

    /// The focused window. Main thread only. / 目前聚焦的視窗。只能在主執行緒呼叫。
    @MainActor private func targetWindow() -> AndroidBackend.Window? {
        let token = focusedToken
        return AndroidBackend.windows.first(where: { $0.window?.token == token })?.window
    }

    /// The focused window's activity. Main thread only. / 目前聚焦視窗的 activity。只能在主執行緒呼叫。
    @MainActor private func targetActivity() -> Activity? {
        guard let token = focusedToken else { return AndroidBackend.activity }
        return AndroidBackendHelpers(environment: AndroidBackend.env).windowActivity(token)
    }

    /// Every later row goes to the open window with this exact title. A window
    /// whose activity has not started yet is refused by name, as an unknown
    /// title is, rather than pressed into the first window.
    /// 之後的每一列都送到標題完全相同的已開啟視窗。activity 尚未啟動的視窗與未知標題一樣，會指名拒絕，
    /// 而不是改按到第一個視窗。
    func focusWindow(titled title: String) throws {
        let found = Self.onMainThread { () -> (token: String?, error: String?) in
            let open = AndroidBackend.windows.compactMap(\.window).filter { $0.isOpen || $0.token == nil }
            guard let window = open.first(where: { $0.title == title }) else {
                let titles = open.map { "'\($0.title)'" }.joined(separator: ", ")
                return (nil, "no open window with that exact title; open titles are \(titles)")
            }
            if let token = window.token,
                AndroidBackendHelpers(environment: AndroidBackend.env).windowActivity(token) == nil
            {
                return (nil, "the window is open but its activity has not started yet")
            }
            return (window.token, nil)
        }
        if let error = found.error {
            throw SynthesiserError.unsupported("focus '\(title)': \(error)")
        }
        focusedToken = found.token
        settled = false
    }

    /// Changes with `focus`, so the replay measures the new window's geometry.
    /// 隨 `focus` 改變，讓重放重新量測新視窗的幾何。
    func currentWindowIdentity() -> Int {
        focusedToken.map { $0.hashValue | 1 } ?? 1
    }

    /// Zero origin and the density as scale.
    ///
    /// An Android activity fills the screen and has no frame the app can be
    /// positioned within, so `frame` and `client` are the same origin and both
    /// are zero. `WindowGeometry.screenPosition(of:)` then does the point-to-
    /// pixel multiply, in the same place as on every other platform.
    ///
    /// 原點為零，縮放為 density。
    ///
    /// Android 的 activity 填滿整個螢幕，且沒有一個「app 可在其中被定位」的外框，因此 `frame` 與
    /// `client` 是同一個原點，且兩者皆為零。接著由 `WindowGeometry.screenPosition(of:)` 完成點到
    /// 像素的乘算——與其他每個平台在同一個地方。
    func currentWindowGeometry() throws -> WindowGeometry {
        // The client origin follows the root scroll host: since 2026-10-09 an
        // oversized root starts at its top-left (as on iOS), not at the window
        // origin every Android action file was measured at, so the content has
        // moved by `rootScrollDisplacement` pixels. Adding it keeps those files
        // pressing the same views -- and keeps them right after a scroll.
        // client 原點跟著 root scroll 宿主走：自 2026-10-09 起，超大的根從左上角開始(與 iOS 相同),而不是每份
        // Android 動作檔量測時的視窗原點，所以內容移動了 `rootScrollDisplacement` 像素。加上它，那些檔案按到的
        // 仍是同一個 view——捲動之後也一樣。
        let density = self.density
        // x, y, and 1 while a layout that can still move the content is on its way.
        // x、y,以及「還有一次可能移動內容的排版在路上」時為 1。
        func read() -> [Int32] {
            Self.onMainThread { () -> [Int32] in
                guard
                    let content = self.targetWindow()?
                    .content
                else { return [0, 0, 1] }
                let helpers = AndroidBackendHelpers(environment: AndroidBackend.env)
                let shift = helpers.rootScrollDisplacement(content)
                guard shift.count == 2 else { return [0, 0, 1] }
                return shift + [helpers.rootScrollPending(content) ? 1 : 0]
            }
        }
        // The first read waits for the host to stop moving. A replay measures one
        // second after launch, and the push that clears the mode button -- 94 px on
        // the 420 dpi emulator -- lands a layout pass later: the same file put P35's
        // point at y 793 on one run and 887 on the next (2026-10-13). Standing still
        // is not enough, because the host also stands still before that push, so
        // the host is asked whether a layout is still on its way.
        // 第一次讀取會等宿主不再移動。重放在啟動後一秒量測，而讓開模式按鈕的下移(420 dpi emulator 上是 94 px)
        // 晚一次 layout 才到:同一個檔案把 P35 的點在一次執行放在 y 793,下一次放在 887(2026-10-13)。
        // 只看「沒在動」不夠，因為下移之前宿主同樣沒在動，所以還會問宿主是否仍有排版在路上。
        var shift = read()
        if !settled {
            var same = 0
            for _ in 0..<40 where same < 3 {
                Thread.sleep(forTimeInterval: 0.1)
                let next = read()
                same = next == shift && next[2] == 0 ? same + 1 : 0
                shift = next
            }
            settled = same >= 3
            if !settled {
                // Said, because the point this origin places would otherwise be
                // off by the push with nothing to show why.
                // 說出來，否則這個原點所放的點會差一段下移，而沒有任何東西說明原因。
                try? FileHandle.standardError.write(contentsOf:
                    Data(
                        ("-actionfile: the root scroll host was still moving after 4 s; "
                            + "measured at (\(shift[0]), \(shift[1])) px\n").utf8
                    )
                )
            }
        }
        let origin = (Double(shift[0]) / density, Double(shift[1]) / density)
        return WindowGeometry(frameOrigin: origin, clientOrigin: origin, scale: density)
    }

    /// Android's double-tap timeout, read rather than assumed.
    /// Android 的 double-tap 逾時值，讀取而非假設。
    var doubleClickInterval: Int {
        let milliseconds =
            (try? JavaClass<ViewConfiguration>().getDoubleTapTimeout()) ?? 300
        return Int(milliseconds) * 1000
    }

    func perform(_ action: InputAction, in geometry: WindowGeometry) throws {
        // `focus` first. It switches every later row to the named window (see
        // `focusedToken`), and throws when there is no such window: a silent no-op
        // would leave every later coordinate resolving against the same window while
        // the file claims to have switched -- the failure this verb was added to
        // remove.
        // `focus` 先處理。它把之後每一列切到指名的視窗(見 `focusedToken`),沒有那個視窗時 throw:一個靜默的
        // 空操作，會讓其後每一個座標仍相對於同一個視窗解析，而那個檔案卻宣稱自己切換過了——那正是這個動作被加進來
        // 所要消除的失敗。
        if case .focus(let title) = action {
            try focusWindow(titled: title)
            return
        }

        switch action {
            case .move(let point):
                // No reveal while the finger is down: scrolling the root then would
                // move the content under a press in progress, and the drag would
                // land somewhere the file never pointed at.
                // 手指按著時不捲動：那時捲動根會把正在按壓中的內容移走，拖曳就落在檔案從未指向的地方。
                let position = try place(point, in: geometry, reveal: pressDownTime == nil)
                lastPoint = (Double(position.x), Double(position.y))
                // No event. A `move` row on a touch screen has nothing to post
                // -- there is no hover -- so it only records where the next
                // click without coordinates should land. Posting an ACTION_MOVE
                // outside a press would be a gesture the file did not ask for.
                // 不投遞任何事件。在觸控螢幕上，`move` 列沒有東西可投遞——沒有 hover 這回事——
                // 因此它只記錄「下一個沒有座標的點擊該落在哪裡」。在按壓之外投遞 ACTION_MOVE，
                // 會是一個檔案並未要求的手勢。
                //
                // Inside a press -- between `mousedown` and `mouseup` -- the
                // finger is down, so a `move` row is the finger moving and is
                // posted as ACTION_MOVE. That is how a file drags after a held
                // press (P88's long-press hover, 2026-10-15).
                // 在按壓之內——`mousedown` 與 `mouseup` 之間——手指是按著的，因此 `move` 列就是手指在移動，
                // 以 ACTION_MOVE 投遞。檔案就是這樣在按住之後拖曳(P88 的長按 hover,2026-10-15)。
                if let downTime = pressDownTime {
                    try dispatchMove(at: (Double(position.x), Double(position.y)), downTime: downTime)
                }

            case .click(_, let point):
                let position = try resolve(point, in: geometry)
                let downTime = try dispatch(action: actionDown, at: position, downTime: nil)
                _ = try dispatch(action: actionUp, at: position, downTime: downTime)

            case .doubleClick(let button, let point):
                try performDoubleClick(button, at: point, in: geometry)

            case .longPress(let point, let micros):
                try longPress(at: point, micros: micros, in: geometry)

            case .hover(let point):
                try hover(at: point, in: geometry)

            case .mouseDown(_, let point):
                let position = try resolve(point, in: geometry)
                pressDownTime = try dispatch(action: actionDown, at: position, downTime: nil)

            case .mouseUp(_, let point):
                let position = try resolve(point, in: geometry, reveal: false)
                _ = try dispatch(action: actionUp, at: position, downTime: pressDownTime)
                pressDownTime = nil

            case .scroll(let dx, let dy):
                try scroll(dx: dx, dy: dy)

            case .swipe:
                // A trackpad's; here a row is dragged with `mousedown` and `move`.
                // 屬於觸控板；在這裡以 `mousedown` 與 `move` 拖動一列。
                throw SynthesiserError.unsupported("swipe is a trackpad gesture, macOS only")

            case .pinch(let scalePercent, let velocityPercent):
                try twoContactGesture(
                    scale: Double(scalePercent) / 100,
                    radians: 0,
                    speed: velocityPercent == 0 ? 1 : Double(velocityPercent) / 100
                )

            case .rotate(let degrees, let degreesPerSecond):
                // The default angular speed is 1 radian per second because that
                // is what the iOS runner picks when the row says 0, and a file
                // that says nothing should mean the same thing on both.
                // 預設角速度為每秒 1 弧度,因為當那一列寫 0 時 iOS 的 runner 就是這麼選的;
                // 一份沒有指定的檔案,在兩者上應該是同一個意思。
                let radians = Double(degrees) * .pi / 180
                let perSecond =
                    degreesPerSecond == 0 ? 1 : Double(degreesPerSecond) * .pi / 180
                try twoContactGesture(
                    scale: 1,
                    radians: radians,
                    speed: perSecond
                )

            case .sleep(let microseconds):
                Thread.sleep(forTimeInterval: Double(microseconds) / 1_000_000)

            case .keyDown(let key):
                try dispatchKey(key, action: keyActionDown)

            case .keyUp(let key):
                try dispatchKey(key, action: keyActionUp)

            case .key(let key):
                try dispatchKey(key, action: keyActionDown)
                try dispatchKey(key, action: keyActionUp)

            case .tapLabel(let label, let dx, let dy):
                // The offset is in points from the centre, as on the desktop;
                // MotionEvent takes pixels.
                // 位移以點為單位、自中心起算，與桌面相同;MotionEvent 用的是像素。
                let centre = try reveal(label: label, offset: (Int32(dx * density), Int32(dy * density)))
                let position = (x: centre.x + dx * density, y: centre.y + dy * density)
                lastPoint = position
                let downTime = try dispatch(action: actionDown, at: position, downTime: nil)
                _ = try dispatch(action: actionUp, at: position, downTime: downTime)

            case .orientation(let name):
                // The activity asks for the orientation, which is how an Android
                // app is turned without a person holding the device; the
                // configuration change that follows is the same one a rotation
                // produces. `landscapeLeft` is the device turned left, which
                // Android calls landscape; `landscapeRight` is reverse landscape.
                // 由 activity 要求方向——這是在沒有人拿著裝置時轉動 Android app 的方式;隨之而來的組態改變,和一次
                // 旋轉產生的完全相同。`landscapeLeft` 是裝置向左轉,Android 稱為 landscape;`landscapeRight` 則是
                // reverse landscape。
                // `ActivityInfo.SCREEN_ORIENTATION_*` values, fixed in the platform
                // since API 1 (LANDSCAPE 0, PORTRAIT 1) and API 9 (REVERSE_* 8, 9).
                // Written out rather than read from `AndroidContent`, which this
                // file keeps out on purpose (see the imports).
                // `ActivityInfo.SCREEN_ORIENTATION_*` 的值,自 API 1(LANDSCAPE 0、PORTRAIT 1)與 API 9
                // (REVERSE_* 8、9)起在平台中固定。直接寫出,而不是從本檔刻意不引入的 `AndroidContent` 讀取。
                let requested: Int32 =
                    switch name {
                        case "landscapeLeft": 0
                        case "landscapeRight": 8
                        case "portraitUpsideDown": 9
                        default: 1
                    }
                Self.onMainThread {
                    // The focused window's activity, as every other row uses: after a
                    // `focus` row the file means that window, and asking the first
                    // window's activity would turn the wrong one.
                    // 目前聚焦視窗的 activity,與其他每一列相同:`focus` 列之後檔案指的是那個視窗，向第一個視窗的
                    // activity 要求會轉錯視窗。
                    self.targetActivity()?.setRequestedOrientation(requested)
                }

            case .focus:
                // Returned above; listed so a new case cannot be added without
                // the compiler pointing here.
                // 已於上方返回；在此列出，是為了讓新增 case 時編譯器必定指向此處。
                break
        }
    }

    /// The `downTime` of a press still in progress, so its release names the
    /// same gesture.
    ///
    /// Android identifies a gesture by the `downTime` shared by all its events.
    /// A release carrying a fresh timestamp is a release of nothing, and the
    /// view that took the press never sees it end.
    ///
    /// 進行中按壓的 `downTime`，使其釋放事件指的是同一個手勢。
    ///
    /// Android 以「該手勢所有事件共用的 `downTime`」來識別一個手勢。一個帶著全新時間戳的釋放事件
    /// 是「對無物的釋放」，而接收了該次按壓的 view 永遠等不到它結束。
    private var pressDownTime: Int64?

    /// `throws`, because `screenPosition(of:)` does. This file is Android-only,
    /// so a `try` inside a non-throwing function here is invisible to every
    /// build that does not include this backend.
    /// `throws`，因為 `screenPosition(of:)` 會 throw。本檔僅限 Android，因此「在不會 throw 的函式裡
    /// 加上 `try`」在任何不含本 backend 的建置中都看不見。
    /// Pixels the replay has scrolled the root host by itself, to reach points
    /// that started off screen. Subtracted from every later point, because the
    /// file did not know about that scroll.
    /// 重放自己把 root 宿主捲動的像素量(為了觸及一開始在畫面外的點)。之後的每個點都要減掉它，因為檔案不知道
    /// 有這次捲動。
    private var revealShift = (x: 0, y: 0)

    /// A file point as a window pixel, brought on screen first when `reveal` is
    /// set and the point is outside the root scroll host. See
    /// RootScrollHost.reveal. Each scroll it makes is reported, so a capture
    /// that ends scrolled says why.
    /// 把檔案中的點換成視窗像素;`reveal` 為真且該點在 root 捲動宿主之外時，先把它捲進畫面。見 RootScrollHost.reveal。
    /// 每次捲動都會回報，讓結束時是捲動狀態的截圖說得出原因。
    private func place(
        _ point: Point,
        in geometry: WindowGeometry,
        reveal: Bool
    ) throws -> (x: Int, y: Int) {
        let raw = try geometry.screenPosition(of: point)
        var position = aim((x: raw.x - revealShift.x, y: raw.y - revealShift.y))
        guard reveal else { return position }
        let target = position
        let moved = Self.onMainThread { () -> [Int32] in
            guard
                let content = self.targetWindow()?
                .content
            else { return [0, 0] }
            return AndroidBackendHelpers(environment: AndroidBackend.env)
                .rootScrollReveal(content, Int32(target.x), Int32(target.y))
        }
        if moved.count == 2, moved[0] != 0 || moved[1] != 0 {
            revealShift.x += Int(moved[0])
            revealShift.y += Int(moved[1])
            position.x -= Int(moved[0])
            position.y -= Int(moved[1])
            try? FileHandle.standardError.write(contentsOf:
                Data(
                    ("-actionfile: scrolled the root by (\(moved[0]), \(moved[1])) px to reach "
                        + "(\(Int(point.x)), \(Int(point.y)))\n").utf8
                )
            )
        }
        return position
    }

    /// How long `reveal` keeps looking for a label that is not shown yet. / `reveal` 等待尚未顯示之文字的時間上限。
    private static let labelWait: TimeInterval = 5

    /// Where the view showing `label` is, after scrolling the root so that it is
    /// on screen. The position is read from the view itself, so it holds whatever
    /// the layout has become. 顯示 `label` 的 view 在哪裡(先把根捲到讓它在螢幕上)。位置讀自 view 本身，所以不論版面變成怎樣都成立。
    /// `offset` is the pixel offset an offset taplabel presses at; the point it names is
    /// scrolled into view with the label.
    /// `offset` 是帶位移的 taplabel 要按的像素位移；它所指的點會和標籤一起被捲進畫面。
    private func reveal(
        label: String,
        offset: (x: Int32, y: Int32),
        until deadline: Date? = nil
    ) throws -> (x: Double, y: Double) {
        // A label that is not shown yet is looked for again, every 0.2 s for up to
        // `labelWait`: a menu or sheet the previous row opened can take longer than
        // the file's sleep on a slow emulator. CI's software-rendered pixel_6 missed
        // "Chocolate" and "Sheet: open Apples" that way, which a local pixel_6 shows in
        // time (2026-11-14). A label that never shows still fails, only later.
        // 還沒出現的文字，每 0.2 秒再找一次，最多 `labelWait`:前一列打開的選單或 sheet,在慢的模擬器上可能比檔案的
        // sleep 更久才出現。CI 以軟體繪圖的 pixel_6 就這樣錯過了「Chocolate」與「Sheet: open Apples」,本機的 pixel_6
        // 則及時顯示(2026-11-14)。始終不出現的文字仍然失敗，只是晚一點。
        let deadline = deadline ?? Date().addingTimeInterval(Self.labelWait)
        let found = Self.onMainThread { () -> [Int32] in
            guard
                let window = self.targetWindow(),
                let content = window.content
            else { return [] }
            let helpers = AndroidBackendHelpers(environment: AndroidBackend.env)
            let centre = helpers.centreOfLabel(self.targetActivity(), label, offset.x, offset.y)
            guard centre.count == 2 else { return [] }
            let moved = helpers.rootScrollReveal(content, centre[0] + offset.x, centre[1] + offset.y)
            guard moved.count == 2 else { return centre }
            return [centre[0] - moved[0], centre[1] - moved[1], moved[0], moved[1]]
        }
        guard found.count >= 2 else {
            if Date() < deadline {
                Thread.sleep(forTimeInterval: 0.2)
                return try reveal(label: label, offset: offset, until: deadline)
            }
            throw SynthesiserError.labelNotFound(label)
        }
        if found.count == 4 {
            revealShift.x += Int(found[2])
            revealShift.y += Int(found[3])
        }
        return (Double(found[0]), Double(found[1]))
    }

    /// How many points `place` has resolved; the key a point is re-aimed by.
    /// `place` 已解析過幾個點;重新瞄準時用來辨認一個點的鍵。
    private var placeCount = 0

    /// The records in `<action file>.aims`, by the order `place` meets them;
    /// empty when there is no such file. See `aim`.
    /// `<動作檔>.aims` 裡的紀錄,依 `place` 遇到它們的順序;沒有該檔時為空。見 `aim`。
    private lazy var aims: [Int: String] = {
        guard let file = ActionFileReplay.requestedFile,
              let text = try? String(contentsOfFile: file.path + ".aims", encoding: .utf8)
        else { return [:] }
        var result: [Int: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\t", maxSplits: 3, omittingEmptySubsequences: false)
            if parts.count == 4, let index = Int(parts[0]) { result[index] = String(parts[3]) }
        }
        return result
    }()

    /// The pixel a file point means, moved to where the view it was aimed at is
    /// now when `<action file>.aims` says which view that was.
    ///
    /// A file holds positions, and each change to where a root starts or how
    /// wide an app is laid out leaves every one of them stale (2026-10-12).
    /// Without an `.aims` file this prints what each pixel is aimed at -- the
    /// record to keep from a build the file is known to land on. With one, it
    /// moves each pixel to that view on this build and prints both, because a
    /// point that was moved and one that could not be matched replay alike.
    /// AndroidBackendHelpers.kt, `aimDescribe`, has the matching rule.
    ///
    /// 檔案中的一個點所代表的像素;當 `<動作檔>.aims` 說得出它原本瞄準哪個 view 時,移到那個 view 現在的位置。
    ///
    /// 檔案存的是位置,而「根從哪裡開始」或「app 以多寬排版」每改一次,每一個位置都會過期(2026-10-12)。
    /// 沒有 `.aims` 檔時,這裡印出每個像素瞄準的是什麼——要從「已知該檔會點中」的建置上留下來的紀錄。
    /// 有的時候,把每個像素移到本建置上的那個 view,並把兩者都印出來,因為「被移動過的點」與「對不上的點」
    /// 重放起來一模一樣。比對規則見 AndroidBackendHelpers.kt 的 `aimDescribe`。
    private func aim(_ position: (x: Int, y: Int)) -> (x: Int, y: Int) {
        placeCount += 1
        let index = placeCount
        let record = aims[index]
        let answer = Self.onMainThread { () -> (described: String, resolved: [Int32]) in
            guard let activity = self.targetActivity() else { return ("", []) }
            let helpers = AndroidBackendHelpers(environment: AndroidBackend.env)
            if let record { return ("", helpers.aimResolve(activity, record)) }
            let described = helpers.aimDescribe(activity, Int32(position.x), Int32(position.y))
            return (described?.toString() ?? "", [])
        }
        guard record != nil else {
            try? FileHandle.standardError.write(contentsOf:
                Data(
                    "-actionfile: aim \(index)\t\(position.x)\t\(position.y)\t\(answer.described)\n"
                        .utf8
                )
            )
            return position
        }
        let resolved = answer.resolved
        let by = ["unmatched", "inside", "near", "inside-resized"]
        guard resolved.count == 5, resolved[2] != 0 else {
            try? FileHandle.standardError.write(contentsOf:
                Data("-actionfile: aimed \(index) (\(position.x), \(position.y)) by=unmatched\n"
                    .utf8)
            )
            return position
        }
        let moved = (x: Int(resolved[0]), y: Int(resolved[1]))
        try? FileHandle.standardError.write(contentsOf:
            Data(
                (
                    "-actionfile: aimed \(index) (\(position.x), \(position.y)) -> (\(moved.x), \(moved.y)) "
                        + "by=\(by[Int(resolved[2])]) apart=\(resolved[3])"
                        + (resolved[4] == 1 ? " class-changed" : "") + "\n"
                ).utf8
            )
        )
        return moved
    }

    private func resolve(
        _ point: Point?,
        in geometry: WindowGeometry,
        reveal: Bool = true
    ) throws -> (x: Double, y: Double) {
        guard let point else { return lastPoint }
        let position = try place(point, in: geometry, reveal: reveal)
        lastPoint = (Double(position.x), Double(position.y))
        return lastPoint
    }

    /// A drag, because a touch screen has no wheel.
    ///
    /// `scroll` is written in wheel notches, and the runner on iOS settled on
    /// 40 points per notch with the sign inverted -- scrolling down means
    /// dragging up. The same convention is used here so one file means the same
    /// thing on both, and the gesture is kept inside the screen for the reason
    /// the iOS runner had to learn: a drag that leaves the window is not a
    /// short drag, it is no drag at all.
    ///
    /// 以拖曳代替,因為觸控螢幕沒有滾輪。
    ///
    /// `scroll` 是以滾輪格數書寫的，而 iOS 的 runner 最後採用「一格 40 點、符號相反」——向下捲動
    /// 意味著向上拖曳。此處沿用同一套約定，使同一份檔案在兩者上意義相同；而該手勢會被保持在螢幕
    /// 之內，理由與 iOS runner 學到的相同：一個離開視窗的拖曳不是「較短的拖曳」，而是根本沒有拖曳。
    private func scroll(dx: Int, dy: Int) throws {
        let pointsPerNotch = 40.0
        let travel = (
            x: -Double(dx) * pointsPerNotch * density,
            y: -Double(dy) * pointsPerNotch * density
        )

        let start = lastPoint
        let end = (x: start.x + travel.x, y: start.y + travel.y)

        let downTime = try dispatch(action: actionDown, at: start, downTime: nil)

        // Intermediate points, because a single jump from start to end is not
        // read as a fling and some scroll views ignore it entirely.
        // 中間點是必要的：從起點直接跳到終點的單一事件不會被判讀為 fling，而某些捲動視圖會完全
        // 忽略它。
        let steps = 8
        for step in 1...steps {
            let fraction = Double(step) / Double(steps)
            Thread.sleep(forTimeInterval: 0.016)
            try dispatchMove(
                at: (x: start.x + travel.x * fraction, y: start.y + travel.y * fraction),
                downTime: downTime
            )
        }

        // The finger rests before it lifts. Lifted straight off the last move, the
        // drag is a fling: P34's two notches (80 points) ran its list to the end,
        // rows 85-99, on 2026-10-13, where the file records rows 2-15.
        // 手指在抬起之前先停住。緊接著最後一次移動就抬起的話，這個拖曳會變成 fling:2026-10-13,P34 的兩格
        // (80 點)把清單一路帶到最後(第 85-99 列),而檔案記錄的是第 2-15 列。
        Thread.sleep(forTimeInterval: 0.15)
        try dispatchMove(at: end, downTime: downTime)
        Thread.sleep(forTimeInterval: 0.05)
        _ = try dispatch(action: actionUp, at: end, downTime: downTime)
        lastPoint = end
    }

    /// Move a mouse pointer there and report the cursor Android would draw.
    ///
    /// **`onResolvePointerIcon` is Android's own answer, not this backend's, and that is the whole value of
    /// this verb.** `AndroidBackend+Cursors.swift` calls `View.setPointerIcon`; checking that the
    /// setter was called proves nothing about which view the pointer is over. `ViewGroup`'s
    /// implementation hit-tests down to the child under the coordinates, asks it, and falls back
    /// to its own icon -- so calling it on the decor view with a hover event at a point exercises
    /// the REGION as well as the shape. A row inside the mesh view and a row outside it therefore
    /// answer the question a capture cannot: whether the crosshair is confined to the view that
    /// asked for it.
    ///
    /// **The event has to say it came from a mouse.** `onResolvePointerIcon` is only meaningful
    /// for a pointer device; an event left at the default source is a touch, and a touch has no
    /// icon. `setSource(SOURCE_MOUSE)` after `obtain` is what makes it one -- the six-argument
    /// `obtain` has no source parameter.
    ///
    /// **This does NOT prove a pointer is drawn on screen.** This AVD has no pointer device at all
    /// (`dumpsys input` lists only `gpio-keys` and twelve `virtio_input_multi_touch`), so nothing
    /// is rendered and nothing can be photographed. What is proved is the decision: given a
    /// pointer at that coordinate, this is the icon Android resolves.
    ///
    /// 把一個滑鼠指標移到那裡,並回報 Android 會畫出的游標。
    ///
    /// **`onResolvePointerIcon` 是 Android 自己的答案、不是本 backend 的,而那正是這個動作的全部價值。**
    /// `AndroidBackend+Cursors.swift` 呼叫的是 `View.setPointerIcon`;而「確認 setter 被呼叫過」
    /// 對「指標正位於哪個 view 之上」什麼也證明不了。`ViewGroup` 的實作會往下 hit-test 到座標底下的
    /// 子 view、問它,然後才退回自己的圖示——因此在 decor view 上以一個 hover 事件呼叫它,同時檢驗了
    /// **區域**與形狀。於是一列在 mesh view 之內、一列在它之外,就回答了擷圖回答不了的問題:
    /// 那個十字**有沒有被侷限**在提出要求的那個 view 之內。
    ///
    /// **那個事件必須說明自己來自滑鼠。** `onResolvePointerIcon` 只對指標裝置有意義;一個維持預設來源的
    /// 事件是觸控,而觸控沒有圖示。`obtain` 之後的 `setSource(SOURCE_MOUSE)` 才讓它成為指標事件
    /// ——六參數的 `obtain` 沒有 source 參數。
    ///
    /// **這**不**證明螢幕上畫出了一個指標。** 這個 AVD 根本沒有指標裝置(`dumpsys input` 只列出
    /// `gpio-keys` 與十二個 `virtio_input_multi_touch`),因此什麼都不會被繪製、也沒有東西可拍。
    /// 被證明的是那個**決定**:若有一個指標位於該座標,Android 解析出來的就是這個圖示。
    private func hover(at point: Point, in geometry: WindowGeometry) throws {
        let position = try place(point, in: geometry, reveal: true)
        lastPoint = (Double(position.x), Double(position.y))

        // The modifiers a keydown row holds, as a real pointer's hover carries them: a hover
        // with Command held must say so (P88, 2026-10-10). / keydown 列按住的修飾鍵，與真實指標的 hover
        // 一樣帶上：按住 Command 的 hover 必須說出來(P88,2026-10-10)。
        let meta = heldModifiers
        let clock = try JavaClass<SystemClock>()
        let now = clock.uptimeMillis()

        let name = Self.onMainThread { () -> String in
            guard
                let activity = self.targetActivity(),
                let decor = activity.getWindow()?.getDecorView(),
                let motionClass = try? JavaClass<MotionEvent>(),
                let deviceClass = try? JavaClass<InputDevice>(),
                let event = try? motionClass.obtain(
                    now,
                    now,
                    motionClass.ACTION_HOVER_MOVE,
                    Float(position.x),
                    Float(position.y),
                    meta
                )
            else { return "no activity" }

            event.setSource(deviceClass.SOURCE_MOUSE)
            _ = decor.dispatchGenericMotionEvent(event)
            let icon = decor.onResolvePointerIcon(event, 0)
            event.recycle()
            return Self.pointerIconName(icon, in: activity)
        }

        ActionFileReplay.report(
            "cursor at (\(Int(point.x)), \(Int(point.y))) is \(name)"
        )
    }

    /// Names a `PointerIcon` by asking for each system icon and comparing.
    ///
    /// `PointerIcon` has no readable type, so the only way to name one is to ask for the icons
    /// whose names are known and compare. `equals` compares the type, and `getSystemIcon` returns
    /// a cached instance per type, so this is exact rather than approximate. An icon that matches
    /// none of them is reported as `other`, not guessed at.
    ///
    /// 以「逐一索取系統圖示並比較」的方式為一個 `PointerIcon` 命名。
    ///
    /// `PointerIcon` 沒有可讀取的 type,因此為它命名的唯一方式,就是去索取那些**名字已知**的圖示再比較。
    /// `equals` 比較的是 type,而 `getSystemIcon` 對每個 type 回傳一個快取實例,因此這是精確的、
    /// 不是近似的。與任何一個都不相符的圖示會被回報為 `other`,而不是用猜的。
    private static func pointerIconName(
        _ icon: PointerIcon?,
        in context: AndroidApp.Activity
    ) -> String {
        guard let icon, let iconClass = try? JavaClass<PointerIcon>() else { return "none" }
        let named: [(String, Int32)] = [
            ("arrow", iconClass.TYPE_ARROW),
            ("pointingHand", iconClass.TYPE_HAND),
            ("crosshair", iconClass.TYPE_CROSSHAIR),
            ("text", iconClass.TYPE_TEXT),
            ("resizeHorizontal", iconClass.TYPE_HORIZONTAL_DOUBLE_ARROW),
            ("resizeVertical", iconClass.TYPE_VERTICAL_DOUBLE_ARROW),
            ("notAllowed", iconClass.TYPE_NO_DROP),
            ("default", iconClass.TYPE_DEFAULT),
            ("null", iconClass.TYPE_NULL),
        ]
        for (name, type) in named
            where iconClass.getSystemIcon(context, type)?.equals(icon.as(JavaObject.self)) == true
        {
            return name
        }
        return "other"
    }

    /// A press held down, which is how a finger raises a context menu.
    ///
    /// **The hold is real elapsed time and it has to be.** Android does not read
    /// a duration out of the events: `View.onTouchEvent` posts a
    /// `CheckForLongPress` runnable on ACTION_DOWN and cancels it on ACTION_UP,
    /// so the long click happens if, and only if, the main thread's message
    /// queue gets to that runnable before the release arrives. A down and an up
    /// posted back to back with an `eventTime` 500 ms apart is a tap -- the
    /// timestamps are not what is measured.
    ///
    /// That is also why the sleep stays on the replay thread. `dispatch` hops to
    /// the main thread per event and returns; sleeping here leaves the main
    /// thread free to run the runnable that this verb exists to trigger.
    /// Sleeping on the main thread instead would hold the queue shut for exactly
    /// the interval in which the long press was supposed to fire, and the row
    /// would degrade into a tap with nothing to say so.
    ///
    /// No ACTION_MOVE is sent. A move within the touch slop would be harmless
    /// and one beyond it cancels the pending long press, so the useful number of
    /// move events here is zero.
    ///
    /// 一次被按住的按壓,也就是手指叫出脈絡選單的方式。
    ///
    /// **這個「按住」是真實流逝的時間,而且必須是。** Android 並不從事件裡讀取時長:
    /// `View.onTouchEvent` 在 ACTION_DOWN 時 post 一個 `CheckForLongPress` runnable,並在 ACTION_UP
    /// 時取消它;因此長按會發生,若且唯若主執行緒的訊息佇列在釋放事件抵達之前跑到了那個 runnable。
    /// 兩個背靠背投遞、`eventTime` 相差 500 毫秒的 down 與 up,就是一次點擊——被量的不是那些時間戳。
    ///
    /// 那也正是睡眠留在重放執行緒上的原因。`dispatch` 是每個事件跳一次主執行緒然後返回;在此處睡眠,
    /// 會讓主執行緒有空去跑那個「本動作正是為了觸發它而存在」的 runnable。改在主執行緒上睡,則會在
    /// 「長按本該觸發」的那段區間裡把佇列關死,而那一列會退化成一次點擊,且沒有任何東西會說出這件事。
    ///
    /// 不送 ACTION_MOVE。在 touch slop 之內的移動無害,超出的則會取消待處理的長按;因此此處有用的
    /// move 事件數量是零。
    private func longPress(
        at point: Point?,
        micros: Int,
        in geometry: WindowGeometry
    ) throws {
        let position = try resolve(point, in: geometry)
        let downTime = try dispatch(action: actionDown, at: position, downTime: nil)
        Thread.sleep(forTimeInterval: Double(micros) / 1_000_000)
        _ = try dispatch(action: actionUp, at: position, downTime: downTime)
        lastPoint = position
    }

    /// The meta state a `keydown` row has left held.
    ///
    /// **Android does not remember this for you, and neither does the window.** A synthesised
    /// `KeyEvent` carries its own `metaState` field, and nothing infers it from earlier events --
    /// so a `keydown,shift` followed by `key,upArrow` delivers an arrow with no shift unless the
    /// bit is carried here.
    ///
    /// 一個 `keydown` 列所留下、仍被按住的 meta state。
    ///
    /// **Android 不會替你記住它,那個視窗也不會。** 一個合成的 `KeyEvent` 自帶 `metaState` 欄位,
    /// 而沒有任何東西會從先前的事件推導它——因此 `keydown,shift` 之後接 `key,upArrow`,送出的會是一個
    /// **沒有** shift 的方向鍵,除非那個位元由此處帶過去。
    private var heldModifiers: Int32 = 0

    private var keyActionDown: Int32 {
        (try? JavaClass<AndroidKeyEvent>().ACTION_DOWN) ?? 0
    }

    private var keyActionUp: Int32 {
        (try? JavaClass<AndroidKeyEvent>().ACTION_UP) ?? 1
    }

}

extension AndroidSynthesiser {
    /// **What a key row reaches, and the one thing it does not.**
    ///
    /// `Activity.dispatchKeyEvent` reaches the view hierarchy, so a view that overrides
    /// `dispatchKeyEvent` sees it -- which is why P72's `.onKeyPress` is driven from an action
    /// file and passes. An APP-MENU shortcut is not in the view hierarchy: it lives in
    /// `View.OnUnhandledKeyEventListener`, which `ViewRootImpl` runs after the whole hierarchy has
    /// declined the key, one level above anything an app can post to.
    ///
    /// Measured on 2026-09-23 with P71, and the pair is what makes it a finding rather than a
    /// guess: `actions/android/P71-shortcuts.actions` replayed all 21 of its actions and left the
    /// counters at 0/0/0, while `adb shell input keycombination -t 120 113 47` -- the same Ctrl-S,
    /// injected at system level -- fired it. The shortcuts work; this route does not carry them.
    ///
    /// Same family as the `PopupMenu` limit on the touch side, and with the same escape: a tool
    /// holding INJECT_EVENTS. `adb shell input keycombination` is that tool.
    ///
    /// **An app cannot become that tool, and this was tried rather than assumed.**
    /// `Instrumentation.sendKeySync` is public API and injects through `InputManager`, which
    /// enters at `ViewRootImpl` the way a keyboard does. `InputDispatcher::checkInjectionPermission`
    /// exempts an injector whose uid owns the focused window, and a replay injects into its own
    /// app's own window -- so on paper it should have been allowed. It is not. Built, wired ahead
    /// of the activity path, run on 2026-09-23, and refused seven times out of seven with:
    ///
    ///     java.lang.SecurityException: Injecting input events requires the caller (or the
    ///     source of the instrumentation, if any) to have the INJECT_EVENTS permission.
    ///
    /// The permission is checked before that uid exemption is ever reached. The code is not kept:
    /// a path that is refused on every supported configuration is dead weight that logs on every
    /// key row, and the useful part of it was the sentence above.
    ///
    /// **一個 app 當不了那個工具,而這件事是**試過**的、不是假設的。**
    /// `Instrumentation.sendKeySync` 是公開 API,它經由 `InputManager` 注入,而那會像鍵盤一樣從
    /// `ViewRootImpl` 進入。`InputDispatcher::checkInjectionPermission` 對「uid 持有聚焦視窗」的注入者
    /// 是豁免的,而一次重放注入的正是它自己這支 app 自己的視窗——紙上看它應該被允許。它沒有。
    /// 2026-09-23 建好、接在 activity 路徑之前、實際執行,七次全數被拒:
    ///
    ///     java.lang.SecurityException: Injecting input events requires the caller (or the
    ///     source of the instrumentation, if any) to have the INJECT_EVENTS permission.
    ///
    /// 那個權限在「uid 豁免」被觸及之前就檢查了。那段程式碼沒有保留:一條在每一個受支援組態下都會被拒絕
    /// 的路徑,是會在每一列按鍵上輸出日誌的死重量;它真正有用的部分,就是上面這段話。
    ///
    /// **一個按鍵列抵達得了什麼,以及它唯一抵達不了的東西。**
    ///
    /// `Activity.dispatchKeyEvent` 抵達得了 view 階層,因此一個覆寫了 `dispatchKeyEvent` 的 view 看得到它
    /// ——那正是 P72 的 `.onKeyPress` 能被動作檔驅動並通過的原因。而一個 **app 選單**快捷鍵不在 view 階層裡:
    /// 它住在 `View.OnUnhandledKeyEventListener`,由 `ViewRootImpl` 在整個階層都拒絕該按鍵之後才執行,
    /// 位於任何 app 投遞得到的層級之上。
    ///
    /// 2026-09-23 以 P71 實測,而「成對」正是它之所以是一項發現、而不是一個猜測的原因:
    /// `actions/android/P71-shortcuts.actions` 把 21 個動作全部重放完成,計數器停在 0/0/0;
    /// 而 `adb shell input keycombination -t 120 113 47`——同樣的 Ctrl-S、在系統層級注入——觸發了它。
    /// 那些快捷鍵是好的;是**這條路徑**載不動它們。
    ///
    /// 與觸控那一側的 `PopupMenu` 限制同族,而且有同一個逃生口:一個握有 INJECT_EVENTS 的工具。
    /// `adb shell input keycombination` 就是那個工具。
    private func dispatchKey(_ key: Key, action: Int32) throws {
        guard let code = Self.keyCode(for: key) else {
            throw SynthesiserError.unsupported(
                "key '\(key.rawValue)' on Android: android.view.KeyEvent has no keycode for it"
            )
        }

        // **Both edges happen BEFORE the event is built.** A real keyboard's shift-down carries
        // META_SHIFT_ON and its shift-UP does not: Android clears the bit as it generates the
        // release, so the event that says "shift came up" reports shift not held. Removing the
        // bit after dispatching makes the app print `MODIFIERS up shift=true` -- a release that
        // still claims to be held, which reads as a stuck modifier rather than as a synthesiser
        // bug. AppKitSynthesiser orders it the same way.
        // **兩個邊緣都發生在事件被建構**之前**。** 實體鍵盤的 shift-down 帶有 META_SHIFT_ON,而它的
        // shift-**up** 沒有:Android 在產生放開事件的同時就清掉那個位元,因此「shift 放開了」這個事件回報的是
        // 「shift 未被按住」。若在投遞**之後**才移除那個位元,app 會印出 `MODIFIERS up shift=true`——一次
        // 「仍宣稱被按住」的放開,讀起來像是修飾鍵卡住,而不像 synthesiser 的臭蟲。AppKitSynthesiser 的順序相同。
        if let bit = Self.modifierBit(for: key) {
            if action == keyActionDown {
                heldModifiers |= bit
            } else {
                heldModifiers &= ~bit
            }
        }

        let clock = try JavaClass<SystemClock>()
        let now = clock.uptimeMillis()
        let metaState = heldModifiers

        let dispatched = Self.onMainThread {
            guard let activity = self.targetActivity() else { return false }
            let event = AndroidKeyEvent(
                now, // downTime
                now, // eventTime
                action,
                code,
                Int32(0), // repeatCount
                metaState
            )
            // Back goes to the focused window's OnBackPressedDispatcher, not through
            // dispatchKeyEvent, which no longer reaches it on targetSdk 36 (FrontWindows.dispatchBack).
            // 返回交給有焦點視窗的 OnBackPressedDispatcher,不經 dispatchKeyEvent——targetSdk 36 上那條路到不了它(FrontWindows.dispatchBack)。
            if code == 4, let frontWindows = try? JavaClass<FrontWindows>(),
               frontWindows.dispatchBack(activity, event)
            {
                return true
            }
            // A focused sheet takes the key, as from a keyboard; Escape there cancels it.
            // 有焦點的 sheet 接收按鍵，與實體鍵盤相同;在那裡按 Escape 會取消它。
            if let frontWindows = try? JavaClass<FrontWindows>(), frontWindows.dispatchKey(activity, event) {
                return true
            }
            let handled = activity.dispatchKeyEvent(event)
            // An unhandled key with Control held is offered as a shortcut, as the view
            // root does (`ViewRootImpl`, after the hierarchy turned the key down): that
            // is how a focused text view gets Control-A, X, C, V, Z and Shift-Z. Without
            // it P94's editor ignored every one of them from an action file -- "changes:
            // 0" after 49 rows (2026-10-14). An app menu's shortcuts are still out of
            // reach, as above: they are not in the view hierarchy.
            // 按住 Control 而沒被處理的按鍵會被當成快捷鍵再送一次，與 view root 所做的相同(`ViewRootImpl`,
            // 在整個階層都拒絕該按鍵之後):聚焦的文字 view 就是這樣收到 Control-A、X、C、V、Z 與 Shift-Z 的。
            // 少了這段，P94 的編輯器對動作檔送來的這些按鍵全無反應——49 列之後仍是「changes: 0」(2026-10-14)。
            // app 選單的快捷鍵仍然到不了，理由同上:它們不在 view 階層裡。
            let controlOn: Int32 = 0x1000
            if !handled, action == self.keyActionDown, metaState & controlOn != 0,
               Self.modifierBit(for: key) == nil,
               let decor = activity.getWindow()?.getDecorView()
            {
                _ = decor.dispatchKeyShortcutEvent(event)
            }
            // An unhandled Tab moves the focus, as the view root does for a key
            // that came through the input pipeline. `Activity.dispatchKeyEvent`
            // starts below the view root, so without this a `key,tab` row moved
            // nothing, while `adb shell input keyevent 61` on the same screen went
            // from one `.focusable()` view to the next (P91, 2026-10-13).
            // 沒被處理的 Tab 會移動焦點，與 view root 對經由輸入管線進來的按鍵所做的相同。
            // `Activity.dispatchKeyEvent` 從 view root 之下開始，少了這段，`key,tab` 列什麼都不移動，
            // 而同一個畫面上 `adb shell input keyevent 61` 會從一個 `.focusable()` view 移到下一個。
            let tab: Int32 = 61
            if !handled, action == self.keyActionDown, code == tab,
               let focused = activity.getWindow()?.getDecorView()?.findFocus()
            {
                // View.FOCUS_BACKWARD is 1, FOCUS_FORWARD is 2; the shift bit is 0x1.
                let direction: Int32 = metaState & 0x1 != 0 ? 1 : 2
                if let next = focused.focusSearch(direction) {
                    _ = next.requestFocus(direction)
                }
            }
            return true
        }

        guard dispatched else {
            throw SynthesiserError.unsupported("posting a key without an activity")
        }
    }

    /// `KeyEvent.META_*` for the four modifier keys an action file can hold.
    ///
    /// Left and right spellings set the same bit, because that is what `metaState` records: the
    /// `*_LEFT_ON` / `*_RIGHT_ON` bits exist too, but a view asking "is shift held" reads
    /// `META_SHIFT_ON`, and setting only the side-specific bit would answer no.
    ///
    /// 四個「動作檔可以按住」的修飾鍵所對應的 `KeyEvent.META_*`。
    ///
    /// 左右兩種寫法設定同一個位元,因為 `metaState` 記的就是那個:`*_LEFT_ON` / `*_RIGHT_ON` 也存在,
    /// 但一個 view 問「shift 是不是被按住了」時讀的是 `META_SHIFT_ON`;只設側邊專屬的位元,會得到「否」。
    private static func modifierBit(for key: Key) -> Int32? {
        switch key {
            case .shift, .rightShift: 0x1 // META_SHIFT_ON
            case .option, .rightOption: 0x2 // META_ALT_ON
            case .control, .rightControl: 0x1000 // META_CTRL_ON
            case .command, .rightCommand: 0x1_0000 // META_META_ON
            default: nil
        }
    }

    /// ``Key`` to `android.view.KeyEvent`'s keycodes.
    ///
    /// **Spelled out rather than computed, and F13 upward is the reason it has to be a table.**
    /// The letters and digits are contiguous and could be arithmetic; the function keys are
    /// contiguous only up to F12, because `KEYCODE_F12` is the last one Android defines. Returning
    /// nil there, rather than F12 plus one, is what makes `dispatchKey` able to name the row.
    ///
    /// ``Key`` 到 `android.view.KeyEvent` keycode 的對照。
    ///
    /// **逐項寫出而不是用算的,而「F13 以上」正是它必須是一張表的理由。** 字母與數字是連續的、確實可以
    /// 用算術;功能鍵則只連續到 F12,因為 `KEYCODE_F12` 是 Android 定義的最後一個。在那裡回傳 nil、
    /// 而不是「F12 加一」,才讓 `dispatchKey` 說得出是哪一列有問題。
    private static func keyCode(for key: Key) -> Int32? {
        switch key {
            case .a: 29
            case .b: 30
            case .c: 31
            case .d: 32
            case .e: 33
            case .f: 34
            case .g: 35
            case .h: 36
            case .i: 37
            case .j: 38
            case .k: 39
            case .l: 40
            case .m: 41
            case .n: 42
            case .o: 43
            case .p: 44
            case .q: 45
            case .r: 46
            case .s: 47
            case .t: 48
            case .u: 49
            case .v: 50
            case .w: 51
            case .x: 52
            case .y: 53
            case .z: 54
            case .zero: 7
            case .one: 8
            case .two: 9
            case .three: 10
            case .four: 11
            case .five: 12
            case .six: 13
            case .seven: 14
            case .eight: 15
            case .nine: 16
            case .delete: 67 // KEYCODE_DEL, which is backspace
            case .forwardDelete: 112 // KEYCODE_FORWARD_DEL
            case .escape: 111
            // KEYCODE_BACK. Not posted through dispatchKeyEvent: since targetSdk 36 the app uses
            // predictive back, Activity.onKeyUp no longer calls onBackPressed, and a posted Back did
            // nothing (P114 native-back, CI 46549143072, 2026-12-01). dispatchKey hands it to the
            // focused window's OnBackPressedDispatcher (FrontWindows.dispatchBack), where a real Back
            // lands through androidx's OnBackInvokedCallback; P114's actions match
            // test_support/p114_back_android.zsh's `adb shell input keyevent KEYCODE_BACK` and swipe.
            // KEYCODE_BACK。不經 dispatchKeyEvent 投遞:自 targetSdk 36 起 app 使用 predictive back,Activity.onKeyUp
            // 不再呼叫 onBackPressed,投遞的返回什麼也不做(P114 native-back,CI 46549143072,2026-12-01)。dispatchKey
            // 把它交給有焦點視窗的 OnBackPressedDispatcher(FrontWindows.dispatchBack),即真返回經 androidx 的
            // OnBackInvokedCallback 落下之處;P114 的動作檔與 p114_back_android.zsh 的真返回鍵與滑動結果相同。
            case .back: 4
            case .leftBracket: 71 // KEYCODE_LEFT_BRACKET
            case .space: 62
            case .tab: 61
            case .return: 66 // KEYCODE_ENTER
            case .leftArrow: 21
            case .rightArrow: 22
            case .upArrow: 19
            case .downArrow: 20
            case .home: 122 // KEYCODE_MOVE_HOME, not KEYCODE_HOME (that is the Home BUTTON)
            case .end: 123 // KEYCODE_MOVE_END
            case .pageUp: 92
            case .pageDown: 93
            case .shift: 59 // KEYCODE_SHIFT_LEFT
            case .rightShift: 60
            case .control: 113 // KEYCODE_CTRL_LEFT
            case .rightControl: 114
            case .option: 57 // KEYCODE_ALT_LEFT
            case .rightOption: 58
            case .command: 117 // KEYCODE_META_LEFT
            case .rightCommand: 118
            case .capsLock: 115
            case .function: 119
            case .f1: 131
            case .f2: 132
            case .f3: 133
            case .f4: 134
            case .f5: 135
            case .f6: 136
            case .f7: 137
            case .f8: 138
            case .f9: 139
            case .f10: 140
            case .f11: 141
            case .f12: 142
            // F13 to F20: android.view.KeyEvent stops at KEYCODE_F12.
            case .f13, .f14, .f15, .f16, .f17, .f18, .f19, .f20: nil
            case .keypad0: 144
            case .keypad1: 145
            case .keypad2: 146
            case .keypad3: 147
            case .keypad4: 148
            case .keypad5: 149
            case .keypad6: 150
            case .keypad7: 151
            case .keypad8: 152
            case .keypad9: 153
            case .keypadDecimal: 158 // KEYCODE_NUMPAD_DOT
            case .keypadPlus: 157
            case .keypadMinus: 156
            case .keypadMultiply: 155
            case .keypadDivide: 154
            case .keypadEnter: 160
            case .keypadEquals: 161
            // KEYCODE_CLEAR (28) is the general clear key, not the keypad's.
            case .keypadClear: nil
        }
    }

    /// Half the distance between the two contacts a gesture starts with.
    ///
    /// In points, converted at dispatch like every other coordinate here. 40
    /// points is a span of 80 -- wide enough that `ContinuousGestureContainer`
    /// reads a real initial span (it refuses to track when that span is zero)
    /// and narrow enough that doubling it stays on a phone screen.
    ///
    /// 手勢起始時,兩個接觸點之間距離的一半。
    ///
    /// 以「點」為單位,與此處每一個座標一樣在投遞時換算。40 點代表 80 點的跨距——寬到足以讓
    /// `ContinuousGestureContainer` 讀到一個真實的初始跨距(跨距為零時它拒絕追蹤),窄到即使加倍
    /// 也還留在手機螢幕上。
    private static let gestureRadiusInPoints = 40.0

    /// A pinch or a rotation, as two contacts moving around the last point a
    /// `move` row named.
    ///
    /// **Aimed the same way the iOS runner aims**: the gesture happens around
    /// the pointer, because a gesture recogniser lives on one view and a
    /// gesture delivered to the middle of the window reaches whichever view is
    /// there. The first contact is what chooses the target -- Android routes
    /// the whole gesture to whatever the initial `ACTION_DOWN` hit -- so it goes
    /// down at the centre and the second contact joins beside it.
    ///
    /// The stream is the one `ContinuousGestureContainer` reads: `ACTION_DOWN`,
    /// then `ACTION_POINTER_DOWN` with the pointer index in the action's high
    /// bits (that is where it takes the initial span and angle from), then
    /// `ACTION_MOVE` with both contacts, then `ACTION_POINTER_UP`, which is
    /// where it reports the end.
    ///
    /// 一次縮放或旋轉——兩個接觸點繞著「前一列 `move` 所指名的點」移動。
    ///
    /// **瞄準方式與 iOS 的 runner 相同**:手勢發生在指標周圍,因為一個手勢辨識器只長在一個 view 上,
    /// 而一個送到視窗正中央的手勢,到達的是那裡剛好是誰。選定目標的是第一個接觸點——Android 會把整個
    /// 手勢路由給最初那個 `ACTION_DOWN` 打中的東西——因此它落在中心,第二個接觸點再到它旁邊加入。
    ///
    /// 這個事件串正是 `ContinuousGestureContainer` 所讀的:`ACTION_DOWN`,接著是把 pointer index 放在
    /// action 高位元裡的 `ACTION_POINTER_DOWN`(它由此取得初始跨距與角度),接著是兩個接觸點的
    /// `ACTION_MOVE`,最後是 `ACTION_POINTER_UP`——它在那裡回報結束。
    private func twoContactGesture(scale: Double, radians: Double, speed: Double) throws {
        let centre = lastPoint
        let radius = Self.gestureRadiusInPoints * density
        let endRadius = radius * scale

        // How long the gesture takes, from how far it has to travel and how
        // fast the row asked to travel it. Clamped at both ends: a gesture
        // shorter than a few frames has no `ACTION_MOVE` worth reading, and one
        // longer than three seconds outlasts the sleep any action file puts
        // after it, so its end would land after the screenshot.
        //
        // 這個手勢要花多久:由「要走多遠」與「那一列要求多快」算出。兩端都夾住:短於幾個影格的手勢,
        // 不會有任何值得一讀的 `ACTION_MOVE`;而長於三秒的手勢,會比任何動作檔放在它後面的 sleep
        // 還久——那樣它的結束會落在擷圖之後。
        let travel = radians == 0 ? abs(scale - 1) : abs(radians)
        let duration = min(max(travel / max(speed, 0.01), 0.15), 3.0)
        let steps = min(max(Int(duration / 0.016), 8), 90)
        let stepDelay = duration / Double(steps)

        func contacts(at fraction: Double) -> [(x: Double, y: Double)] {
            let r = radius + (endRadius - radius) * fraction
            let angle = radians * fraction
            let dx = cos(angle) * r
            let dy = sin(angle) * r
            return [
                (x: centre.x - dx, y: centre.y - dy),
                (x: centre.x + dx, y: centre.y + dy),
            ]
        }

        let start = contacts(at: 0)
        let downTime = try dispatchContacts(
            action: actionDown,
            contacts: [start[0]],
            downTime: nil
        )
        _ = try dispatchContacts(
            action: pointerAction(actionPointerDown, index: 1),
            contacts: start,
            downTime: downTime
        )

        for step in 1...steps {
            Thread.sleep(forTimeInterval: stepDelay)
            _ = try dispatchContacts(
                action: actionMove,
                contacts: contacts(at: Double(step) / Double(steps)),
                downTime: downTime
            )
        }

        let end = contacts(at: 1)
        _ = try dispatchContacts(
            action: pointerAction(actionPointerUp, index: 1),
            contacts: end,
            downTime: downTime
        )
        _ = try dispatchContacts(
            action: actionUp,
            contacts: [end[0]],
            downTime: downTime
        )
    }

    /// An action with the pointer index packed into its high bits.
    ///
    /// `ACTION_POINTER_DOWN` and `ACTION_POINTER_UP` say WHICH contact went
    /// down or up, and Android carries that index in the same integer as the
    /// action, shifted by `ACTION_POINTER_INDEX_SHIFT`. Sending the bare
    /// constant instead names contact 0 -- the one that is still down -- and
    /// the container would take the wrong pointer's coordinates without
    /// anything reporting a problem.
    ///
    /// 把 pointer index packed 進高位元的 action。
    ///
    /// `ACTION_POINTER_DOWN` 與 `ACTION_POINTER_UP` 要說出**哪一個**接觸點按下或抬起,而 Android
    /// 把那個索引與 action 放在同一個整數裡,位移量為 `ACTION_POINTER_INDEX_SHIFT`。若送出裸的常數,
    /// 指名的會是接觸點 0——那個還按著的——而容器會取到錯誤指標的座標,且不會有任何東西回報問題。
    private func pointerAction(_ action: Int32, index: Int32) -> Int32 {
        action | (index << pointerIndexShift)
    }

    private var actionPointerDown: Int32 {
        (try? JavaClass<MotionEvent>().ACTION_POINTER_DOWN) ?? 5
    }

    private var actionPointerUp: Int32 {
        (try? JavaClass<MotionEvent>().ACTION_POINTER_UP) ?? 6
    }

    private var pointerIndexShift: Int32 {
        (try? JavaClass<MotionEvent>().ACTION_POINTER_INDEX_SHIFT) ?? 8
    }

    private var toolTypeFinger: Int32 {
        (try? JavaClass<MotionEvent>().TOOL_TYPE_FINGER) ?? 1
    }

    private var sourceTouchscreen: Int32 {
        (try? JavaClass<InputDevice>().SOURCE_TOUCHSCREEN) ?? 0x1002
    }

    /// Builds one `MotionEvent` carrying any number of contacts and hands it to
    /// the activity, on the main thread.
    ///
    /// The single-contact `dispatch` above stays as it is: it is what every
    /// click, drag and scroll goes through, and the five-argument `obtain` it
    /// calls cannot express a second contact. This is the fourteen-argument
    /// overload, which takes the contacts as arrays of `PointerProperties` and
    /// `PointerCoords`.
    ///
    /// 建構一個帶有任意個接觸點的 `MotionEvent`,並在主執行緒上交給該 activity。
    ///
    /// 上面那個單接觸點的 `dispatch` 維持原樣:每一次點擊、拖曳與捲動都走它,而它所呼叫的五參數
    /// `obtain` 表達不出第二個接觸點。此處用的是十四參數的多載,它以
    /// `PointerProperties` 與 `PointerCoords` 的陣列接收那些接觸點。
    @discardableResult
    private func dispatchContacts(
        action: Int32,
        contacts: [(x: Double, y: Double)],
        downTime: Int64?
    ) throws -> Int64 {
        let clock = try JavaClass<SystemClock>()
        let now = clock.uptimeMillis()
        let down = downTime ?? now
        let toolType = toolTypeFinger
        let source = sourceTouchscreen

        let dispatched = Self.onMainThread {
            guard let activity = self.targetActivity() else { return false }
            let frontWindowHasFocus = !activity.hasWindowFocus()

            var properties: [MotionEvent.PointerProperties?] = []
            var coordinates: [MotionEvent.PointerCoords?] = []
            for (index, contact) in contacts.enumerated() {
                let property = MotionEvent.PointerProperties()
                property.id = Int32(index)
                property.toolType = toolType
                properties.append(property)

                let coordinate = MotionEvent.PointerCoords()
                coordinate.x = Float(contact.x)
                coordinate.y = Float(contact.y)
                coordinate.pressure = 1
                coordinate.size = 1
                coordinates.append(coordinate)
            }

            guard
                let event = try? JavaClass<MotionEvent>().obtain(
                    down,
                    now,
                    action,
                    Int32(contacts.count),
                    properties,
                    coordinates,
                    Int32(0), // metaState
                    Int32(0), // buttonState
                    Float(1), // xPrecision
                    Float(1), // yPrecision
                    Int32(0), // deviceId
                    Int32(0), // edgeFlags
                    source,
                    Int32(0) // flags
                )
            else { return false }
            Self.deliver(event, activity: activity, frontWindowHasFocus: frontWindowHasFocus)
            event.recycle()
            return true
        }

        guard dispatched else {
            throw SynthesiserError.unsupported("posting a touch without an activity")
        }
        return down
    }

    /// To the activity, or -- when another window of this app has focus: a
    /// sheet, popover, menu or dropdown -- to that window instead (FrontWindows.kt).
    /// Sent only to the activity, a tap aimed inside a sheet would press
    /// whatever lay behind it (P60's "+1"). A front window that cannot be found
    /// is reported.
    /// 交給 activity;若本 app 的另一個視窗有焦點(sheet、popover、選單或下拉),則改交給那個視窗(FrontWindows.kt)。
    /// 若一律交給 activity,瞄準 sheet 內部的點擊會按到它後方的東西(P60 的「+1」)。找不到的前方視窗會被回報。
    private static func deliver(
        _ event: MotionEvent,
        activity: Activity,
        frontWindowHasFocus: Bool
    ) {
        if frontWindowHasFocus {
            if let frontWindows = try? JavaClass<FrontWindows>(),
               frontWindows.dispatch(activity, event)
            {
                return
            }
            reportPopupOnce()
        }
        _ = activity.dispatchTouchEvent(event)
    }

    private var actionDown: Int32 {
        (try? JavaClass<MotionEvent>().ACTION_DOWN) ?? 0
    }

    private var actionUp: Int32 {
        (try? JavaClass<MotionEvent>().ACTION_UP) ?? 1
    }

    private var actionMove: Int32 {
        (try? JavaClass<MotionEvent>().ACTION_MOVE) ?? 2
    }

    private func dispatchMove(at position: (x: Double, y: Double), downTime: Int64) throws {
        _ = try dispatch(action: actionMove, at: position, downTime: downTime)
    }

    /// Builds one `MotionEvent` and hands it to the activity, on the main
    /// thread.
    ///
    /// A replay runs off the main thread on purpose -- it is nearly all
    /// sleeping, and on the main thread that sleep is the UI's -- but a view
    /// hierarchy may only be touched from the UI thread. So the sleeping stays
    /// on the replay's thread and each individual post hops over, which is what
    /// `AppKitSynthesiser` does for the same reason.
    ///
    /// Synchronously, so an action is delivered before the next one is built. A
    /// press posted asynchronously can be overtaken by its own release.
    ///
    /// 建構一個 `MotionEvent`，並在主執行緒上交給該 activity。
    ///
    /// 重放刻意在主執行緒之外執行——它幾乎全在睡眠，而在主執行緒上那份睡眠同時也是 UI 的睡眠
    /// ——但 view 階層只能從 UI 執行緒觸碰。因此睡眠留在重放自己的執行緒上，而每一次個別的投遞則
    /// 跳過去執行；`AppKitSynthesiser` 基於相同理由也是這麼做的。
    ///
    /// 採同步方式，使某個動作在下一個被建構之前就已送達。以非同步方式投遞的按壓，可能被它自己的
    /// 釋放事件超車。
    @discardableResult
    private func dispatch(
        action: Int32,
        at position: (x: Double, y: Double),
        downTime: Int64?
    ) throws -> Int64 {
        let clock = try JavaClass<SystemClock>()
        let now = clock.uptimeMillis()
        let down = downTime ?? now

        let dispatched = Self.onMainThread {
            guard let activity = self.targetActivity() else { return false }

            // A popup is a different window, which the activity's dispatch cannot
            // reach: `Activity.dispatchTouchEvent` delivers only to this activity's
            // window, and the platform builds menus and Spinner dropdowns as private
            // windows of its own. FrontWindows finds the focused one through
            // WindowInspector and `deliver` below hands the event to it; when it
            // finds none, `reportPopupOnce` says so rather than the click silently
            // doing nothing.
            //
            // Losing window focus is the signal, and it is exact: an activity
            // has window focus unless another window has taken it, which for
            // this app means a popup.
            //
            // 彈出視窗是另一個視窗，而 activity 的 dispatch 抵達不了它:`Activity.dispatchTouchEvent`
            // 只會投遞到本 activity 的視窗，而選單與 Spinner 下拉是平台自建的私有視窗。FrontWindows 以
            // WindowInspector 找到有焦點的那一個，由下面的 `deliver` 交給它；找不到時由 `reportPopupOnce`
            // 說出來，而不是讓那次點擊靜默地毫無作用。
            //
            // 失去視窗焦點就是那個訊號，而且它是精確的：一個 activity 除非有另一個視窗奪走了焦點，
            // 否則就擁有視窗焦點；而對這支 app 而言，那個「另一個視窗」就是彈出視窗。
            let frontWindowHasFocus = !activity.hasWindowFocus()
            guard
                let event = try? JavaClass<MotionEvent>().obtain(
                    down,
                    now,
                    action,
                    Float(position.x),
                    Float(position.y),
                    Int32(0)
                )
            else { return false }
            Self.deliver(event, activity: activity, frontWindowHasFocus: frontWindowHasFocus)
            event.recycle()
            return true
        }

        guard dispatched else {
            throw SynthesiserError.unsupported("posting a touch without an activity")
        }
        return down
    }

    /// Said once per replay, not once per event.
    ///
    /// A click is three dispatches and a drag is many more; one line per event
    /// would bury the replay's own output, which `ActionFileReplay.report`'s
    /// note asks callers not to do. The prefix matches that function's so the
    /// line lands beside the `replaying` and `replayed` pair a reader is
    /// already looking for.
    ///
    /// 每次重放只說一次，而不是每個事件說一次。
    ///
    /// 一次點擊是三次 dispatch，一次拖曳則更多；每個事件一行會把重放自身的輸出淹沒，而那正是
    /// `ActionFileReplay.report` 的說明要求呼叫端不要做的事。此處的前綴與該函式相同，使這一行落在
    /// 讀者本來就在找的 `replaying` 與 `replayed` 這一對旁邊。
    private static let popupReported = Mutex(false)

    private static func reportPopupOnce() {
        let alreadySaid = popupReported.withLock { said -> Bool in
            defer { said = true }
            return said
        }
        guard !alreadySaid else { return }

        let line = "-actionfile: this activity does not have window focus, so a "
            + "window is in front, and FrontWindows found none with focus to deliver to. Touches "
            + "synthesised here then go to the activity's window and cannot reach "
            + "it; this click will do nothing. See AndroidSynthesiser.\n"
        try? FileHandle.standardError.write(contentsOf: Data(line.utf8))
    }

    /// Runs the body on the UI thread and waits for it.
    ///
    /// A view hierarchy may only be touched from the UI thread, and a replay
    /// deliberately does not run there. `DispatchQueue.main.sync` from the main
    /// thread deadlocks, so the check is not defensive tidiness -- the registry
    /// closure that builds this type can be called from either.
    ///
    /// Synchronous, so an event is delivered before the next one is built: a
    /// press posted asynchronously can be overtaken by its own release.
    ///
    /// 在 UI 執行緒上執行本體並等待其完成。
    ///
    /// view 階層只能從 UI 執行緒觸碰，而重放刻意不在該處執行。從主執行緒呼叫
    /// `DispatchQueue.main.sync` 會死鎖，因此這個判斷並非防禦性的整理——建構本型別的那個註冊
    /// closure，兩邊都可能呼叫它。
    ///
    /// 採同步方式，使某個事件在下一個被建構之前就已送達：以非同步方式投遞的按壓，可能被它自己的
    /// 釋放事件超車。
    /// `Result: Sendable` is a real constraint rather than a formality -- the
    /// value crosses a thread boundary -- and both call sites pass a `Double`
    /// and a `Bool`.
    ///
    /// `Result: Sendable` 是一個真實的約束、不是形式:那個值會跨越執行緒邊界。兩個呼叫端分別傳的是
    /// 一個 `Double` 與一個 `Bool`。
    private static func onMainThread<Result: Sendable>(
        _ body: @escaping @MainActor () -> Result
    ) -> Result {
        if Thread.isMainThread {
            return MainActor.assumeIsolated { body() }
        }
        return DispatchQueue.main.sync { MainActor.assumeIsolated { body() } }
    }

    /// Asynchronous delivery was tried and changed nothing; it is recorded
    /// because it looks like a plausible fix for a blanked window.
    ///
    /// The window P12 lost after a synthesised tap was not a delivery problem:
    /// a mis-derived coordinate (299 points at density 2.625 is 785 pixels, the
    /// tab row, not "Increment counter" at 942) pressed a tab button, and the
    /// window emptied because of AndroidBackend's `MATCH_PARENT` sentinel bug
    /// (see `layoutLength` in AndroidBackend.swift). `adb shell input tap` on
    /// the same button did the same. See `bugs/bug-Android.md`.
    ///
    /// 非同步投遞試過了，什麼都沒改變；之所以記下來，是因為它看起來像是「視窗被清空」的合理解法。
    ///
    /// P12 在一次合成觸控之後失去的視窗並不是投遞的問題：一個算錯的座標(299 點在 density 2.625 下
    /// 是 785 像素，落在分頁列上，而不是位於 942 的「Increment counter」)按到了分頁按鈕，而視窗被清空
    /// 是因為 AndroidBackend 的 `MATCH_PARENT` 哨兵值錯誤(見 AndroidBackend.swift 的 `layoutLength`)。
    /// 在同一個按鈕上執行 `adb shell input tap` 結果相同。詳見 `bugs/bug-Android.md`。
}

/// Sheets and popovers in front of the activity -- see FrontWindows.kt.
/// activity 前方的 sheet 與 popover——見 FrontWindows.kt。
@JavaClass("dev.swiftcrossui.androidbackend.FrontWindows")
class FrontWindows: JavaObject {}

extension JavaClass<FrontWindows> {
    /// Delivers a touch given in activity-window coordinates to the focused
    /// sheet or popover; false when the activity's own window has focus.
    /// 把以 activity 視窗座標表示的觸控交給有焦點的 sheet 或 popover;activity 自己的視窗有焦點時回傳 false。
    @JavaStaticMethod
    func dispatch(_ activity: Activity?, _ event: MotionEvent?) -> Bool

    /// Delivers a key to the focused sheet or popover; false when the activity's own window has focus.
    /// 把按鍵交給有焦點的 sheet 或 popover;activity 自己的視窗有焦點時回傳 false。
    @JavaStaticMethod
    fileprivate func dispatchKey(_ activity: Activity?, _ event: AndroidKeyEvent?) -> Bool

    /// Delivers Back to the focused window's OnBackPressedDispatcher, as the system's Back
    /// does since targetSdk 36; false when that window has none. See FrontWindows.kt.
    /// 把返回交給有焦點視窗的 OnBackPressedDispatcher,與 targetSdk 36 起系統的返回相同；該視窗沒有時回傳 false。見 FrontWindows.kt。
    @JavaStaticMethod
    fileprivate func dispatchBack(_ activity: Activity?, _ event: AndroidKeyEvent?) -> Bool
}

extension Activity {
    /// Not in AndroidKit's generated `Activity`, so it is bound here, next to
    /// the only thing that calls it.
    /// AndroidKit 產生的 `Activity` 中沒有這個方法，因此在此處綁定——就放在唯一呼叫它的東西旁邊。
    @JavaMethod
    func dispatchTouchEvent(_ event: MotionEvent?) -> Bool
}

extension AndroidApp.Activity {
    /// Not in the generated bindings, though `dispatchTouchEvent` is.
    ///
    /// Both come from `Window.Callback`, which `Activity` implements; the generator bound one and
    /// not the other. Declared here the way `AndroidBackend+Fonts.swift` declares
    /// `TextView.setGravity`, for the same reason and with the same shape.
    ///
    /// Through the ACTIVITY rather than through `getWindow().getDecorView()`: the decor view's
    /// `dispatchKeyEvent` skips the window callback, which is what gives the activity its chance
    /// at Back and at menu shortcuts. A synthesiser that bypassed it would be driving a slightly
    /// different keyboard from the one a person has.
    ///
    /// 不在產生出來的綁定裡,而 `dispatchTouchEvent` 在。
    ///
    /// 兩者都來自 `Activity` 所實作的 `Window.Callback`;產生器綁了其中一個、沒綁另一個。此處的宣告
    /// 方式與 `AndroidBackend+Fonts.swift` 宣告 `TextView.setGravity` 相同,理由與形狀也相同。
    ///
    /// 走 **activity** 而不是 `getWindow().getDecorView()`:decor view 的 `dispatchKeyEvent` 會跳過
    /// window callback,而那正是 activity 得以處理 Back 與選單快捷鍵的地方。一個繞過它的 synthesiser,
    /// 驅動的會是一個與真人手上稍有不同的鍵盤。
    @JavaMethod
    func dispatchKeyEvent(_ arg0: AndroidView.KeyEvent?) -> Bool
}
