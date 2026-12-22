#if os(Windows)
    import Foundation
    import WindowsDeviceServices

    /// Location on Windows, shared by WinUIBackend and GtkBackend:
    /// `Windows.Devices.Geolocation.Geolocator`. See
    /// `WindowsDeviceServices/location.c`.
    /// Windows 的位置，由 WinUIBackend 與 GtkBackend 共用:`Windows.Devices.Geolocation.Geolocator`。見
    /// `WindowsDeviceServices/location.c`。
    @MainActor
    @_spi(Backends)
    public enum WindowsLocationProvider {
        public nonisolated static let service = "Windows.Devices.Geolocation"

        /// Running requests by number. The number, not an object, goes through C: an event may
        /// already be on its way to the main queue when its request stops.
        /// 以編號記錄執行中的要求。經過 C 的是編號而不是物件：要求停止時，可能已有事件正在前往 main queue 的途中。
        private static var running:
            [UInt: (Int32, Location?, DeviceServiceReport) -> Void] = [:]
        private static var next: UInt = 1

        private static func permission(
            _ status: Int32, _ report: DeviceServiceReport
        ) -> DevicePermissionStatus {
            switch Int(status) {
                case SCUI_WIN_ACCESS_ALLOWED: .authorized
                case SCUI_WIN_ACCESS_NOT_ASKED: .notDetermined
                case SCUI_WIN_ACCESS_UNAVAILABLE: .unavailable(report)
                default: .denied
            }
        }

        /// AppCapability's answer, which shows nothing. / AppCapability 的回答，不顯示任何東西。
        private static func capability() -> (Int32, DeviceServiceReport) {
            var answer = [CChar](repeating: 0, count: 128)
            let status = scui_win_location_status(&answer, Int32(answer.count))
            let text = answer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
            return (
                status,
                DeviceServiceReport(
                    service: "AppCapability(\"location\")", call: "CheckAccess()", answer: text)
            )
        }

        public static func status(
            completion: @escaping @MainActor (DevicePermissionStatus) -> Void
        ) {
            let (status, report) = capability()
            completion(permission(status, report))
        }

        public static func request(
            completion: @escaping @MainActor (DevicePermissionStatus) -> Void
        ) {
            let id = register { status, _, report in
                logger.debug("location permission", metadata: ["answer": "\(report)"])
                completion(permission(status, report))
            }
            scui_win_location_request_access(
                { @Sendable context, status, call, answer in
                    WindowsLocationProvider.deliver(context, status, nil, call, answer, last: true)
                },
                UnsafeMutableRawPointer(bitPattern: id)
            )
        }

        public static func start(
            _ request: LocationRequest,
            handler: @escaping @MainActor (LocationEvent) -> Void
        ) -> @MainActor () -> Void {
            // Making a Geolocator is what shows Windows' question, and a sequence must not ask.
            // 會顯示 Windows 詢問的是建立 Geolocator,而序列不可以詢問。
            let (access, known) = capability()
            if Int(access) != SCUI_WIN_ACCESS_ALLOWED {
                handler(
                    .failed(
                        Int(access) == SCUI_WIN_ACCESS_OFF
                            ? .servicesDisabled(known)
                            : .notAuthorized(permission(access, known), known)))
                return {}
            }
            let id = register { status, location, report in
                switch Int(status) {
                    case SCUI_WIN_LOCATION_FIX:
                        if let location { handler(.location(location)) }
                    case SCUI_WIN_LOCATION_WAITING: handler(.waiting("\(report)"))
                    case SCUI_WIN_LOCATION_DISABLED:
                        // The same status for "you may not" and "location is off": ask which.
                        // 「不可以使用」與「定位已關閉」是同一個狀態：詢問是哪一個。
                        let (now, _) = capability()
                        handler(
                            .failed(
                                Int(now) == SCUI_WIN_ACCESS_DENIED
                                    ? .notAuthorized(.denied, report) : .servicesDisabled(report)))
                    case SCUI_WIN_LOCATION_UNAVAILABLE: handler(.failed(.unavailable(report)))
                    default: handler(.failed(.failed(report)))
                }
            }
            var handle = scui_win_location_start(
                request.accuracy.meters, request.distanceFilter,
                // @Sendable: called on a worker thread; see WindowsSensoryFeedbackProvider.
                // @Sendable:會在 worker 執行緒上呼叫；見 WindowsSensoryFeedbackProvider。
                { @Sendable context, status, fix, call, answer in
                    WindowsLocationProvider.deliver(
                        context, status, fix.map { Location($0.pointee) }, call, answer, last: false)
                },
                UnsafeMutableRawPointer(bitPattern: id)
            )
            return {
                guard let stopping = handle else { return }
                handle = nil
                running[id] = nil
                scui_win_location_stop(stopping)
            }
        }

        private static func register(
            _ event: @escaping (Int32, Location?, DeviceServiceReport) -> Void
        ) -> UInt {
            let id = next
            next += 1
            running[id] = event
            return id
        }

        private nonisolated static func deliver(
            _ context: UnsafeMutableRawPointer?, _ status: Int32, _ location: Location?,
            _ call: UnsafePointer<CChar>?, _ answer: UnsafePointer<CChar>?, last: Bool
        ) {
            let id = UInt(bitPattern: context)
            let report = DeviceServiceReport(
                service: service,
                call: call.map { String(cString: $0) } ?? "",
                answer: answer.map { String(cString: $0) } ?? "")
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let event = running[id] else {
                        LocationServices.activity.eventsAfterStop += 1
                        return
                    }
                    if last { running[id] = nil }
                    event(status, location, report)
                }
            }
        }
    }

    extension Location {
        fileprivate init(_ fix: scui_win_location_fix) {
            func known(_ value: Double) -> Double? { value.isNaN ? nil : value }
            self.init(
                latitude: fix.latitude,
                longitude: fix.longitude,
                horizontalAccuracy: known(fix.accuracy),
                altitude: known(fix.altitude),
                verticalAccuracy: known(fix.altitudeAccuracy),
                speed: known(fix.speed),
                course: known(fix.heading),
                timestamp: Date(timeIntervalSince1970: fix.timestamp)
            )
        }
    }
#endif
