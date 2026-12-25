@_spi(Backends) import SwiftCrossUI

// Windows.ApplicationModel.UserActivities through the provider shared with GtkBackend. Windows continues an activity by
// opening its link, which comes in as any URL does (WinUIApplication+Redirect.swift), so there is nothing to install.
// 經由與 GtkBackend 共用的 provider 使用 Windows.ApplicationModel.UserActivities。Windows 以開啟連結來繼續活動，連結的進入方式與其他 URL 相同
// (WinUIApplication+Redirect.swift),所以沒有要安裝的東西。
extension WinUIBackend: BackendFeatures.UserActivities {
    public func advertiseUserActivity(_ activity: UserActivity, window: Window?) {
        WindowsUserActivityProvider.shared.advertise(activity, window: window?.getHWND().map { UnsafeMutableRawPointer($0) })
    }

    public func withdrawUserActivity(_ activity: UserActivity, window: Window?) {
        WindowsUserActivityProvider.shared.withdraw(activity)
    }

    public func installUserActivityContinuation() {}
}
