import Foundation
import GtkCHelpers
@_spi(Backends) import SwiftCrossUI

// Location follows the OS, not GTK (plan-android-jni.md section 6): CLLocationManager on macOS
// (shared with AppKitBackend), Geolocator on Windows (shared with WinUIBackend), and GeoClue or the
// desktop portal on Linux and WSL (gtk_location.c).
// 位置跟著作業系統，而不是 GTK(plan-android-jni.md 第 6 節):macOS 上是 CLLocationManager(與 AppKitBackend 共用),Windows 上是
// Geolocator(與 WinUIBackend 共用),Linux 與 WSL 上是 GeoClue 或桌面 portal(gtk_location.c)。
extension GtkBackend: BackendFeatures.DeviceLocations {
    public var locationServiceName: String {
        #if os(macOS)
            AppleLocationProvider.service
        #elseif os(Windows)
            WindowsLocationProvider.service
        #else
            String(cString: scui_location_service())
        #endif
    }

    public func locationPermissionStatus(
        _ access: LocationAccess,
        completion: @escaping @MainActor (DevicePermissionStatus) -> Void
    ) {
        #if os(macOS)
            AppleLocationProvider.status(access, completion: completion)
        #elseif os(Windows)
            WindowsLocationProvider.status(completion: completion)
        #else
            completion(LinuxLocationProvider.lastAnswer)
        #endif
    }

    public func requestLocationPermission(
        _ access: LocationAccess,
        completion: @escaping @MainActor (DevicePermissionStatus) -> Void
    ) {
        #if os(macOS)
            AppleLocationProvider.request(access, completion: completion)
        #elseif os(Windows)
            WindowsLocationProvider.request(completion: completion)
        #else
            LinuxLocationProvider.request(completion: completion)
        #endif
    }

    public func startLocationUpdates(
        _ request: LocationRequest,
        handler: @escaping @MainActor (LocationEvent) -> Void
    ) -> @MainActor () -> Void {
        #if os(macOS)
            AppleLocationProvider.start(request, handler: handler)
        #elseif os(Windows)
            WindowsLocationProvider.start(request, handler: handler)
        #else
            LinuxLocationProvider.start(request, handler: handler)
        #endif
    }
}

#if !os(Windows) && !os(macOS)
    /// GeoClue, or the portal in a sandbox. Neither tells what the user decided
    /// before it is started, so the status is the last answer this process got.
    /// GeoClue,或 sandbox 中的 portal。兩者在啟動之前都不會說出使用者的決定，所以狀態是此行程得到的最後一個回答。
    @MainActor
    private enum LinuxLocationProvider {
        static var lastAnswer = DevicePermissionStatus.notDetermined

        @MainActor
        final class Running {
            let event: @MainActor (Int32, Location?, DeviceServiceReport) -> Void
            init(_ event: @escaping @MainActor (Int32, Location?, DeviceServiceReport) -> Void) {
                self.event = event
            }
        }

        /// Starts the service; returns what stops it. / 啟動服務；回傳用來停止它的 closure。
        static func run(
            _ request: LocationRequest,
            event: @escaping @MainActor (Int32, Location?, DeviceServiceReport) -> Void
        ) -> @MainActor () -> Void {
            let running = Unmanaged.passRetained(
                Running { status, location, report in
                    switch Int(status) {
                        case SCUI_LOCATION_STARTED, SCUI_LOCATION_FIX: lastAnswer = .authorized
                        case SCUI_LOCATION_DENIED: lastAnswer = .denied
                        case SCUI_LOCATION_UNAVAILABLE: lastAnswer = .unavailable(report)
                        default: break
                    }
                    event(status, location, report)
                })
            var handle = scui_location_start(
                Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName,
                request.accuracy.meters,
                request.distanceFilter,
                { context, status, fix, call, answer in
                    let location = fix.map { Location($0.pointee) }
                    let report = DeviceServiceReport(
                        service: String(cString: scui_location_service()),
                        call: call.map { String(cString: $0) } ?? "",
                        answer: answer.map { String(cString: $0) } ?? ""
                    )
                    let address = UInt(bitPattern: context)
                    // Called from the GTK main loop. / 由 GTK main loop 呼叫。
                    MainActor.assumeIsolated {
                        guard let pointer = UnsafeRawPointer(bitPattern: address) else { return }
                        // Kept alive here: the event may stop, and so release, itself.
                        // 在這裡保持存活:event 可能會停止並因此釋放自己。
                        let running = Unmanaged<Running>.fromOpaque(pointer).takeUnretainedValue()
                        withExtendedLifetime(running) { running.event(status, location, report) }
                    }
                },
                running.toOpaque()
            )
            return {
                guard let stopping = handle else { return }
                handle = nil
                // No callback comes after this. / 此後不會再有 callback。
                scui_location_stop(stopping)
                running.release()
            }
        }

        static func start(
            _ request: LocationRequest,
            handler: @escaping @MainActor (LocationEvent) -> Void
        ) -> @MainActor () -> Void {
            run(request) { status, location, report in
                switch Int(status) {
                    case SCUI_LOCATION_FIX:
                        if let location { handler(.location(location)) }
                    case SCUI_LOCATION_STARTED, SCUI_LOCATION_WAITING:
                        handler(.waiting("\(report)"))
                    case SCUI_LOCATION_DENIED:
                        handler(.failed(.notAuthorized(.denied, report)))
                    case SCUI_LOCATION_UNAVAILABLE:
                        handler(.failed(.unavailable(report)))
                    default:
                        handler(.failed(.failed(report)))
                }
            }
        }

        /// Starting is how both ask, so start, take the answer and stop.
        /// 兩者都是在啟動時詢問，所以啟動、取得回答、然後停止。
        static func request(completion: @escaping @MainActor (DevicePermissionStatus) -> Void) {
            var stop: (@MainActor () -> Void)?
            var isAnswered = false
            stop = run(LocationRequest(accuracy: .kilometer, distanceFilter: 0)) { status, _, report in
                guard !isAnswered, Int(status) != SCUI_LOCATION_WAITING else { return }
                isAnswered = true
                if Int(status) == SCUI_LOCATION_FAILED {
                    logger.error("location permission", metadata: ["answer": "\(report)"])
                }
                let answer = lastAnswer
                // No callback comes before scui_location_start returns, so `stop` is set.
                // scui_location_start 回傳之前不會有 callback,所以 `stop` 已設定。
                stop?()
                stop = nil
                completion(answer)
            }
        }
    }

    extension Location {
        init(_ fix: scui_location_fix) {
            func known(_ value: Double) -> Double? { value.isNaN ? nil : value }
            self.init(
                latitude: fix.latitude,
                longitude: fix.longitude,
                horizontalAccuracy: known(fix.accuracy),
                altitude: known(fix.altitude),
                speed: known(fix.speed),
                course: known(fix.heading),
                timestamp: Date(timeIntervalSince1970: fix.timestamp)
            )
        }
    }
#endif
