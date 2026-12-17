import AndroidKit
import SwiftJava

// The listeners that used to be one small Kotlin class each (ViewOnLongClickListener,
// ViewOnContextClickListener, CustomOnCheckedChangeListener, CustomMenuItemClickListener,
// CustomPopupDismissListener, ButtonPressListener, SecondaryClickListener, DropListener,
// SwiftUnhandledKeyListener, SwiftFocusChangeListener, ListItemSelectedListener and
// ActivityListener), now built on the one `SwiftCallback` class with their logic here. The notes
// those Kotlin files carried are kept beside the code they explain.
//
// 過去各自是一個小 Kotlin 類別的 listener(ViewOnLongClickListener、ViewOnContextClickListener、
// CustomOnCheckedChangeListener、CustomMenuItemClickListener、CustomPopupDismissListener、ButtonPressListener、
// SecondaryClickListener、DropListener、SwiftUnhandledKeyListener、SwiftFocusChangeListener、
// ListItemSelectedListener 與 ActivityListener),現在都建在同一個 `SwiftCallback` 類別上，邏輯在這裡。那些 Kotlin
// 檔案的說明保留在它們所解釋的程式碼旁邊。

extension SwiftCallback.Event {
    /// Sent by Swift through `invoke(_:_:)`, never by an interface: `args[0]` is a `SwiftObject`
    /// holding the handler's new closure.
    /// 只由 Swift 經 `invoke(_:_:)` 送出、沒有介面會送：`args[0]` 是裝著 handler 新 closure 的 `SwiftObject`。
    static let replaceAction = SwiftCallback.Event(rawValue: 1001)
}

/// Android constants the listeners compare against, by their framework names. Literal values
/// because each one is a `static final int` in the platform API, fixed since its API level.
/// listener 比對用的 Android 常數，以框架裡的名稱命名。用字面值，因為每一個都是平台 API 中的 `static final int`,
/// 自其 API level 起就固定不變。
enum AndroidConstants {
    // MotionEvent
    static let actionDown: Int32 = 0
    static let actionUp: Int32 = 1
    static let actionMove: Int32 = 2
    static let actionCancel: Int32 = 3
    static let actionPointerDown: Int32 = 5
    static let actionPointerUp: Int32 = 6
    static let toolTypeStylus: Int32 = 2
    static let toolTypeMouse: Int32 = 3
    static let buttonSecondary: Int32 = 2
    static let buttonStylusSecondary: Int32 = 0x40
    // HapticFeedbackConstants.CONTEXT_CLICK
    static let hapticContextClick: Int32 = 6
    // DragEvent
    static let dragStarted: Int32 = 1
    static let dragLocation: Int32 = 2
    static let drop: Int32 = 3
    static let dragEnded: Int32 = 4
    static let dragEntered: Int32 = 5
    static let dragExited: Int32 = 6
    // KeyEvent.ACTION_DOWN
    static let keyActionDown: Int32 = 0
    // AdapterView.INVALID_POSITION
    static let invalidPosition: Int32 = -1
    // ClipDescription
    static let mimeTypeTextUriList = "text/uri-list"
    static let mimeTypeTextPlain = "text/plain"
}

extension ClipData.Item {
    /// Not bound by AndroidKit (its Uri lives in AndroidNet). AndroidKit 沒有綁定(它的 Uri 在 AndroidNet)。
    @JavaMethod
    func getUri() -> AndroidUri?
}

extension AndroidKit.Activity {
    @JavaMethod
    func requestDragAndDropPermissions(_ event: DragEvent?) -> DragAndDropPermissions?
}

// AndroidxLifecycle and AndroidxLifecycleObserver are bound in AndroidxFragmentRepresentable.swift.
// AndroidxLifecycle 與 AndroidxLifecycleObserver 的繫結在 AndroidxFragmentRepresentable.swift。

@JavaInterface("androidx.core.util.Consumer")
struct AndroidxConsumer {
    @JavaMethod
    func accept(_ value: JavaObject?)
}

extension FragmentActivity {
    @JavaMethod
    func getLifecycle() -> AndroidxLifecycle?

    @JavaMethod
    func addOnNewIntentListener(_ listener: AndroidxConsumer?)

    @JavaMethod
    func addOnConfigurationChangedListener(_ listener: AndroidxConsumer?)
}

