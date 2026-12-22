@_spi(Backends) import SwiftCrossUI

// CLLocationManager, shared by UIKitBackend, AppKitBackend and GtkBackend on macOS. See
// AppleLocationProvider. / CLLocationManager,由 UIKitBackend、AppKitBackend 與 macOS 上的 GtkBackend 共用。
// 見 AppleLocationProvider。
extension AppKitBackend: BackendFeatures.DeviceLocations {
    public var locationServiceName: String { AppleLocationProvider.service }

    public func locationPermissionStatus(
        _ access: LocationAccess,
        completion: @escaping @MainActor (DevicePermissionStatus) -> Void
    ) {
        AppleLocationProvider.status(access, completion: completion)
    }

    public func requestLocationPermission(
        _ access: LocationAccess,
        completion: @escaping @MainActor (DevicePermissionStatus) -> Void
    ) {
        AppleLocationProvider.request(access, completion: completion)
    }

    public func startLocationUpdates(
        _ request: LocationRequest,
        handler: @escaping @MainActor (LocationEvent) -> Void
    ) -> @MainActor () -> Void {
        AppleLocationProvider.start(request, handler: handler)
    }
}
