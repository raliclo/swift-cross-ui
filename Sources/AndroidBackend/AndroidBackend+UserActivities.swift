import AndroidKit
import Foundation
@_spi(Backends) import SwiftCrossUI
import SwiftJava

/// `.userActivity` and `.onContinueUserActivity` on Android.
///
/// Android asks an activity what the user is doing in it by calling methods the activity's class overrides, so the app's
/// MainActivity extends `ScuiHandoffActivity` or `ScuiActivity` (Kotlin/ScuiActivity.kt). From API 37 the system offers
/// the activity on the user's other Android devices (Continue On); before that only this device's assistant and Recents
/// ask, and the way to another device is the activity's link, from a ``ShareLink``.
///
/// An activity comes back as an extra of the intent the system starts MainActivity with, on the other device; its link
/// comes as any URL does (AndroidBackend+IncomingURLs.swift).
///
/// Android 上的 `.userActivity` 與 `.onContinueUserActivity`。Android 以呼叫 activity 類別所覆寫的方法來詢問使用者正在做什麼，所以 app 的 MainActivity 繼承
/// `ScuiHandoffActivity` 或 `ScuiActivity`(Kotlin/ScuiActivity.kt)。自 API 37 起，系統會在使用者的其他 Android 裝置上提供該活動(Continue On);在那之前只有這台裝置的助理與
/// 「最近使用」會詢問，要到另一台裝置則使用活動的連結，由 ``ShareLink`` 送出。活動回來時是系統在另一台裝置上啟動 MainActivity 之 intent 的 extra;它的連結與其他 URL
/// 的進入方式相同(AndroidBackend+IncomingURLs.swift)。
extension AndroidBackend: BackendFeatures.UserActivities {
    public func advertiseUserActivity(_ activity: UserActivity, window: Window?) {
        guard let host = userActivityHost(of: window) else {
            UserActivities.report(
                .failed(
                    DeviceServiceReport(
                        service: "Activity", call: "is ScuiActivity",
                        answer: "MainActivity extends another class, so Android has nothing to ask")),
                for: activity)
            return
        }
        let id = ObjectIdentifier(activity)
        let offer: ScuiUserActivity
        if let known = Self.offeredActivities[id] {
            offer = known
        } else {
            offer = ScuiUserActivity(
                asked: SwiftAction(environment: Self.env) { [weak activity] in
                    MainActor.assumeIsolated {
                        guard let activity, let offer = Self.offeredActivities[id] else { return }
                        UserActivities.requested(activity, by: host.getUserActivityCall())
                        Self.fill(offer, from: activity)
                    }
                },
                environment: Self.env)
            Self.offeredActivities[id] = offer
        }
        Self.fill(offer, from: activity)
        host.offerUserActivity(activity.isEligibleForHandoff ? offer : nil)

        var requests = 0
        if case .advertised(_, _, let count, _) = UserActivities.status(of: activity.activityType) {
            requests = count
        }
        let answer = activity.isEligibleForHandoff ? host.handoffAnswer() : "isEligibleForHandoff is false"
        let handoff = DeviceServiceReport(
            service: "Continue On", call: "Activity.setHandoffEnabled(true)",
            answer: answer.isEmpty ? "isHandoffEnabled() is true" : answer)
        UserActivities.report(
            answer.isEmpty
                ? .advertised(reach: .otherDevices, report: handoff, requests: requests, elsewhere: nil)
                : .advertised(
                    reach: .thisDevice,
                    report: DeviceServiceReport(
                        service: "assistant and Recents", call: "Activity.onProvideAssistContent",
                        answer: "Android calls it when they ask"),
                    requests: requests, elsewhere: handoff),
            for: activity)
    }

    public func withdrawUserActivity(_ activity: UserActivity, window: Window?) {
        guard Self.offeredActivities.removeValue(forKey: ObjectIdentifier(activity)) != nil else { return }
        userActivityHost(of: window)?.offerUserActivity(nil)
    }

    public func installUserActivityContinuation() {
        SwiftCallback.installActivityListener(
            on: Self.activity.as(FragmentActivity.self)!,
            delegate: UserActivityIntentListener(),
            environment: Self.env
        )
        Self.continueUserActivity(in: Self.activity.getIntent())
    }

    /// The activity an intent carries, once: the extra is removed, so a later read of the same launch
    /// intent does not deliver it again. / intent 帶的活動，只送一次:extra 會被移除，之後再讀同一個啟動 intent 不會重送。
    static func continueUserActivity(in intent: Intent?) {
        let extra = "dev.swiftcrossui.userActivity"
        guard let intent, intent.hasExtra(extra) else { return }
        let json = intent.getStringExtra(extra)
        intent.removeExtra(extra)
        guard let content = UserActivityContent(json: Data(json.utf8)) else {
            logger.warning("not a readable user activity: \(json)")
            return
        }
        UserActivities.receive(UserActivity(content))
    }

    private static var offeredActivities: [ObjectIdentifier: ScuiUserActivity] = [:]

    private static func fill(_ offer: ScuiUserActivity, from activity: UserActivity) {
        offer.fill(
            activity.content.json, activity.link?.absoluteString ?? "",
            activity.webpageURL?.absoluteString ?? "", activity.title ?? "")
    }

    /// The window's activity, when its class can be asked. / 視窗的 activity;僅在其類別可被詢問時。
    private func userActivityHost(of window: Window?) -> ScuiActivity? {
        presentingActivity(for: window).as(ScuiActivity.self)
    }
}

/// Hands an activity that arrives while the app runs (`onNewIntent`) to the backend.
/// 把 app 執行中抵達的活動(`onNewIntent`)交給 backend。
/// `@unchecked Sendable` as `IncomingURLListener`: called only on the main thread.
final class UserActivityIntentListener: ActivityDelegate, @unchecked Sendable {
    func onNewIntent(for activity: FragmentActivity, intent: Intent, env: JNIEnvironment?) {
        MainActor.assumeIsolated { AndroidBackend.continueUserActivity(in: intent) }
    }
}

/// The Swift side of Kotlin/ScuiActivity.kt. / Kotlin/ScuiActivity.kt 的 Swift 側。
@JavaClass("dev.swiftcrossui.androidbackend.ScuiActivity")
class ScuiActivity: JavaObject {
    @JavaMethod
    func offerUserActivity(_ offer: ScuiUserActivity?)

    @JavaMethod
    func handoffAnswer() -> String

    @JavaMethod
    func getUserActivityCall() -> String
}

@JavaClass("dev.swiftcrossui.androidbackend.ScuiUserActivity")
class ScuiUserActivity: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(asked: SwiftAction?, environment: JNIEnvironment? = nil)

    @JavaMethod
    func fill(_ json: String, _ link: String, _ webpage: String, _ title: String)
}