extension SwiftCallback {
    /// `java.lang.Boolean.TRUE`, made once: a touch listener answers true on every event of a
    /// gesture it consumes. 只建立一次的 `java.lang.Boolean.TRUE`:觸控 listener 對它消耗的手勢每個事件都回答 true。
    nonisolated(unsafe) private static var trueObject: JavaObject?

    static func answer(_ value: Bool, environment: JNIEnvironment?) -> JavaObject? {
        guard value else { return nil }
        if let trueObject { return trueObject }
        let object = boolean(true, environment: environment)
        trueObject = object
        return object
    }

    /// The `index`th argument as `T`, or nil. 第 `index` 個參數轉成 `T`,或 nil。
    static func argument<T: AnyJavaObject>(_ args: [JavaObject?], _ index: Int, as type: T.Type) -> T? {
        guard index < args.count, let object = args[index] else { return nil }
        return object.as(type)
    }

    // MARK: Click-like listeners / 點按類 listener

    /// The touch half of a context menu, and `.onLongPressGesture`; answers true (consumed).
    /// context menu 的觸控那一半，以及 `.onLongPressGesture`;回答 true(已消耗)。
    static func longClickListener(
        environment: JNIEnvironment? = nil,
        action: @escaping () -> Void
    ) -> AndroidKit.View.OnLongClickListener? {
        SwiftCallback(environment: environment) { event, _ in
            guard event == .longClick else { return nil }
            action()
            return SwiftCallback.answer(true, environment: environment)
        }.as(AndroidKit.View.OnLongClickListener.self)
    }

    /// The mouse/stylus half of a context menu. Android keeps it on a slot separate from the long
    /// click, which is why there are two. Answers true.
    /// context menu 的滑鼠/觸控筆那一半。Android 把它放在與長按分開的位置，所以有兩個。回答 true。
    static func contextClickListener(
        environment: JNIEnvironment? = nil,
        action: @escaping () -> Void
    ) -> AndroidKit.View.OnContextClickListener? {
        SwiftCallback(environment: environment) { event, _ in
            guard event == .contextClick else { return nil }
            action()
            return SwiftCallback.answer(true, environment: environment)
        }.as(AndroidKit.View.OnContextClickListener.self)
    }

    static func checkedChangeListener(
        environment: JNIEnvironment? = nil,
        action: @escaping () -> Void
    ) -> AndroidKit.CompoundButton.OnCheckedChangeListener? {
        SwiftCallback(environment: environment) { event, _ in
            if event == .checkedChange { action() }
            return nil
        }.as(AndroidKit.CompoundButton.OnCheckedChangeListener.self)
    }

    /// Answers true: the click is handled here. 回答 true:點按在此處理。
    static func menuItemClickListener(
        environment: JNIEnvironment? = nil,
        action: @escaping () -> Void
    ) -> AndroidKit.MenuItem.OnMenuItemClickListener? {
        SwiftCallback(environment: environment) { event, _ in
            guard event == .menuItemClick else { return nil }
            action()
            return SwiftCallback.answer(true, environment: environment)
        }.as(AndroidKit.MenuItem.OnMenuItemClickListener.self)
    }

    /// Reports a popup's dismissal back to Swift.
    ///
    /// A PopupWindow is dismissed by touching outside it, and nothing in the view tree hears that.
    /// Without this, the modifier's isPresented stays true, the next press is a no-op because it is
    /// already "presented", and the popover never comes back.
    ///
    /// 把 popup 的關閉回報給 Swift。PopupWindow 是靠觸碰它以外的地方來關閉的，而 view 樹中沒有任何東西會聽到這件事。
    /// 少了它,modifier 的 isPresented 會維持為真，下一次按下不會有作用——因為它「已經呈現了」——而該 popover 再也不會回來。
    static func popupDismissListener(
        environment: JNIEnvironment? = nil,
        action: @escaping () -> Void
    ) -> AndroidKit.PopupWindow.OnDismissListener? {
        SwiftCallback(environment: environment) { event, _ in
            if event == .popupDismiss { action() }
            return nil
        }.as(AndroidKit.PopupWindow.OnDismissListener.self)
    }

    // MARK: Touch listeners / 觸控 listener

    /// `ViewConfiguration.get(context).scaledTouchSlop`, as a Float. 轉成 Float 的 scaledTouchSlop。
    static func touchSlop(of view: AndroidKit.View, environment: JNIEnvironment?) -> Float {
        // swiftlint:disable:next force_try
        let configuration = try! JavaClass<ViewConfiguration>(environment: environment)
            .get(view.getContext())
        return Float(configuration?.getScaledTouchSlop() ?? 0)
    }

