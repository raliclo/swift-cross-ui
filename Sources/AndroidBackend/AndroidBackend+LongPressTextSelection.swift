import AndroidKit
@_spi(Backends) import SwiftCrossUI
import SwiftJava

extension AndroidBackend: BackendFeatures.LongPressTextSelection {
    /// The long press, the drag and the hit test are `TextInputHooks`'s touch
    /// hook (`TextInputHooks.touchEvent`), masked in only while this is on:
    /// `getOffsetForPosition(x, y)` under the finger and
    /// `setSelection(anchor, extent)`, with the platform's `ViewConfiguration`
    /// long-press timeout and touch slop. Each time the selection moves, the
    /// handler reads it back -- `getSelectionStart()` is Android's anchor and
    /// `getSelectionEnd()` its extent, unordered, so a backward selection
    /// arrives backward. Until 2026-12-17 this lived in `CustomEditText.kt`.
    ///
    /// 長按、拖曳與命中測試是 `TextInputHooks` 的 touch hook(`TextInputHooks.touchEvent`),只在開啟時加入遮罩：以
    /// `getOffsetForPosition(x, y)` 取手指底下的位置、`setSelection(anchor, extent)` 選取，用平台 `ViewConfiguration` 的
    /// 長按逾時與 touch slop。每次選取移動時 handler 讀回選取——`getSelectionStart()` 是 Android 的錨點、
    /// `getSelectionEnd()` 是延伸點，不排序，所以反向選取以反向抵達。2026-12-17 之前它在 `CustomEditText.kt`。
    public func setLongPressTextSelection(
        ofTextInput textInput: Widget,
        enabled: Bool,
        onChange: (@MainActor (TextDragSelection, TextDragSelectionPhase) -> Void)?
    ) {
        guard let field = textInput.as(SwiftEditText.self),
            let hooks = field.hooksObject(as: TextInputHooks.self)
        else { return }
        guard enabled, let onChange else {
            hooks.setLongPressSelection(field, handler: nil)
            return
        }
        hooks.setLongPressSelection(field) { view, phaseNumber in
            let selection = TextDragSelection(
                anchor: Int(view.getSelectionStart()),
                extent: Int(view.getSelectionEnd())
            )
            let phase: TextDragSelectionPhase =
                switch phaseNumber {
                    case 0: .began
                    case 1: .changed
                    default: .ended
                }
            MainActor.assumeIsolated {
                onChange(selection, phase)
            }
        }
    }
}
