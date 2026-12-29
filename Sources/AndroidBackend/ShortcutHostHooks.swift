import AndroidKit
import SwiftJava

/// The window's content view: a `SwiftLinearLayout` with one addition, it offers an unconsumed key
/// to the app's shortcut table before giving up on it. It was `ShortcutHostLayout.kt` until
/// 2026-12-17; the steps are the same, moved into Swift. It is a LinearLayout, not a
/// `SwiftViewGroup`, because it stacks the rows above the content with the scroll host taking the
/// rest by weight.
///
/// **Why this exists, and it is a reachability problem rather than a correctness one.** App-menu
/// shortcuts already worked through `View.OnUnhandledKeyEventListener` on the decor view -- `adb
/// shell input keycombination` fires all three of P71's, including the disabled one staying
/// silent. What could not reach them was an action file. `AndroidSynthesiser` posts through
/// `Activity.dispatchKeyEvent`, and `ViewRootImpl` runs the unhandled-key manager AFTER
/// `mView.dispatchKeyEvent` returns -- one level above anything an application can post to. The
/// way round it was tried and refused: `Instrumentation.sendKeySync` needs INJECT_EVENTS, a
/// permission an app cannot hold, and the SecurityException is quoted in `AndroidSynthesiser`.
///
/// **This keeps the semantics and lowers the altitude.** `superDispatchKeyEvent` runs first, so
/// the table is consulted only after the whole view hierarchy has declined the key -- which is
/// exactly what "unhandled" meant, one level down. A text field still sees its own keys first.
///
/// **Nothing fires twice.** Returning true here makes `mView.dispatchKeyEvent` return true, so
/// `ViewRootImpl` stops before the unhandled-key manager.
///
/// It holds the listener rather than asking the table itself: `SwiftCallback.applicationShortcutListener` already
/// carries the ACTION_DOWN guard and the `getUnicodeChar(0)` decision, and a second copy of those
/// is a second place for them to drift.
///
/// 視窗的 content view:一個 `SwiftLinearLayout`,外加一件事：在放棄一個沒有被消耗的按鍵之前，先把它交給 app 的快捷鍵表。
/// 2026-12-17 之前它是 `ShortcutHostLayout.kt`;步驟相同、移到 Swift。它是 LinearLayout 而不是 `SwiftViewGroup`,因為它
/// 要把內容上方的各列堆疊起來、由捲動宿主以 weight 佔滿其餘空間。**它為何存在——那是「抵達不了」的問題，不是「不正確」
/// 的問題。** app 選單快捷鍵原本就能經由 decor view 上的 `View.OnUnhandledKeyEventListener` 運作;抵達不了它們的是**動作檔**:
/// `AndroidSynthesiser` 經由 `Activity.dispatchKeyEvent` 投遞，而 `ViewRootImpl` 在 `mView.dispatchKeyEvent` 回傳**之後**
/// 才執行 unhandled-key manager,比任何 app 投遞得到的層級高一層;`Instrumentation.sendKeySync` 需要 app 持有不了的
/// INJECT_EVENTS。**這個做法保留語意、降低高度**:`superDispatchKeyEvent` 先跑，只有在整個 view 階層都拒絕之後才查那張表。
/// **不會有東西觸發兩次**:此處回傳 true 會讓 `ViewRootImpl` 在 unhandled-key manager 之前就停了。它**持有**那個 listener,
/// 而不是自己去查表:`SwiftCallback.applicationShortcutListener` 已經帶著 ACTION_DOWN 的守衛與 `getUnicodeChar(0)` 的抉擇，再抄一份就是多一個
/// 讓它們漂移的地方。
final class ShortcutHostHooks: SwiftLinearLayoutHooks {
    let hooks: SwiftHooks = [.key, .attach, .childChanged]

    var shortcutListener: AndroidKit.View.OnUnhandledKeyEventListener?

    // **The rows above the content start below the status bar, whichever row is first.**
    // Only the navigation title kept clear of it, by padding itself; a `.toolbar` row or
    // the `.refreshable` button was the first child instead and sat at y = 0, its buttons
    // drawn through the clock and the battery, while the content below still left the
    // inset blank (P53 and P54, 2026-10-12). The stack takes the inset once, as padding,
    // when it holds anything besides the content, and tells the backend so the content
    // stops adding its own.
    // **內容上方的各列從狀態列下方開始，不論哪一列排第一。**原本只有導覽標題靠自己的 padding 避開;`.toolbar` 那一列或
    // `.refreshable` 的按鈕若是第一個子元件，就落在 y = 0,按鈕畫在時鐘與電池上，而下方的內容仍然留著那段空白
    // (P53 與 P54,2026-10-12)。堆疊只要除了內容之外還有別的東西，就以 padding 的形式吃下這段內縮一次，
    // 並通知 backend,讓內容不再自己加。
    var onChromeChange: (() -> Void)?
    private var hadChrome = false
    private var chromeChangeRunnable: Runnable?

