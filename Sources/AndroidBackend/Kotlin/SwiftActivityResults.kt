package dev.swiftcrossui.androidbackend

import android.app.Activity
import androidx.activity.ComponentActivity
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.contract.ActivityResultContract
import androidx.activity.result.contract.ActivityResultContracts
import androidx.fragment.app.FragmentActivity
import java.lang.ref.WeakReference

/**
 * One activity-result launcher per contract, registered on the first activity before it starts.
 *
 * `registerForActivityResult` is allowed only before the activity reaches STARTED, so a picker or
 * permission request cannot register its launcher when the user asks for it. Every contract below is
 * registered once, from `AndroidBackend.init`, and a request names its contract by number and
 * carries a [SwiftCallback]; the result arrives as `SwiftCallback.ACTIVITY_RESULT` with the args
 * `[result, contract]`. Inputs and results are the contracts' own types, unconverted: Swift builds
 * the input and reads the result.
 *
 * A request from a window after the first is launched from that window's own registry, once, and
 * unregistered with its result, so the system UI returns to that window (as
 * `AndroidBackendHelpers.launchOnce` did until 2026-12-17).
 *
 * 每個 contract 一個 activity result launcher,在第一個 activity 啟動前註冊。`registerForActivityResult` 只允許在
 * activity 到達 STARTED 之前呼叫，所以選擇器或權限要求無法在使用者提出時才註冊。下方每個 contract 都由
 * `AndroidBackend.init` 註冊一次；要求以編號指定 contract 並帶一個 [SwiftCallback];結果以
 * `SwiftCallback.ACTIVITY_RESULT` 送達，參數為 `[result, contract]`。輸入與結果都是 contract 自己的型別、不做轉換:
 * 由 Swift 建立輸入、讀取結果。第一個之後的視窗提出的要求，從該視窗自己的 registry 啟動一次、拿到結果就註銷，讓系統
 * UI 回到那個視窗(2026-12-17 之前 `AndroidBackendHelpers.launchOnce` 也是這樣做)。
 */
object SwiftActivityResults {
    /** Intent -> ActivityResult. */
    const val START_ACTIVITY = 0
    /** Array<String> of MIME types -> List<Uri>. */
    const val OPEN_DOCUMENTS = 1
    /** Uri? (initial location) -> Uri?. */
    const val OPEN_DOCUMENT_TREE = 2
    /** String (suggested name) -> Uri?. */
    const val CREATE_DOCUMENT = 3
    /** Array<String> of permissions -> Map<String, Boolean>. */
    const val REQUEST_PERMISSIONS = 4
    /** Uri (where to write) -> Boolean. */
    const val TAKE_PICTURE = 5
    /** String (MIME type) -> List<Uri>. */
    const val GET_MULTIPLE_CONTENTS = 6
    /** IntentSenderRequest -> ActivityResult. */
    const val START_INTENT_SENDER = 7
    private const val COUNT = 8

    private fun contract(id: Int): ActivityResultContract<*, *> =
        when (id) {
            START_ACTIVITY -> ActivityResultContracts.StartActivityForResult()
            OPEN_DOCUMENTS -> ActivityResultContracts.OpenMultipleDocuments()
            OPEN_DOCUMENT_TREE -> ActivityResultContracts.OpenDocumentTree()
            CREATE_DOCUMENT -> ActivityResultContracts.CreateDocument("*/*")
            REQUEST_PERMISSIONS -> ActivityResultContracts.RequestMultiplePermissions()
            TAKE_PICTURE -> ActivityResultContracts.TakePicture()
            GET_MULTIPLE_CONTENTS -> ActivityResultContracts.GetMultipleContents()
            START_INTENT_SENDER -> ActivityResultContracts.StartIntentSenderForResult()
            else -> throw IllegalArgumentException("no activity result contract $id")
        }

    @Suppress("UNCHECKED_CAST")
    private fun anyContract(id: Int) = contract(id) as ActivityResultContract<Any?, Any?>

    private val launchers = arrayOfNulls<ActivityResultLauncher<Any?>>(COUNT)
    private val pending = arrayOfNulls<SwiftCallback>(COUNT)
    private var registeredOn: WeakReference<Activity>? = null

    private fun deliver(id: Int, result: Any?) {
        val callback = pending[id] ?: return
        pending[id] = null
        callback.invoke(SwiftCallback.ACTIVITY_RESULT, arrayOf<Any?>(result, id))
    }

    /** Called once, before [activity] starts. 只呼叫一次，在 [activity] 啟動之前。 */
    @JvmStatic
    fun register(activity: FragmentActivity) {
        registeredOn = WeakReference(activity)
        for (id in 0 until COUNT) {
            launchers[id] = activity.registerForActivityResult(anyContract(id)) { deliver(id, it) }
        }
    }

    /**
     * Starts [contract] with [input]; [callback] gets the result. False when nothing was launched
     * (no registration, or an unknown contract), and then [callback] is not called.
     *
     * 以 [input] 啟動 [contract];[callback] 收到結果。沒有啟動任何東西時(尚未註冊或未知的 contract)回傳 false,此時
     * [callback] 不會被呼叫。
     */
    @JvmStatic
    fun launch(activity: Activity?, contract: Int, input: Any?, callback: SwiftCallback): Boolean {
        if (contract !in 0 until COUNT) return false
        val window = activity as? ComponentActivity
        if (window != null && window !== registeredOn?.get()) {
            var launcher: ActivityResultLauncher<Any?>? = null
            launcher =
                window.activityResultRegistry.register("scui-swift-${System.nanoTime()}", anyContract(contract)) {
                    result ->
                    launcher?.unregister()
                    callback.invoke(SwiftCallback.ACTIVITY_RESULT, arrayOf<Any?>(result, contract))
                }
            launcher.launch(input)
            return true
        }
        val launcher = launchers[contract] ?: return false
        pending[contract] = callback
        launcher.launch(input)
        return true
    }
}
