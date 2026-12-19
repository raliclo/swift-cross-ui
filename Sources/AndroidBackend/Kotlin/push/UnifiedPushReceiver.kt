package dev.swiftcrossui.androidbackend.push

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import dev.swiftcrossui.androidbackend.SwiftCallback
import java.util.UUID
import org.json.JSONObject

/**
 * The UnifiedPush connector's receiver (spec AND_3, https://unifiedpush.org/developers/spec/android/):
 * a distributor such as ntfy answers REGISTER with NEW_ENDPOINT and delivers each push as MESSAGE,
 * all as explicit broadcasts to this app. Remote push on Android without Google Play services;
 * see AndroidBackend+RemoteNotifications.swift for the rest, which is Swift.
 *
 * **Why Kotlin at all (plan-android-jni.md section 2 keeps Kotlin to forwarders).** Android delivers
 * a broadcast to a manifest-declared receiver by instantiating the named class, so it must be a
 * `BroadcastReceiver` subclass; Swift cannot be one. And a push can arrive when the app is not
 * running: Android starts the process for the receiver alone, with no activity, so Swift (loaded in
 * `MainActivity.onCreate`) is not there. In that case the push is shown from here, as the OS shows an
 * APNs or FCM notification; that and the four one-call helpers below are all this file does. When Swift
 * is running it has set [listener], and everything is forwarded to it unchanged.
 *
 * UnifiedPush 連接端的 receiver(spec AND_3):ntfy 之類的 distributor 以 NEW_ENDPOINT 回應 REGISTER,並以 MESSAGE
 * 送達每則推播，全都是送給本 app 的明確廣播。這是沒有 Google Play 服務時的 Android 遠端推播；其餘(Swift)見
 * AndroidBackend+RemoteNotifications.swift。**為何要用 Kotlin**:Android 以類別名稱實例化 manifest 宣告的 receiver,
 * 所以它必須是 `BroadcastReceiver` 子類別,Swift 做不到。而推播可能在 app 未執行時抵達:Android 只為 receiver 啟動行程、
 * 沒有 activity,因此 Swift(在 `MainActivity.onCreate` 載入)不在。這時由這裡顯示推播，如同 OS 顯示 APNs 或 FCM 通知；
 * 本檔只做這件事與下面四個單一呼叫的 helper。Swift 執行中時它已設定 [listener],一切原封不動轉給它。
 */
class UnifiedPushReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        val receivedToken = intent.getStringExtra(EXTRA_TOKEN) ?: return
        // The spec: a call for a token this app did not register is ignored.
        // spec:不是本 app 註冊的 token,一律忽略。
        if (receivedToken != token(context)) return
        val text = when (action) {
            ACTION_NEW_ENDPOINT -> intent.getStringExtra("endpoint") ?: return
            ACTION_REGISTRATION_FAILED -> intent.getStringExtra("reason") ?: ""
            ACTION_MESSAGE -> intent.getStringExtra("id") ?: ""
            ACTION_UNREGISTERED -> ""
            else -> return
        }
        val payload = intent.getByteArrayExtra("bytesMessage")?.let { String(it, Charsets.UTF_8) }
            ?: intent.getStringExtra("message") ?: ""
        val forward = listener
        if (forward != null) {
            forward.invoke(PUSH_EVENT, arrayOf<Any?>(action, receivedToken, text, payload))
        } else if (action == ACTION_MESSAGE) {
            show(context, text.ifEmpty { UUID.randomUUID().toString() }, payload)
        }
    }

    companion object {
        /** Swift-only event number, as `SwiftCallback.Event.replaceAction` (1001). / 只給 Swift 的事件編號。 */
        const val PUSH_EVENT = 1002
        const val ACTION_REGISTER = "org.unifiedpush.android.distributor.REGISTER"
        const val ACTION_UNREGISTER = "org.unifiedpush.android.distributor.UNREGISTER"
        const val ACTION_NEW_ENDPOINT = "org.unifiedpush.android.connector.NEW_ENDPOINT"
        const val ACTION_REGISTRATION_FAILED = "org.unifiedpush.android.connector.REGISTRATION_FAILED"
        const val ACTION_UNREGISTERED = "org.unifiedpush.android.connector.UNREGISTERED"
        const val ACTION_MESSAGE = "org.unifiedpush.android.connector.MESSAGE"
        const val EXTRA_TOKEN = "token"
        /** Extras on the activity intent a tapped push opens. / 被點擊的推播所開啟之 activity intent 的 extra。 */
        const val EXTRA_OPENED_ID = "dev.swiftcrossui.push.id"
        const val EXTRA_OPENED_DATA = "dev.swiftcrossui.push.data"
        private const val PREFERENCES = "dev.swiftcrossui.push"
        private const val CHANNEL_ID = "dev.swiftcrossui.push"

        /** Set by Swift while it runs; null in a process started for the receiver alone. */
        @JvmStatic
        @Volatile
        var listener: SwiftCallback? = null

        /** The connection token, made once and kept (the spec: same token every launch). / 連線 token,建立一次後保留。 */
        @JvmStatic
        fun token(context: Context): String {
            val preferences = context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
            return preferences.getString("token", null) ?: UUID.randomUUID().toString().also {
                preferences.edit().putString("token", it).apply()
            }
        }

        /** Packages with a receiver for REGISTER (needs the manifest's `<queries>`). / 有 REGISTER receiver 的套件。 */
        @JvmStatic
        fun distributors(context: Context): Array<String> =
            context.packageManager.queryBroadcastReceivers(Intent(ACTION_REGISTER), 0)
                .mapNotNull { it.activityInfo?.packageName }
                .filter { it != context.packageName }
                .distinct()
                .toTypedArray()

        /**
         * REGISTER to `distributor`. `pi` identifies this app (AND_3: the distributor reads its
         * creator package); `application` is the AND_2 spelling older distributors read.
         * 向 `distributor` 送出 REGISTER。`pi` 用來識別本 app(AND_3);`application` 是舊版 distributor 讀的 AND_2 寫法。
         */
        @JvmStatic
        fun register(context: Context, distributor: String, description: String) {
            val identity = PendingIntent.getBroadcast(
                context, 0, Intent("dev.swiftcrossui.push.IDENTITY").setPackage(context.packageName),
                PendingIntent.FLAG_IMMUTABLE,
            )
            context.sendBroadcast(
                Intent(ACTION_REGISTER).setPackage(distributor)
                    .putExtra(EXTRA_TOKEN, token(context))
                    .putExtra("application", context.packageName)
                    .putExtra("pi", identity)
                    .putExtra("message", description)
                    .putExtra("features", arrayOf("BYTES_MESSAGE"))
            )
        }

        @JvmStatic
        fun unregister(context: Context, distributor: String) {
            context.sendBroadcast(
                Intent(ACTION_UNREGISTER).setPackage(distributor).putExtra(EXTRA_TOKEN, token(context))
            )
        }

        /**
         * Shows a push the way the OS shows an APNs or FCM one. `payload` is read as UnifiedPush.swift's
         * `RemoteNotification(payload:)` reads it -- `title`/`body`, or FCM's `notification` -- and handed
         * back whole in the tap's intent. Needs POST_NOTIFICATIONS (API 33+); without it Android drops it.
         * 以 OS 顯示 APNs 或 FCM 推播的方式顯示推播。`payload` 的讀法同 Swift 的 `RemoteNotification(payload:)`,並整份放進點擊的 intent。
         */
        @JvmStatic
        fun show(context: Context, id: String, payload: String) {
            var title = ""
            var body = payload
            val data = JSONObject()
            runCatching {
                val json = JSONObject(payload)
                val notification = json.optJSONObject("notification")
                title = json.optString("title", notification?.optString("title", "") ?: "")
                body = json.optString("body", json.optString("message", notification?.optString("body", "") ?: ""))
                json.keys().forEach { key ->
                    val value = json.opt(key)
                    if (value is String && key != "title" && key != "body") data.put(key, value)
                }
                json.optJSONObject("data")?.let { map -> map.keys().forEach { data.put(it, map.optString(it)) } }
            }
            val manager = context.getSystemService(NotificationManager::class.java)
            if (manager.getNotificationChannel(CHANNEL_ID) == null) {
                manager.createNotificationChannel(
                    NotificationChannel(CHANNEL_ID, "Push notifications", NotificationManager.IMPORTANCE_HIGH)
                )
            }
            val open = context.packageManager.getLaunchIntentForPackage(context.packageName)
                ?: Intent().setPackage(context.packageName)
            open.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .putExtra(EXTRA_OPENED_ID, id)
                .putExtra(EXTRA_OPENED_DATA, data.toString())
            val tap = PendingIntent.getActivity(
                context, id.hashCode(), open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            val builder = Notification.Builder(context, CHANNEL_ID)
                .setContentTitle(title.ifEmpty { context.applicationInfo.loadLabel(context.packageManager) })
                .setContentText(body)
                .setSmallIcon(context.applicationInfo.icon.takeIf { it != 0 } ?: android.R.drawable.ic_dialog_info)
                .setAutoCancel(true)
                .setContentIntent(tap)
            if (Build.VERSION.SDK_INT >= 26) builder.setChannelId(CHANNEL_ID)
            manager.notify(id, 0, builder.build())
        }
    }
}
