package dev.swiftcrossui.androidbackend

/**
 * The hook bits of [SwiftViewGroup], [SwiftView] and [SwiftEditText], one numbering for all three.
 *
 * A forwarder crosses JNI for a hook only when its bit is set; otherwise the override calls `super`
 * without leaving Kotlin. `SwiftHooks` in SwiftViewGroup.swift mirrors these values and must change
 * with them. A bit a class has no override for is ignored by that class.
 *
 * [SwiftViewGroup]、[SwiftView] 與 [SwiftEditText] 的 hook 位元，三者共用一套編號。轉接類別只在位元設定時為該 hook
 * 跨 JNI;否則覆寫直接呼叫 `super`、不離開 Kotlin。SwiftViewGroup.swift 的 `SwiftHooks` 與這些值對應，必須一起改。
 * 某類別沒有覆寫的位元，該類別會忽略。
 */
object SwiftHooks {
    const val MEASURE = 1 shl 0
    const val LAYOUT = 1 shl 1
    const val SIZE_CHANGED = 1 shl 2
    const val LAYOUT_PARAMS = 1 shl 3
    const val DRAW = 1 shl 4
    const val DISPATCH_DRAW = 1 shl 5
    const val ON_DRAW = 1 shl 6
    const val CHILD_DRAWING_ORDER = 1 shl 7
    const val DISPATCH_TOUCH = 1 shl 8
    const val INTERCEPT_TOUCH = 1 shl 9
    const val TOUCH = 1 shl 10
    const val GENERIC_MOTION = 1 shl 11
    const val HOVER = 1 shl 12
    const val KEY = 1 shl 13
    const val ATTACH = 1 shl 14
    const val SCROLL_CHANGED = 1 shl 15
    const val ACCESSIBILITY = 1 shl 16
    const val TEXT_CHANGED = 1 shl 17
    const val INPUT_CONNECTION = 1 shl 18
    const val KEY_PRE_IME = 1 shl 19
    /** [SwiftLinearLayout] only: onViewAdded / onViewRemoved. 僅 [SwiftLinearLayout]:onViewAdded / onViewRemoved。 */
    const val CHILD_CHANGED = 1 shl 20
    const val SELECTION_CHANGED = 1 shl 21
}
