package dev.swiftcrossui.androidbackend

import android.view.View
import android.view.ViewGroup
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityNodeInfo.AccessibilityAction
import android.widget.EditText
import android.widget.ImageView
import android.widget.TextView
import java.util.WeakHashMap

/**
 * Who takes a view out of the accessibility tree. `importantForAccessibility` is one flag with three writers:
 * `accessibilityHidden(_:)`, an element that stands for what is inside it, and a modal element beside it. Each may
 * change its mind without the others, so each is kept and the flag is what they add up to.
 *
 * 誰把一個 view 移出無障礙樹。`importantForAccessibility` 只有一個旗標，卻有三個寫入者：`accessibilityHidden(_:)`、代表其內容的元素，以及旁邊的
 * modal 元素。各自可能在其他兩者不知情時改變，因此分別保存，旗標則是三者的總和。
 */
object AccessibilityHiding {
    private val app = WeakHashMap<View, Boolean>()
    private val element = WeakHashMap<View, Boolean>()
    private val modal = WeakHashMap<View, Int>()

    fun isHiddenByApp(view: View) = app.containsKey(view)

    @JvmStatic
    fun setByApp(view: View, hidden: Boolean) {
        if (hidden) app[view] = true else app.remove(view)
        apply(view)
    }

    fun setByElement(view: View, hidden: Boolean) {
        if (hidden) element[view] = true else element.remove(view)
        apply(view)
    }

    fun addModal(view: View, change: Int) {
        val count = (modal[view] ?: 0) + change
        if (count > 0) modal[view] = count else modal.remove(view)
        apply(view)
    }

    private fun apply(view: View) {
        val hidden = app.containsKey(view) || element.containsKey(view) || modal.containsKey(view)
        val flag =
            if (hidden) View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
            else View.IMPORTANT_FOR_ACCESSIBILITY_AUTO
        if (view.importantForAccessibility != flag) view.importantForAccessibility = flag
    }
}

/**
 * The element of a view with accessibility modifiers, held by the `SwiftAccessibilityDelegate` of its host. TalkBack asks
 * for a node each time it lands there, and what the app did not say is read from the views inside at that moment.
 *
 * Android has no field for these, each checked in the SDK 36 `AccessibilityNodeInfo` reference: a heading's level (it is
 * in the role description), `playsSound`, `startsMediaSession`, `allowsDirectInteraction`, `causesPageTurn`,
 * `isSummaryElement`, and app-made rotors (TalkBack's reading controls are a fixed list), which are actions here.
 *
 * 帶有無障礙 modifier 的 view 的元素，由其 host 的 `SwiftAccessibilityDelegate` 持有。TalkBack 每次停留時都會要求一個 node,app 沒有說明的部分就在那一刻從
 * 內部的 view 讀出。Android 對以下各項沒有欄位(逐一查過 SDK 36 的 `AccessibilityNodeInfo` 參考文件):標題層級(寫在角色說明裡)、`playsSound`、
 * `startsMediaSession`、`allowsDirectInteraction`、`causesPageTurn`、`isSummaryElement`,以及 app 自訂的 rotor(TalkBack 的閱讀控制是固定清單),在此以動作呈現。
 */
