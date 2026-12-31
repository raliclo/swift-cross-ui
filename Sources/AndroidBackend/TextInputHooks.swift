import AndroidKit
@_spi(Backends) import SwiftCrossUI
import SwiftJava

/// The text field, secure field and text editor on Android: a `SwiftEditText` driven by this
/// object. It was `Kotlin/CustomEditText.kt` and `Kotlin/SecureEditText.kt` until 2026-12-17
/// (plan-android-jni.md, wave 2); the rules are the same, moved into Swift.
///
/// Three hooks cross JNI, each only while it is needed:
///
/// - `onTextChanged`, always. EditText calls it with an empty string several times before the
///   first draw, so a change is reported only once the field has drawn, and never for text Swift
///   set itself (`setText(_:_:)`).
/// - `onDraw`, until the first draw only: the bit is cleared there, so a field does not cross JNI
///   for every frame it draws.
/// - `onTouchEvent`, only while long-press drag selection is on (`setLongPressSelection`).
///
/// Android 上的文字欄位、安全欄位與文字編輯器：由這個物件驅動的 `SwiftEditText`。2026-12-17 之前它是
/// `Kotlin/CustomEditText.kt` 與 `Kotlin/SecureEditText.kt`(plan-android-jni.md 第 2 波);規則相同，移到 Swift。
/// 只有三個 hook 跨 JNI,各自只在需要時:`onTextChanged` 一直都要;EditText 在第一次繪製之前會以空字串呼叫它好幾次，
/// 所以要等欄位畫過之後才回報變更，而且 Swift 自己設定的文字(`setText(_:_:)`)從不回報。`onDraw` 只到第一次繪製為止：
/// 位元在那裡清掉，欄位不必每畫一幀就跨一次 JNI。`onTouchEvent` 只在長按拖曳選取開啟時(`setLongPressSelection`)。
class TextInputHooks: SwiftEditTextHooks {
    let hooks: SwiftHooks

    /// The mask in force; `hooks` is only the one the field starts with.
    /// 目前生效的遮罩;`hooks` 只是欄位一開始的那個。
    private var mask: SwiftHooks

    /// A `SecureField`: the input type goes through `applyInputType(_:_:)`'s password rule.
    /// `SecureField`:輸入類型經過 `applyInputType(_:_:)` 的密碼規則。
    let isSecure: Bool

    var onChange: ((String) -> Void)?
    private(set) var onSubmit: (() -> Void)?

    private var hasBeenRendered = false
    private var isSettingText = false

    /// Whether a change is the user's. / 某次變更是否來自使用者。
    var isReporting: Bool { !isSettingText && hasBeenRendered }

    init(isSecure: Bool, hooks: SwiftHooks = [.textChanged, .onDraw]) {
        self.isSecure = isSecure
        self.hooks = hooks
        mask = hooks
    }

    // For AttributedTextInputHooks to override. / 供 AttributedTextInputHooks 覆寫。
    func selectionChanged(_ view: SwiftEditText) {}
    func textEdited(_ view: SwiftEditText, isUndo: Bool) {}
    func formatChosen(_ view: SwiftEditText, index: Int32) {}
    func keyEvent(_ view: SwiftEditText, _ event: AndroidView.KeyEvent) -> Bool { view.superDispatchKeyEvent(event) }

    private func setMask(_ newMask: SwiftHooks, on view: SwiftEditText) {
        guard newMask != mask else { return }
        mask = newMask
        view.setHooks(newMask.rawValue)
    }

    func onDraw(_ view: SwiftEditText, canvas: AndroidGraphics.Canvas) {
        hasBeenRendered = true
        setMask(mask.subtracting(.onDraw), on: view)
        view.superOnDraw(canvas)
    }

    func textChanged(_ view: SwiftEditText, text: String, start: Int32, lengthBefore: Int32, lengthAfter: Int32) {
        // `text` is TextView's whole buffer, what `getText()` returned here before.
        // `text` 是 TextView 的整個緩衝區，即先前此處 `getText()` 回傳的內容。
        if isReporting {
            onChange?(text)
        }
    }