    /// Reports whether a button is being held down, for `ButtonStyleConfiguration.isPressed`.
    ///
    /// **It never consumes an event.** The handler returns nil, which `SwiftCallback.onTouch` reads
    /// as false, so `View.dispatchTouchEvent` goes on to run `View.onTouchEvent` as if this
    /// listener were not there -- the click still fires, the ripple still draws, and
    /// `View.isPressed` is still maintained by the view itself. That is the whole reason a listener
    /// was acceptable here at all: a `View` has room for exactly one `OnTouchListener`, so one that
    /// changed behaviour would be trading a working button for a highlight.
    ///
    /// **The abandon case is the point of the ACTION_MOVE branch.** A press that ends by dragging
    /// off the button has to report false, or a `ButtonStyle` latches into its pressed appearance
    /// for good. The bounds test is `View`'s own: `View.onTouchEvent` calls
    /// `pointInView(x, y, mTouchSlop)` and clears its pressed state when that goes false, so
    /// matching it means this listener and the ripple stop and start together.
    ///
    /// **ACTION_UP and ACTION_CANCEL report false unconditionally**, without the equality check the
    /// ACTION_MOVE branch uses. SwiftCrossUI rebuilds this listener on every commit, and a press
    /// schedules a re-render, so the listener that sees the release is routinely not the one that
    /// saw the press. Edge-triggering the release against a `down` this instance never observed
    /// would drop it, and a dropped release is the latch. `initiallyDown` (from `View.isPressed()`)
    /// closes the same gap for ACTION_MOVE.
    ///
    /// **Not handled, and shared with the other backends:** a view disabled mid-press stops
    /// receiving touch events, so the release is reported at the next touch instead.
    ///
    /// 回報一顆按鈕是否正被按住，供 `ButtonStyleConfiguration.isPressed` 使用。
    ///
    /// **它從不消耗事件。** handler 回傳 nil,`SwiftCallback.onTouch` 把它讀成 false,因此 `View.dispatchTouchEvent`
    /// 會繼續執行 `View.onTouchEvent`,彷彿這個 listener 不存在——點擊照樣觸發、漣漪照樣繪製，而 `View.isPressed`
    /// 仍由 view 自己維護。一個 `View` 恰好只有一個 `OnTouchListener` 的位置，會改變行為的 listener 等於拿一顆可用的
    /// 按鈕去換一個高亮。
    ///
    /// **ACTION_MOVE 那一支的存在意義就是放棄的情況。** 以「拖離按鈕」結束的按壓必須回報 false,否則 `ButtonStyle`
    /// 會永遠卡在按下的外觀上。邊界判斷是 `View` 自己的 `pointInView(x, y, mTouchSlop)`,與之一致，這個 listener 與
    /// 漣漪會一起停、一起起。
    ///
    /// **ACTION_UP 與 ACTION_CANCEL 會無條件回報 false。** SwiftCrossUI 每次 commit 都重建這個 listener,而按壓會排入
    /// 重繪，所以看到放開的 listener 通常不是看到按下的那一個；拿本實例沒觀察過的 `down` 做邊緣觸發會把放開丟掉，那就是
    /// 卡住的成因。`initiallyDown`(來自 `View.isPressed()`)為 ACTION_MOVE 補上同一個缺口。
    ///
    /// **未處理、與其他 backend 共通的一點：** 按壓中途被停用的 view 收不到觸控事件，放開要到下一次觸控才回報。
    static func buttonPressListener(
        initiallyDown: Bool,
        environment: JNIEnvironment? = nil,
        handler: @escaping (Bool) -> Void
    ) -> AndroidKit.View.OnTouchListener? {
        final class State {
            var down: Bool
            var inside: Bool
            var slop: Float?
            init(_ down: Bool) {
                self.down = down
                inside = down
            }
        }
        let state = State(initiallyDown)
        return SwiftCallback(environment: environment) { event, args in
            guard event == .touch,
                let view = SwiftCallback.argument(args, 0, as: AndroidKit.View.self),
                let motion = SwiftCallback.argument(args, 1, as: MotionEvent.self)
            else { return nil }
            switch motion.getActionMasked() {
                case AndroidConstants.actionDown:
                    state.down = true
                    state.inside = true
                    handler(true)
                case AndroidConstants.actionMove:
                    guard state.down else { break }
                    let slop = state.slop ?? SwiftCallback.touchSlop(of: view, environment: environment)
                    state.slop = slop
                    let x = motion.getX()
                    let y = motion.getY()
                    let nowInside = x >= -slop && y >= -slop
                        && x < Float(view.getWidth()) + slop && y < Float(view.getHeight()) + slop
                    if nowInside != state.inside {
                        state.inside = nowInside
                        handler(nowInside)
                    }
                case AndroidConstants.actionUp, AndroidConstants.actionCancel:
                    state.down = false
                    state.inside = false
                    handler(false)
                default:
                    break
            }
            return nil
        }.as(AndroidKit.View.OnTouchListener.self)
    }

