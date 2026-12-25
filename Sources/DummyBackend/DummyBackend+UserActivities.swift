@_spi(Backends) import SwiftCrossUI

// Records what it was given, for tests. / 記錄收到了什麼，供測試使用。
extension DummyBackend: BackendFeatures.UserActivities {
    public func advertiseUserActivity(_ activity: UserActivity, window: Window?) {
        userActivities[activity.activityType] = activity.content
        userActivityLog.append("advertise \(activity.title ?? "-")")
        UserActivities.report(
            .advertised(
                reach: .otherDevices,
                report: DeviceServiceReport(service: "DummyBackend", call: "advertise", answer: "recorded"),
                requests: 0, elsewhere: nil),
            for: activity)
    }

    public func withdrawUserActivity(_ activity: UserActivity, window: Window?) {
        userActivities[activity.activityType] = nil
        userActivityLog.append("withdraw \(activity.title ?? "-")")
    }

    public func installUserActivityContinuation() {
        userActivityLog.append("install")
    }
}
