#if canImport(CoreLocation)
    import CoreLocation
    import Foundation
    @_spi(Backends) import SwiftCrossUI

    /// Location on iOS and macOS: `CLLocationManager`, whatever the
    /// backend: AppKitBackend, UIKitBackend, GtkBackend on macOS.
    ///
    /// Not `CLLocationUpdate.liveUpdates`, which the plan named first: it takes
    /// a kind of activity, and neither an accuracy nor a distance filter.
    ///
    /// The status is read before anything is started. On macOS
    /// `startUpdatingLocation` itself shows the permission prompt, and a
    /// sequence must not ask; so "not determined" is an error here.
    ///
    /// iOS 與 macOS 的位置:`CLLocationManager`,不論 backend 是 UIKitBackend、AppKitBackend 或 macOS 上的 GtkBackend。沒有使用計畫中
    /// 先提到的 `CLLocationUpdate.liveUpdates`:它接受的是活動種類，既沒有精確度也沒有距離篩選。啟動任何東西之前先讀取狀態：在 macOS
    /// 上 `startUpdatingLocation` 本身就會顯示權限詢問，而序列不可以詢問；因此「未決定」在這裡是錯誤。
    @MainActor
    enum AppleLocationProvider {
        nonisolated static let service = "CLLocationManager"

        static func status(
            _ access: LocationAccess,
            completion: @escaping @MainActor (DevicePermissionStatus) -> Void
        ) {
            AppleAuthorizationReader.read { completion(status(of: $0, for: access)) }
        }

        nonisolated static func status(
            of status: CLAuthorizationStatus, for access: LocationAccess
        ) -> DevicePermissionStatus {
            switch status {
                case .notDetermined: .notDetermined
                case .restricted, .denied: .denied
                #if !os(macOS)
                    // Asking for .always again may still show the system's upgrade prompt.
                    // 再次要求 .always 時，系統仍可能顯示升級詢問。
                    case .authorizedWhenInUse: access == .always ? .notDetermined : .authorized
                #endif
                default: .authorized
            }
        }

        static func request(
            _ access: LocationAccess,
            completion: @escaping @MainActor (DevicePermissionStatus) -> Void
        ) {
            status(access) { current in
                guard current == .notDetermined else {
                    completion(current)
                    return
                }
                ask(access, completion: completion)
            }
        }

        private static func ask(
            _ access: LocationAccess,
            completion: @escaping @MainActor (DevicePermissionStatus) -> Void
        ) {
            // Without the usage string the system ignores the request and never answers.
            // 沒有用途說明字串時，系統會忽略要求且永遠不回答。
            let keys = usageKeys(access)
            guard keys.contains(where: { Bundle.main.object(forInfoDictionaryKey: $0) != nil }) else {
                locationLogger.error(
                    "location permission not asked: Info.plist has none of \(keys.joined(separator: ", "))")
                completion(.notDetermined)
                return
            }
            let asker = AppleLocationPermissionAsker(access: access, completion: completion)
            asker.ask()
        }

        nonisolated static func usageKeys(_ access: LocationAccess) -> [String] {
            #if os(macOS)
                ["NSLocationUsageDescription", "NSLocationWhenInUseUsageDescription",
                 "NSLocationAlwaysAndWhenInUseUsageDescription"]
            #else
                access == .always
                    ? ["NSLocationAlwaysAndWhenInUseUsageDescription"]
                    : ["NSLocationWhenInUseUsageDescription"]
            #endif
        }

        static func start(
            _ request: LocationRequest,
            handler: @escaping @MainActor (LocationEvent) -> Void
        ) -> @MainActor () -> Void {
            let updates = AppleLocationUpdates(handler: handler)
            updates.start(request)
            return { updates.stop() }
        }

        nonisolated static func location(_ location: CLLocation) -> Location {
            Location(
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude,
                // Core Location writes "unknown" as a negative number. / Core Location 以負數表示「未知」。
                horizontalAccuracy: known(location.horizontalAccuracy),
                altitude: location.verticalAccuracy > 0 ? location.altitude : nil,
                verticalAccuracy: location.verticalAccuracy > 0 ? location.verticalAccuracy : nil,
                speed: known(location.speed),
                course: known(location.course),
                timestamp: location.timestamp
            )
        }

        private nonisolated static func known(_ value: Double) -> Double? {
            value >= 0 ? value : nil
        }
    }

    /// Reads the permission. A new `CLLocationManager` can say "not determined", or the opposite, before
    /// it has heard from the system (macOS, CI run 51151913206); it calls
    /// `locationManagerDidChangeAuthorization` once it has.
    /// 讀取權限。新的 `CLLocationManager` 在得到系統的消息之前，可能說「未決定」,也可能相反(macOS,CI run 51151913206);得到之後會呼叫
    /// `locationManagerDidChangeAuthorization`。
    @MainActor
    private final class AppleAuthorizationReader: NSObject, CLLocationManagerDelegate {
        private let manager = CLLocationManager()
        private var completion: (@MainActor (CLAuthorizationStatus) -> Void)?
        private var keepAlive: AppleAuthorizationReader?

        static func read(_ completion: @escaping @MainActor (CLAuthorizationStatus) -> Void) {
            let reader = AppleAuthorizationReader()
            reader.completion = completion
            reader.keepAlive = reader
            reader.manager.delegate = reader
            // Not promised in a time; two seconds is plenty. / 沒有保證時限；兩秒已綽綽有餘。
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                reader.finish()
            }
        }

        nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
            MainActor.assumeIsolated { self.finish() }
        }

        private func finish() {
            guard let completion else { return }
            self.completion = nil
            manager.delegate = nil
            keepAlive = nil
            completion(manager.authorizationStatus)
        }
    }

    /// Asks once, and answers when the status is no longer "not determined".
    /// 詢問一次，並在狀態不再是「未決定」時回答。
    @MainActor
    private final class AppleLocationPermissionAsker: NSObject, CLLocationManagerDelegate {
        private let manager = CLLocationManager()
        private let access: LocationAccess
        private var completion: (@MainActor (DevicePermissionStatus) -> Void)?
        private var before: CLAuthorizationStatus = .notDetermined
        // The manager holds its delegate weakly, so this holds itself until it has the answer.
        // manager 以 weak 持有 delegate,所以在得到答案之前由它自己持有自己。
        private var keepAlive: AppleLocationPermissionAsker?

        init(
            access: LocationAccess,
            completion: @escaping @MainActor (DevicePermissionStatus) -> Void
        ) {
            self.access = access
            self.completion = completion
        }

        func ask() {
            keepAlive = self
            before = manager.authorizationStatus
            manager.delegate = self
            #if os(tvOS)
                manager.requestWhenInUseAuthorization()
            #else
                switch access {
                    case .whenInUse: manager.requestWhenInUseAuthorization()
                    case .always:
                        manager.requestAlwaysAuthorization()
                        #if !os(macOS)
                            // From "when in use" iOS may keep the answer to itself (it asks later, when
                            // the app uses the location in the background): report what holds now.
                            // 由「使用期間」升級時 iOS 可能不回答(之後 app 在背景使用位置時才詢問)：回報目前成立的狀態。
                            if before == .authorizedWhenInUse {
                                Task { @MainActor in
                                    try? await Task.sleep(nanoseconds: 60_000_000_000)
                                    self.finish()
                                }
                            }
                        #endif
                }
            #endif
        }

        // Also called right after `delegate` is set, with the status as it was.
        // 設定 `delegate` 之後也會立刻以原本的狀態呼叫一次。
        nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
            MainActor.assumeIsolated {
                guard self.manager.authorizationStatus != self.before else { return }
                self.finish()
            }
        }

        private func finish() {
            guard let completion else { return }
            self.completion = nil
            manager.delegate = nil
            completion(AppleLocationProvider.status(of: manager.authorizationStatus, for: access))
            keepAlive = nil
        }
    }

    /// One running location request. 一個執行中的位置要求。
    @MainActor
    final class AppleLocationUpdates: NSObject, CLLocationManagerDelegate {
        private let manager = CLLocationManager()
        private var handler: (@MainActor (LocationEvent) -> Void)?

        init(handler: @escaping @MainActor (LocationEvent) -> Void) {
            self.handler = handler
        }

        func start(_ request: LocationRequest) {
            AppleAuthorizationReader.read { self.start(request, as: $0) }
        }

        private func start(_ request: LocationRequest, as status: CLAuthorizationStatus) {
            guard handler != nil else { return }  // stopped meanwhile / 期間已停止
            let allowed = AppleLocationProvider.status(of: status, for: .whenInUse)
            guard allowed == .authorized else {
                if allowed == .denied {
                    reportDenial("authorizationStatus", Self.name(status))
                    return
                }
                fail(
                    .notAuthorized(
                        allowed,
                        DeviceServiceReport(
                            service: AppleLocationProvider.service, call: "authorizationStatus",
                            answer: Self.name(status))))
                return
            }
            switch request.accuracy.meters {
                case 0: manager.desiredAccuracy = kCLLocationAccuracyBest
                case let meters: manager.desiredAccuracy = meters
            }
            manager.distanceFilter =
                request.distanceFilter > 0 ? request.distanceFilter : kCLDistanceFilterNone
            manager.delegate = self
            #if os(tvOS)
                manager.requestLocation()  // tvOS has no continuous updates / tvOS 沒有連續更新
            #else
                manager.startUpdatingLocation()
            #endif
        }

        func stop() {
            handler = nil
            manager.delegate = nil
            manager.stopUpdatingLocation()
        }

        private func fail(_ error: LocationError) {
            handler?(.failed(error))
        }

        nonisolated func locationManager(
            _ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]
        ) {
            let converted = locations.map(AppleLocationProvider.location)
            MainActor.assumeIsolated {
                for location in converted { self.handler?(.location(location)) }
            }
        }

        nonisolated func locationManager(
            _ manager: CLLocationManager, didFailWithError error: any Error
        ) {
            let code = (error as? CLError)?.code
            let text = "didFailWithError \((error as NSError).domain) \((error as NSError).code)"
            MainActor.assumeIsolated {
                switch code {
                    // "Unable to obtain a location value right away": the manager keeps trying.
                    // 「無法立即取得位置」:manager 會繼續嘗試。
                    case .locationUnknown?: self.handler?(.waiting(text))
                    case .denied?: self.reportDenial("startUpdatingLocation()", text)
                    default:
                        self.fail(
                            .failed(
                                DeviceServiceReport(
                                    service: AppleLocationProvider.service,
                                    call: "startUpdatingLocation()", answer: text)))
                }
            }
        }

        /// `.denied` is the app's permission taken away, or location turned off for the whole device.
        /// `locationServicesEnabled()` can block, so it is asked off the main thread.
        /// `.denied` 是 app 的權限被收回，或整台裝置的定位被關閉。`locationServicesEnabled()` 可能卡住，所以不在主執行緒上詢問。
        private func reportDenial(_ call: String, _ text: String) {
            Task { @MainActor in
                let enabled = await Task.detached { CLLocationManager.locationServicesEnabled() }.value
                let report = DeviceServiceReport(
                    service: AppleLocationProvider.service, call: call,
                    answer: "\(text), locationServicesEnabled \(enabled)")
                self.fail(enabled ? .notAuthorized(.denied, report) : .servicesDisabled(report))
            }
        }

        nonisolated static func name(_ status: CLAuthorizationStatus) -> String {
            switch status {
                case .notDetermined: "notDetermined"
                case .restricted: "restricted"
                case .denied: "denied"
                case .authorizedAlways: "authorizedAlways"
                #if !os(macOS)
                    case .authorizedWhenInUse: "authorizedWhenInUse"
                #endif
                default: "CLAuthorizationStatus(\(status.rawValue))"
            }
        }
    }
#endif
