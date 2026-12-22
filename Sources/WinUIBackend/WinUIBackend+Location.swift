@_spi(Backends) import SwiftCrossUI

// Windows.Devices.Geolocation.Geolocator, shared with GtkBackend on Windows. See
// WindowsLocationProvider. / Windows.Devices.Geolocation.Geolocator,與 Windows 上的 GtkBackend 共用。
// 見 WindowsLocationProvider。
extension WinUIBackend: BackendFeatures.DeviceLocations {
    public var locationServiceName: String { WindowsLocationProvider.service }

    public func locationPermissionStatus(
        _ access: LocationAccess,
        completion: @escaping @MainActor (DevicePermissionStatus) -> Void
    ) {
        WindowsLocationProvider.status(completion: completion)
    }

    public func requestLocationPermission(
        _ access: LocationAccess,
        completion: @escaping @MainActor (DevicePermissionStatus) -> Void
    ) {
        WindowsLocationProvider.request(completion: completion)
    }

    public func startLocationUpdates(
        _ request: LocationRequest,
        handler: @escaping @MainActor (LocationEvent) -> Void
    ) -> @MainActor () -> Void {
        WindowsLocationProvider.start(request, handler: handler)
    }
}
