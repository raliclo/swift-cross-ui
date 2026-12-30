package dev.swiftcrossui.androidbackend

import android.view.View
import android.view.accessibility.AccessibilityNodeInfo
import java.lang.ref.WeakReference

/**
 * Carries the accessibility properties Android keeps on the NODE rather than on the view.
 *
 * **`View.setTooltipText` was tried first and does not do this.** It is one line, needs no class,
 * and TalkBack does speak a tooltip -- so it looked like the cheap correct answer. Measured on
 * 2026-09-16 with `adb shell uiautomator dump`: the node's `hint` attribute came back EMPTY on a
 * button carrying `.accessibilityHint("Removes the file permanently")`. A tooltip is a tooltip;
 * `AccessibilityNodeInfo.hintText` is a different field, and only a delegate can reach it.
 *
 * The delegate holds data and nothing else -- no callback into Swift, no listener. Two strings and
 * an override that copies them onto the node. That matters for what it rules out: there is no
 * lifetime question, no thread question, and nothing to leak.
 *
 * `stateDescription` rides along rather than staying on `View.setStateDescription`: with one place
 * for both, a view cannot end up with its hint on the node and its value on the view.
 *
 * 承載 Android 放在**節點**上、而非放在 view 上的那些無障礙屬性。
 *
 * **先試過 `View.setTooltipText`,而它做不到這件事。** 它只有一行、不需要任何類別,而且 TalkBack 確實
 * 會唸出 tooltip——所以它看起來像是既便宜又正確的答案。2026-09-16 以 `adb shell uiautomator dump`
 * 量測:一顆帶著 `.accessibilityHint("Removes the file permanently")` 的按鈕,其節點的 `hint` 屬性回報
 * 為**空**。tooltip 就是 tooltip;`AccessibilityNodeInfo.hintText` 是另一個欄位,而只有 delegate 能
 * 抵達它。
 *
 * 這個 delegate 只持有資料,別的都不做——沒有回呼進 Swift、沒有 listener。兩個字串,加上一個把它們
 * 複製到節點上的 override。這一點的重要性在於它排除了什麼:沒有生命週期問題、沒有執行緒問題,也沒有
 * 任何東西會洩漏。
 *
 * `stateDescription` 搭這班車,而不是留在 `View.setStateDescription` 上:兩者放在同一個地方,一個 view
 * 就不會落得「提示在節點上、值在 view 上」。
 */
class SwiftAccessibilityDelegate : View.AccessibilityDelegate() {
    private var hint: String? = null
    private var stateDescription: String? = null

    // Set and clear as separate methods, rather than one taking a nullable string.
    //
    // swift-java maps a Kotlin `String?` parameter to a non-optional Swift `String`, so a single
    // setter could only express "no hint" as `""` -- and an empty hint is a legitimate request
    // that means something else: a node a screen reader announces as having none, as opposed to
    // one the platform may still derive a hint for. Two methods keep the two answers apart.
    //
    // 「設定」與「清除」寫成兩個方法,而不是一個接受 nullable 字串的方法。
    //
    // swift-java 會把 Kotlin 的 `String?` 參數映射成 Swift 的非 optional `String`,因此單一個 setter
    // 只能用 `""` 來表達「沒有提示」——而「空提示」是一個正當的要求,而且意思不同:那是一個「螢幕
    // 閱讀器會宣告為沒有提示」的節點,相對於「平台仍可能為它推導出一個提示」的節點。兩個方法讓這兩個
    // 答案不會混為一談。
    fun setHintText(value: String) { hint = value }

    fun clearHintText() { hint = null }

    fun setStateDescriptionText(value: String) { stateDescription = value }

    fun clearStateDescriptionText() { stateDescription = null }

    // The identifier `.accessibilityIdentifier(_:)` sets, as the node's view id resource
    // name: the `resource-id` uiautomator and Espresso find a node by. Not spoken.
    // `.accessibilityIdentifier(_:)` 設定的識別碼，作為節點的 view id resource name:uiautomator 與 Espresso
    // 用來找節點的 `resource-id`。不會被唸出。
    private var viewIdResource: String? = null

