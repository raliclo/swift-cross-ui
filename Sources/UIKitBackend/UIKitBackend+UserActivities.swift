@_spi(Backends) import SwiftCrossUI
import UIKit

// `NSUserActivity` through the provider the Apple backends share. It is the scene's too, which is how iOS knows whose
// activity it is on an iPad with several windows.
// 經由 Apple 各 backend 共用的 provider 使用 `NSUserActivity`。它也屬於 scene,iPad 有多個視窗時 iOS 由此得知是誰的活動。
extension UIKitBackend: BackendFeatures.UserActivities {
    public func advertiseUserActivity(_ activity: UserActivity, window: Window?) {
        let native = AppleUserActivityProvider.shared.advertise(activity)
        if let scene = window?.windowScene, scene.userActivity !== native { scene.userActivity = native }
    }

    public func withdrawUserActivity(_ activity: UserActivity, window: Window?) {
        guard let native = AppleUserActivityProvider.shared.withdraw(activity) else { return }
        if let scene = window?.windowScene, scene.userActivity === native { scene.userActivity = nil }
    }

    /// Nothing to install: `SceneDelegate` has the methods iOS calls.
    /// 沒有要安裝的東西:iOS 呼叫的方法在 `SceneDelegate` 裡。
    public func installUserActivityContinuation() {}

    /// Handoff, a Spotlight result, Siri, or a universal link. A web page no view continues is a URL
    /// like any other. / Handoff、Spotlight 的結果、Siri,或 universal link。沒有 view 繼續的網頁與其他 URL 相同。
    static func continueUserActivity(_ native: NSUserActivity) {
        UserActivities.receive(AppleUserActivityProvider.activity(from: native)) { url in
            onReceiveURL?(url)
        }
    }
}
