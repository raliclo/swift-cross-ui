package dev.swiftcrossui.androidbackend

import android.app.Dialog
import android.content.DialogInterface
import android.os.Bundle
import androidx.activity.ComponentDialog
import androidx.activity.OnBackPressedCallback
import androidx.appcompat.app.AppCompatDialogFragment
import androidx.fragment.app.FragmentActivity

/**
 * A logic-free dialog fragment whose lifecycle and Back are handled in Swift (`SwiftDialogFragment.swift`).
 *
 * A fragment needs a no-argument constructor, because FragmentManager re-creates it by class name;
 * so the Swift object and the hook mask arrive through [bind] after construction. A fragment
 * re-created without them has no handle, and every hook calls `super`.
 *
 * [BACK] puts a callback on the dialog's own OnBackPressedDispatcher (the dialog is a ComponentDialog,
 * as `CustomSheet` relies on too); the activity does not see Back while the dialog is in front.
 *
 * 一個不含邏輯的 dialog fragment,生命週期與返回由 Swift 處理(`SwiftDialogFragment.swift`)。fragment 需要無參數建構式，
 * 因為 FragmentManager 以類別名稱重建它；所以 Swift 物件與 hook 遮罩在建構之後經 [bind] 送達。沒有它們而被重建的
 * fragment 沒有 handle,每個 hook 都呼叫 `super`。[BACK] 會在 dialog 自己的 OnBackPressedDispatcher 上掛一個 callback
 * (dialog 是 ComponentDialog,`CustomSheet` 也依賴這一點);dialog 在前景時 activity 收不到返回。
 */
class SwiftDialogFragment() : AppCompatDialogFragment() {
    var handle: SwiftObject? = null
        private set
    private var handlePointer: Long = 0L
    private var hooks: Int = 0

    private val backCallback =
        object : OnBackPressedCallback(false) {
            override fun handleOnBackPressed() {
                swiftBack(handlePointer)
            }
        }

    fun bind(handle: SwiftObject, hooks: Int) {
        this.handle = handle
        handlePointer = handle.pointerValue
        this.hooks = hooks
        backCallback.isEnabled = hooks and BACK != 0
    }

    fun setHooks(hooks: Int) {
        this.hooks = if (handlePointer == 0L) 0 else hooks
        backCallback.isEnabled = this.hooks and BACK != 0
    }

    /** Shows this fragment in [activity]; a member here so R8 cannot rename what Swift calls. 在 [activity] 中顯示；寫成這裡的成員，R8 才不會改名 Swift 呼叫的東西。 */
    fun showIn(activity: FragmentActivity, tag: String) {
        show(activity.supportFragmentManager, tag)
    }

    private fun on(bit: Int) = hooks and bit != 0

    override fun onCreateDialog(savedInstanceState: Bundle?): Dialog {
        val dialog =
            if (on(CREATE_DIALOG)) swiftCreateDialog(handlePointer, savedInstanceState)
            else super.onCreateDialog(savedInstanceState)
        (dialog as? ComponentDialog)?.onBackPressedDispatcher?.addCallback(this, backCallback)
        return dialog
    }

    fun superOnCreateDialog(savedInstanceState: Bundle?): Dialog = super.onCreateDialog(savedInstanceState)

    override fun onStart() {
        super.onStart()
        if (on(LIFECYCLE)) swiftLifecycle(handlePointer, START, null)
    }

    override fun onResume() {
        super.onResume()
        if (on(LIFECYCLE)) swiftLifecycle(handlePointer, RESUME, null)
    }

    override fun onPause() {
        if (on(LIFECYCLE)) swiftLifecycle(handlePointer, PAUSE, null)
        super.onPause()
    }

    override fun onStop() {
        if (on(LIFECYCLE)) swiftLifecycle(handlePointer, STOP, null)
        super.onStop()
    }

    override fun onDestroyView() {
        if (on(LIFECYCLE)) swiftLifecycle(handlePointer, DESTROY_VIEW, null)
        super.onDestroyView()
    }

    override fun onDismiss(dialog: DialogInterface) {
        super.onDismiss(dialog)
        if (on(DISMISS)) swiftLifecycle(handlePointer, DISMISSED, dialog)
    }

    override fun onCancel(dialog: DialogInterface) {
        super.onCancel(dialog)
        if (on(DISMISS)) swiftLifecycle(handlePointer, CANCELLED, dialog)
    }

    // Implemented in SwiftDialogFragment.swift. 實作於 SwiftDialogFragment.swift。
    private external fun swiftCreateDialog(handle: Long, savedInstanceState: Bundle?): Dialog

    private external fun swiftLifecycle(handle: Long, event: Int, dialog: DialogInterface?)

    private external fun swiftBack(handle: Long)

    /** Hook bits and lifecycle events; SwiftDialogFragment.swift mirrors them. Hook 位元與生命週期事件;SwiftDialogFragment.swift 與之對應。 */
    companion object {
        const val CREATE_DIALOG = 1 shl 0
        const val LIFECYCLE = 1 shl 1
        const val DISMISS = 1 shl 2
        const val BACK = 1 shl 3

        const val START = 1
        const val RESUME = 2
        const val PAUSE = 3
        const val STOP = 4
        const val DESTROY_VIEW = 5
        const val DISMISSED = 6
        const val CANCELLED = 7
    }
}
