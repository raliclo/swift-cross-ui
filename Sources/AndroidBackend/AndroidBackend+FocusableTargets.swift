import AndroidKit
import SwiftCrossUI
import SwiftJava

/// `.focusable()` on Android: a `SwiftViewGroup` that can hold the focus. It was
/// `FocusableContainer.kt` until 2026-12-17; the steps are the same, moved into Swift.
///
/// A view is not focusable by default here, and in touch mode it also needs
/// `setFocusableInTouchMode` or `requestFocus()` fails. Both follow `focusableNow`.
///
/// **A touch focuses it and is not taken.** `dispatchTouchEvent` sees every touch on its way to
/// the children; the down asks for the focus and the event goes on as it would have. The hook is
/// set only while `focusableNow` is true, because only then can it do anything.
///
/// Tab needs nothing here: an unhandled Tab reaches the view root, which runs its own focus
/// search, and `KeyEventHooks` reports a key without consuming it.
///
/// The view carries `tag`, so a `KeyEventHooks` container can ask with one `findViewWithTag`
/// call whether a focusable container is below it -- what `FocusableContainer.isHeldBy` walked
/// the children for in Kotlin.
///
/// Android 上的 `.focusable()`:一個能持有焦點的 `SwiftViewGroup`。2026-12-17 之前它是 `FocusableContainer.kt`;
/// 步驟相同、移到 Swift。view 在這裡預設不可聚焦，在 touch mode 下還需要 `setFocusableInTouchMode`,否則
/// `requestFocus()` 會失敗;兩者都跟著 `focusableNow`。觸碰會讓它取得焦點但不被拿走:`dispatchTouchEvent` 看得到
/// 每個前往子 view 的觸碰，按下時要求焦點，事件照原樣往下走;只有 `focusableNow` 為 true 時這個 hook 才有事可做，
/// 所以只在那時設定。Tab 在這裡不需要處理:沒被處理的 Tab 會到 view root,由它自己搜尋焦點;`KeyEventHooks` 只回報、
/// 不消耗。view 帶著 `tag`,讓 `KeyEventHooks` 容器以一次 `findViewWithTag` 就能問出底下是否有可聚焦的容器——即
/// Kotlin 的 `FocusableContainer.isHeldBy` 逐一走訪子 view 所做的事。
final class FocusableHooks: SwiftViewGroupHooks {
    static let tag = "dev.swiftcrossui.androidbackend.focusable"

    private(set) var hooks: SwiftHooks = [.dispatchTouch]
    private(set) var focusableNow = true

    /// A container already set up as `FocusableContainer`'s initialiser did.
    /// 已依 `FocusableContainer` 初始化方式設定好的容器。
    static func makeContainer(_ context: AndroidKit.Context?, environment: JNIEnvironment?) -> SwiftViewGroup {
        let container = SwiftViewGroup(context, hooks: FocusableHooks(), environment: environment)
        container.setFocusable(true)
        container.setFocusableInTouchMode(true)
        container.setDescendantFocusability(focusBeforeDescendants)
        container.setTag(JavaString(tag, environment: environment).as(JavaObject.self))
        return container
    }

    /// Whether `view` holds a focusable container somewhere below it.
    /// `view` 底下是否有可聚焦的容器。
    static func isHeld(by view: AndroidKit.View, environment: JNIEnvironment?) -> Bool {
        // `findViewWithTag` checks `view` itself first; `view` never carries this tag here
        // (it is the asking container), so the answer is about the views below it.
        // `findViewWithTag` 會先檢查 `view` 本身;這裡的 `view` 是發問的容器，從不帶這個 tag,所以答案只關於它底下的 view。
        view.findViewWithTag(JavaString(tag, environment: environment).as(JavaObject.self)) != nil
    }

    /// `FocusableContainer.focusableNow`'s setter. `FocusableContainer.focusableNow` 的 setter。
    func setFocusableNow(_ value: Bool, view: SwiftViewGroup) {
        focusableNow = value
        view.setFocusable(value)
        view.setFocusableInTouchMode(value)
        if !value && view.isFocused() {
            view.clearFocus()
        }
        let newHooks: SwiftHooks = value ? [.dispatchTouch] : []
        if newHooks != hooks {
            hooks = newHooks
            view.setHooks(newHooks.rawValue)
        }
    }

    func dispatchTouchEvent(_ view: SwiftViewGroup, _ event: AndroidView.MotionEvent) -> Bool {
        if event.getActionMasked() == actionDown && focusableNow && !view.isFocused() {
            _ = view.requestFocus()
        }
        return view.superDispatchTouchEvent(event)
    }

    /// `ViewGroup.FOCUS_BEFORE_DESCENDANTS`.
    private static let focusBeforeDescendants: Int32 = 0x20000
    /// `MotionEvent.ACTION_DOWN`.
    private let actionDown: Int32 = 0
}

extension AndroidBackend: BackendFeatures.FocusableTargets {
    public func createFocusableTarget(wrapping child: Widget) -> Widget {
        let container = FocusableHooks.makeContainer(Self.activity, environment: Self.env)
        container.addView(child)
        return container.as(AndroidKit.View.self)!
    }

    public func updateFocusableTarget(
        _ target: Widget,
        environment: EnvironmentValues,
        isFocusable: Bool
    ) {
        guard let container = target.as(SwiftViewGroup.self),
            let hooks = container.hooksObject(as: FocusableHooks.self)
        else { return }
        hooks.setFocusableNow(isFocusable && environment.isEnabled, view: container)
    }
}
