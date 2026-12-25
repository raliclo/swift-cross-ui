package dev.swiftcrossui.androidbackend

import android.app.assist.AssistContent
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.appcompat.app.AppCompatActivity
import org.json.JSONObject

/**
 * What an activity offers of what the user is doing in it: `.userActivity` (AndroidBackend+UserActivities.swift).
 *
 * Kotlin because Android asks by calling methods an activity overrides, and JNI cannot make a subclass. An app that uses
 * `.userActivity` makes its MainActivity extend this class, or ScuiHandoffActivity (KotlinHandoff/), which adds Continue On
 * and must be compiled against API 37. An app that does not use it needs neither.
 *
 * Here is what every Android since 6 asks for: `onProvideAssistContent`. The assistant gets the activity's link and page,
 * and Recents offers the page's address to copy or share.
 *
 * activity 提供「使用者正在其中做什麼」的內容:`.userActivity`(AndroidBackend+UserActivities.swift)。用 Kotlin 是因為 Android 以呼叫 activity 覆寫的方法來
 * 詢問，而 JNI 無法建立子類別。使用 `.userActivity` 的 app 讓 MainActivity 繼承這個類別，或繼承 ScuiHandoffActivity(KotlinHandoff/):它加上 Continue On,必須以
 * API 37 編譯。不使用的 app 兩者都不需要。這裡是 Android 6 以來都會詢問的 `onProvideAssistContent`:助理得到活動的連結與網頁，「最近使用」則提供該網頁的網址供複製或分享。
 */
open class ScuiActivity : AppCompatActivity() {
    protected var userActivity: ScuiUserActivity? = null

    /** What the system called last to ask for it; Swift reads it when [ScuiUserActivity.asked] runs. / 系統最近一次用來詢問的呼叫。 */
    var userActivityCall = ""
        protected set

    open fun offerUserActivity(offer: ScuiUserActivity?) {
        userActivity = offer
    }

    /** "" when Android itself offers the activity on the user's other devices, else why not. / Android 自己會在其他裝置上提供活動時為 "",否則說明原因。 */
    open fun handoffAnswer(): String =
        if (Build.VERSION.SDK_INT < 37) "not in API ${Build.VERSION.SDK_INT}; added in 37"
        else "$localClassName is no ScuiHandoffActivity"

    protected fun ask(call: String): ScuiUserActivity? {
        val offer = userActivity ?: return null
        userActivityCall = call
        offer.asked.call()
        return userActivity
    }

    override fun onProvideAssistContent(content: AssistContent) {
        super.onProvideAssistContent(content)
        val offer = ask("onProvideAssistContent") ?: return
        if (offer.link.isNotEmpty()) {
            content.intent = Intent(Intent.ACTION_VIEW, Uri.parse(offer.link)).setPackage(packageName)
        }
        val page = JSONObject().put("@context", "https://schema.org").put("@type", "CreativeWork").put("name", offer.title)
        if (offer.webpage.isNotEmpty()) {
            content.webUri = Uri.parse(offer.webpage)
            page.put("url", offer.webpage)
        }
        content.structuredData = page.toString()
    }

    companion object {
        /** The extra another device's start of this activity carries, the activity as JSON. / 另一台裝置啟動此 activity 時所帶的 extra,即 JSON 形式的活動。 */
        const val EXTRA = "dev.swiftcrossui.userActivity"
    }
}

/** The content, filled in by Swift; [asked] brings it up to date. / 由 Swift 填入的內容;[asked] 會更新它。 */
class ScuiUserActivity(val asked: SwiftAction) {
    var json = ""
        private set
    var link = ""
        private set
    var webpage = ""
        private set
    var title = ""
        private set

    fun fill(json: String, link: String, webpage: String, title: String) {
        this.json = json
        this.link = link
        this.webpage = webpage
        this.title = title
    }
}