    /// Sets the text without reporting it as a change. 設定文字，但不回報為變更。
    func setText(_ view: SwiftEditText, _ text: String) {
        withoutReporting {
            view.setText(javaCharSequence(text, environment: view.javaEnvironment))
        }
    }

    func withoutReporting(_ body: () -> Void) {
        let was = isSettingText
        isSettingText = true
        defer { isSettingText = was }
        body()
    }

    // ---- submit / 送出

    // EditorInfo's IME action values (android.view.inputmethod.EditorInfo, stable since API 3).
    // EditorInfo 的 IME action 值(自 API 3 起不變)。
    private static let imeNull: Int32 = 0
    private static let imeActionGo: Int32 = 2
    private static let imeActionSearch: Int32 = 3
    private static let imeActionSend: Int32 = 4
    private static let imeMaskAction: Int32 = 0xFF

    /// Whether `.ignoresSafeArea(.keyboard)` is around the input.
    /// 輸入是否位於 `.ignoresSafeArea(.keyboard)` 之中。
    var ignoresKeyboard = false
    private var submitLabel: SubmitLabel?

    /// The action `submitLabel(_:)` chose, which submits as Go, Search and Send do.
    /// `submitLabel(_:)` 所選的動作，與 Go、Search、Send 一樣會送出。
    private func isSubmitAction(_ action: Int32) -> Bool {
        action == Self.imeActionSend || action == Self.imeActionGo || action == Self.imeActionSearch
            || action == submitLabel?.imeAction.action
    }

    /// Puts `submitLabel(_:)` on the keyboard's action key, and asks for ASCII keys
    /// when `keyboardType(_:)` does.
    /// 把 `submitLabel(_:)` 放到鍵盤的動作鍵上，並在 `keyboardType(_:)` 要求時要求 ASCII 按鍵。
    func applyKeyboard(_ view: SwiftEditText, environment: EnvironmentValues) {
        ignoresKeyboard = environment.ignoresKeyboardSafeArea
        let label = environment.submitLabel
        var options = view.getImeOptions()
        if label != submitLabel {
            submitLabel = label
            let wanted: (action: Int32, text: String?) =
                label?.imeAction ?? (action: Self.imeActionGo, text: nil)
            options = (options & ~Self.imeMaskAction) | wanted.action
            view.setImeActionLabel(
                wanted.text.map { javaCharSequence($0, environment: view.javaEnvironment) },
                wanted.action
            )
        }
        if environment.keyboardType == .asciiCapable {
            options |= AndroidBackend.imeFlagForceASCII
        } else {
            options &= ~AndroidBackend.imeFlagForceASCII
        }
        guard options != view.getImeOptions() else { return }
        view.setImeOptions(options)
        view.getContext().getSystemService("input_method")?
            .as(InputMethodManager.self)?
            .restartInput(view)
    }

    /// The editor-action listener's body, installed on every field at creation.
    /// 編輯器動作 listener 的內容，建立時裝在每個欄位上。
    func editorAction(_ view: AndroidKit.TextView, actionId: Int32) -> Bool {
        let action =
            actionId == Self.imeNull ? view.getImeOptions() & Self.imeMaskAction : actionId
        guard isSubmitAction(action) else { return false }
        onSubmit?()
        return onSubmit != nil
    }

    /// A submit handler, or nil; with one, an IME action that does not submit becomes Go.
    /// 送出 handler 或 nil;有 handler 時，不會送出的 IME action 改為 Go。
    func setOnSubmit(_ view: SwiftEditText, _ action: (() -> Void)?) {
        onSubmit = action
        guard action != nil else { return }
        let currentOptions = view.getImeOptions()
        if !isSubmitAction(currentOptions & Self.imeMaskAction) {
            view.setImeOptions((currentOptions & ~Self.imeMaskAction) | Self.imeActionGo)
        }
    }

    // ---- secure entry / 安全輸入

