package dev.swiftcrossui.androidbackend

import android.content.Context
import android.graphics.Canvas
import android.text.Editable
import android.text.TextWatcher
import android.view.ActionMode
import android.view.KeyEvent
import android.view.Menu
import android.view.MenuItem
import android.view.MotionEvent
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import android.widget.EditText
import dev.swiftcrossui.androidbackend.SwiftHooks.INPUT_CONNECTION
import dev.swiftcrossui.androidbackend.SwiftHooks.KEY
import dev.swiftcrossui.androidbackend.SwiftHooks.KEY_PRE_IME
import dev.swiftcrossui.androidbackend.SwiftHooks.ON_DRAW
import dev.swiftcrossui.androidbackend.SwiftHooks.SELECTION_CHANGED
import dev.swiftcrossui.androidbackend.SwiftHooks.TEXT_CHANGED
import dev.swiftcrossui.androidbackend.SwiftHooks.TOUCH

/**
 * A logic-free text field whose hooks are implemented in Swift (`SwiftEditText.swift`); the same
 * arrangement as [SwiftViewGroup].
 *
 * TextView calls `onTextChanged` from its own constructor, before [hooks] is assigned; [hooks] is
 * still 0 then, so that call goes to `super` and never reaches Swift.
 *
 * The base is the platform EditText, not AppCompatEditText: the fields it replaces (CustomEditText,
 * SecureEditText) were platform EditTexts, and AppCompat brings its own background drawable and
 * padding, which `.automatic` restores (ajni-text-dialogs, 2026-12-17).
 *
 * 一個不含邏輯、hook 由 Swift 實作的文字欄位(`SwiftEditText.swift`);與 [SwiftViewGroup] 的安排相同。TextView 在
 * 自己的建構式中就會呼叫 `onTextChanged`,那時 [hooks] 尚未指定、仍為 0,所以那次呼叫走 `super`,不會到 Swift。
 * 基底是平台的 EditText 而非 AppCompatEditText:它取代的欄位(CustomEditText、SecureEditText)是平台 EditText,
 * 而 AppCompat 帶有自己的背景 drawable 與 padding,`.automatic` 會還原它們(ajni-text-dialogs,2026-12-17)。
 */
class SwiftEditText(context: Context, val handle: SwiftObject?, hooks: Int) :
    EditText(context) {
    private val handlePointer: Long = handle?.pointerValue ?: 0L

    var hooks: Int = 0
        set(value) {
            field = if (handlePointer == 0L) 0 else value
        }

    init {
        this.hooks = hooks
    }

    private fun on(bit: Int) = hooks and bit != 0

    override fun onTextChanged(text: CharSequence?, start: Int, lengthBefore: Int, lengthAfter: Int) {
        super.onTextChanged(text, start, lengthBefore, lengthAfter)
        if (on(TEXT_CHANGED)) {
            swiftTextChanged(handlePointer, text?.toString() ?: "", start, lengthBefore, lengthAfter)
        }
    }

    override fun onDraw(canvas: Canvas) {
        if (on(ON_DRAW)) swiftOnDraw(handlePointer, canvas) else super.onDraw(canvas)
    }

    fun superOnDraw(canvas: Canvas) = super.onDraw(canvas)

    override fun onTouchEvent(event: MotionEvent): Boolean =
        if (on(TOUCH)) swiftTouchEvent(handlePointer, event) else super.onTouchEvent(event)

    fun superOnTouchEvent(event: MotionEvent) = super.onTouchEvent(event)

    override fun dispatchKeyEvent(event: KeyEvent): Boolean =
        if (on(KEY)) swiftKeyEvent(handlePointer, event) else super.dispatchKeyEvent(event)

    fun superDispatchKeyEvent(event: KeyEvent) = super.dispatchKeyEvent(event)

    override fun onKeyPreIme(keyCode: Int, event: KeyEvent): Boolean =
        if (on(KEY_PRE_IME)) swiftKeyPreIme(handlePointer, keyCode, event)
        else super.onKeyPreIme(keyCode, event)

    fun superOnKeyPreIme(keyCode: Int, event: KeyEvent) = super.onKeyPreIme(keyCode, event)

    /** Swift sees the platform's connection and `outAttrs` and returns the one to use. Swift 看到平台的連線與 `outAttrs`,回傳要用的那一個。 */
    override fun onCreateInputConnection(outAttrs: EditorInfo): InputConnection? {
        val connection = super.onCreateInputConnection(outAttrs)
        return if (on(INPUT_CONNECTION)) swiftInputConnection(handlePointer, outAttrs, connection)
        else connection
    }

    override fun onSelectionChanged(selStart: Int, selEnd: Int) {
        super.onSelectionChanged(selStart, selEnd)
        if (on(SELECTION_CHANGED)) swiftSelectionChanged(handlePointer)
    }

    /** Whether Undo or Redo is running. Undo 或 Redo 是否正在執行。 */
    private var isUndoing = false

    /** Every way to undo ends here: the menu, Ctrl+Z and an input method. 每種復原方式最後都到這裡：選單、Ctrl+Z 與輸入法。 */
    override fun onTextContextMenuItem(id: Int): Boolean {
        isUndoing = id == android.R.id.undo || id == android.R.id.redo
        try {
            return super.onTextContextMenuItem(id)
        } finally {
            isUndoing = false
        }
    }

    /**
     * Reports each edit once it is complete, when spans and text may be changed again, and adds a format item per title
     * to the menu of a selection. 每次編輯完成後才回報(此時可以再變更 span 與文字),並在選取的選單中為每個標題加入一個格式項目。
     */
    fun startAttributedEditing(formats: Array<String>) {
        addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(text: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(text: CharSequence?, start: Int, before: Int, count: Int) {}
            override fun afterTextChanged(text: Editable?) = swiftTextEdited(handlePointer, isUndoing)
        })
        customSelectionActionModeCallback = object : ActionMode.Callback {
            private val group = generateViewId()

            override fun onCreateActionMode(mode: ActionMode, menu: Menu): Boolean {
                if (isEnabled) formats.forEachIndexed { index, title -> menu.add(group, index, 200 + index, title) }
                return true
            }

            override fun onPrepareActionMode(mode: ActionMode, menu: Menu) = false

            override fun onActionItemClicked(mode: ActionMode, item: MenuItem): Boolean {
                if (item.groupId != group) return false
                swiftFormat(handlePointer, item.itemId)
                return true
            }

            override fun onDestroyActionMode(mode: ActionMode) {}
        }
    }

    // Implemented in SwiftEditText.swift. 實作於 SwiftEditText.swift。
    private external fun swiftTextChanged(
        handle: Long,
        text: String,
        start: Int,
        lengthBefore: Int,
        lengthAfter: Int,
    )

    private external fun swiftTextEdited(handle: Long, isUndo: Boolean)

    private external fun swiftSelectionChanged(handle: Long)

    private external fun swiftFormat(handle: Long, index: Int)

    private external fun swiftOnDraw(handle: Long, canvas: Canvas)

    private external fun swiftTouchEvent(handle: Long, event: MotionEvent): Boolean

    private external fun swiftKeyEvent(handle: Long, event: KeyEvent): Boolean

    private external fun swiftKeyPreIme(handle: Long, keyCode: Int, event: KeyEvent): Boolean

    private external fun swiftInputConnection(
        handle: Long,
        outAttrs: EditorInfo,
        connection: InputConnection?,
    ): InputConnection?
}
