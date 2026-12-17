import AndroidGraphics
import AndroidKit
import SwiftJava
@_spi(Backends) import SwiftCrossUI

// Every JNI or WinRT call in the bindings throws, and these are calls that cannot fail at runtime, so
// force tries are allowed in this file, as in the rest of the backend.
// 綁定裡每個 JNI 或 WinRT 呼叫都會 throw,而這些呼叫在執行期不會失敗，所以本檔與 backend 其他檔一樣允許 force try。
// swiftlint:disable force_try

/// A button-style toggle whose label is a SwiftCrossUI view (`Toggle(isOn:label:)` with
/// `.toggleStyle(.button)`): the hooks of its `SwiftViewGroup`. It was `ViewLabelToggleButton.kt`
/// until 2026-12-17; the drawing and the click moved to `createToggle` below.
///
/// Drawn as `styleToggleButton` draws the string-label `ToggleButton`: clear while off, the theme's
/// `colorPrimary` (or the SwiftCrossUI tint) filled behind the label while on, 6 dp corners, the
/// fill reaching 6 dp past the label at each side without taking part in the layout, and 6 dp above
/// and below. The label is the only child and a click anywhere on the frame flips the state and
/// calls `onChange`. TalkBack sees a toggle button named by the label's texts, checkable, with its
/// checked state -- the one hook this view forwards.
///
/// 標籤為 SwiftCrossUI view 的按鈕樣式 toggle(`.toggleStyle(.button)` 的 `Toggle(isOn:label:)`):其 `SwiftViewGroup` 的
/// hooks。2026-12-17 之前它是 `ViewLabelToggleButton.kt`;繪製與點擊移到下方的 `createToggle`。
///
/// 畫法與 `styleToggleButton` 畫字串標籤 `ToggleButton` 相同：關時透明，開時在標籤後填滿主題的 `colorPrimary`(或 SwiftCrossUI
/// 的 tint),6 dp 圓角，填色在標籤左右各多出 6 dp 且不參與排版，上下各 6 dp。標籤是唯一的子 view,在框上任何位置點擊都會翻轉
/// 狀態並呼叫 `onChange`。TalkBack 看到以標籤文字命名、可勾選、帶勾選狀態的 toggle button——這是本 view 唯一轉送的 hook。
final class ViewLabelToggleHooks: SwiftViewGroupHooks {
    let hooks: SwiftHooks = [.accessibility]

    var isOn = false
    var onChange: ((Bool) -> Void)?

    /// The on fill and the theme colour it starts in. 開啟時的填色與其起始的主題色。
    var fill: AndroidGraphics.GradientDrawable?
    var themePrimary: Int32 = 0

    func accessibilityNodeInfo(_ view: SwiftViewGroup, _ info: JavaObject) {
        let node = info.as(ButtonNodeInfo.self)!
        node.setClassName(ButtonNodeInfo.toggleButtonClassName)
        node.setCheckable(true)
        node.setChecked(isOn)
    }
}

extension AndroidBackend: BackendFeatures.ViewLabelToggleButtons {
    public func createToggle(wrapping widget: Widget) -> Widget {
        let hooks = ViewLabelToggleHooks()
        let toggle = SwiftViewGroup(Self.activity, hooks: hooks, environment: Self.env)
        toggle.setClickable(true)
        toggle.setFocusable(true)
        let density = AndroidBackend.density { toggle.getResources().getDisplayMetrics().density }
        let pad = Int32(Float(Self.viewLabelToggleVerticalPadding) * density)
        toggle.setPadding(0, pad, 0, pad)

        let context = toggle.getContext()!
        let value = AndroidKit.TypedValue(environment: Self.env)
        let primary =
            context.getTheme().resolveAttribute(ViewLabelToggleConstants.colorPrimary, value, true)
            ? (value.resourceId != 0 ? context.getColor(value.resourceId) : value.data)
            : ViewLabelToggleConstants.blue
        let filled = AndroidGraphics.GradientDrawable(environment: Self.env)
        filled.setCornerRadius(6 * density)
        filled.setColor(primary)
        hooks.fill = filled
        hooks.themePrimary = primary
        let outset = -Int32(Float(ViewLabelToggleConstants.fillOutset) * density)
        let states = AndroidGraphics.StateListDrawable(environment: Self.env)
        states.addState(
            [ViewLabelToggleConstants.stateActivated],
            AndroidGraphics.InsetDrawable(filled, outset, 0, outset, 0, environment: Self.env)
        )
        states.addState([], AndroidGraphics.ColorDrawable(0, environment: Self.env))  // Color.TRANSPARENT
        toggle.setBackground(states)

        // The view comes with the click rather than being captured; see `createButton`.
        // view 隨點擊一起送來而不被捕捉；見 `createButton`。
        let listener = SwiftCallback(environment: Self.env) { event, arguments in
            if event == .click, let view = arguments.first??.as(AndroidKit.View.self), view.isEnabled() {
                hooks.isOn.toggle()
                view.setActivated(hooks.isOn)
                hooks.onChange?(hooks.isOn)
                view.sendAccessibilityEvent(ViewLabelToggleConstants.typeViewClicked)
            }
            return nil
        }
        toggle.setOnClickListener(listener.as(AndroidView.View.OnClickListener.self))

        let content = widget.as(AndroidKit.View.self)!
        toggle.addView(content, 0, Self.centredWrappingParams())
        return toggle.as(AndroidKit.View.self)!
    }

