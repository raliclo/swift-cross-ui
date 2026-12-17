import AndroidKit
import SwiftJava

/// One key event as `KeyEventHooks` read it, handed to the Swift closure in one piece.
/// `KeyEventHooks` 讀到的一個按鍵事件，整份交給 Swift closure。
struct KeyEventSnapshot: Sendable {
    /// `KeyEventHooks.phaseDown`, `phaseUp` or `phaseRepeat`.
    var phase: Int32
    /// Android's `KeyEvent` keycode, which `AndroidBackend+KeyEvents.swift` maps to a `KeyEquivalent`.
    var keyCode: Int32
    /// The character this key produces with NO modifiers -- which key it is.
    var bareChar: Int32
    /// The character it produced WITH the modifiers held -- what it typed.
    var typedChar: Int32
    var metaState: Int32
    var isModifier: Bool
}

/// A `SwiftViewGroup` that takes focus and reports the keys it receives. It was
/// `KeyEventContainer.kt`, a bare ViewGroup, until 2026-12-17; the steps are the same, moved into
/// Swift, and the measure, layout and default layout params are that ViewGroup's rather than
/// `SwiftViewGroup`'s FrameLayout ones.
///
/// **Taking focus is half the feature and the half that is easy to leave out**, which is the
/// lesson `NSKeyEventTarget` wrote down after the AppKit version compiled, ran, and reported
/// nothing. On Android the two halves are `setFocusableInTouchMode` and an actual
/// `requestFocus()`: a container is not focusable by default, and a focusable view that nothing
/// ever focuses receives no keys however well the rest is written.
///
/// **`dispatchKeyEvent`, and `super` first.** A focused descendant -- a text field -- must see
/// its own keys before this container claims anything, so `superDispatchKeyEvent` runs first and a
/// `true` from it ends the matter. That is the same rule AppKit's version states as "a text control
/// keeps focus".
///
/// **`onKeyDown`/`onKeyUp` would not have been enough.** They are only called for keys the view
/// hierarchy did not otherwise consume, and a modifier such as Shift is consumed by the
/// framework's meta-state tracking before it gets there -- so a modifiers-only change, which
/// `KeyPress` reports as `key == nil`, would never arrive.
///
/// The key hook is set only while there is an action: without one the Kotlin override was plain
/// `super`.
///
/// 一個會取得焦點、並回報它所收到的按鍵的 `SwiftViewGroup`。2026-12-17 之前它是 `KeyEventContainer.kt`(一個單純的
/// ViewGroup);步驟相同、移到 Swift,量測、排版與預設 layout params 用的是那個 ViewGroup 的，而不是 `SwiftViewGroup`
/// 的 FrameLayout 版本。**取得焦點是這項功能的一半，而且是容易被漏掉的那一半**——那正是 AppKit 版本「編得過、跑得動、
/// 卻什麼都不回報」之後,`NSKeyEventTarget` 記下的教訓。在 Android 上，那兩半是 `setFocusableInTouchMode` 與一次真正的
/// `requestFocus()`。**用 `dispatchKeyEvent`,而且 `super` 先跑。** 持有焦點的後代——例如文字欄位——必須先看到屬於它
/// 自己的按鍵;`superDispatchKeyEvent` 回傳 `true` 就到此為止。**`onKeyDown`/`onKeyUp` 不夠用。** 它們只在 view 階層
/// 沒有以其他方式消耗掉該按鍵時才會被呼叫，而 Shift 這類修飾鍵在抵達之前就被框架的 meta-state 追蹤消耗掉了。沒有 action
/// 時不設 key hook:那時 Kotlin 的覆寫就只是 `super`。
final class KeyEventHooks: SwiftViewGroupHooks {
    static let phaseDown: Int32 = 0
    static let phaseUp: Int32 = 1
    static let phaseRepeat: Int32 = 2

    private static let baseHooks: SwiftHooks = [.measure, .layout, .layoutParams, .attach]

    private(set) var hooks: SwiftHooks = baseHooks
    private var onKey: ((KeyEventSnapshot) -> Void)?

    /// A container already set up as `KeyEventContainer`'s initialiser did.
    /// 已依 `KeyEventContainer` 初始化方式設定好的容器。
    static func makeContainer(_ context: AndroidKit.Context?, environment: JNIEnvironment?) -> SwiftViewGroup {
        let container = SwiftViewGroup(context, hooks: KeyEventHooks(), environment: environment)
        container.setFocusable(true)
        container.setFocusableInTouchMode(true)
        // See ShortcutHostHooks. 見 ShortcutHostHooks。
        container.setDefaultFocusHighlightEnabled(false)
        // Descendants keep their own focus; this container only takes it when nothing else wants
        // it. FOCUS_BEFORE_DESCENDANTS is the default and would put a text field behind this container.
        // 後代保有它們自己的焦點;只有在沒有別的東西要它時，這個容器才拿走。
        // 預設的 FOCUS_BEFORE_DESCENDANTS 會把文字欄位排在這個容器後面。
        container.setDescendantFocusability(focusAfterDescendants)
        return container
    }

