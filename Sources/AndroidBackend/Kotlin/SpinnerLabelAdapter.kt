package dev.swiftcrossui.androidbackend

import android.R
import android.content.Context
import android.graphics.Canvas
import android.graphics.ColorFilter
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.Drawable
import android.util.TypedValue
import android.view.View
import android.view.ViewGroup
import android.widget.ArrayAdapter
import android.widget.TextView

// `.menu`, the default picker style, drawn as UIKitBackend's UIButtonPicker is:
// the selected option in the label colour followed by an up/down chevron, no
// background and no minimum size, opening the option list on a tap. The
// framework Spinner's underlined box with its 48 dp minimum height made P17's
// picker 90 x 48 where iOS's is about 30 x 22 (2026-10-10).
//
// The Spinner itself is a plain android.widget.Spinner set up from Swift
// (AndroidBackend+Pickers.swift, since 2026-12-17, when CustomSpinner was
// removed). What stays here is what Swift cannot write: an ArrayAdapter
// subclass, whose getView runs on every layout of the closed picker, and the
// chevron Drawable, drawn on every frame.
//
// `.menu`,即預設的 picker 樣式，畫成 UIKitBackend 的 UIButtonPicker 那樣：以標籤色顯示選取的選項，後面接一個
// 上下雙箭頭，沒有背景也沒有最小尺寸，點一下打開選項清單。框架 Spinner 帶底線的方框與 48 dp 最小高度，讓 P17 的
// picker 量出 90 x 48,而 iOS 的約 30 x 22(2026-10-10)。Spinner 本身是由 Swift 設定的普通 android.widget.Spinner
// (AndroidBackend+Pickers.swift,自 2026-12-17 移除 CustomSpinner 起)。留在這裡的是 Swift 寫不出來的：一個
// ArrayAdapter 子類別(其 getView 在收合 picker 每次排版時執行),以及每一幀都要畫的箭頭 Drawable。

// The closed picker's face: the label and the chevrons. The open list keeps
// the framework's rows. 收合時的外觀：標籤與箭頭。展開的清單保留框架的列。
class SpinnerLabelAdapter(
    context: Context,
    options: Array<String>,
    private val labelColor: Int,
    private val labelSize: Float,
    private val labelLineHeight: Int,
    private val labelTypeface: Typeface,
) : ArrayAdapter<String>(context, R.layout.simple_list_item_1, options) {
    override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
        val label = (convertView as? TextView) ?: TextView(context)
        label.text = getItem(position)
        label.setPadding(0, 0, 0, 0)
        label.includeFontPadding = false
        label.setTextColor(labelColor)
        label.setTextSize(TypedValue.COMPLEX_UNIT_DIP, labelSize)  // already at the user's text size / 已是使用者的文字大小
        if (labelLineHeight > 0) label.lineHeight = labelLineHeight
        label.typeface = labelTypeface
        label.maxLines = 1
        val density = context.resources.displayMetrics.density
        label.compoundDrawablePadding = (2 * density).toInt()
        label.setCompoundDrawablesRelative(null, null, Chevrons(labelColor, labelSize * density), null)
        return label
    }
}

// SF Symbols' chevron.up.chevron.down at the label's size: two chevrons
// stacked, stroked in the label colour. The box is the image UIButton lays
// out, wider and taller than the strokes: iOS's picker with "S" selected
// measures 27 x 22 (P17, --debug), and this box makes the Android one the
// same; drawn only to the glyph it was 21 x 20, so a readout laid over it
// truncated to "p..." where iOS shows "pi...".
// SF Symbols 的 chevron.up.chevron.down,大小隨標籤：上下疊放的兩個箭頭，以標籤色描邊。外框是 UIButton
// 排版用的圖片框，比線條寬也比線條高:iOS 選了 "S" 的 picker 量出 27 x 22(P17,--debug),這個外框讓
// Android 的一樣大;只框到線條時是 21 x 20,疊在上面的讀數被截成 "p...",而 iOS 顯示 "pi..."。
internal class Chevrons(color: Int, private val textSize: Float) : Drawable() {
    private val width = (textSize * 0.86f).toInt()
    private val height = (textSize * 1.28f).toInt()
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        this.color = color
        style = Paint.Style.STROKE
        strokeWidth = textSize * 0.09f
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }

    init {
        setBounds(0, 0, width, height)
    }

    override fun draw(canvas: Canvas) {
        val b = bounds
        val glyphWidth = textSize * 0.55f
        val glyphHeight = textSize * 0.8f
        val left = b.exactCenterX() - glyphWidth / 2
        val right = b.exactCenterX() + glyphWidth / 2
        val mid = b.exactCenterX()
        val top = b.exactCenterY() - glyphHeight / 2
        val bottom = b.exactCenterY() + glyphHeight / 2
        val arm = glyphWidth * 0.5f
        val path = Path()
        path.moveTo(left, top + arm)
        path.lineTo(mid, top)
        path.lineTo(right, top + arm)
        path.moveTo(left, bottom - arm)
        path.lineTo(mid, bottom)
        path.lineTo(right, bottom - arm)
        canvas.drawPath(path, paint)
    }

    override fun getIntrinsicWidth() = width

    override fun getIntrinsicHeight() = height

    override fun setAlpha(alpha: Int) {
        paint.alpha = alpha
    }

    override fun setColorFilter(colorFilter: ColorFilter?) {
        paint.colorFilter = colorFilter
    }

    @Deprecated("Deprecated in Java")
    override fun getOpacity() = PixelFormat.TRANSLUCENT
}