class AccessibilityElement(
    private val added: Int,
    private val removed: Int,
    private val level: Int,
    private val behavior: Int,
    private val adjustable: Boolean,
    private val kinds: IntArray,
    private val names: Array<String>,
    private val rotors: Array<String>,
    private val callback: SwiftCallback,
) {
    private class Item(val view: View, val info: AccessibilityNodeInfo) {
        val isButton get() = info.className?.toString() == BUTTON
        val label: CharSequence? get() = info.contentDescription ?: info.text ?: joinedText(view)
    }

    private fun collect(view: View, into: MutableList<Item>) {
        if (view.visibility != View.VISIBLE || AccessibilityHiding.isHiddenByApp(view)) return
        val delegate = view.accessibilityDelegate as? SwiftAccessibilityDelegate
        val element = delegate?.element
        val stops =
            if (element != null) !element.keepsChildren(view)
            else !view.contentDescription.isNullOrEmpty() || view.isClickable || view !is ViewGroup
        if (stops) {
            val info = view.createAccessibilityNodeInfo()
            val item = Item(view, info)
            val silent = view !is ImageView && item.label.isNullOrEmpty() && !view.isClickable && element == null
            if (!silent) into.add(item)
            return
        }
        for (index in 0 until (view as ViewGroup).childCount) collect(view.getChildAt(index), into)
    }

    private fun items(host: View): List<Item> {
        val found = mutableListOf<Item>()
        if (behavior == IGNORE || behavior == CONTAIN) return found
        for (index in 0 until (host as ViewGroup).childCount) collect(host.getChildAt(index), found)
        return found
    }

    fun keepsChildren(host: View): Boolean = keepsChildren(items(host))

    private fun keepsChildren(items: List<Item>) =
        if (behavior == UNSAID) items.size > 1 else behavior == CONTAIN

    /** Keeps the views inside in the tree or out of it. 讓內部的 view 留在樹上或離開樹。 */
    fun updateChildren(host: View) {
        val keeps = keepsChildren(host)
        for (index in 0 until (host as ViewGroup).childCount) {
            AccessibilityHiding.setByElement(host.getChildAt(index), !keeps)
        }
    }

    private fun traits(sole: Item?, buttons: List<Item>): Int {
        var traits = added
        if (buttons.isNotEmpty() || sole?.isButton == true) traits = traits or IS_BUTTON
        if (kinds.contains(DEFAULT) && traits and ROLES == 0) traits = traits or IS_BUTTON
        return traits and removed.inv()
    }

    val isModal get() = added and removed.inv() and IS_MODAL != 0

    fun describe(host: View, info: AccessibilityNodeInfo) {
        updateChildren(host)
        val items = items(host)
        val keeps = keepsChildren(items)
        val sole = items.singleOrNull()
        val buttons = if (keeps || items.size < 2) emptyList() else items.filter { it.isButton }
        val traits = traits(sole, buttons)
        fun has(trait: Int) = traits and trait != 0

        if (sole != null) {
            val inner = sole.info
            info.className = if (inner.className?.toString() == BUTTON && !has(IS_BUTTON)) VIEW else inner.className
            info.isEnabled = inner.isEnabled
            info.isCheckable = inner.isCheckable
            info.isChecked = inner.isChecked
            info.rangeInfo = inner.rangeInfo
            info.isPassword = inner.isPassword
            if (info.hintText == null) info.hintText = inner.hintText
            if (info.stateDescription == null) info.stateDescription = inner.stateDescription
            for (action in inner.actionList) if (action.id in FORWARDED) info.addAction(action)
            info.isClickable = inner.isClickable
        } else {
            info.className = if (keeps) GROUP else VIEW
        }
        if (host.contentDescription.isNullOrEmpty() && !keeps) {
            val others = buttons.drop(1)
            val label = items.filter { it !in others }.mapNotNull { it.label }.filter { it.isNotEmpty() }
            if (label.isNotEmpty()) info.contentDescription = label.joinToString(", ")
        }

        when {
            has(IS_SEARCH_FIELD) -> info.className = EditText::class.java.name
            has(IS_TOGGLE) -> {
                info.className = "android.widget.Switch"
                info.isCheckable = true
                info.isChecked = has(IS_SELECTED)
            }
            has(IS_TAB_BAR) -> info.className = "android.widget.TabWidget"
            has(IS_LINK) -> setRoleDescription(info, "link")
            has(IS_BUTTON) -> info.className = BUTTON
            has(IS_IMAGE) -> info.className = ImageView::class.java.name
            adjustable -> info.className = "android.widget.SeekBar"
        }
        if (has(IS_HEADER)) {
            info.isHeading = true
            if (level > 0) setRoleDescription(info, "heading $level")
        }
        if (has(IS_KEYBOARD_KEY)) info.isTextEntryKey = true
        if (has(IS_SELECTED)) info.isSelected = true
        if (has(UPDATES_FREQUENTLY)) info.liveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        if (has(IS_MODAL)) info.paneTitle = info.contentDescription ?: ""

        for (index in kinds.indices) {
            when (kinds[index]) {
                DEFAULT -> info.addAction(AccessibilityAction.ACTION_CLICK)
                ESCAPE -> {
                    info.isDismissable = true
                    info.addAction(AccessibilityAction.ACTION_DISMISS)
                }
                SHOW_MENU -> {
                    info.isLongClickable = true
                    info.addAction(AccessibilityAction(AccessibilityNodeInfo.ACTION_LONG_CLICK, names[index]))
                }
                else -> info.addAction(AccessibilityAction(FIRST_ACTION + index, names[index]))
            }
        }
        if (kinds.contains(DEFAULT) || buttons.isNotEmpty()) {
            info.isClickable = true
            info.addAction(AccessibilityAction.ACTION_CLICK)
        }
        for ((index, button) in buttons.withIndex()) {
            info.addAction(AccessibilityAction(FIRST_BUTTON + index, button.label ?: ""))
        }
        describeRotors(info)
        if (adjustable) {
            info.isScrollable = true
            info.addAction(AccessibilityAction.ACTION_SCROLL_FORWARD)
            info.addAction(AccessibilityAction.ACTION_SCROLL_BACKWARD)
        }
        info.isScreenReaderFocusable = !keeps || kinds.isNotEmpty() || adjustable || traits != 0 || rotors.isNotEmpty()
    }

    private fun run(kind: Int): Boolean {
        val index = kinds.lastIndexOf(kind)
        if (index < 0) return false
        send(index)
        return true
    }

    private fun send(index: Int) {
        callback.invoke(SwiftCallback.ACCESSIBILITY_ACTION, arrayOf<Any?>(index))
    }

    // Rotors: two actions each, "Flagged: next" and "Flagged: previous". Swift finds the entry, and `moveTo` takes the
    // accessibility focus there, which is TalkBack's place in the window. The entry offers the actions as well, since TalkBack
    // lists those of the view it is on. / rotor:每個 rotor 兩個動作,「Flagged: next」與「Flagged: previous」。由 Swift 找出那一站,`moveTo` 把無障礙焦點帶到那裡，也就是 TalkBack 在視窗中的位置。
    // 該站也提供這些動作，因為 TalkBack 列出的是它所在 view 的動作。

    val hasRotors get() = rotors.isNotEmpty()

    fun describeRotors(info: AccessibilityNodeInfo) {
        for ((index, name) in rotors.withIndex()) info.addAction(AccessibilityAction(FIRST_ROTOR + index, name))
    }

    /** `entry` is where the action was run, if on an entry. False when it leads nowhere. `entry` 為動作執行所在的站(若在某一站上)。沒有下一站時回傳 false。 */
    fun runRotorAction(action: Int, entry: Int?): Boolean {
        if (action !in FIRST_ROTOR until FIRST_ROTOR + rotors.size) return false
        return callback.invoke(
            SwiftCallback.ACCESSIBILITY_ACTION, arrayOf<Any?>(ROTOR + action - FIRST_ROTOR, entry ?: -1)
        ) == true
    }

    fun moveTo(target: View, entry: SwiftAccessibilityDelegate.RotorStop): Boolean {
        val found = mutableListOf<Item>()
        collect(target, found)
        val stop = found.firstOrNull()?.view ?: return false
        val delegate = stop.accessibilityDelegate as? SwiftAccessibilityDelegate
            ?: SwiftAccessibilityDelegate().takeIf { stop.accessibilityDelegate == null }?.also { stop.accessibilityDelegate = it }
        delegate?.rotorStop = entry
        // Refused while no service explores by touch; a switch or a keyboard goes by the input focus.
        // 沒有以觸控探索的服務時會被拒絕；開關控制與鍵盤依輸入焦點移動。
        if (!stop.performAccessibilityAction(AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS, null)) stop.requestFocus()
        return true
    }

    fun perform(host: View, action: Int, arguments: android.os.Bundle?): Boolean {
        val items = items(host)
        val sole = items.singleOrNull()?.view
        val buttons = if (keepsChildren(items) || items.size < 2) emptyList() else items.filter { it.isButton }
        when (action) {
            AccessibilityNodeInfo.ACTION_CLICK ->
                return run(DEFAULT) || (sole ?: buttons.firstOrNull()?.view)?.performAccessibilityAction(action, arguments) == true
            AccessibilityNodeInfo.ACTION_DISMISS -> if (run(ESCAPE)) return true
            AccessibilityNodeInfo.ACTION_LONG_CLICK -> if (run(SHOW_MENU)) return true
            AccessibilityNodeInfo.ACTION_SCROLL_FORWARD -> if (adjustable) { send(INCREMENT); return true }
            AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD -> if (adjustable) { send(DECREMENT); return true }
            in FIRST_BUTTON until FIRST_BUTTON + buttons.size ->
                return buttons[action - FIRST_BUTTON].view
                    .performAccessibilityAction(AccessibilityNodeInfo.ACTION_CLICK, null)
            in FIRST_ACTION until FIRST_ACTION + kinds.size -> { send(action - FIRST_ACTION); return true }
            in FIRST_ROTOR until FIRST_ROTOR + rotors.size -> return runRotorAction(action, null)
        }
        return action in FORWARDED && sole?.performAccessibilityAction(action, arguments) == true
    }

    private companion object {
        const val BUTTON = "android.widget.Button"
        const val VIEW = "android.view.View"
        const val GROUP = "android.view.ViewGroup"

        // `behavior`; the values are AndroidBackend+AccessibilityElements.swift's, as are `kinds` and the two indices.
        // `behavior`;數值與 AndroidBackend+AccessibilityElements.swift 相同，`kinds` 與那兩個索引亦然。
        const val UNSAID = -1
        const val IGNORE = 0
        const val CONTAIN = 2
        const val DEFAULT = 1
        const val ESCAPE = 2
        const val SHOW_MENU = 3
        const val INCREMENT = -1
        const val DECREMENT = -2
        const val ROTOR = 1 shl 16

        // An action id of the app's own has something in its top byte. app 自己的動作編號，最高位元組不為零。
        const val FIRST_ACTION = 0x7E000000
        const val FIRST_BUTTON = 0x7E010000
        const val FIRST_ROTOR = 0x7E020000

        val FORWARDED = setOf(
            AccessibilityNodeInfo.ACTION_CLICK,
            AccessibilityNodeInfo.ACTION_LONG_CLICK,
            AccessibilityNodeInfo.ACTION_SCROLL_FORWARD,
            AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD,
            AccessibilityNodeInfo.ACTION_SET_TEXT,
            AccessibilityNodeInfo.ACTION_SET_SELECTION,
            AccessibilityAction.ACTION_SET_PROGRESS.id,
        )

        // AccessibilityTraits.rawValue
        const val IS_BUTTON = 1 shl 0
        const val IS_HEADER = 1 shl 1
        const val IS_SELECTED = 1 shl 2
        const val IS_LINK = 1 shl 3
        const val IS_SEARCH_FIELD = 1 shl 4
        const val IS_IMAGE = 1 shl 5
        const val IS_KEYBOARD_KEY = 1 shl 7
        const val UPDATES_FREQUENTLY = 1 shl 10
        const val IS_MODAL = 1 shl 14
        const val IS_TOGGLE = 1 shl 15
        const val IS_TAB_BAR = 1 shl 16

        const val ROLES =
            IS_HEADER or IS_LINK or IS_SEARCH_FIELD or IS_IMAGE or IS_KEYBOARD_KEY or IS_TOGGLE or IS_TAB_BAR

        /** Where AndroidX keeps it; TalkBack reads it from there. AndroidX 存放的位置,TalkBack 由此讀取。 */
        fun setRoleDescription(info: AccessibilityNodeInfo, text: String) {
            info.extras.putCharSequence("AccessibilityNodeInfo.roleDescription", text)
        }

        fun joinedText(view: View): CharSequence? {
            if (view is TextView) return view.text
            if (view !is ViewGroup) return null
            val texts = (0 until view.childCount).mapNotNull { joinedText(view.getChildAt(it)) }.filter { it.isNotEmpty() }
            return if (texts.isEmpty()) null else texts.joinToString(" ")
        }
    }
}