    public func updateToggle(
        _ toggle: Widget,
        environment: EnvironmentValues,
        onChange: @escaping (Bool) -> Void
    ) {
        let toggle = toggle.as(SwiftViewGroup.self)!
        let hooks = toggle.hooksObject(as: ViewLabelToggleHooks.self)!
        hooks.onChange = onChange
        toggle.setEnabled(environment.isEnabled)
        // Named by the label's texts, which TalkBack then does not read a second time.
        // 以標籤文字命名,TalkBack 便不會再唸第二次標籤。
        toggle.setContentDescription(Self.joinedText(toggle).map(Self.charSequence(from:)))
        for index in 0..<toggle.getChildCount() {
            toggle.getChildAt(index)?.setImportantForAccessibility(4)  // IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        }
        // The on fill in the tint, colorPrimary when there is none. 開啟時的填色用 tint,沒有時用 colorPrimary。
        let tint = tintColorInt(environment)
        hooks.fill?.setColor(tint != 0 ? tint : hooks.themePrimary)
    }

    public func setState(ofViewLabelToggle toggle: Widget, to state: Bool) {
        let toggle = toggle.as(SwiftViewGroup.self)!
        toggle.hooksObject(as: ViewLabelToggleHooks.self)!.isOn = state
        toggle.setActivated(state)
    }

    /// No inset at the sides and 6 dp above and below, as `styleToggleButton`
    /// pads the string-label toggle; the fill reaches past the sides without
    /// taking part in the layout.
    /// 左右不內縮、上下各 6 dp,與 `styleToggleButton` 對字串標籤 toggle 的 padding 相同；填色超出左右兩側但不參與排版。
    public func toggleButtonPadding(in environment: EnvironmentValues) -> SIMD2<Int> {
        SIMD2(0, Int(Self.viewLabelToggleVerticalPadding) * 2)
    }

    @MainActor static let viewLabelToggleVerticalPadding: Int32 = 6

    /// White on the filled (on) toggle and the theme's primary colour off, both
    /// faded when disabled, as `applyToggleButtonTextColors` colours the
    /// string-label toggle. An app's own colour wins.
    /// 開(填滿)時白色、關時主題的 primary 色，停用時兩者都變淡，與 `applyToggleButtonTextColors` 為字串標籤 toggle 上色的
    /// 方式相同。app 自己的顏色優先。
    public func computeToggleLabelEnvironment(
        from environment: EnvironmentValues,
        isOn: Bool
    ) -> EnvironmentValues {
        guard environment.foregroundColor == nil else { return environment }
        let base: SwiftCrossUI.Color =
            isOn ? .white : (accentColor(for: environment) ?? environment.suggestedForegroundColor)
        return environment.with(
            \.foregroundColor, environment.isEnabled ? base : base.opacity(0.38)
        )
    }
}

/// The platform values the toggle uses: `android.R.attr` ids read once, and `static final int`s of
/// the SDK, which javac inlines into every app.
/// toggle 用到的平台值:`android.R.attr` 的 id 只讀一次，其餘是 SDK 的 `static final int`,javac 會把它們內嵌進每個 app。
@MainActor
enum ViewLabelToggleConstants {
    static let fillOutset: Int32 = 6
    static let blue = Int32(bitPattern: 0xFF00_00FF)  // Color.BLUE
    static let typeViewClicked: Int32 = 1  // AccessibilityEvent.TYPE_VIEW_CLICKED
    static let colorPrimary: Int32 = try! JavaClass<AndroidR.R.attr>().colorPrimary
    static let stateActivated: Int32 = try! JavaClass<AndroidR.R.attr>().state_activated
}
// swiftlint:enable force_try