    /// The stack, set up as `ShortcutHostLayout`'s initialiser did.
    /// 依 `ShortcutHostLayout` 初始化方式設定好的堆疊。
    static func makeStack(_ context: AndroidKit.Context?, environment: JNIEnvironment?) -> SwiftLinearLayout {
        let stack = SwiftLinearLayout(context, hooks: ShortcutHostHooks(), environment: environment)
        // **A key event follows the FOCUS CHAIN, and without this the key hook is never called
        // at all.**
        //
        // `ViewGroup.dispatchKeyEvent` does not walk its children: it dispatches to `mFocused`, or
        // to itself if it is the focused view, and otherwise returns false. So when nothing in the
        // app has focus -- the ordinary state of a window with no text field, and exactly P71's --
        // the decor's `mFocused` is null and no view below it ever sees the key. Measured, not
        // assumed: an instrumented build of `ShortcutHostLayout` logged nothing at all across 21
        // replayed actions on 2026-09-23.
        //
        // Focusable lets this view hold focus when nothing inside it does, so the window always has
        // a focused view for a key to reach. A text field still takes focus when it is tapped or
        // focused from code; the descendant focusability below says why it is BEFORE.
        //
        // **一個按鍵事件跟著焦點鏈走，少了這一段，key hook 根本不會被呼叫。** `ViewGroup.dispatchKeyEvent` 不走訪子節點:
        // 只派給 `mFocused`,或在自己就是聚焦 view 時派給自己，否則回傳 false。app 裡沒有任何東西持有焦點時(沒有文字欄位的
        // 視窗本來就是這樣，正是 P71 的狀態),decor 的 `mFocused` 是 null,底下沒有 view 看得到按鍵。這是量出來的:
        // 2026-09-23,加了儀器的 `ShortcutHostLayout` 在 21 個重放動作之間一行都沒有印出來。可聚焦讓本 view 在內部沒有東西
        // 持有焦點時自己持有，視窗因此永遠有一個按鍵到得了的聚焦 view;文字欄位被點擊或由程式碼聚焦時仍會取得焦點。
        stack.setFocusable(true)
        stack.setFocusableInTouchMode(true)
        // No default focus highlight: this view is the whole window and takes focus
        // at launch when the device is not in touch mode (adb, a keyboard), and the
        // framework then washed every pixel of the app with 7.5% black -- white read
        // 236 in every Android screenshot until the first touch (2026-10-10).
        // 不要預設的焦點高亮：這個 view 就是整個視窗，裝置不在觸控模式(adb、鍵盤)時一啟動就取得焦點，框架便在 app 的
        // 每個像素上蓋一層 7.5% 的黑——第一次觸碰之前，每張 Android 截圖裡的白都是 236(2026-10-10)。
        stack.setDefaultFocusHighlightEnabled(false)
        // BEFORE, not AFTER. AFTER made the window's DEFAULT focus -- the one Android
        // assigns on the first layout, which no field asked for -- go to the first text
        // field. The soft keyboard rose over every app that had one (P2 P15 P21 P36),
        // and when a button press relaid the page the root ScrollView scrolled the
        // focused field into view, carrying P21's buttons off screen. BEFORE gives the
        // default focus to this view; a field that is tapped, or focused from code
        // (`FocusState`), calls requestFocus() on itself, which BEFORE does not block.
        // 用 BEFORE 而非 AFTER。AFTER 讓視窗的**預設**焦點(Android 在第一次排版時指派、沒有任何欄位要求過的那個)落在
        // 第一個文字欄位：每一支有文字欄位的 app 都彈出軟體鍵盤(P2 P15 P21 P36),按鈕觸發重新排版時，根 ScrollView 會把
        // 有焦點的欄位捲進畫面，把 P21 的按鈕捲出畫面。BEFORE 讓預設焦點給本 view;被點擊、或由程式碼(`FocusState`)
        // 聚焦的欄位是對自己呼叫 requestFocus(),BEFORE 不會阻擋。
        stack.setDescendantFocusability(focusBeforeDescendants)
        return stack
    }

    func keyEvent(_ view: SwiftLinearLayout, _ event: AndroidView.KeyEvent) -> Bool {
        if view.superDispatchKeyEvent(event) { return true }
        return shortcutListener?.onUnhandledKeyEvent(view, event) ?? false
    }

    func attached(_ view: SwiftLinearLayout, _ attached: Bool) {
        if attached {
            _ = view.requestFocus()
        }
    }

