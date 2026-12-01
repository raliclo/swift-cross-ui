package dev.swiftcrossui.androidbackend

import android.app.Activity
import androidx.activity.OnBackPressedDispatcherOwner
import androidx.activity.findViewTreeOnBackPressedDispatcherOwner
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.inspector.WindowInspector
import java.util.WeakHashMap
import java.lang.ref.WeakReference

/**
 * The windows this app puts in front of its activity -- sheets and popovers --
 * so the in-process synthesiser can reach them.
 *
 * `Activity.dispatchTouchEvent` delivers to the activity's own window only. A
 * sheet is a Dialog and a popover a PopupWindow, each a window of its own, so
 * every synthesised tap aimed at one landed on the activity behind it: P60's
 * "+1" inside its settings sheet was pressed and the count stayed 0 (2026-10-01).
 * Each of them registers its root view here while shown; the synthesiser hands
 * an event to the focused one, translated from activity-window coordinates to
 * that window's own.
 *
 * Menus and Spinner dropdowns are built by the platform and never register
 * here; focused() finds them through WindowInspector instead.
 *
 * 本 app 放在 activity 前方的視窗——sheet 與 popover——好讓行程內的 synthesiser 碰得到它們。
 * `Activity.dispatchTouchEvent` 只投遞到 activity 自己的視窗。sheet 是一個 Dialog、popover 是一個
 * PopupWindow,各自都是獨立的視窗，因此每一次瞄準它們的合成點擊都落在後方的 activity 上:P60 設定
 * sheet 裡的「+1」被按了，count 仍是 0(2026-10-01)。它們在顯示期間把根 view 登記在這裡;synthesiser
 * 把事件交給有焦點的那一個，並把座標從 activity 視窗換算到該視窗自己的座標。選單與 Spinner 下拉由
 * 平台建立，不經過這裡登記，由 focused() 以 WindowInspector 找到。
 */
object FrontWindows {
    private val roots = ArrayList<WeakReference<View>>()
    // The OnBackPressedDispatcher behind each front window that has one, for
    // dispatchBack: a BottomSheetDialog sets no view-tree owner on its decor, so
    // the sheet registers its dialog here (2026-12-01). / 每個前景視窗背後的
    // OnBackPressedDispatcher(若有),供 dispatchBack 使用:BottomSheetDialog 不在 decor 上設定
    // view-tree owner,所以 sheet 在此登記它的 dialog(2026-12-01)。
    private val backOwners = WeakHashMap<View, OnBackPressedDispatcherOwner>()

    @JvmStatic
    @JvmOverloads
    fun add(root: View, backOwner: OnBackPressedDispatcherOwner? = null) {
        remove(root)
        roots.add(WeakReference(root))
        if (backOwner != null) backOwners[root] = backOwner
    }

    @JvmStatic
    fun remove(root: View) {
        roots.removeAll { it.get() == null || it.get() === root }
        backOwners.remove(root)
    }

    /**
     * The front window with focus, or null when [activity]'s own window has it.
     *
     * A registered sheet or popover first. Otherwise any window of this process
     * that has focus other than [activity]'s own -- the window the synthesiser
     * dispatches into anyway: a PopupMenu, a Spinner's dropdown, an alert, or
     * another activity such as P60's settings window. The platform builds menus
     * and dropdowns and keeps them private, so they never register;
     * `WindowInspector.getGlobalWindowViews` (API 29, public, no permission) lists
     * every window root of the process, theirs included. Without it the replay
     * could open P92's menu and choose nothing from it ("no shown view has the
     * text Edit", 2026-10-21).
     *
     * Only [activity]'s decor is left out, compared by identity. Two broader rules
     * fail. Walking each root's context up to an Activity never matches, so the
     * target activity's window counts as a front window too, every key goes
     * straight to its decor, AndroidSynthesiser's Control-shortcut offer never
     * runs, and P94's editor reads "changes: 0". Leaving out every window of type
     * TYPE_BASE_APPLICATION loses P60's settings window, an activity of its own
     * ("no shown view has the text +1").
     *
     * 有焦點的前景視窗;[activity] 自己的視窗有焦點時為 null。先找登記過的 sheet 或 popover;否則找本行程中
     * 除了 [activity] 自己(synthesiser 本來就送進去的那個視窗)以外任何有焦點的視窗:PopupMenu、Spinner 的下拉、
     * alert,或另一個 activity,例如 P60 的設定視窗。選單與下拉由平台建立並保持私有，從不登記;
     * `WindowInspector.getGlobalWindowViews`(API 29,公開，不需權限)列出本行程每個視窗的根，包括它們。少了它，
     * 重放能打開 P92 的選單卻選不到任何東西(「no shown view has the text Edit」,2026-10-21)。
     * 只排除 [activity] 的 decor,以同一物件比較。兩種較寬的規則都不行。沿每個根的 context 找到 Activity 從不會比對成功,
     * 於是目標 activity 的視窗也被當成前景視窗，按鍵全部直接送進它的 decor,AndroidSynthesiser 補送 Control 快捷鍵的
     * 那一步不會執行,P94 的編輯器讀作「changes: 0」。排除所有 TYPE_BASE_APPLICATION 視窗，則會失去 P60 的設定視窗
     * ——它本身是個 activity(「no shown view has the text +1」)。
     */
    @JvmStatic
    fun focused(activity: Activity?): View? {
        roots.mapNotNull { it.get() }
            .lastOrNull { it.isAttachedToWindow && it.hasWindowFocus() }
            ?.let { return it }
        val own = activity?.window?.decorView
        return WindowInspector.getGlobalWindowViews().lastOrNull {
            it.isAttachedToWindow && it.hasWindowFocus() && it !== own
        }
    }

