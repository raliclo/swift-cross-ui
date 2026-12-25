#if canImport(ObjectiveC)
    import Foundation

    /// `NSUserActivity`, shared by AppKitBackend, UIKitBackend and GtkBackend on macOS.
    ///
    /// The system hands an activity to another device only when the app is signed with a team
    /// and its Info.plist lists the type under `NSUserActivityTypes`; without the entry
    /// `NSUserActivity` accepts the activity all the same and nothing happens, so the entry
    /// is checked here and said.
    ///
    /// `NSUserActivity`,由 AppKitBackend、UIKitBackend 與 macOS 上的 GtkBackend 共用。只有 app 以 team 簽署、且 Info.plist 的 `NSUserActivityTypes`
    /// 列出該類型時，系統才會把活動交給另一台裝置；沒有列出時 `NSUserActivity` 照樣收下，卻什麼也不會發生，所以在這裡檢查並說明。
    @_spi(Backends) @MainActor public final class AppleUserActivityProvider: NSObject {
        public static let shared = AppleUserActivityProvider()

        private struct Entry {
            var activity: UserActivity
            var native: NSUserActivity
        }

        private var entries: [ObjectIdentifier: Entry] = [:]

        /// Fills in an `NSUserActivity` for `activity` and makes it current. Returns it when
        /// it is new, for the backend to give to its window, which makes it current again
        /// whenever the window is the one in use.
        /// 為 `activity` 填好 `NSUserActivity` 並使它成為目前的活動。新建立時回傳它，由 backend 交給視窗；視窗成為使用中的視窗時會再次讓它成為目前的活動。
        public func advertise(_ activity: UserActivity) -> NSUserActivity {
            let id = ObjectIdentifier(activity)
            let native = entries[id]?.native ?? NSUserActivity(activityType: activity.activityType)
            Self.fill(native, from: activity)
            native.delegate = self
            // The system then asks for the content again just before it hands the activity over.
            // 系統在交接之前會再索取一次內容。
            native.needsSave = true
            entries[id] = Entry(activity: activity, native: native)
            native.becomeCurrent()
            UserActivities.report(status(of: activity), for: activity)
            return native
        }

        /// Hands the native activity to a window, unless it was withdrawn meanwhile. / 把原生活動交給視窗，除非已在此期間撤回。
        public func attach(_ activity: UserActivity, to window: (NSUserActivity) -> Void) {
            if let native = entries[ObjectIdentifier(activity)]?.native { window(native) }
        }

        public func withdraw(_ activity: UserActivity) -> NSUserActivity? {
            guard let entry = entries.removeValue(forKey: ObjectIdentifier(activity)) else { return nil }
            entry.native.delegate = nil
            entry.native.invalidate()
            return entry.native
        }

        private func status(of activity: UserActivity) -> UserActivityStatus {
            let types = Bundle.main.object(forInfoDictionaryKey: "NSUserActivityTypes") as? [String] ?? []
            let call = "becomeCurrent() for \(activity.activityType)"
            guard types.contains(activity.activityType) else {
                return .failed(
                    DeviceServiceReport(
                        service: "NSUserActivity", call: call,
                        answer: "the Info.plist's NSUserActivityTypes has \(types), so no device will offer it"))
            }
            // Asked again when the content changes; the count goes on. / 內容改變時會再問一次；計數延續。
            var requests = 0
            if case .advertised(_, _, let count, _) = UserActivities.status(of: activity.activityType) {
                requests = count
            }
            let report = DeviceServiceReport(service: "NSUserActivity", call: call, answer: "accepted")
            return activity.isEligibleForHandoff
                ? .advertised(reach: .otherDevices, report: report, requests: requests, elsewhere: nil)
                : .advertised(
                    reach: .thisDevice, report: report, requests: requests,
                    elsewhere: DeviceServiceReport(
                        service: "NSUserActivity", call: "isEligibleForHandoff", answer: "false"))
        }

        /// The activity `native` holds. `native` 所含的活動。
        public static func activity(from native: NSUserActivity) -> UserActivity {
            let activity = UserActivity(activityType: native.activityType)
            activity.title = native.title
            activity.userInfo = native.userInfo
            activity.requiredUserInfoKeys = native.requiredUserInfoKeys
            activity.webpageURL = native.webpageURL
            activity.expirationDate = native.expirationDate
            activity.keywords = native.keywords
            activity.targetContentIdentifier = native.targetContentIdentifier
            activity.isEligibleForHandoff = native.isEligibleForHandoff
            activity.isEligibleForSearch = native.isEligibleForSearch
            return activity
        }

        public static func fill(_ native: NSUserActivity, from activity: UserActivity) {
            native.title = activity.title
            native.userInfo = activity.userInfo
            native.requiredUserInfoKeys = activity.requiredUserInfoKeys
            // Anything but http and https raises an exception. / http 與 https 以外的會引發例外。
            native.webpageURL = activity.webpageURL.flatMap {
                ["http", "https"].contains($0.scheme?.lowercased()) ? $0 : nil
            }
            native.expirationDate = activity.expirationDate
            native.keywords = activity.keywords
            native.targetContentIdentifier = activity.targetContentIdentifier
            native.isEligibleForHandoff = activity.isEligibleForHandoff
            native.isEligibleForSearch = activity.isEligibleForSearch
            #if os(iOS) || os(visionOS)
                native.isEligibleForPrediction = activity.isEligibleForPrediction
            #endif
        }

        fileprivate func willSave(_ native: NSUserActivity) {
            guard let entry = entries.values.first(where: { $0.native === native }) else { return }
            UserActivities.requested(entry.activity, by: "userActivityWillSave")
            Self.fill(native, from: entry.activity)
        }
    }

    extension AppleUserActivityProvider: NSUserActivityDelegate {
        // On whichever thread the system asks, and it reads the activity when this returns.
        // 可能在系統索取時的任何執行緒上；它在此方法返回時讀取活動。
        public nonisolated func userActivityWillSave(_ userActivity: NSUserActivity) {
            nonisolated(unsafe) let userActivity = userActivity
            if Thread.isMainThread {
                MainActor.assumeIsolated { self.willSave(userActivity) }
            } else {
                DispatchQueue.main.sync { MainActor.assumeIsolated { self.willSave(userActivity) } }
            }
        }
    }
#endif
