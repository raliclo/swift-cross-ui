package dev.swiftcrossui.androidbackend

import android.os.Bundle
import android.content.Intent
import android.util.Log
import android.view.View
import android.view.ViewGroup
import androidx.appcompat.app.AppCompatActivity

// A SwiftCrossUI window after the first, as an activity of its own.
//
// Android's unit of a window is an activity: on a phone each one is a task of
// its own in Recents, on a tablet or foldable it can sit beside the first in
// split screen (FLAG_ACTIVITY_LAUNCH_ADJACENT), and on a desktop-mode device it
// is a separate resizable window. AndroidBackend builds the window's content
// in Swift, leaves it in ScuiWindows under a token, and starts this activity
// with that token; the activity takes the content as its own.
//
// 第一個之後的 SwiftCrossUI 視窗，以獨立的 activity 呈現。Android 的「視窗」單位就是 activity:在手機上每個都是
// 「最近使用」裡的一個獨立工作，在平板或折疊機上可在分割畫面中與第一個並排(FLAG_ACTIVITY_LAUNCH_ADJACENT),在桌面
// 模式的裝置上則是可縮放的獨立視窗。AndroidBackend 在 Swift 中建好視窗內容，以 token 放進 ScuiWindows,再帶著
// 該 token 啟動此 activity;activity 把內容據為己有。
open class ScuiWindowActivity : ScuiActivity() {
    private var token: String? = null
    private var replacingTask = false
    private var contentView: View? = null
    private val sizeListener = View.OnLayoutChangeListener { _, left, top, right, bottom, oldLeft, oldTop, oldRight, oldBottom ->
        if (right - left != oldRight - oldLeft || bottom - top != oldBottom - oldTop) {
            token?.let { ScuiWindows.onResized[it]?.call() }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val token = intent.getStringExtra(EXTRA_TOKEN)
        val content = token?.let { ScuiWindows.contents[it] }
        if (token == null || content == null) {
            // Recreated by the system after the process died: the Swift side
            // that owned this window is gone, so there is nothing to show.
            // 行程結束後被系統重建：擁有此視窗的 Swift 端已不在，沒有東西可顯示。
            finish()
            return
        }
        this.token = token
        val previous = ScuiWindows.activities[token]
        previous?.detachSizeListener()
        (content.parent as? ViewGroup)?.removeView(content)
        setContentView(content)
        contentView = content
        ScuiWindows.activities[token] = this
        // First, so that it is asked last (DocumentWindows.kt). 最先加入，因此最後才被詢問(DocumentWindows.kt)。
        ScuiDocumentWindows.activityCreated(this, token)
        // Closable, minimizable and resizable, set before the activity existed (WindowBehaviors.kt).
        // 在 activity 存在之前就設定的 closable、minimizable 與 resizable(WindowBehaviors.kt)。
        ScuiWindowBehaviors.activityCreated(this, token)
        // The Back handler, set before the activity existed (BackNavigation.kt).
        // 在 activity 存在之前就設定的返回 handler(BackNavigation.kt)。
        ScuiBackNavigation.activityCreated(this, token)
        // The window's size is whatever this activity is given -- full screen,
        // half of a split, a free-form window -- and changes with it, so Swift
        // hears about every new size rather than computing one up front.
        // 視窗尺寸就是此 activity 被分配到的大小——全螢幕、分割的一半、自由視窗——並隨之改變，所以 Swift 會聽到每個
        // 新尺寸，而不是事先算一個。
        content.addOnLayoutChangeListener(sizeListener)
        ScuiWindows.titles[token]?.let { AndroidBackendHelpers().setWindowTitle(this, it) }
        ScuiWindowIcons.byToken[token]?.let { AndroidBackendHelpers().setWindowIcon(this, it) }
        if (previous?.replacingTask == true) {
            previous.finishAndRemoveTask()
            ScuiWindows.onResized[token]?.call()
        }
    }

    private fun detachSizeListener() {
        contentView?.removeOnLayoutChangeListener(sizeListener)
        contentView = null
    }

    /** A task inherits its root's resizability. / task 繼承根 Activity 的可縮放性。 */
    internal fun replaceWithResizableTask() {
        val token = token ?: return
        if (replacingTask || isFinishing || ScuiWindows.activities[token] !== this) return
        replacingTask = true
        try {
            startActivity(
                Intent(this, ScuiWindowActivity::class.java)
                    .putExtra(EXTRA_TOKEN, token)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_DOCUMENT or Intent.FLAG_ACTIVITY_MULTIPLE_TASK)
            )
        } catch (error: RuntimeException) {
            replacingTask = false
            Log.w("SCUI-WindowBehaviors", "Could not replace the fixed-size task", error)
        }
    }

    override fun onDestroy() {
        val token = token
        detachSizeListener()
        val currentActivity = token?.let { ScuiWindows.activities[it] }
        if (token != null && ScuiWindows.activities[token] === this) {
            ScuiWindows.activities.remove(token)
        }
        if (token != null && isFinishing && currentActivity === this) {
            ScuiWindows.contents.remove(token)
            ScuiWindows.titles.remove(token)
            ScuiWindows.onResized.remove(token)
            ScuiWindowBehaviors.windowClosed(this, token)
            ScuiBackNavigation.windowClosed(this, token)
            ScuiDocumentWindows.windowClosed(token)
            ScuiWindows.onClosed.remove(token)?.call()
        }
        super.onDestroy()
    }

    companion object {
        const val EXTRA_TOKEN = "scui_window_token"
    }
}

/** The windows after the first, by token. 第一個之後的視窗，以 token 為鍵。 */
object ScuiWindows {
    val contents = HashMap<String, View>()
    val titles = HashMap<String, String>()
    val activities = HashMap<String, ScuiWindowActivity>()
    val onClosed = HashMap<String, SwiftAction>()
    val onResized = HashMap<String, SwiftAction>()
}
