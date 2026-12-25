#if os(Windows)
    import Foundation
    import WindowsDeviceServices

    /// `UserActivityChannel` and a session for the window, shared by WinUIBackend and GtkBackend. See
    /// `WindowsDeviceServices/user_activity.c`.
    ///
    /// Windows opens the activity's ``UserActivity/link`` to continue it, so the app needs a scheme:
    /// ``UserActivities/linkScheme``, registered for its executable.
    ///
    /// `UserActivityChannel` 與視窗的 session,由 WinUIBackend 與 GtkBackend 共用。見 `WindowsDeviceServices/user_activity.c`。Windows 以開啟活動的
    /// ``UserActivity/link`` 來繼續它，所以 app 需要 scheme:``UserActivities/linkScheme``,並為執行檔登記。
    @_spi(Backends) @MainActor public final class WindowsUserActivityProvider {
        public static let shared = WindowsUserActivityProvider()
        private static let service = "Windows.ApplicationModel.UserActivities"

        /// What Windows has for an activity, and what it still waits for.
        /// Windows 手上這個活動的內容，以及還在等待的部分。
        private final class Entry {
            let activity: UserActivity
            var window: UnsafeMutableRawPointer?
            var native: UnsafeMutableRawPointer?
            var session: UnsafeMutableRawPointer?
            /// A save is on its way; `isStale` when the content changed since. 儲存進行中；之後內容又變動時 `isStale` 為 true。
            var isSaving = false
            var isStale = false
            var isWithdrawn = false

            init(_ activity: UserActivity) { self.activity = activity }
        }

        private var entries: [ObjectIdentifier: Entry] = [:]

        /// `window` is an `HWND`, or `nil` before the window has one.
        /// `window` 是 `HWND`;視窗還沒有時為 `nil`。
        public func advertise(_ activity: UserActivity, window: UnsafeMutableRawPointer?) {
            let id = ObjectIdentifier(activity)
            let entry = entries[id] ?? Entry(activity)
            entries[id] = entry
            entry.window = window ?? entry.window
            save(entry)
        }

        public func withdraw(_ activity: UserActivity) {
            guard let entry = entries.removeValue(forKey: ObjectIdentifier(activity)) else { return }
            entry.isWithdrawn = true
            end(entry)
        }

        private func end(_ entry: Entry) {
            guard let native = entry.native else { return }
            scui_win_activity_end(native, entry.session)
            (entry.native, entry.session) = (nil, nil)
        }

        private func save(_ entry: Entry) {
            guard !entry.isSaving else {
                entry.isStale = true
                return
            }
            let activity = entry.activity
            guard let link = activity.link else {
                UserActivities.report(
                    .failed(
                        DeviceServiceReport(
                            service: Self.service, call: "UserActivity.ActivationUri",
                            answer: activity.isEligibleForHandoff
                                ? "the app has no scheme: set UserActivities.linkScheme"
                                : "isEligibleForHandoff is false, so there is no link to open")),
                    for: activity)
                return
            }
            // One identifier for one content, so that Windows adds to its activity. / 一份內容一個識別字，讓 Windows 加到同一個活動上。
            let identifier = "\(activity.activityType)/\(activity.targetContentIdentifier ?? activity.title ?? "")"
            entry.isSaving = true
            let strings = [identifier, activity.title ?? activity.activityType, link.absoluteString,
                activity.webpageURL?.absoluteString].map { $0.map { Array($0.utf16) + [0] } }
            let context = Unmanaged.passRetained(entry).toOpaque()
            strings[0]!.withUnsafeBufferPointer { identifier in
                strings[1]!.withUnsafeBufferPointer { title in
                    strings[2]!.withUnsafeBufferPointer { link in
                        (strings[3] ?? [0]).withUnsafeBufferPointer { webpage in
                            scui_win_activity_save(
                                identifier.baseAddress, title.baseAddress, link.baseAddress,
                                webpage.count > 1 ? webpage.baseAddress : nil,
                                // @Sendable: this comes on a thread of its own. / @Sendable:會在自己的執行緒上到達。
                                { @Sendable context, native, call, answer in
                                    let call = call.map { String(cString: $0) } ?? ""
                                    let answer = answer.map { String(cString: $0) } ?? ""
                                    let (entry, native) = (UInt(bitPattern: context), UInt(bitPattern: native))
                                    DispatchQueue.main.async {
                                        MainActor.assumeIsolated {
                                            WindowsUserActivityProvider.shared.saved(
                                                Unmanaged<Entry>.fromOpaque(UnsafeRawPointer(bitPattern: entry)!)
                                                    .takeRetainedValue(),
                                                UnsafeMutableRawPointer(bitPattern: native), call, answer)
                                        }
                                    }
                                },
                                context)
                        }
                    }
                }
            }
        }

        private func saved(
            _ entry: Entry, _ native: UnsafeMutableRawPointer?, _ call: String, _ answer: String
        ) {
            entry.isSaving = false
            guard !entry.isWithdrawn else {
                if let native { scui_win_activity_end(native, nil) }
                return
            }
            let report = DeviceServiceReport(service: Self.service, call: call, answer: answer)
            guard let native else {
                UserActivities.report(.unavailable(report), for: entry.activity)
                return
            }
            end(entry)  // the previous content's session / 前一份內容的 session
            entry.native = native
            begin(entry, report)
            if entry.isStale {
                entry.isStale = false
                save(entry)
            }
        }

        /// The session needs the window, which may not be there yet. / session 需要視窗，而視窗可能還不存在。
        private func begin(_ entry: Entry, _ report: DeviceServiceReport) {
            guard let native = entry.native, entry.session == nil else { return }
            var session = "no window yet"
            if let window = entry.window {
                var answer = [CChar](repeating: 0, count: 128)
                entry.session = scui_win_activity_begin(native, window, &answer, Int32(answer.count))
                session = String(cString: answer)
            }
            var report = report
            report.answer += "; " + session
            UserActivities.report(
                .advertised(
                    reach: .thisDevice, report: report, requests: 0,
                    elsewhere: DeviceServiceReport(
                        service: "Windows Resume", call: "wns/raw/resume",
                        answer: "comes from the app's own server, with Microsoft's approval; no app can call it")),
                for: entry.activity)
        }

        /// For a window that got its `HWND` after the activity. / 供在活動之後才取得 `HWND` 的視窗使用。
        public func setWindow(_ window: UnsafeMutableRawPointer, for activity: UserActivity) {
            guard let entry = entries[ObjectIdentifier(activity)], entry.window == nil else { return }
            entry.window = window
            if entry.native != nil { save(entry) }
        }
    }
#endif
