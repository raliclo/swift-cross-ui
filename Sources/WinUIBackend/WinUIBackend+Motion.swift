@_spi(Backends) import SwiftCrossUI

// Windows.Devices.Sensors, shared with GtkBackend on Windows. See WindowsMotionProvider.
// Windows.Devices.Sensors,與 Windows 上的 GtkBackend 共用。見 WindowsMotionProvider。
extension WinUIBackend: BackendFeatures.DeviceMotionSensors {
    public func startMotionUpdates(
        _ request: MotionRequest,
        handler: @escaping @MainActor (MotionSensorEvent) -> Void
    ) -> @MainActor () -> Void {
        WindowsMotionProvider.start(request, handler: handler)
    }
}