    // Input type is a bitfield of a class (text, number, phone), a variation (name, URL, email)
    // and flags. Mostly it tells the IME which keyboard to show, but the text and number classes
    // also have a "password" variation, which obscures the input as well; a field cannot be both
    // "email" and "password". So a secure field gives itself the password variation (the
    // transformation that hides the text) and gives the IME the keyboard type. SecureEditText did
    // the second half with a KeyListener whose getInputType() returned the keyboard type:
    // TextView.setKeyListener copies that into the editor's input type, adjusts the multi-line
    // flag for the text class, makes the view focusable, clickable and long-clickable, and
    // restarts the IME. The same steps are taken here with setRawInputType, which sets the input
    // type without touching the transformation or the key listener.
    //
    // 輸入類型是一個位元欄位：類別(文字、數字、電話)、變體(姓名、URL、email)與旗標。它大多只告訴輸入法要顯示哪個鍵盤，
    // 但文字與數字類別還有「密碼」變體，會一併遮蔽輸入；欄位不能同時是「email」又是「密碼」。所以安全欄位給自己密碼變體
    // (隱藏文字的 transformation),把鍵盤類型交給輸入法。SecureEditText 的後半段是用一個 getInputType() 回傳鍵盤類型的
    // KeyListener 做的:TextView.setKeyListener 把它複製成編輯器的輸入類型、為文字類別調整多行旗標、讓 view 可聚焦、可點擊、
    // 可長按，並重新啟動輸入法。此處以 setRawInputType 走同樣的步驟；它設定輸入類型，不碰 transformation 或 key listener。
    private static let typeMaskClass: Int32 = 0x0000_000F
    private static let typeMaskFlags: Int32 = 0x00FF_F000
    private static let typeClassText: Int32 = 0x0000_0001
    private static let typeClassNumber: Int32 = 0x0000_0002
    private static let typeTextVariationPassword: Int32 = 0x0000_0080
    private static let typeNumberVariationPassword: Int32 = 0x0000_0010
    private static let typeTextFlagMultiLine: Int32 = 0x0002_0000

    /// Sets the input type; a secure field keeps its password variation and shows the IME `type`.
    /// 設定輸入類型；安全欄位保留密碼變體，讓輸入法看到 `type`。
    func applyInputType(_ view: SwiftEditText, _ type: Int32) {
        guard isSecure else {
            view.setInputType(type)
            return
        }
        if type & Self.typeMaskClass == Self.typeClassNumber {
            view.setInputType(
                Self.typeClassNumber | (type & Self.typeMaskFlags) | Self.typeNumberVariationPassword
            )
        } else {
            view.setInputType(Self.typeClassText | Self.typeTextVariationPassword)
        }
        var keyboardType = type
        if keyboardType & Self.typeMaskClass == Self.typeClassText {
            if view.isSingleLine() {
                keyboardType &= ~Self.typeTextFlagMultiLine
            } else {
                keyboardType |= Self.typeTextFlagMultiLine
            }
        }
        view.setRawInputType(keyboardType)
        view.setFocusableInTouchMode(true)
        view.setFocusable(true)
        view.setClickable(true)
        view.setLongClickable(true)
        view.getContext().getSystemService("input_method")?
            .as(InputMethodManager.self)?
            .restartInput(view)
    }

    // ---- long-press drag selection / 長按拖曳選取