    func setOnKey(_ action: ((KeyEventSnapshot) -> Void)?, view: SwiftViewGroup) {
        onKey = action
        let newHooks = action == nil ? Self.baseHooks : Self.baseHooks.union(.key)
        if newHooks != hooks {
            hooks = newHooks
            view.setHooks(newHooks.rawValue)
        }
    }

    // ViewGroup's default, WRAP_CONTENT both ways, as the FrameLayout.LayoutParams the Kotlin
    // override casts to; `layout` below ignores the gravity it adds.
    // ViewGroup 的預設(兩向 WRAP_CONTENT),以 Kotlin 覆寫要轉型的 FrameLayout.LayoutParams 形式回傳;下方的 `layout`
    // 不理會它多出的 gravity。
    func defaultLayoutParams(_ view: SwiftViewGroup) -> AndroidKit.ViewGroup.LayoutParams? {
        AndroidKit.FrameLayout.LayoutParams(wrapContent, wrapContent).as(AndroidKit.ViewGroup.LayoutParams.self)
    }

    func measure(_ view: SwiftViewGroup, widthSpec: Int32, heightSpec: Int32) {
        view.measureChildren(widthSpec, heightSpec)
        view.setMeasured(Self.resolveSizeOfZero(widthSpec), Self.resolveSizeOfZero(heightSpec))
    }

    func layout(_ view: SwiftViewGroup, changed: Bool, left: Int32, top: Int32, right: Int32, bottom: Int32) {
        for index in 0..<view.getChildCount() {
            view.getChildAt(index)?.layout(0, 0, right - left, bottom - top)
        }
    }

    func attached(_ view: SwiftViewGroup, _ attached: Bool) {
        guard attached else { return }
        // Around a `.focusable()` view the keys are that view's: wait for it to be focused.
        // 包著 `.focusable()` 的 view 時，按鍵屬於那個 view:等它取得焦點。
        // Nor is this container a focus stop then: Tab would land on it between the two.
        // 那時這個容器也不是焦點停駐點：否則 Tab 會在兩者之間落到它身上。
        if FocusableHooks.isHeld(by: view, environment: nil) {
            view.setFocusable(false)
            view.setFocusableInTouchMode(false)
        } else {
            _ = view.requestFocus()
        }
    }

    func keyEvent(_ view: SwiftViewGroup, _ event: AndroidView.KeyEvent) -> Bool {
        guard let onKey else { return view.superDispatchKeyEvent(event) }
        if view.superDispatchKeyEvent(event) { return true }

        let phase =
            if event.getAction() == actionUp {
                Self.phaseUp
            } else if event.getRepeatCount() > 0 {
                Self.phaseRepeat
            } else {
                Self.phaseDown
            }
        let keyCode = event.getKeyCode()
        // swiftlint:disable:next force_try
        let isModifier = try! JavaClass<AndroidView.KeyEvent>().isModifierKey(keyCode)
        // `getUnicodeChar(0)` asks which key this is, ignoring what is held; the no-argument form
        // asks what it produced. `SwiftCallback.applicationShortcutListener` records the same distinction, and
        // `KeyPress` is written in exactly these two halves.
        // `getUnicodeChar(0)` 問的是「這是哪一個鍵」,與按著什麼無關;不帶引數的那個問的是「它產生了什麼」。
        // `SwiftCallback.applicationShortcutListener` 記載了同一個分別，而 `KeyPress` 正是由這兩半寫成的。
        onKey(
            KeyEventSnapshot(
                phase: phase,
                keyCode: keyCode,
                bareChar: event.getUnicodeChar(0),
                typedChar: event.getUnicodeChar(),
                metaState: event.getMetaState(),
                isModifier: isModifier
            )
        )

        // **Not consumed.** Reporting a key is not the same as handling it, and swallowing every
        // key would take Back and Tab away from the rest of the app. AppKit's version calls
        // `super` for anything it did not report, for the same reason.
        // **不消耗它。** 回報一個按鍵與處理一個按鍵不是同一件事;吞掉每一個按鍵，會把 Back 與 Tab 從 app 其餘部分手上
        // 拿走。AppKit 的版本對它沒有回報的東西呼叫 `super`,理由相同。
        return false
    }

    /// `View.resolveSize(0, spec)`: the spec's size when it is EXACTLY, otherwise 0 (AT_MOST
    /// takes the smaller of 0 and the spec's size, UNSPECIFIED takes 0).
    /// `View.resolveSize(0, spec)`:EXACTLY 時為 spec 的尺寸，否則為 0(AT_MOST 取 0 與 spec 尺寸的較小者,UNSPECIFIED 取 0)。
    private static func resolveSizeOfZero(_ spec: Int32) -> Int32 {
        let modeMask: UInt32 = 0xC000_0000
        let exactly: UInt32 = 0x4000_0000
        let measuredSizeMask: Int32 = 0x00FF_FFFF
        return UInt32(bitPattern: spec) & modeMask == exactly ? spec & measuredSizeMask : 0
    }

    /// `ViewGroup.FOCUS_AFTER_DESCENDANTS`.
    private static let focusAfterDescendants: Int32 = 0x40000
    /// `ViewGroup.LayoutParams.WRAP_CONTENT`.
    private let wrapContent: Int32 = -2
    /// `KeyEvent.ACTION_UP`.
    private let actionUp: Int32 = 1
}