    /// `.onTapGesture(.secondary)`: a right click with a mouse, the secondary button with a stylus,
    /// or a press held for the long-press timeout with a finger. Consumes the gesture it tracks.
    /// `.onTapGesture(.secondary)`:滑鼠右鍵、觸控筆的次要按鈕，或手指按住達長按逾時。會消耗它追蹤的手勢。
    static func secondaryClickListener(
        environment: JNIEnvironment? = nil,
        action: @escaping () -> Void
    ) -> AndroidKit.View.OnTouchListener? {
        final class State {
            var buttonState: Int32 = 0
            var x = Float.nan
            var y = Float.nan
            var isTracking = false
            var slop: Float?
            var longPressTimeout: Int64?

            func reset() {
                buttonState = 0
                x = .nan
                y = .nan
                isTracking = false
            }
        }
        let state = State()
        return SwiftCallback(environment: environment) { event, args in
            guard event == .touch,
                let view = SwiftCallback.argument(args, 0, as: AndroidKit.View.self),
                let motion = SwiftCallback.argument(args, 1, as: MotionEvent.self)
            else { return nil }
            switch motion.getActionMasked() {
                case AndroidConstants.actionCancel:
                    state.reset()
                    return nil

                case AndroidConstants.actionDown, AndroidConstants.actionPointerDown:
                    state.buttonState = motion.getButtonState()
                    state.x = motion.getX()
                    state.y = motion.getY()
                    state.isTracking = true
                    return SwiftCallback.answer(true, environment: environment)

                case AndroidConstants.actionMove:
                    guard state.isTracking else { return nil }
                    let slop = state.slop ?? SwiftCallback.touchSlop(of: view, environment: environment)
                    state.slop = slop
                    let dx = state.x - motion.getX()
                    let dy = state.y - motion.getY()
                    let hasMoved = (dx * dx + dy * dy).squareRoot() >= slop
                    state.isTracking = !hasMoved

                    switch motion.getToolType(0) {
                        case AndroidConstants.toolTypeMouse, AndroidConstants.toolTypeStylus:
                            state.buttonState = motion.getButtonState()
                        default:
                            let timeout = state.longPressTimeout ?? {
                                // swiftlint:disable:next force_try
                                Int64(try! JavaClass<ViewConfiguration>(environment: environment)
                                    .getLongPressTimeout())
                            }()
                            state.longPressTimeout = timeout
                            if state.isTracking,
                                motion.getEventTime() - motion.getDownTime() >= timeout
                            {
                                _ = view.performHapticFeedback(AndroidConstants.hapticContextClick)
                                action()
                                state.isTracking = false
                            }
                    }
                    return SwiftCallback.answer(!hasMoved, environment: environment)

                case AndroidConstants.actionUp, AndroidConstants.actionPointerUp:
                    var isSecondaryAction = false
                    if state.isTracking {
                        switch motion.getToolType(0) {
                            case AndroidConstants.toolTypeMouse:
                                isSecondaryAction =
                                    state.buttonState & AndroidConstants.buttonSecondary != 0
                            case AndroidConstants.toolTypeStylus:
                                isSecondaryAction =
                                    state.buttonState & AndroidConstants.buttonStylusSecondary != 0
                            default:
                                // A finger is handled by ACTION_MOVE. 手指由 ACTION_MOVE 處理。
                                isSecondaryAction = false
                        }
                    }
                    if isSecondaryAction {
                        _ = view.performHapticFeedback(AndroidConstants.hapticContextClick)
                        action()
                    }
                    state.reset()
                    return SwiftCallback.answer(isSecondaryAction, environment: environment)

                default:
                    return nil
            }
        }.as(AndroidKit.View.OnTouchListener.self)
    }

