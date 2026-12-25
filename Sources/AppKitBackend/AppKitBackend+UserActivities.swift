import AppKit
@_spi(Backends) import SwiftCrossUI

// `NSUserActivity` through the provider the Apple backends share. A window that has an activity makes it current again
// whenever it becomes the main window (NSResponder.userActivity), so the activity on offer is the one of the window in
// use. / 經由 Apple 各 backend 共用的 provider 使用 `NSUserActivity`。擁有活動的視窗每次成為 main window 時都會讓它再次成為目前的活動
// (NSResponder.userActivity),所以對外提供的是使用中視窗的活動。
extension AppKitBackend: BackendFeatures.UserActivities {
    public func advertiseUserActivity(_ activity: UserActivity, window: Window?) {
        let native = AppleUserActivityProvider.shared.advertise(activity)
        if window?.userActivity !== native { window?.userActivity = native }
    }

    public func withdrawUserActivity(_ activity: UserActivity, window: Window?) {
        guard let native = AppleUserActivityProvider.shared.withdraw(activity) else { return }
        if window?.userActivity === native { window?.userActivity = nil }
    }

    /// Nothing to install: `NSCustomApplicationDelegate` has the method macOS calls.
    /// 沒有要安裝的東西:macOS 呼叫的方法在 `NSCustomApplicationDelegate` 裡。
    public func installUserActivityContinuation() {}
}

@MainActor extension NSCustomApplicationDelegate {
    /// Handoff, a Spotlight result, or a universal link. / Handoff、Spotlight 的結果，或 universal link。
    func application(
        _ application: NSApplication,
        continue userActivity: NSUserActivity,
        restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void
    ) -> Bool {
        UserActivities.receive(AppleUserActivityProvider.activity(from: userActivity)) { [weak self] url in
            self?.onOpenURLs?([url])
        }
        return true
    }

    /// The other device named the activity and then could not send it.
    /// 另一台裝置報出了活動的名稱，之後卻無法送出。
    func application(
        _ application: NSApplication,
        didFailToContinueUserActivityWithType userActivityType: String,
        error: any Error
    ) {
        logger.warning("could not continue the user activity \(userActivityType): \(error)")
    }
}
