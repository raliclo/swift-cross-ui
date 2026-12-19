package dev.swiftcrossui.androidbackend

import android.Manifest
import android.app.Activity
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import org.json.JSONArray
import org.json.JSONObject

/**
 * Local notifications on Android: the part that has to run while no Swift is loaded.
 *
 * **Why this is Kotlin, against this branch's "logic in Swift" (plan-android-jni.md section 2).**
 * An alarm fires into a `BroadcastReceiver`, and JNI cannot subclass one, so the receiver class is
 * unavoidable. When it fires the app's process may have been killed: Android starts a bare process
 * for the receiver, with no activity, and `onReceive` has about ten seconds. Loading the app's
 * Swift library there and starting its runtime to build one notification is a whole app start
 * inside that budget, and a reboot needs the same code again to re-arm the alarms
 * (`BOOT_COMPLETED`). So posting and re-arming are here, and scheduling uses the same functions
 * rather than a second copy in Swift. What runs only while the app does stays in Swift
 * (`AndroidBackend+Notifications.swift`): the permission request through
 * [SwiftActivityResults], the authorization status, and reading a tap back from the activity's
 * intent.
 *
 * **Exact alarms.** `setExactAndAllowWhileIdle`, so a reminder fires on time in Doze. That needs
 * `USE_EXACT_ALARM` (granted at install on API 33+, which minSdk 36 covers; Google Play allows it
 * for alarm and calendar apps, an appointment reminder among them) or the user-granted
 * `SCHEDULE_EXACT_ALARM`. Where neither is held, `canScheduleExactAlarms()` is false and the alarm
 * is `setAndAllowWhileIdle`: still delivered, in Doze within the system's window (about ten minutes)
 * rather than to the second; [schedule] returns false then so Swift can say so.
 *
 * Pending notifications are a JSON array in the shared preferences `scui.notifications`, which is
 * what `pending()` lists and what a reboot re-arms from.
 *
 * Android 上的本機通知：沒有載入 Swift 時也必須執行的部分。**為何是 Kotlin**:alarm 觸發到 `BroadcastReceiver`,JNI 無法
 * 繼承它，所以 receiver 類別免不了。觸發時 app 行程可能已被殺掉：Android 為 receiver 起一個沒有 activity 的空行程,
 * `onReceive` 約有十秒；在那裡載入 Swift 函式庫並啟動執行環境只為了建一則通知，等於在這個預算內完整啟動一次 app;重開機後
 * 重新設定 alarm(`BOOT_COMPLETED`)也需要同樣的程式。所以發送與重設在這裡，排程也用同一組函式，而不是在 Swift 再寫一份。
 * 只在 app 執行時發生的事留在 Swift:經 [SwiftActivityResults] 要求權限、授權狀態、從 activity 的 intent 讀回點擊。
 * **精確 alarm**:用 `setExactAndAllowWhileIdle`,讓提醒在 Doze 中也準時。需要 `USE_EXACT_ALARM`(API 33+ 安裝即授予，
 * minSdk 36 涵蓋;Google Play 允許鬧鐘與行事曆類 app 使用，約診提醒屬之)或使用者授予的 `SCHEDULE_EXACT_ALARM`。兩者都沒有時
 * `canScheduleExactAlarms()` 為 false,改用 `setAndAllowWhileIdle`:仍會送達，在 Doze 中落在系統的時間窗(約十分鐘)內而非
 * 精確到秒；此時 [schedule] 回傳 false 讓 Swift 說明。待發通知以 JSON 陣列存在 shared preferences `scui.notifications`。
 */
object SwiftNotifications {
    const val CHANNEL_ID = "scui-notifications"
    const val SILENT_CHANNEL_ID = "scui-notifications-silent"
    const val ACTION_FIRE = "dev.swiftcrossui.androidbackend.NOTIFICATION_FIRE"
    /** The tap's intent action; Swift reads it (`AndroidBackend+Notifications.swift`). */
    const val ACTION_RESPONSE = "dev.swiftcrossui.androidbackend.NOTIFICATION_RESPONSE"
    const val EXTRA_ID = "scui.notification.id"
    const val EXTRA_USER_INFO = "scui.notification.userInfo"
    private const val PREFERENCES = "scui.notifications"
    private const val KEY_PENDING = "pending"
    private const val KEY_ASKED = "askedPostNotifications"
    /** Tag for `NotificationManager.notify(tag, id, ...)`; the app's id is the tag's suffix. */
    private const val TAG_PREFIX = "scui:"