    // MARK: Drop target / 放置目標

    /// `onDrop(of:isTargeted:perform:)` on Android.
    ///
    /// **The return value of `ACTION_DRAG_STARTED` is the whole contract.** A view that returns
    /// false there is not offered the drag again -- no ENTERED, no DROP -- so the accepted-type
    /// check happens at the start of the gesture, from `acceptedTypes`, and not at the end of it.
    ///
    /// `requestDragAndDropPermissions` on drop, because a URI from another app is not readable
    /// without it. Skipping it produces the failure that looks like an empty drop: the item
    /// arrives, its URI is present, and opening it fails.
    ///
    /// `onDrop` gets each item as (MIME type, value): a URI where the item had one, otherwise its
    /// text. Its answer is the listener's answer to ACTION_DROP.
    ///
    /// Android 上的 `onDrop(of:isTargeted:perform:)`。**`ACTION_DRAG_STARTED` 的回傳值就是整份契約。** 在該事件回傳
    /// false 的 view 不會再被提供這次拖曳——沒有 ENTERED、沒有 DROP——因此「接受哪些型別」的檢查依 `acceptedTypes` 在手勢的
    /// **開始**進行，而不是結束。drop 時呼叫 `requestDragAndDropPermissions`,因為來自其他 app 的 URI 若不如此便無法讀取；
    /// 略過它會產生「看起來像空白 drop」的失敗：項目抵達了、URI 也在，然後開啟失敗。`onDrop` 收到每個項目的 (MIME 型別, 值):
    /// 有 URI 時是 URI,否則是文字。它的回答就是 listener 對 ACTION_DROP 的回答。
    static func dropListener(
        activity: AndroidKit.Activity,
        acceptedTypes: [String],
        environment: JNIEnvironment? = nil,
        onHover: @escaping (Bool) -> Void,
        onDrop: @escaping ([(type: String, value: String)]) -> Bool
    ) -> AndroidKit.View.OnDragListener? {
        final class State {
            var isHovering = false
        }
        let state = State()
        let wanted = acceptedTypes.filter { !$0.isEmpty }

        func setHovering(_ hovering: Bool) {
            guard state.isHovering != hovering else { return }
            state.isHovering = hovering
            onHover(hovering)
        }

        func contains(_ view: AndroidKit.View, _ drag: DragEvent) -> Bool {
            // The binding is HoverGestures' (one lookup, shared). 繫結在 HoverGestures(只查找一次、共用)。
            KotlinContentShapes.contains(view, drag.getX(), drag.getY())
        }

        func handleDrop(_ drag: DragEvent) -> Bool {
            // Before the ClipData is read, not after. The permission is what makes another app's
            // URI openable, and it is scoped to this event.
            // 在讀取 ClipData 之前，而非之後。這道權限讓另一個 app 的 URI 得以開啟，作用範圍僅限這一次事件。
            _ = activity.requestDragAndDropPermissions(drag)
            guard let clip = drag.getClipData() else { return false }
            var items: [(type: String, value: String)] = []
            for index in 0..<clip.getItemCount() {
                guard let item = clip.getItemAt(index) else { continue }
                if let uri = item.getUri() {
                    items.append((AndroidConstants.mimeTypeTextUriList, uri.toString()))
                } else if let text = item.getText() {
                    items.append((AndroidConstants.mimeTypeTextPlain, text.toString()))
                }
            }
            guard !items.isEmpty else { return false }
            return onDrop(items)
        }

        return SwiftCallback(environment: environment) { event, args in
            guard event == .drag,
                let view = SwiftCallback.argument(args, 0, as: AndroidKit.View.self),
                let drag = SwiftCallback.argument(args, 1, as: DragEvent.self)
            else { return nil }
            switch drag.getAction() {
                case AndroidConstants.dragStarted:
                    guard let description = drag.getClipDescription() else { return nil }
                    return SwiftCallback.answer(
                        wanted.contains { description.hasMimeType($0) },
                        environment: environment
                    )
                // Over a corner of the frame outside the content shape the drag is not over this
                // target: the hover follows the shape, and a drop there is refused.
                // 在 frame 角落、content shape 之外時，拖曳並不在本目標之上：懸停狀態跟隨形狀，在那裡放下會被拒絕。
                case AndroidConstants.dragEntered, AndroidConstants.dragLocation:
                    setHovering(contains(view, drag))
                case AndroidConstants.dragExited, AndroidConstants.dragEnded:
                    setHovering(false)
                case AndroidConstants.drop:
                    setHovering(false)
                    guard contains(view, drag) else { return nil }
                    return SwiftCallback.answer(handleDrop(drag), environment: environment)
                default:
                    break
            }
            return SwiftCallback.answer(true, environment: environment)
        }.as(AndroidKit.View.OnDragListener.self)
    }

