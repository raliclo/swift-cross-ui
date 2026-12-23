import Logging
@_spi(Backends) import SwiftCrossUI

let locationLogger = Logger(label: "SwiftCrossUILocation")

extension LocationServices {
    /// The service to use: the backend's own, else Core Location on Apple's
    /// systems, where no backend has one (see `BackendFeatures.DeviceLocations`).
    /// 要使用的服務：backend 自己的，否則在 Apple 的系統上是 Core Location;那裡沒有 backend 提供(見
    /// `BackendFeatures.DeviceLocations`)。
    static var current: (any BackendFeatures.DeviceLocations)? {
        #if canImport(CoreLocation)
            backend ?? AppleLocationService()
        #else
            backend
        #endif
    }

    static var currentName: String { current?.locationServiceName ?? backendName }

    static func permission(
        _ ask: (
            any BackendFeatures.DeviceLocations,
            @escaping @MainActor (DevicePermissionStatus) -> Void
        ) -> Void
    ) async -> DevicePermissionStatus {
        guard let current else {
            return .unavailable(
                DeviceServiceReport(
                    service: backendName, call: "BackendFeatures.DeviceLocations",
                    answer: "not implemented"))
        }
        return await withCheckedContinuation { continuation in
            ask(current) { continuation.resume(returning: $0) }
        }
    }
}

#if canImport(CoreLocation)
    /// AppleLocationProvider in the shape of a backend's service.
    /// 以 backend 服務的形狀呈現的 AppleLocationProvider。
    @MainActor
    struct AppleLocationService: BackendFeatures.DeviceLocations {
        var locationServiceName: String { AppleLocationProvider.service }

        func locationPermissionStatus(
            _ access: LocationAccess,
            completion: @escaping @MainActor (DevicePermissionStatus) -> Void
        ) {
            AppleLocationProvider.status(access, completion: completion)
        }

        func requestLocationPermission(
            _ access: LocationAccess,
            completion: @escaping @MainActor (DevicePermissionStatus) -> Void
        ) {
            AppleLocationProvider.request(access, completion: completion)
        }

        func startLocationUpdates(
            _ request: LocationRequest,
            handler: @escaping @MainActor (LocationEvent) -> Void
        ) -> @MainActor () -> Void {
            AppleLocationProvider.start(request, handler: handler)
        }
    }
#endif
