package dev.swiftcrossui.androidbackend.firebase

import android.content.Context
import android.content.Intent
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailabilityLight
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import dev.swiftcrossui.androidbackend.SwiftCallback
import dev.swiftcrossui.androidbackend.push.UnifiedPushReceiver
import org.json.JSONObject

/**
 * FCM for AndroidBackend, compiled only into an app built with its Firebase config
 * (`SCUI_FIREBASE_CONFIG`, a google-services.json; testapp/package_android.zsh, build.gradle.kts).
 * Without one this file is not in the APK, AndroidBackend+FirebasePush.swift finds no class and
 * registration says what to supply, so no app carries firebase-messaging it cannot use.
 *
 * **Why Kotlin.** FCM delivers through a `FirebaseMessagingService` subclass named in the manifest,
 * which Android instantiates by name, and a data message can arrive in a process started for it
 * alone, with no Swift loaded; then it is shown from here, as UnifiedPushReceiver does. Everything
 * else is forwarded to Swift unchanged.
 *
 * AndroidBackend 的 FCM,只編進帶 Firebase 設定(`SCUI_FIREBASE_CONFIG`,一份 google-services.json)建置的 app。沒有設定時
 * 本檔不在 APK 裡,AndroidBackend+FirebasePush.swift 找不到類別，註冊會說明要提供什麼，因此沒有 app 會帶著用不到的
 * firebase-messaging。**為何是 Kotlin**:FCM 經由 manifest 指名的 `FirebaseMessagingService` 子類別送達,Android 以名稱實例化它，
 * 而 data message 可能在只為它啟動、沒有載入 Swift 的行程中抵達；這時由這裡顯示，與 UnifiedPushReceiver 相同。其餘原封不動轉給 Swift。
 */
class FirebasePushService : FirebaseMessagingService() {
    override fun onNewToken(token: String) {
        FirebasePush.listener?.invoke(FirebasePush.EVENT, arrayOf<Any?>("token", token, ""))
    }

    override fun onMessageReceived(message: RemoteMessage) {
        val payload = JSONObject()
        message.notification?.let {
            payload.put("notification", JSONObject().put("title", it.title ?: "").put("body", it.body ?: ""))
        }
        if (message.data.isNotEmpty()) payload.put("data", JSONObject(message.data as Map<*, *>))
        val id = message.messageId ?: ""
        val forward = FirebasePush.listener
        if (forward != null) {
            forward.invoke(FirebasePush.EVENT, arrayOf<Any?>("message", id, payload.toString()))
        } else {
            UnifiedPushReceiver.show(this, id.ifEmpty { java.util.UUID.randomUUID().toString() }, payload.toString())
        }
    }
}

object FirebasePush {
    /** Swift-only event number, next to UnifiedPushReceiver.PUSH_EVENT (1002). / 只給 Swift 的事件編號。 */
    const val EVENT = 1003

    @JvmStatic
    @Volatile
    var listener: SwiftCallback? = null

    /** "" when FCM can run here, else why not. / FCM 可在此執行時為 "",否則說明原因。 */
    @JvmStatic
    fun unavailableReason(context: Context): String {
        val code = GoogleApiAvailabilityLight.getInstance().isGooglePlayServicesAvailable(context)
        if (code != ConnectionResult.SUCCESS) {
            return "Google Play services is not usable on this device (ConnectionResult $code)"
        }
        if (FirebaseApp.getApps(context).isEmpty()) {
            return "Firebase did not initialize from the app's google-services.json values"
        }
        return ""
    }

    /** The token, answered through [listener] as ("token", value) or ("error", message). */
    @JvmStatic
    fun requestToken() {
        FirebaseMessaging.getInstance().token.addOnCompleteListener { task ->
            val answer = if (task.isSuccessful) arrayOf<Any?>("token", task.result ?: "", "")
            else arrayOf<Any?>("error", "", task.exception?.toString() ?: "unknown error")
            listener?.invoke(EVENT, answer)
        }
    }

    @JvmStatic
    fun deleteToken() {
        FirebaseMessaging.getInstance().deleteToken()
    }

    /**
     * The data of an FCM notification message the user tapped: FCM opens the launcher activity
     * with the message's data as string extras and `google.message_id`. "" when `intent` is not one.
     * 使用者點擊的 FCM 通知訊息的資料:FCM 以 string extra 與 `google.message_id` 開啟 launcher activity。不是時為 ""。
     */
    @JvmStatic
    fun tappedMessage(intent: Intent): String {
        val extras = intent.extras ?: return ""
        val id = extras.getString("google.message_id") ?: return ""
        val data = JSONObject()
        for (key in extras.keySet()) {
            if (key.startsWith("google.") || key.startsWith("gcm.") || key == "from" || key == "collapse_key") continue
            extras.getString(key)?.let { data.put(key, it) }
        }
        intent.removeExtra("google.message_id")
        return JSONObject().put("id", id).put("data", data).toString()
    }
}