    // MARK: Keys and focus / 按鍵與焦點

    /// Application-menu shortcuts on Android, which has no menu bar to hang them on; see
    /// `ApplicationShortcuts`. An `OnUnhandledKeyEventListener` (and `ShortcutHostLayout`'s
    /// unhandled-key hook) rather than an `OnKeyListener`, so a key reaches the table only after
    /// every view in the hierarchy declined it.
    ///
    /// ACTION_DOWN only: a key press delivers down and up, and acting on both would run every
    /// shortcut twice. `getUnicodeChar(0)` is the character the key produces with NO modifiers:
    /// the no-argument form applies the live meta state, where Ctrl-S maps to a control code or 0.
    ///
    /// Android 上的應用程式選單快捷鍵(見 `ApplicationShortcuts`)。用 `OnUnhandledKeyEventListener`(以及
    /// `ShortcutHostLayout` 的 unhandled-key hook)而非 `OnKeyListener`,讓按鍵只在階層中每個 view 都拒絕之後才抵達快捷鍵表。
    /// 只處理 ACTION_DOWN:一次按鍵送出 down 與 up,兩個都處理會讓每個快捷鍵執行兩次。`getUnicodeChar(0)` 是這個鍵在
    /// **沒有任何修飾鍵**時產生的字元：不帶引數的版本會套用當下的 meta state,Ctrl-S 在那裡對應到控制碼或 0。
    static func applicationShortcutListener(
        id: Int32,
        environment: JNIEnvironment? = nil
    ) -> AndroidKit.View.OnUnhandledKeyEventListener? {
        SwiftCallback(environment: environment) { event, args in
            guard event == .unhandledKey,
                let key = SwiftCallback.argument(args, 1, as: KeyEvent.self),
                key.getAction() == AndroidConstants.keyActionDown
            else { return nil }
            // Whether a shortcut matched, which is what the listener must report: true for a key
            // nothing matched would swallow it from everything downstream.
            // 「是否有快捷鍵相符」正是 listener 必須回報的：對沒有相符的按鍵回答 true 會把它從下游吞掉。
            let matched = ApplicationShortcuts.handle(
                id: id,
                unicodeChar: key.getUnicodeChar(0),
                metaState: key.getMetaState()
            )
            return SwiftCallback.answer(matched, environment: environment)
        }.as(AndroidKit.View.OnUnhandledKeyEventListener.self)
    }

