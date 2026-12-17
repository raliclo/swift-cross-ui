package dev.swiftcrossui.androidbackend

import android.graphics.Matrix
import android.graphics.Shader
import android.graphics.SweepGradient

// Moved out of PathView.kt on 2026-12-17, when PathView became a SwiftView with its drawing in
// Swift (PathView.swift, PathViewHooks.sweepShader, the same steps). FittedTextView.kt still
// builds its text gradient in Kotlin and calls this; it goes when that file moves.
// 2026-12-17 自 PathView.kt 移出：PathView 改為 SwiftView、繪製移到 Swift(PathView.swift 的
// PathViewHooks.sweepShader,步驟相同)。FittedTextView.kt 仍在 Kotlin 建構文字漸層並呼叫此函式；該檔移走時一併移除。

/**
 * A conic gradient as SwiftUI's AngularGradient draws it: a full turn clockwise from
 * three o'clock, rotated to start at [startDegrees], with the stops of that turn
 * (ResolvedFillStyle.angularTurnStops). SweepGradient wants positions from 0 to 1, so
 * the first colour is put at 0 and the last at 1 when the stops do not reach them.
 * 同 SwiftUI 的 AngularGradient 的錐形漸層：自三點鐘方向順時針一整圈，旋轉到 [startDegrees] 起始，色標是那一圈的。
 * SweepGradient 要求位置從 0 到 1,色標沒涵蓋時在 0 補第一個顏色、在 1 補最後一個顏色。
 */
internal fun scuiSweepShader(cx: Float, cy: Float, startDegrees: Float, colors: IntArray, positions: FloatArray): Shader {
    val c = colors.toMutableList()
    val p = positions.toMutableList()
    if (p.first() > 0f) { c.add(0, c.first()); p.add(0, 0f) }
    if (p.last() < 1f) { c.add(c.last()); p.add(1f) }
    val shader = SweepGradient(cx, cy, c.toIntArray(), p.toFloatArray())
    val matrix = Matrix()
    matrix.setRotate(startDegrees, cx, cy)
    shader.setLocalMatrix(matrix)
    return shader
}