    fun setViewIdResourceText(value: String) { viewIdResource = value }

    fun clearViewIdResourceText() { viewIdResource = null }

    /** Set for the host of a view with accessibility modifiers. 為帶有無障礙 modifier 的 view 的 host 設定。 */
    var element: AccessibilityElement? = null
        private set

    /** The rotor this view is an entry of, once an action led here: that of `rotor`'s element, which each commit replaces. 動作抵達此處之後，此 view 所屬的 rotor:即 `rotor` 的元素的，該元素每次 commit 都會更換。 */
    class RotorStop(private val rotor: WeakReference<SwiftAccessibilityDelegate>, val entry: Int) {
        val element get() = rotor.get()?.element
    }

    var rotorStop: RotorStop? = null
        get() = field.takeIf { element?.hasRotors != true }

    fun moveToRotorEntry(target: View, entry: Int): Boolean =
        element?.moveTo(target, RotorStop(WeakReference(this), entry)) == true

    private var silenced: List<View> = emptyList()
    private var watchesAttachment = false

    /** One call for all of it: seven JNI calls a commit would be seven for every element on screen. 一次呼叫全部設定，避免每個元素每次 commit 都有七次 JNI。 */
    fun setElement(
        host: View,
        added: Int,
        removed: Int,
        level: Int,
        behavior: Int,
        adjustable: Boolean,
        kinds: IntArray,
        names: Array<String>,
        rotors: Array<String>,
        callback: SwiftCallback,
    ) {
        val element = AccessibilityElement(added, removed, level, behavior, adjustable, kinds, names, rotors, callback)
        this.element = element
        element.updateChildren(host)
        if (element.isModal && !watchesAttachment) {
            watchesAttachment = true
            host.addOnAttachStateChangeListener(object : View.OnAttachStateChangeListener {
                override fun onViewAttachedToWindow(view: View) { view.post { silenceOthers(view) } }

                override fun onViewDetachedFromWindow(view: View) = restoreOthers()
            })
        }
        silenceOthers(host)
    }

    /**
     * While a modal element is on screen, the rest of its window is out of the tree. Android's own modals are windows of
     * their own, so there is no property for one inside a window.
     * modal 元素在畫面上時，同一視窗的其他部分離開樹。Android 自己的 modal 都是獨立視窗，因此沒有「視窗內的 modal」這個屬性。
     */
    private fun silenceOthers(host: View) {
        val others = mutableListOf<View>()
        if (element?.isModal == true && host.isAttachedToWindow) {
            var view = host
            while (true) {
                val parent = view.parent as? android.view.ViewGroup ?: break
                for (index in 0 until parent.childCount) {
                    val sibling = parent.getChildAt(index)
                    if (sibling !== view) others.add(sibling)
                }
                view = parent
            }
        }
        if (others == silenced) return
        for (view in others) AccessibilityHiding.addModal(view, 1)
        restoreOthers()
        silenced = others
    }

    private fun restoreOthers() {
        for (view in silenced) AccessibilityHiding.addModal(view, -1)
        silenced = emptyList()
    }

    override fun onInitializeAccessibilityNodeInfo(host: View, info: AccessibilityNodeInfo) {
        super.onInitializeAccessibilityNodeInfo(host, info)
        hint?.let { info.hintText = it }
        stateDescription?.let { info.stateDescription = it }
        element?.describe(host, info)
        rotorStop?.element?.describeRotors(info)
        viewIdResource?.let { info.viewIdResourceName = it }
    }

    override fun performAccessibilityAction(host: View, action: Int, args: android.os.Bundle?): Boolean =
        element?.perform(host, action, args) == true ||
            rotorStop?.let { it.element?.runRotorAction(action, it.entry) } == true ||
            super.performAccessibilityAction(host, action, args)
}
