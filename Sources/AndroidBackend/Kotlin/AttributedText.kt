package dev.swiftcrossui.androidbackend

import android.graphics.Typeface
import android.text.Spanned
import android.text.TextPaint
import android.text.style.CharacterStyle
import android.text.style.MetricAffectingSpan
import android.text.style.SuggestionSpan

/**
 * How a range of an attributed text editor looks, as one span. Android has a span class per property but none for
 * the colour of an underline, which only `TextPaint` has; one span for all of them also makes "replace the look of this range" one removal and one insertion.
 *
 * 帶屬性文字編輯器中一段範圍的外觀，以單一 span 表示。Android 每個屬性各有一個 span 類別，但底線的顏色沒有，只有 `TextPaint` 有;
 * 用一個 span 表示全部，也讓「取代這段範圍的外觀」成為一次移除加一次插入。
 */
class AttributedTextSpan(
    private val typeface: Typeface,
    private val size: Float,
    private val flags: Int,
    private val color: Int,
    private val background: Int,
    private val underlineColor: Int,
) : MetricAffectingSpan() {
    fun copy() = AttributedTextSpan(typeface, size, flags, color, background, underlineColor)

    override fun updateMeasureState(paint: TextPaint) {
        paint.typeface = typeface
        paint.textSize = size
    }

    override fun updateDrawState(paint: TextPaint) {
        updateMeasureState(paint)
        if (flags and AttributedText.COLOR != 0) paint.color = color
        if (flags and AttributedText.BACKGROUND != 0) paint.bgColor = background
        if (flags and AttributedText.UNDERLINE_COLOR != 0) {
            paint.underlineColor = underlineColor
            paint.underlineThickness = paint.getUnderlineThickness()
        } else if (flags and AttributedText.UNDERLINE != 0) {
            paint.isUnderlineText = true
        }
        if (flags and AttributedText.STRIKETHROUGH != 0) paint.isStrikeThruText = true
    }
}

/**
 * The text of an attributed text editor, for `AndroidBackend+AttributedTextEditor.swift`, which mirrors the flags.
 * `AndroidBackend+AttributedTextEditor.swift` 所用的帶屬性文字編輯器文字操作;該檔案有相同的旗標。
 */
object AttributedText {
    const val UNDERLINE = 1
    const val STRIKETHROUGH = 2
    const val COLOR = 4
    const val BACKGROUND = 8
    const val UNDERLINE_COLOR = 16

    /** Read back only. 只用於讀回。 */
    const val ITALIC = 32
    const val MONOSPACED = 64

    /** The first text starts the undo history; a later one is a step of it. 第一段文字是復原歷史的起點;之後的是其中一步。 */
    @JvmStatic
    fun replace(view: SwiftEditText, start: Int, end: Int, text: String, isFirst: Boolean) {
        if (isFirst) view.setText(text) else view.text.replace(start, end, text)
    }

    /**
     * Whether a span is the look of the text. What an input method composes and what the spelling checker marks are
     * character styles as well, and stay. 某個 span 是否為文字的外觀。輸入法組字與拼字檢查的標記也是字元樣式，它們會保留。
     */
    private fun isLook(text: Spanned, span: CharacterStyle) =
        text.getSpanFlags(span) and Spanned.SPAN_COMPOSING == 0 && span !is SuggestionSpan

    /** A span can be in a text once. 一個 span 在一段文字中只能出現一次。 */
    private fun copy(span: CharacterStyle) =
        if (span is AttributedTextSpan) span.copy() else CharacterStyle.wrap(span)

    @JvmStatic
    fun setStyle(
        view: SwiftEditText,
        start: Int,
        end: Int,
        typeface: Typeface,
        size: Float,
        flags: Int,
        color: Int,
        background: Int,
        underlineColor: Int,
    ) {
        val text = view.text
        for (span in text.getSpans(start, end, CharacterStyle::class.java)) {
            if (!isLook(text, span)) continue
            val from = text.getSpanStart(span)
            val to = text.getSpanEnd(span)
            if (to <= start && from < start || from >= end && to > end) continue
            text.removeSpan(span)
            // The parts outside the range keep the look. 範圍以外的部分保留外觀。
            if (from < start) text.setSpan(copy(span), from, start, Spanned.SPAN_EXCLUSIVE_INCLUSIVE)
            if (to > end) text.setSpan(copy(span), end, to, Spanned.SPAN_EXCLUSIVE_INCLUSIVE)
        }
        text.setSpan(
            AttributedTextSpan(typeface, size, flags, color, background, underlineColor),
            start,
            end,
            Spanned.SPAN_EXCLUSIVE_INCLUSIVE,
        )
    }

    /**
     * What the text is painted with: a paint after every span over a run has changed it, 8 numbers a run (start, end,
     * flags, weight, size in 1/100 px, colour, background, underline colour).
     * 文字實際的繪製設定：涵蓋該段的每個 span 都改過之後的 paint,每段 8 個數字(起點、終點、旗標、字重、以 1/100 px 計的大小、顏色、背景、底線顏色)。
     */
    @JvmStatic
    fun styles(view: SwiftEditText): IntArray {
        val text = view.text
        val result = ArrayList<Int>()
        var start = 0
        while (start < text.length) {
            val end = text.nextSpanTransition(start, text.length, CharacterStyle::class.java)
            val paint = TextPaint(view.paint)
            for (span in text.getSpans(start, end, CharacterStyle::class.java)) {
                if (isLook(text, span)) span.updateDrawState(paint)
            }
            var flags = 0
            if (paint.isUnderlineText || paint.underlineColor != 0) flags = flags or UNDERLINE
            if (paint.underlineColor != 0) flags = flags or UNDERLINE_COLOR
            if (paint.isStrikeThruText) flags = flags or STRIKETHROUGH
            if (paint.color != view.currentTextColor) flags = flags or COLOR
            if (paint.bgColor != 0) flags = flags or BACKGROUND
            val typeface = paint.typeface ?: Typeface.DEFAULT
            if (typeface.isItalic) flags = flags or ITALIC
            if (paint.measureText("i") == paint.measureText("W")) flags = flags or MONOSPACED
            result += listOf(
                start, end, flags, typeface.weight, Math.round(paint.textSize * 100),
                paint.color, paint.bgColor, paint.underlineColor,
            )
            start = end
        }
        return result.toIntArray()
    }
}