    /**
     * Delivers [event], given in the activity window's coordinates, to the
     * focused front window. Returns false when there is none.
     */
    @JvmStatic
    fun dispatch(activity: Activity, event: MotionEvent): Boolean {
        val root = focused(activity) ?: return false
        val decor = activity.window?.decorView ?: return false
        val activityOrigin = IntArray(2)
        val rootOrigin = IntArray(2)
        decor.getLocationOnScreen(activityOrigin)
        root.getLocationOnScreen(rootOrigin)
        val copy = MotionEvent.obtain(event)
        copy.offsetLocation(
            (activityOrigin[0] - rootOrigin[0]).toFloat(),
            (activityOrigin[1] - rootOrigin[1]).toFloat(),
        )
        root.dispatchTouchEvent(copy)
        copy.recycle()
        return true
    }

    /**
     * Delivers a key to the focused front window, as a keyboard does: Escape
     * or Back then reaches the sheet's dialog, which cancels it. Returns false
     * when [activity]'s own window has focus. Without it every key went to
     * the activity and Escape left P49's sheet open (2026-10-20).
     */
    @JvmStatic
    fun dispatchKey(activity: Activity, event: KeyEvent): Boolean {
        val root = focused(activity) ?: return false
        root.dispatchKeyEvent(event)
        return true
    }

    /**
     * Delivers a synthesised Back to the OnBackPressedDispatcher of the focused
     * window -- the front sheet's ComponentDialog, else the activity -- on the key's
     * release, which is where the system's Back lands. Returns false when that
     * window has no dispatcher (a platform menu or dropdown), so the caller posts
     * the key as before and the window closes itself.
     *
     * Since targetSdk 36 the app opts into predictive back: ViewRootImpl hands Back
     * to the window's OnBackInvokedCallback before any view sees the key, and
     * Activity.onKeyUp and Dialog.onKeyUp no longer call onBackPressed. A
     * KEYCODE_BACK posted through dispatchKeyEvent then did nothing: P114's
     * native-back and sheet-back stayed where they were (CI 46549143072,
     * 2026-12-01), while a real Back from `adb shell input keyevent` and the edge
     * swipe still popped (test_support/p114_back_android.zsh). androidx registers
     * that OnBackInvokedCallback to forward to this dispatcher, so calling it is
     * the same path a person's Back takes; with no enabled callback the
     * dispatcher falls back to the activity's or dialog's own Back (leave the app,
     * cancel a dismissable sheet), as the system does.
     *
     * 把合成的返回交給有焦點視窗的 OnBackPressedDispatcher——前景 sheet 的 ComponentDialog,否則是 activity——
     * 在按鍵放開時，也就是系統返回落下的地方。該視窗沒有 dispatcher(平台的選單或下拉)時回傳 false,呼叫端照舊投遞
     * 按鍵，由視窗自己關閉。自 targetSdk 36 起 app 採用 predictive back:ViewRootImpl 在任何 view 看到按鍵前就把返回
     * 交給視窗的 OnBackInvokedCallback,Activity.onKeyUp 與 Dialog.onKeyUp 不再呼叫 onBackPressed。經
     * dispatchKeyEvent 投遞的 KEYCODE_BACK 因此什麼也不做:P114 的 native-back 與 sheet-back 停在原處(CI
     * 46549143072,2026-12-01),而 `adb shell input keyevent` 的真返回與邊緣滑動仍會彈出
     * (test_support/p114_back_android.zsh)。androidx 註冊的 OnBackInvokedCallback 正是轉交給這個 dispatcher,
     * 所以呼叫它就是真人返回走的路；沒有啟用的 callback 時,dispatcher 退回 activity 或 dialog 自己的返回
     * (離開 app、取消可關閉的 sheet),與系統相同。
     */
    @JvmStatic
    fun dispatchBack(activity: Activity, event: KeyEvent): Boolean {
        val root = focused(activity) ?: activity.window?.decorView ?: return false
        val owner = backOwners[root]
            ?: root.findViewTreeOnBackPressedDispatcherOwner()
            ?: (activity as? OnBackPressedDispatcherOwner)?.takeIf { root === activity.window?.decorView }
            ?: return false
        if (event.action == KeyEvent.ACTION_UP && !event.isCanceled) {
            owner.onBackPressedDispatcher.onBackPressed()
        }
        return true
    }
}
