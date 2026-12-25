#if !os(macOS) && !os(Windows)
    import Foundation
    import GtkCHelpers
    @_spi(Backends) import SwiftCrossUI

    /// Activities on Linux: KDE Connect carries an activity's ``UserActivity/link`` to the user's other
    /// devices when the user sends it from a ``ShareLink``, whose sheet lists them. See gtk_user_activity.c
    /// for what was looked for and why nothing offers the activity there by itself.
    ///
    /// Linux 上的活動：使用者從 ``ShareLink`` 送出活動的 ``UserActivity/link`` 時(表單會列出裝置),由 KDE Connect 帶到使用者的其他裝置。找過什麼、以及為何
    /// 沒有東西會自動在那裡提供活動，見 gtk_user_activity.c。
    @MainActor
    final class LinuxUserActivityProvider {
        static let shared = LinuxUserActivityProvider()
        private static let service = "KDE Connect (org.kde.kdeconnect)"
        private static let call = "deviceNames(onlyReachable: true, onlyPaired: true)"

        func advertise(_ activity: UserActivity) {
            UserActivities.report(status(of: activity), for: activity)
        }

        func withdraw(_ activity: UserActivity) {}

        private func status(of activity: UserActivity) -> UserActivityStatus {
            guard activity.link != nil else {
                return .failed(
                    DeviceServiceReport(
                        service: Self.service, call: "UserActivity.link",
                        answer: activity.isEligibleForHandoff
                            ? "the app has no scheme: set UserActivities.linkScheme"
                            : "isEligibleForHandoff is false"))
            }
            let (devices, answer) = Self.devices()
            let report = DeviceServiceReport(service: Self.service, call: Self.call, answer: answer)
            guard let devices, !devices.isEmpty else { return .unavailable(report) }
            return .advertised(
                reach: .sentByUser(devices: devices.map(\.name)), report: report, requests: 0, elsewhere: nil)
        }

        /// The devices, or `nil` when KDE Connect is not there, and what was answered.
        /// 裝置清單;KDE Connect 不存在時為 `nil`;以及回答的內容。
        static func devices() -> (devices: [(id: String, name: String)]?, answer: String) {
            final class List {
                var devices: [(id: String, name: String)] = []
            }
            let list = List()
            var answer = [CChar](repeating: 0, count: 512)
            let count = scui_kdeconnect_devices(
                { context, id, name in
                    guard let context, let id, let name else { return }
                    Unmanaged<List>.fromOpaque(context).takeUnretainedValue().devices
                        .append((String(cString: id), String(cString: name)))
                },
                Unmanaged.passUnretained(list).toOpaque(), &answer, Int32(answer.count))
            return (count < 0 ? nil : list.devices, String(cString: answer))
        }

        /// Hears the links other devices send. KDE Connect on this desktop does not open them itself.
        /// 聽取其他裝置送來的連結。這個桌面上的 KDE Connect 不會自己開啟它們。
        func listen() {
            scui_kdeconnect_listen { text in
                guard let text else { return }
                let string = String(cString: text)
                MainActor.assumeIsolated {
                    guard let url = URL(string: string), let scheme = UserActivities.linkScheme,
                        url.scheme?.lowercased() == scheme.lowercased(), UserActivity(link: url) != nil
                    else { return }
                    logger.info("KDE Connect brought a user activity: \(string)")
                    _ = UserActivities.receive(url: url)
                }
            }
        }
    }
#endif
