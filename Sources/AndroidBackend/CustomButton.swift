import AndroidGraphics
import AndroidKit
import SwiftJava

/// The hooks of a SwiftCrossUI button: a `SwiftViewGroup` (a FrameLayout) whose one forwarded hook
/// names it a Button for TalkBack. It was `CustomButton.kt` until 2026-12-17; its styling and
/// naming moved to `AndroidBackend+CustomButton.swift`, its click listener to a `SwiftCallback`.
/// SwiftCrossUI 按鈕的 hooks:一個 `SwiftViewGroup`(FrameLayout),唯一轉送的 hook 讓 TalkBack 把它稱為 Button。2026-12-17
/// 之前它是 `CustomButton.kt`;樣式與命名移到 `AndroidBackend+CustomButton.swift`,點擊 listener 改為 `SwiftCallback`。
final class CustomButtonHooks: SwiftViewGroupHooks {
    let hooks: SwiftHooks = [.accessibility]

    /// The click action, swapped in place on each update; see `updateButton`.
    /// 點擊動作，每次更新時就地替換；見 `updateButton`。
    let box = ButtonActionBox({})

    func accessibilityNodeInfo(_ view: SwiftViewGroup, _ info: JavaObject) {
        info.as(ButtonNodeInfo.self)!.setClassName(ButtonNodeInfo.buttonClassName)
    }
}

/// The setters of `android.view.accessibility.AccessibilityNodeInfo` the buttons need; AndroidKit
/// does not bind the class.
/// 按鈕需要的 `android.view.accessibility.AccessibilityNodeInfo` setter;AndroidKit 沒有綁定這個類別。
@JavaClass("android.view.accessibility.AccessibilityNodeInfo")
class ButtonNodeInfo: JavaObject {
    @JavaMethod
    func setClassName(_ className: CharSequence?)

    @JavaMethod
    func setCheckable(_ checkable: Bool)

    @JavaMethod
    func setChecked(_ checked: Bool)

    /// Made once: TalkBack asks for node info often. 只建立一次:TalkBack 經常索取 node info。
    nonisolated(unsafe) static let buttonClassName = JavaString("android.widget.Button")
        .as(CharSequence.self)
    nonisolated(unsafe) static let toggleButtonClassName = JavaString("android.widget.ToggleButton")
        .as(CharSequence.self)
}

/// `Context.getDrawable(int)`, which AndroidKit does not bind (AndroidContent does not import
/// AndroidGraphics). / AndroidKit 沒有綁定 `Context.getDrawable(int)`(AndroidContent 沒有引入 AndroidGraphics)。
@JavaClass("android.content.Context")
class ButtonDrawableContext: JavaObject {
    @JavaMethod
    func getDrawable(_ id: Int32) -> AndroidGraphics.Drawable!
}

extension AndroidBackend {
    /// **Every text in the label, in order, joined by spaces -- not just the first.** P67's second
    /// button, labelled with two `Text`s, would otherwise announce itself as "two", dropping
    /// "texts". The other backends agree: GtkBackend over AT-SPI names it `two texts`, SwiftUI's
    /// VoiceOver reads both, and WinUIBackend joins them. Nil when the label has no text.
    /// **標籤裡的每一段文字，依序、以空白串接——不是只取第一段。** P67 的第二顆按鈕以兩個 `Text` 標示，否則會把自己宣告為
    /// 「two」、丟掉「texts」。其他 backend 一致:GtkBackend 經 AT-SPI 命名為 `two texts`、SwiftUI 的 VoiceOver 兩段都唸、
    /// WinUIBackend 也串接。標籤沒有文字時為 nil。
    static func joinedText(_ view: AndroidKit.View) -> String? {
        var texts: [String] = []
        collectText(view, into: &texts)
        return texts.isEmpty ? nil : texts.joined(separator: " ")
    }

    private static func collectText(_ view: AndroidKit.View, into texts: inout [String]) {
        if let textView = view.as(AndroidKit.TextView.self),
            let text = textView.getText()?.toString(), !text.isEmpty
        {
            texts.append(text)
            return
        }
        guard let group = view.as(AndroidKit.ViewGroup.self) else { return }
        for index in 0..<group.getChildCount() {
            if let child = group.getChildAt(index) {
                collectText(child, into: &texts)
            }
        }
    }
}
