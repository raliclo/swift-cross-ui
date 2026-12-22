#if os(Windows)
    import CWindowsNotifications
    import Foundation
    @_spi(Backends) import SwiftCrossUI

    /// Local notifications on Windows as toasts, shared by WinUIBackend and
    /// GtkBackend on Windows: device services follow the OS, not the UI toolkit
    /// (testapp/plan/plan-android-jni.md section 6).
    ///
    /// **Why Windows.UI.Notifications and not the Windows App SDK's
    /// `AppNotificationManager`.** `AppNotificationManager` has no scheduled
    /// notification -- `AppNotification` can only be shown now -- and a reminder
    /// that the app has to be running to show is not a reminder. It also exists
    /// only where the Windows App SDK is loaded, which GtkBackend never does.
    /// `ToastNotifier.AddToSchedule` hands the toast to the OS, which shows it
    /// at its time whether the app runs or not.
    ///
    /// **Identity (AUMID) for an unpackaged app**, checked rather than assumed:
    /// `CreateToastNotifierWithId` needs an AUMID the shell knows, and an
    /// unpackaged process has none. `scui_toast_initialize` registers one under
    /// `HKCU\Software\Classes\AppUserModelId` with a COM activator, the
    /// mechanism Microsoft documents for unpackaged apps ("Send a local app
    /// notification from other types of unpackaged apps"). The AUMID is the
    /// bundle identifier where there is one, else `SwiftCrossUI.<exe name>`; the
    /// activator CLSID is derived from it, so it stays the same across runs.
    ///
    /// 在 Windows 上以 toast 顯示的本機通知，由 WinUIBackend 與 Windows 上的 GtkBackend 共用。**為何用
    /// Windows.UI.Notifications 而不是 Windows App SDK 的 `AppNotificationManager`**:後者沒有排程通知
    /// (`AppNotification` 只能立即顯示),而 app 必須在執行才會顯示的提醒不算提醒；它也只存在於載入 Windows App
    /// SDK 的行程，GtkBackend 從不載入。`ToastNotifier.AddToSchedule` 把 toast 交給 OS,不論 app 是否執行都會
    /// 準時顯示。**未封裝 app 的身分(AUMID)**是查證過的，不是假設：`CreateToastNotifierWithId` 需要 shell 認得的
    /// AUMID,未封裝的行程沒有。`scui_toast_initialize` 在 `HKCU\Software\Classes\AppUserModelId` 下註冊一個並附
    /// COM activator(微軟為未封裝 app 文件化的機制)。AUMID 有 bundle identifier 時用它，否則用
    /// `SwiftCrossUI.<exe 名稱>`;activator CLSID 由它推導，每次執行都相同。
    @MainActor
    public final class WindowsToastNotificationProvider {
        public static let shared = WindowsToastNotificationProvider()

        private var handler: (@MainActor (NotificationResponse) -> Void)?
        private var held: [NotificationResponse] = []
        /// `nil` before `start`, then the HRESULT of `scui_toast_initialize`.
        /// `start` 之前為 `nil`,之後為 `scui_toast_initialize` 的 HRESULT。
        private var initializeResult: Int32?
        private var loggedDiagnostics = false
        nonisolated(unsafe) private static var runOnMain: (@escaping @MainActor () -> Void) -> Void = {
            action in DispatchQueue.main.async { MainActor.assumeIsolated { action() } }
        }

        public let appUserModelID: String
        let activatorCLSID: String
        let displayName: String

        private init() {
            let executable = URL(fileURLWithPath: CommandLine.arguments.first ?? "app")
                .deletingPathExtension().lastPathComponent
            let name = executable.isEmpty ? "SwiftCrossUIApp" : executable
            displayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? name
            let sanitized = String(
                name.map { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" ? $0 : "-" }
            )
            appUserModelID = Bundle.main.bundleIdentifier ?? "SwiftCrossUI.\(sanitized)"
            activatorCLSID = Self.clsid(for: appUserModelID)
        }

        /// Registers the identity and the activator and starts listening.
        /// `runOnMain` is the backend's way onto its UI thread; a click arrives
        /// on a COM thread. / 註冊身分與 activator 並開始接收。`runOnMain` 是 backend 回到 UI 執行緒的方式；
        /// 點擊在 COM 執行緒上抵達。
        public func setResponseHandler(
            _ action: @escaping @MainActor (NotificationResponse) -> Void,
            runOnMain: @escaping (@escaping @MainActor () -> Void) -> Void
        ) {
            handler = action
            Self.runOnMain = runOnMain
            start()
            let pending = held
            held = []
            for response in pending { action(response) }
        }

        @discardableResult
        private func start() -> Int32 {
            if let initializeResult { return initializeResult }
            let result = scui_toast_initialize(
                appUserModelID, displayName, "", activatorCLSID,
                { arguments, _ in
                    let text = arguments.map { String(cString: $0) } ?? ""
                    WindowsToastNotificationProvider.runOnMain {
                        WindowsToastNotificationProvider.shared.activated(arguments: text)
                    }
                },
                nil
            )
            initializeResult = result
            if result < 0 {
                logger.warning(
                    "toast notifications: identity registration failed",
                    metadata: ["hresult": "\(Self.hex(result))", "aumid": "\(appUserModelID)"]
                )
            }
            return result
        }

        private func activated(arguments: String) {
            guard let payload = Self.payload(fromLaunch: arguments) else { return }
            let response = NotificationResponse(
                notificationID: payload.id, userInfo: payload.userInfo, action: .open,
                launchedApp: scui_toast_launched_by_activation() != 0
            )
            if let handler {
                handler(response)
            } else {
                held.append(response)
            }
        }

        public func authorizationStatus(
            completion: @escaping @MainActor (NotificationAuthorizationStatus) -> Void
        ) {
            let initialized = start()
            if initialized < 0 {
                completion(
                    .unavailable(
                        reason: "registering AUMID \(appUserModelID) failed (\(Self.hex(initialized)))"
                    )
                )
                return
            }
            let setting = scui_toast_setting()
            // How the platform took this app's identity (CWindowsNotifications.h), once per launch.
            // 平台如何接受本 app 的身分(見 CWindowsNotifications.h),每次啟動記一次。
            if !loggedDiagnostics {
                loggedDiagnostics = true
                logger.notice(
                    "toast notifications: identity",
                    metadata: [
                        "result": "\(String(cString: scui_toast_diagnostics()))",
                        "aumid": "\(appUserModelID)",
                    ]
                )
            }
            switch setting {
                case 0: completion(.authorized)
                case 1, 2, 3, 4: completion(.denied)
                default:
                    completion(
                        .unavailable(reason: "ToastNotifier.Setting failed (\(Self.hex(setting)))")
                    )
            }
        }

        /// Windows does not ask: notifications are on unless the user or a
        /// policy turned them off, which this reports.
        /// Windows 不詢問：除非使用者或政策關掉，通知預設開啟；這裡回報該狀態。
        public func requestAuthorization(
            options: NotificationAuthorizationOptions,
            completion: @escaping @MainActor (NotificationAuthorizationStatus) -> Void
        ) {
            authorizationStatus(completion: completion)
        }

        public func schedule(
            _ notification: LocalNotification,
            fireDate: Date,
            completion: @escaping @MainActor ((any Error)?) -> Void
        ) {
            start()
            let xml = Self.toastXML(for: notification)
            let result = scui_toast_schedule(
                Self.tag(for: notification.id), xml, fireDate.timeIntervalSince1970
            )
            completion(
                result < 0
                    ? NotificationError(.platform, "AddToSchedule failed (\(Self.hex(result)))")
                    : nil
            )
        }

        public func cancel(ids: [String]) {
            start()
            for id in ids { scui_toast_cancel(Self.tag(for: id)) }
        }

        private final class Entries {
            var items: [(xml: String, seconds: Double)] = []
        }

        private func entries(
            _ list: (scui_toast_entry_callback?, UnsafeMutableRawPointer?) -> Int32
        ) -> [(xml: String, seconds: Double)] {
            start()
            let box = Entries()
            let context = Unmanaged.passRetained(box).toOpaque()
            _ = list(
                { _, xml, seconds, context in
                    guard let context else { return }
                    let box = Unmanaged<Entries>.fromOpaque(context).takeUnretainedValue()
                    box.items.append((xml.map { String(cString: $0) } ?? "", seconds))
                },
                context
            )
            Unmanaged<Entries>.fromOpaque(context).release()
            return box.items
        }

        public func pending(completion: @escaping @MainActor ([LocalNotification]) -> Void) {
            let items = entries { scui_toast_list_scheduled($0, $1) }
            completion(
                items.compactMap { item in
                    guard let payload = Self.payload(fromToastXML: item.xml) else { return nil }
                    let texts = Self.texts(inToastXML: item.xml)
                    return LocalNotification(
                        id: payload.id,
                        content: NotificationContent(
                            title: texts.first ?? "",
                            body: texts.dropFirst().joined(separator: "\n"),
                            userInfo: payload.userInfo
                        ),
                        trigger: .date(Date(timeIntervalSince1970: item.seconds))
                    )
                }
            )
        }

        public func delivered(completion: @escaping @MainActor ([String]) -> Void) {
            let items = entries { scui_toast_list_history($0, $1) }
            completion(items.compactMap { Self.payload(fromToastXML: $0.xml)?.id })
        }

        // MARK: Encoding / 編碼

        struct Payload: Codable {
            var id: String
            var userInfo: [String: String]
        }

        static let launchPrefix = "scui-notification:"

        static func toastXML(for notification: LocalNotification) -> String {
            let payload = Payload(id: notification.id, userInfo: notification.content.userInfo)
            let json =
                (try? JSONEncoder().encode(payload)).flatMap { String(data: $0, encoding: .utf8) }
                ?? "{}"
            var lines = "<text>\(escape(notification.content.title))</text>"
            if let subtitle = notification.content.subtitle {
                lines += "<text>\(escape(subtitle))</text>"
            }
            lines += "<text>\(escape(notification.content.body))</text>"
            let audio = notification.content.playsSound ? "" : "<audio silent=\"true\"/>"
            return """
                <toast launch="\(escape(launchPrefix + json))"><visual><binding template="ToastGeneric">\
                \(lines)</binding></visual>\(audio)</toast>
                """
        }

        static func payload(fromLaunch launch: String) -> Payload? {
            guard launch.hasPrefix(launchPrefix) else { return nil }
            let json = Data(launch.dropFirst(launchPrefix.count).utf8)
            return try? JSONDecoder().decode(Payload.self, from: json)
        }

        static func payload(fromToastXML xml: String) -> Payload? {
            guard let start = xml.range(of: "launch=\"") else { return nil }
            guard let end = xml[start.upperBound...].firstIndex(of: "\"") else { return nil }
            return payload(fromLaunch: unescape(String(xml[start.upperBound..<end])))
        }

        static func texts(inToastXML xml: String) -> [String] {
            var result: [String] = []
            var rest = xml[...]
            while let open = rest.range(of: "<text>"),
                let close = rest[open.upperBound...].range(of: "</text>")
            {
                result.append(unescape(String(rest[open.upperBound..<close.lowerBound])))
                rest = rest[close.upperBound...]
            }
            return result
        }

        static func escape(_ text: String) -> String {
            text.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
                .replacingOccurrences(of: "\"", with: "&quot;")
                .replacingOccurrences(of: "'", with: "&apos;")
        }

        static func unescape(_ text: String) -> String {
            text.replacingOccurrences(of: "&quot;", with: "\"")
                .replacingOccurrences(of: "&apos;", with: "'")
                .replacingOccurrences(of: "&lt;", with: "<")
                .replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&amp;", with: "&")
        }

        static func fnv1a(_ text: String, seed: UInt64 = 0xcbf2_9ce4_8422_2325) -> UInt64 {
            var hash = seed
            for byte in text.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 0x0000_0100_0000_01b3
            }
            return hash
        }

        /// 12 hex digits (48 bits of the hash). `ScheduledToastNotification.Id` documents 16
        /// characters, and AddToSchedule refused a 16-digit Id with 0x803E0120 WPN_E_DEV_ID_SIZE
        /// on windows-latest (CI run 50452840944); an app's ids can be longer still.
        /// 12 個十六進位數字(雜湊的 48 位元)。`ScheduledToastNotification.Id` 文件寫 16 字元，但 windows-latest 上
        /// AddToSchedule 以 0x803E0120 WPN_E_DEV_ID_SIZE 拒絕了 16 位的 Id(CI run 50452840944);app 的 id 還可能更長。
        static func tag(for id: String) -> String {
            let hash = fnv1a(id)
            let digits = String(hash & 0xFFFF_FFFF_FFFF, radix: 16)
            return String(repeating: "0", count: 12 - digits.count) + digits
        }

        static func clsid(for aumid: String) -> String {
            let high = fnv1a(aumid)
            let low = fnv1a(aumid, seed: 0x8422_2325_cbf2_9ce4)
            func hex(_ value: UInt64, _ width: Int) -> String {
                let digits = String(value, radix: 16, uppercase: true)
                return String(repeating: "0", count: max(0, width - digits.count)) + digits
            }
            // Version 4 and RFC 4122 variant bits, so it is a well-formed GUID.
            // 設定 version 4 與 RFC 4122 variant 位元，使它是格式正確的 GUID。
            let a = high >> 32
            let b = (high >> 16) & 0xFFFF
            let c = (high & 0x0FFF) | 0x4000
            let d = ((low >> 48) & 0x3FFF) | 0x8000
            let e = low & 0xFFFF_FFFF_FFFF
            return "{\(hex(a, 8))-\(hex(b, 4))-\(hex(c, 4))-\(hex(d, 4))-\(hex(e, 12))}"
        }

        static func hex(_ result: Int32) -> String {
            "0x" + String(UInt32(bitPattern: result), radix: 16, uppercase: true)
        }
    }
#endif