    private fun preferences(context: Context) =
        context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)

    private fun load(context: Context): JSONArray =
        try {
            JSONArray(preferences(context).getString(KEY_PENDING, "[]"))
        } catch (_: Exception) {
            JSONArray()
        }

    private fun save(context: Context, entries: JSONArray) {
        preferences(context).edit().putString(KEY_PENDING, entries.toString()).apply()
    }

    private fun without(entries: JSONArray, id: String): JSONArray {
        val result = JSONArray()
        for (index in 0 until entries.length()) {
            val entry = entries.optJSONObject(index) ?: continue
            if (entry.optString("id") != id) result.put(entry)
        }
        return result
    }

    /** Creates the channel; idempotent. 建立 channel;重複呼叫無妨。 */
    @JvmStatic
    fun ensureChannel(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null
            && manager.getNotificationChannel(SILENT_CHANNEL_ID) != null) return
        val label = context.applicationInfo.loadLabel(context.packageManager).toString()
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, label, NotificationManager.IMPORTANCE_HIGH)
        )
        // playsSound == false posts here: a channel without sound or vibration, the platform's way
        // to silence one notification. / playsSound == false 送到這裡：沒有聲音與震動的頻道，是平台讓單則通知靜音的方式。
        manager.createNotificationChannel(
            NotificationChannel(SILENT_CHANNEL_ID, "$label (silent)", NotificationManager.IMPORTANCE_HIGH).apply {
                setSound(null, null)
                enableVibration(false)
            }
        )
    }

    private fun alarmIntent(context: Context, id: String): PendingIntent {
        val intent = Intent(context, SwiftNotificationReceiver::class.java)
            .setAction(ACTION_FIRE)
            .setData(android.net.Uri.fromParts("scui-notification", id, null))
            .putExtra(EXTRA_ID, id)
        return PendingIntent.getBroadcast(
            context, 0, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
    }

    /** Arms the alarm for [entry]; true when exact. 為 [entry] 設 alarm;精確時為 true。 */
    private fun arm(context: Context, entry: JSONObject): Boolean {
        val alarms = context.getSystemService(AlarmManager::class.java) ?: return false
        val operation = alarmIntent(context, entry.optString("id"))
        val at = entry.optLong("fireAt")
        return if (alarms.canScheduleExactAlarms()) {
            alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, operation)
            true
        } else {
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, operation)
            false
        }
    }

    /**
     * Schedules a notification at [fireAtMillis] (epoch milliseconds), replacing one with the same
     * [id]. [userInfoJson] is a JSON object of strings. Returns true when the alarm is exact.
     *
     * 於 [fireAtMillis](epoch 毫秒)排程通知，取代相同 [id] 者。[userInfoJson] 是字串的 JSON 物件。alarm 精確時回傳 true。
     */
    @JvmStatic
    fun schedule(
        context: Context,
        id: String,
        title: String,
        subtitle: String?,
        body: String,
        userInfoJson: String,
        playsSound: Boolean,
        fireAtMillis: Long,
    ): Boolean {
        val entry = JSONObject()
            .put("id", id)
            .put("title", title)
            .put("subtitle", if (subtitle.isNullOrEmpty()) JSONObject.NULL else subtitle)
            .put("body", body)
            .put("userInfo", JSONObject(userInfoJson))
            .put("sound", playsSound)
            .put("fireAt", fireAtMillis)
        val entries = without(load(context), id)
        entries.put(entry)
        save(context, entries)
        return arm(context, entry)
    }

    /** Removes pending and shown notifications with [id]. 移除 [id] 的待發與已顯示通知。 */
    @JvmStatic
    fun cancel(context: Context, id: String) {
        context.getSystemService(AlarmManager::class.java)?.cancel(alarmIntent(context, id))
        save(context, without(load(context), id))
        context.getSystemService(NotificationManager::class.java)?.cancel(TAG_PREFIX + id, 0)
    }

    /** The pending notifications as a JSON array. 待發通知的 JSON 陣列。 */
    @JvmStatic
    fun pendingJson(context: Context): String = load(context).toString()

    /** 0 not determined, 1 denied, 2 authorized. / 0 未決定、1 拒絕、2 允許。 */
    @JvmStatic
    fun authorizationStatus(context: Context): Int {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return 1
        if (manager.areNotificationsEnabled()) return 2
        val granted = context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        // Granted but off in Settings is denied; never asked is not determined.
        // 已授予但在設定裡關掉算拒絕；從未詢問算未決定。
        return if (!granted && !preferences(context).getBoolean(KEY_ASKED, false)) 0 else 1
    }

    /** Asks for POST_NOTIFICATIONS through [SwiftActivityResults]; false when nothing launched. */
    @JvmStatic
    fun requestPostNotifications(activity: Activity, callback: SwiftCallback): Boolean {
        preferences(activity).edit().putBoolean(KEY_ASKED, true).apply()
        return SwiftActivityResults.launch(
            activity, SwiftActivityResults.REQUEST_PERMISSIONS,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS), callback
        )
    }

    /** Ids of this app's notifications in the status bar, as a JSON array. 狀態列上本 app 通知的 id(JSON 陣列)。 */
    @JvmStatic
    fun activeIdsJson(context: Context): String {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return "[]"
        return manager.activeNotifications
            .mapNotNull { it.tag }
            .filter { it.startsWith(TAG_PREFIX) }
            .map { it.removePrefix(TAG_PREFIX) }
            .fold(JSONArray()) { array, id -> array.put(id) }
            .toString()
    }

    /** Posts the pending notification [id] now. 立刻發出待發通知 [id]。 */
    fun post(context: Context, id: String) {
        val entries = load(context)
        var entry: JSONObject? = null
        for (index in 0 until entries.length()) {
            val candidate = entries.optJSONObject(index) ?: continue
            if (candidate.optString("id") == id) entry = candidate
        }
        save(context, without(entries, id))
        entry ?: return

        ensureChannel(context)

        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: Intent().setPackage(context.packageName)
        launch.setAction(ACTION_RESPONSE)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra(EXTRA_ID, id)
            .putExtra(EXTRA_USER_INFO, entry.optJSONObject("userInfo")?.toString() ?: "{}")
        val tap = PendingIntent.getActivity(
            context, id.hashCode(), launch,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val channel = if (entry.optBoolean("sound", true)) CHANNEL_ID else SILENT_CHANNEL_ID
        val builder = Notification.Builder(context, channel)
            .setSmallIcon(context.applicationInfo.icon)
            .setContentTitle(entry.optString("title"))
            .setContentText(entry.optString("body"))
            .setStyle(Notification.BigTextStyle().bigText(entry.optString("body")))
            .setContentIntent(tap)
            .setAutoCancel(true)
            .setCategory(Notification.CATEGORY_REMINDER)
            .setWhen(entry.optLong("fireAt"))
            .setShowWhen(true)
        if (!entry.isNull("subtitle")) builder.setSubText(entry.optString("subtitle"))
        // Silence is the silent channel's (above): Notification.Builder has no setSilent. / 靜音由靜音頻道負責(見上):Notification.Builder 沒有 setSilent。
        context.getSystemService(NotificationManager::class.java)
            ?.notify(TAG_PREFIX + id, 0, builder.build())
    }

    /** After a reboot or an update, alarms are gone; arm every pending one again. */
    fun rearm(context: Context) {
        val entries = load(context)
        val now = System.currentTimeMillis()
        for (index in 0 until entries.length()) {
            val entry = entries.optJSONObject(index) ?: continue
            // Due while the device was off: shown now, late, rather than never.
            // 關機期間到期的：現在顯示(遲到),而不是永遠不顯示。
            if (entry.optLong("fireAt") <= now) post(context, entry.optString("id")) else arm(context, entry)
        }
    }
}

/**
 * The alarm's target, and `BOOT_COMPLETED` / `MY_PACKAGE_REPLACED`; see [SwiftNotifications] for
 * why this class exists. 只做轉交：alarm 的目標，以及開機與更新後的重設；為何存在見 [SwiftNotifications]。
 */
class SwiftNotificationReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            SwiftNotifications.ACTION_FIRE ->
                intent.getStringExtra(SwiftNotifications.EXTRA_ID)?.let {
                    SwiftNotifications.post(context, it)
                }
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED ->
                SwiftNotifications.rearm(context)
        }
    }
}
