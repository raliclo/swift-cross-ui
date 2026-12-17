package dev.swiftcrossui.androidbackend

import android.app.Activity
import android.widget.NumberPicker

/**
 * `.wheel`: a NumberPicker that asks for UIKit's wheel size. Only the measure override is here;
 * the options, the listener and the enabled state are set from Swift (AndroidBackend+Pickers.swift,
 * since 2026-12-17).
 *
 * `.wheel`:要求 UIKit 滾輪尺寸的 NumberPicker。這裡只有 measure 覆寫；選項、listener 與啟用狀態由 Swift 設定
 * (AndroidBackend+Pickers.swift,自 2026-12-17)。
 */
class CustomNumberPicker(activity: Activity) : NumberPicker(activity) {
    // A NumberPicker asks for 64 x 180 dp; UIKit's wheel (UIPickerView) is 320 x 216 pt, and
    // the same Picker took a fifth of the width on Android that it took on iOS (P74,
    // 2026-10-12). The wheel asks for UIKit's size and still yields to a smaller offer.
    // NumberPicker 要的是 64 x 180 dp;UIKit 的滾輪(UIPickerView)是 320 x 216 pt,同一個 Picker 在 Android 上只有 iOS
    // 五分之一寬(P74,2026-10-12)。滾輪改要 UIKit 的尺寸，給得比較小時仍然讓步。
    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        super.onMeasure(widthMeasureSpec, heightMeasureSpec)
        val density = resources.displayMetrics.density
        fun resolve(want: Int, spec: Int): Int =
            when (MeasureSpec.getMode(spec)) {
                MeasureSpec.EXACTLY -> MeasureSpec.getSize(spec)
                MeasureSpec.AT_MOST -> minOf(want, MeasureSpec.getSize(spec))
                else -> want
            }
        setMeasuredDimension(
            resolve((320 * density).toInt(), widthMeasureSpec),
            resolve((216 * density).toInt(), heightMeasureSpec),
        )
    }
}
