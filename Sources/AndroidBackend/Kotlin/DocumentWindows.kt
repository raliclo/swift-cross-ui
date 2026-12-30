package dev.swiftcrossui.androidbackend

import android.app.Activity
import android.app.Application
import android.os.Bundle
import android.util.Log
import androidx.activity.OnBackPressedCallback
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner

/**
 * `BackendFeatures.DocumentWindows` on Android (AndroidBackend+Documents.swift).
 *
 * Back on a window after the first finishes its activity, so a callback below every other asks
 * Swift first. Swift calls letThrough() from inside it when the window may close; otherwise it asks
 * the user and closes the window itself. The callback is added before those of WindowBehaviors.kt
 * and BackNavigation.kt, and the dispatcher runs the one added last: a NavigationStack pops, and a
 * window that is not closable refuses, before anything is asked.
 *
 * The suspension action runs when the last started activity of the app has stopped, which is the
 * last moment Android promises before it may end the process.
 *
 * Android 上的 `BackendFeatures.DocumentWindows`(AndroidBackend+Documents.swift)。
 *
 * 在第一個之後的視窗上按返回會結束它的 activity,因此由一個位於所有其他 callback 之下的 callback 先詢問 Swift。視窗可以關閉時,Swift 在其中呼叫
 * letThrough();否則它會詢問使用者並自行關閉視窗。這個 callback 比 WindowBehaviors.kt 與 BackNavigation.kt 的更早加入，而 dispatcher 執行最後加入的那個：
 * 因此 NavigationStack 會先彈出、不可關閉的視窗會先拒絕，然後才輪到詢問。
 *
 * suspension 動作在 app 最後一個已啟動的 activity 停止時執行，那是 Android 可能結束行程之前所保證的最後時刻。
 */
object ScuiDocumentWindows {
    private const val TAG = "SCUI-DocumentWindows"

    private val closeRequests = HashMap<String, SwiftAction>()
    private var mayClose = false
    private var suspension: SwiftAction? = null
    private val started = HashSet<Activity>()
    private var isObserving = false

    /** Set before the window's activity starts. 在視窗的 activity 啟動之前設定。 */
    @JvmStatic
    fun setCloseRequest(token: String, action: SwiftAction?) {
        if (action != null) closeRequests[token] = action else closeRequests.remove(token)
    }

    /** Called by Swift from inside a close request: the window may close. 由 Swift 在關閉詢問中呼叫：視窗可以關閉。 */
    @JvmStatic
    fun letThrough() {
        mayClose = true
    }

    fun activityCreated(activity: ScuiWindowActivity, token: String) {
        if (token !in closeRequests) return
        activity.onBackPressedDispatcher.addCallback(
            activity,
            object : OnBackPressedCallback(true) {
                override fun handleOnBackPressed() {
                    val request = closeRequests[token]
                    mayClose = request == null
                    request?.call()
                    if (!mayClose) {
                        Log.i(TAG, "Back asks before closing a document")
                        return
                    }
                    isEnabled = false
                    activity.window.decorView.post { activity.onBackPressedDispatcher.onBackPressed() }
                }
            },
        )
    }

    fun windowClosed(token: String) {
        closeRequests.remove(token)
    }

    @JvmStatic
    fun setSuspension(activity: Activity, action: SwiftAction?) {
        suspension = action
        if (isObserving) return
        isObserving = true
        val state = (activity as? LifecycleOwner)?.lifecycle?.currentState
        if (state?.isAtLeast(Lifecycle.State.STARTED) == true) started.add(activity)
        activity.application.registerActivityLifecycleCallbacks(
            object : Application.ActivityLifecycleCallbacks {
                override fun onActivityStarted(activity: Activity) {
                    started.add(activity)
                }

                override fun onActivityStopped(activity: Activity) {
                    started.remove(activity)
                    // A rotation stops the activity too, and starts another at once.
                    // 旋轉也會停止 activity,並立刻啟動另一個。
                    if (started.isEmpty() && !activity.isChangingConfigurations) suspension?.call()
                }

                override fun onActivityCreated(activity: Activity, state: Bundle?) {}

                override fun onActivityResumed(activity: Activity) {}

                override fun onActivityPaused(activity: Activity) {}

                override fun onActivitySaveInstanceState(activity: Activity, state: Bundle) {}

                override fun onActivityDestroyed(activity: Activity) {
                    started.remove(activity)
                }
            }
        )
    }
}