    // SwiftCrossUI's longPressTextSelection(), with the rules of LongPressSelectionTracker: the
    // platform's long-press timeout and touch slop decide; until the timeout the press is
    // EditText's (a tap still places the caret and focuses); a move past the slop first leaves it
    // all to EditText and its parents (a scroll stays a scroll). When the timeout fires with the
    // finger still near, the press is taken away: EditText gets ACTION_CANCEL, every parent is told
    // requestDisallowInterceptTouchEvent, and from then on the moves set the selection from the
    // anchor with getOffsetForPosition -- EditText.setSelection(start, stop), which is
    // Selection.setSelection on its text, keeps a backward one backward -- and are not passed on,
    // so nothing scrolls. The release keeps the selection and shows no menu. Long-clickable is off
    // meanwhile, which stops EditText's own long press (word selection and its action mode) from
    // firing at the same timeout. The touch hook is masked in only while this is on.
    //
    // SwiftCrossUI 的 longPressTextSelection(),規則與 LongPressSelectionTracker 相同：由平台的長按逾時與 touch slop
    // 決定；逾時之前按壓屬於 EditText(點擊照樣放插入點並取得焦點);先移動超過 slop 就全部交給 EditText 與它的父層
    // (捲動仍是捲動)。逾時觸發時手指仍在附近，就把按壓拿走:EditText 收到 ACTION_CANCEL,每個父層都被
    // requestDisallowInterceptTouchEvent,之後每次移動以 getOffsetForPosition 從錨點設定選取——
    // EditText.setSelection(start, stop) 即對其文字的 Selection.setSelection,讓反向選取保持反向——且不往下傳，所以不會
    // 捲動。放開後保留選取、不顯示選單。期間關閉 long-clickable,讓 EditText 自己的長按(選字與 action mode)不會在同一個
    // 逾時觸發。只在開啟時才把 touch hook 加入遮罩。
    private enum LongPressState {
        case idle, pending, selecting, passedThrough
    }

    // MotionEvent's action values (stable since API 1). MotionEvent 的 action 值(自 API 1 起不變)。
    private static let actionDown: Int32 = 0
    private static let actionUp: Int32 = 1
    private static let actionMove: Int32 = 2
    private static let actionCancel: Int32 = 3

    private var longPressHandler: ((SwiftEditText, Int32) -> Void)?
    private var longPressWasLongClickable = true
    private var longPressState = LongPressState.idle
    private var longPressDown: (x: Float, y: Float) = (0, 0)
    private var longPressLast: (x: Float, y: Float) = (0, 0)
    private var longPressDownTime: Int64 = 0
    private var longPressAnchor: Int32 = 0
    private var longPressSlop: Float = 0
    /// The delayed `Runnable` that starts a selection; the same object is posted and removed.
    /// 啟動選取的延遲 `Runnable`;post 與 remove 的是同一個物件。
    private var longPressFire: JavaLang.Runnable?

    /// Turns long-press drag selection on (a handler, given the phase: 0 began, 1 changed,
    /// 2 ended) or off (nil). 開啟(handler,收到階段:0 began、1 changed、2 ended)或關閉(nil)長按拖曳選取。
    func setLongPressSelection(_ view: SwiftEditText, handler: ((SwiftEditText, Int32) -> Void)?) {
        let wasEnabled = longPressHandler != nil
        longPressHandler = handler
        if handler != nil && !wasEnabled {
            longPressWasLongClickable = view.isLongClickable()
            view.setLongClickable(false)
            // swiftlint:disable:next force_try
            let configuration = try! JavaClass<AndroidView.ViewConfiguration>()
            longPressSlop = Float(configuration.get(view.getContext()).getScaledTouchSlop())
            if longPressFire == nil {
                // The view through a Java weak reference and self weakly: the view holds the
                // runnable (while posted) and this object holds it, so strong links would be a
                // cycle neither collector can see (`JavaWeakReference`).
                // view 經 Java 弱參照、self 以弱參照：view(post 期間)與這個物件都持有這個 runnable,強連結會形成兩邊
                // 回收器都看不到的循環(`JavaWeakReference`)。
                let weakView = JavaWeakReference(view, environment: view.javaEnvironment)
                let callback = SwiftCallback(environment: view.javaEnvironment) { [weak self] event, _ in
                    if event == .run, let self, let view = weakView.get()?.as(SwiftEditText.self) {
                        self.beginLongPressSelection(view)
                    }
                    return nil
                }
                longPressFire = callback.as(JavaLang.Runnable.self)
            }
            setMask(mask.union(.touch), on: view)
        } else if handler == nil && wasEnabled {
            view.setLongClickable(longPressWasLongClickable)
            _ = view.removeCallbacks(longPressFire)
            longPressState = .idle
            setMask(mask.subtracting(.touch), on: view)
        }
    }