    func childChanged(_ view: SwiftLinearLayout, _ child: AndroidKit.View?, added: Bool) {
        let has = view.as(AndroidKit.LinearLayout.self).map(Self.hasTopChrome) ?? false
        guard has != hadChrome else { return }
        hadChrome = has
        let activity = view.getContext()?.as(AndroidKit.Activity.self)
        var top: Int32 = 0
        if has, let activity {
            let inset = AndroidBackendHelpers(environment: nil).getSafeAreaTopInset(activity)
            let density = view.getResources().getDisplayMetrics().density
            // Math.round(float): floor(x + 0.5). Math.round(float):floor(x + 0.5)。
            top = Int32((Float(inset) * density + 0.5).rounded(.down))
        }
        view.setPadding(view.getPaddingLeft(), top, view.getPaddingRight(), view.getPaddingBottom())
        // Posted: a row is added while the backend is in the middle of an update.
        // 以 post 送出：加入一列時 backend 正在更新途中。
        _ = view.post(chromeChangeCallback())
    }

    private func chromeChangeCallback() -> Runnable? {
        if let chromeChangeRunnable { return chromeChangeRunnable }
        let callback = SwiftCallback { [weak self] event, _ in
            if event == .run {
                self?.onChromeChange?()
            }
            return nil
        }
        chromeChangeRunnable = callback.as(Runnable.self)
        return chromeChangeRunnable
    }

    /// Whether the stack holds a row above the scroll host, the child with a weight; the toolbar's bottom row is after it.
    /// 堆疊裡在捲動宿主(帶有 weight 的那個子 view)之上是否還有別的列；工具列的底部那一列在它之後。
    static func hasTopChrome(_ stack: AndroidKit.LinearLayout) -> Bool {
        let count = stack.getChildCount()
        for index in 0..<count {
            let params = stack.getChildAt(index)?.getLayoutParams()?.as(AndroidKit.LinearLayout.LayoutParams.self)
            if let params, params.weight > 0 { return index > 0 }
        }
        return count > 1
    }

    /// The height, in dp rounded up, of the rows above the scroll host -- title, toolbar,
    /// refresh -- as they lay out at this width. Measured rather than read back from the last
    /// layout, so a row added since then already counts. The scroll host is the child with a
    /// weight.
    ///
    /// 捲動宿主上方各列(標題、工具列、refresh)在目前寬度下的高度，單位 dp、無條件進位。是量出來的，而不是讀上一次排版
    /// 的結果，所以在那之後才加入的列也已計入。捲動宿主是帶有 weight 的那個子 view。
    static func chromeHeightDp(_ stack: AndroidKit.LinearLayout) -> Int32 {
        let metrics = stack.getResources().getDisplayMetrics()!
        let width = stack.getWidth()
        let available =
            width > 0 ? width - stack.getPaddingLeft() - stack.getPaddingRight() : metrics.widthPixels
        var pixels: Int32 = 0
        for index in 0..<stack.getChildCount() {
            guard let child = stack.getChildAt(index) else { continue }
            let params = child.getLayoutParams()?.as(AndroidKit.LinearLayout.LayoutParams.self)
            if child.getVisibility() == gone || (params.map { $0.weight > 0 } ?? false) { continue }
            child.measure(exactly(available), unspecified)
            pixels += child.getMeasuredHeight() + (params?.topMargin ?? 0) + (params?.bottomMargin ?? 0)
        }
        return Int32((Double(pixels) / Double(metrics.density)).rounded(.up))
    }

    /// `View.MeasureSpec.makeMeasureSpec(size, EXACTLY)`.
    private static func exactly(_ size: Int32) -> Int32 {
        Int32(bitPattern: (UInt32(bitPattern: size) & 0x3FFF_FFFF) | 0x4000_0000)
    }

    /// `View.MeasureSpec.makeMeasureSpec(0, UNSPECIFIED)`.
    private static let unspecified: Int32 = 0
    /// `View.GONE`.
    private static let gone: Int32 = 8
    /// `ViewGroup.FOCUS_BEFORE_DESCENDANTS`.
    private static let focusBeforeDescendants: Int32 = 0x20000
}

extension SwiftLinearLayout {
    /// The root stack's shortcut listener (`ShortcutHostHooks`). 根堆疊的快捷鍵 listener(`ShortcutHostHooks`)。
    func setShortcutListener(_ listener: AndroidKit.View.OnUnhandledKeyEventListener?) {
        hooksObject(as: ShortcutHostHooks.self)?.shortcutListener = listener
    }

    /// Run, posted, when a row above the content comes or goes (`ShortcutHostHooks`).
    /// 內容上方有列加入或移除時，以 post 執行(`ShortcutHostHooks`)。
    func setOnChromeChange(_ action: (() -> Void)?) {
        hooksObject(as: ShortcutHostHooks.self)?.onChromeChange = action
    }
}