    /// Reports every focus move in the window to `onChange`, while `view` is attached.
    ///
    /// **`View.setOnFocusChangeListener` was tried first and reports the wrong thing.** It fires
    /// for the view it is set on and for nothing inside it, and a SwiftCrossUI widget is usually a
    /// container: the `EditText` takes the focus and the container's listener stays silent.
    /// Measured on 2026-09-16 with P70 on the emulator -- a tap put a caret in the email field
    /// while the app still showed `focused field: none` and `focus changes heard: 0`.
    /// `ViewTreeObserver.OnGlobalFocusChangeListener` is the Android counterpart of watching
    /// AppKit's window first responder: the event being reported is one the widget is not told
    /// about -- the focus LEAVING it.
    ///
    /// **On the window's observer only while the view is attached.** The view holds the callback
    /// as an attach-state listener, which puts it on and takes it off the observer; when
    /// `onChange` answers false (its id is gone) the callback takes itself off. The callback
    /// reaches itself through a Java weak reference, and the observer is held only while the
    /// callback is on it, so nothing here outlives the view's attachment.
    ///
    /// 把視窗內每一次焦點移動回報給 `onChange`,只在 `view` 附加期間。**先試過 `View.setOnFocusChangeListener`,而它回報的是
    /// 錯的東西。** 它只為被設定的那個 view 觸發、不為它裡面的任何東西觸發，而 SwiftCrossUI 的 widget 通常是容器:`EditText`
    /// 取得焦點，容器上的 listener 保持沉默。2026-09-16 在模擬器上以 P70 量到——一次點擊把游標放進 email 欄位，而 app 仍顯示
    /// `focused field: none` 與 `focus changes heard: 0`。`ViewTreeObserver.OnGlobalFocusChangeListener` 是「觀察 AppKit 視窗
    /// first responder」在 Android 上的對應物：要回報的事件正是 widget 不會被告知的——焦點**離開**它。**只在 view 附加期間掛在視窗的
    /// observer 上。** view 以 attach-state listener 持有 callback,由它掛上、拿下 observer;`onChange` 回答 false(id 已不存在)
    /// 時 callback 把自己拿掉。callback 經 Java 弱參照找到自己,observer 只在 callback 掛在上面時被持有，所以這裡沒有東西比 view 的
    /// 附加期更長命。
    static func installGlobalFocusListener(
        on view: AndroidKit.View,
        environment: JNIEnvironment? = nil,
        onChange: @escaping () -> Bool
    ) {
        final class State {
            var observer: ViewTreeObserver?
            var callback: JavaWeakReference?

            var listener: ViewTreeObserver.OnGlobalFocusChangeListener? {
                callback?.get()?.as(ViewTreeObserver.OnGlobalFocusChangeListener.self)
            }

            func attach(_ view: AndroidKit.View) {
                detach()
                guard let treeObserver = view.getViewTreeObserver() else { return }
                treeObserver.addOnGlobalFocusChangeListener(listener)
                observer = treeObserver
            }

            func detach() {
                if let observer, observer.isAlive() {
                    observer.removeOnGlobalFocusChangeListener(listener)
                }
                observer = nil
            }
        }
        let state = State()
        let callback = SwiftCallback(environment: environment) { event, args in
            switch event {
                case .viewAttached:
                    if let attached = SwiftCallback.argument(args, 0, as: AndroidKit.View.self) {
                        state.attach(attached)
                    }
                case .viewDetached:
                    state.detach()
                case .globalFocusChange:
                    // No view is passed on: `onChange` re-asks its own widget `hasFocus()`, which
                    // covers the subtree; `oldFocus` and `newFocus` do not answer that.
                    // 不傳遞 view:`onChange` 重新問它自己的 widget `hasFocus()`,那涵蓋整棵子樹;`oldFocus` 與
                    // `newFocus` 回答不了這個問題。
                    if !onChange() { state.detach() }
                default:
                    break
            }
            return nil
        }
        state.callback = JavaWeakReference(callback, environment: environment)
        view.addOnAttachStateChangeListener(
            callback.as(AndroidKit.View.OnAttachStateChangeListener.self)
        )
        if view.isAttachedToWindow() { state.attach(view) }
    }

    // MARK: Lists / 清單

    /// One callback for a ListView's item-selected AND item-click listeners, because on a
    /// touchscreen only one of them ever fires.
    ///
    /// `OnItemSelectedListener` is about the *focused* item -- the one a D-pad or a trackball moved
    /// to. A ListView on a touchscreen is in touch mode, where there is no focused item at all, so
    /// tapping a row fires `onItemClick` and never `onItemSelected`. Registering only the selected
    /// listener was accepted and did nothing: P16's sidebar rows lit up under the press, its
    /// `selection` binding never changed, and its detail pane read "Select an area".
    ///
    /// The action is replaced with `setListSelectionAction(_:on:)`; it runs only when the position
    /// changes.
    ///
    /// 一個 callback 同時當 ListView 的 item-selected 與 item-click listener,因為在觸控螢幕上兩者只有一個會觸發。
    /// `OnItemSelectedListener` 講的是**取得焦點**的項目(D-pad 或軌跡球移到的那一個)。觸控螢幕上的 ListView 處於 touch mode,
    /// 根本沒有取得焦點的項目，因此點一列觸發的是 `onItemClick`,永遠不是 `onItemSelected`。只註冊 selected listener 是一個被接受
    /// 卻什麼都不做的選項:P16 的側欄列在按壓下會亮起、`selection` 繫結從未改變,detail 窗格一直是「Select an area」。動作以
    /// `setListSelectionAction(_:on:)` 替換；只在位置改變時執行。
    static func listSelectionListener(environment: JNIEnvironment? = nil) -> SwiftCallback {
        final class State {
            var action: ((Int) -> Void)?
            var oldSelectedPosition = AndroidConstants.invalidPosition
        }
        let state = State()

        func select(_ position: Int32) {
            if position != state.oldSelectedPosition { state.action?(Int(position)) }
            state.oldSelectedPosition = position
        }

        return SwiftCallback(environment: environment) { event, args in
            switch event {
                case .itemSelected, .itemClick:
                    select(SwiftCallback.argument(args, 2, as: JavaInteger.self)?.intValue()
                        ?? AndroidConstants.invalidPosition)
                case .nothingSelected:
                    select(AndroidConstants.invalidPosition)
                case .replaceAction:
                    if let object = SwiftCallback.argument(args, 0, as: SwiftObject.self) {
                        state.action = object.value() as? (Int) -> Void
                    }
                default:
                    break
            }
            return nil
        }
    }

