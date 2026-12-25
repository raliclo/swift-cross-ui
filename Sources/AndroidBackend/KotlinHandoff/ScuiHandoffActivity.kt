package dev.swiftcrossui.androidbackend

import android.app.HandoffActivityData
import android.app.HandoffActivityDataRequestInfo
import android.app.HandoffActivityParams
import android.net.Uri
import android.os.Build
import android.os.PersistableBundle
import android.util.Log

/**
 * Continue On, Android 17's handoff: the user's other Android devices offer the activity while it is in front.
 *
 * Its types are new in API 37, so this file is compiled only into an app that compiles against 37 or later
 * (testapp/androidContainer/gradleProject/build.gradle.kts, -PscuiHandoff). It runs on older Android too, where
 * nothing calls the method. The system starts the same activity on the other device with the extra, or opens the web
 * page where the app is not installed.
 *
 * Android 17 的 handoff「Continue On」:活動在前景時，使用者的其他 Android 裝置會提供它。它的型別自 API 37 才有，所以本檔只編進以 37 以上編譯的 app。較舊的 Android 上
 * 也能執行，只是沒有東西會呼叫這個方法。系統會在另一台裝置上以該 extra 啟動同一個 activity;沒有安裝 app 時則開啟網頁。
 */
open class ScuiHandoffActivity : ScuiActivity() {
    override fun offerUserActivity(offer: ScuiUserActivity?) {
        super.offerUserActivity(offer)
        if (Build.VERSION.SDK_INT < 37) return
        val params =
            if (offer?.webpage.isNullOrEmpty()) null
            else HandoffActivityParams.Builder().setAllowHandoffWithoutPackageInstalled(true).build()
        setHandoffEnabled(offer != null, params)
    }

    override fun handoffAnswer(): String =
        if (Build.VERSION.SDK_INT < 37) super.handoffAnswer()
        else if (isHandoffEnabled) "" else "isHandoffEnabled() is false"

    override fun onHandoffActivityDataRequested(requestInfo: HandoffActivityDataRequestInfo): HandoffActivityData? {
        val offer = ask("onHandoffActivityDataRequested(isActiveRequest: ${requestInfo.isActiveRequest})") ?: return null
        val extras = PersistableBundle().apply { putString(EXTRA, offer.json) }
        val builder = HandoffActivityData.Builder(componentName).setExtras(extras)
        if (offer.webpage.isNotEmpty()) builder.setFallbackUri(Uri.parse(offer.webpage))
        Log.i("SCUI-UserActivity", "handoff data: $componentName ${offer.json}")
        return builder.build()
    }
}