    func touchEvent(_ view: SwiftEditText, _ event: AndroidView.MotionEvent) -> Bool {
        guard longPressHandler != nil else { return view.superOnTouchEvent(event) }
        switch event.getActionMasked() {
            case Self.actionDown:
                longPressDown = (event.getX(), event.getY())
                longPressLast = longPressDown
                longPressDownTime = event.getDownTime()
                longPressState = .pending
                _ = view.removeCallbacks(longPressFire)
                // swiftlint:disable:next force_try
                let timeout = try! JavaClass<AndroidView.ViewConfiguration>().getLongPressTimeout()
                _ = view.postDelayed(longPressFire, Int64(timeout))
            case Self.actionMove:
                let x = event.getX()
                let y = event.getY()
                longPressLast = (x, y)
                if longPressState == .selecting {
                    extendLongPressSelection(view, x: x, y: y, phase: 1)
                    return true
                }
                let dx = x - longPressDown.x
                let dy = y - longPressDown.y
                if longPressState == .pending && (dx * dx + dy * dy).squareRoot() > longPressSlop {
                    longPressState = .passedThrough
                    _ = view.removeCallbacks(longPressFire)
                }
            case Self.actionUp:
                _ = view.removeCallbacks(longPressFire)
                if longPressState == .selecting {
                    longPressState = .idle
                    extendLongPressSelection(view, x: event.getX(), y: event.getY(), phase: 2)
                    return true
                }
                longPressState = .idle
            case Self.actionCancel:
                _ = view.removeCallbacks(longPressFire)
                if longPressState == .selecting {
                    longPressState = .idle
                    extendLongPressSelection(view, x: longPressLast.x, y: longPressLast.y, phase: 2)
                    return true
                }
                longPressState = .idle
            default:
                break
        }
        return view.superOnTouchEvent(event)
    }

    private func beginLongPressSelection(_ view: SwiftEditText) {
        guard longPressState == .pending, longPressHandler != nil else { return }
        longPressState = .selecting
        // swiftlint:disable force_try
        let now = try! JavaClass<AndroidOS.SystemClock>().uptimeMillis()
        let cancel = try! JavaClass<AndroidView.MotionEvent>().obtain(
            longPressDownTime,
            now,
            Self.actionCancel,
            longPressLast.x,
            longPressLast.y,
            Int32(0)
        )
        // swiftlint:enable force_try
        _ = view.superOnTouchEvent(cancel)
        cancel?.recycle()
        view.getParent()?.requestDisallowInterceptTouchEvent(true)
        if !view.hasFocus() {
            _ = view.requestFocus()
        }
        longPressAnchor = view.getOffsetForPosition(longPressDown.x, longPressDown.y)
        extendLongPressSelection(view, x: longPressLast.x, y: longPressLast.y, phase: 0)
    }

    private func extendLongPressSelection(_ view: SwiftEditText, x: Float, y: Float, phase: Int32) {
        let length = view.getText().length()
        let anchor = min(max(longPressAnchor, 0), length)
        let extent = min(max(view.getOffsetForPosition(x, y), 0), length)
        view.setSelection(anchor, extent)
        longPressHandler?(view, phase)
    }
}

/// `android.view.inputmethod.InputMethodManager`, for the one call a secure field needs.
/// AndroidKit does not bind it. `InputMethodManager`,只為安全欄位需要的那一個呼叫;AndroidKit 沒有綁定它。
@JavaClass("android.view.inputmethod.InputMethodManager")
class InputMethodManager: JavaObject {
    @JavaMethod
    func restartInput(_ view: AndroidKit.View?)
}

/// A Java CharSequence holding `string`. `AndroidBackend.charSequence(from:)` is main-actor
/// isolated (it reads `AndroidBackend.env`); the hooks objects are called from JNI callbacks that
/// are not, so they pass the environment of the view they are setting (CI 49979436461, 2026-12-17).
/// 一個裝著 `string` 的 Java CharSequence。`AndroidBackend.charSequence(from:)` 隔離於 main actor(它讀
/// `AndroidBackend.env`);hooks 物件從非隔離的 JNI callback 被呼叫，所以傳入所設定之 view 的 environment。
func javaCharSequence(_ string: String, environment: JNIEnvironment?) -> CharSequence {
    JavaString(string, environment: environment).as(CharSequence.self)!
}