    /// Gives a `listSelectionListener` its new action. 給 `listSelectionListener` 新的動作。
    static func setListSelectionAction(
        _ action: @escaping (Int) -> Void,
        on callback: SwiftCallback,
        environment: JNIEnvironment? = nil
    ) {
        let object = SwiftObject(action, environment: environment)
        _ = callback.invoke(SwiftCallback.Event.replaceAction.rawValue, [object])
    }

    // MARK: Activity / Activity

    /// Connects `delegate` to the activity's lifecycle, new intents and configuration changes.
    /// The activity keeps the callback alive (lifecycle observer and two listeners), so nothing in
    /// Swift has to hold it; the callback holds the activity only through a Java weak reference.
    /// Every one of these runs on the main thread, Android's contract for activity callbacks.
    ///
    /// 把 `delegate` 接到 activity 的生命週期、新 intent 與設定變更。activity 讓 callback 保持存活(lifecycle observer 與兩個
    /// listener),所以 Swift 不必持有它;callback 只經 Java 弱參照持有 activity。這些全都在主執行緒上執行，那是 Android 對 activity
    /// 回呼的契約。
    static func installActivityListener(
        on activity: FragmentActivity,
        delegate: any ActivityDelegate,
        environment: JNIEnvironment? = nil
    ) {
        let weakActivity = JavaWeakReference(activity, environment: environment)
        let callback = SwiftCallback(environment: environment) { event, args in
            // Android calls these on the main thread, so handing the JNI objects and the delegate
            // into MainActor.assumeIsolated does not cross threads. Without the nonisolated(unsafe)
            // copies Swift 6 refused the sends (CI 49977669754, 2026-12-17).
            // Android 在主執行緒上呼叫這些，所以把 JNI 物件與 delegate 交給 MainActor.assumeIsolated 不會跨執行緒;
            // 沒有 nonisolated(unsafe) 副本時 Swift 6 拒絕這些傳送(CI 49977669754,2026-12-17)。
            nonisolated(unsafe) let delegate = delegate
            nonisolated(unsafe) let args = args
            // The activity itself is read from the weak reference below. 下方由弱參照取得 activity 本身。
            guard let found = weakActivity.get()?.as(FragmentActivity.self) else { return nil }
            nonisolated(unsafe) let activity = found
            MainActor.assumeIsolated {
                let env = AndroidBackend.env
                switch event {
                    case .lifecycleStart: delegate.onStart(of: activity, env: env)
                    case .lifecycleResume: delegate.onResume(of: activity, env: env)
                    case .lifecyclePause: delegate.onPause(of: activity, env: env)
                    case .lifecycleStop: delegate.onStop(of: activity, env: env)
                    case .lifecycleDestroy: delegate.onDestroy(of: activity, env: env)
                    case .accept:
                        if let intent = SwiftCallback.argument(args, 0, as: AndroidKit.Intent.self) {
                            delegate.onNewIntent(for: activity, intent: intent, env: env)
                        } else if let configuration = SwiftCallback.argument(
                            args, 0, as: AndroidKit.Configuration.self
                        ) {
                            delegate.onConfigurationChanged(
                                for: activity, to: configuration, env: env
                            )
                        }
                    default:
                        break
                }
            }
            return nil
        }
        activity.getLifecycle()?.addObserver(callback.as(AndroidxLifecycleObserver.self))
        activity.addOnNewIntentListener(callback.as(AndroidxConsumer.self))
        activity.addOnConfigurationChangedListener(callback.as(AndroidxConsumer.self))
    }
}
