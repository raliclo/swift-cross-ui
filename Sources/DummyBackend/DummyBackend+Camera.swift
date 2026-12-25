@_spi(Backends) import SwiftCrossUI

// Answers what a test told it to. / 回答測試所指定的內容。
extension DummyBackend: BackendFeatures.CameraPermissions {
    public func cameraPermissionStatus(completion: @escaping @MainActor (DevicePermissionStatus) -> Void) {
        completion(cameraPermission)
    }

    public func requestCameraPermission(completion: @escaping @MainActor (DevicePermissionStatus) -> Void) {
        if cameraPermission == .notDetermined { cameraPermission = .authorized }
        completion(cameraPermission)
    }
}

extension DummyBackend: BackendFeatures.CameraFrameSources, BackendFeatures.CameraFrameViews {
    public func startCamera(
        _ request: CameraRequest, handler: @escaping @MainActor (CameraEvent) -> Void
    ) -> @MainActor () -> Void {
        if let cameraError {
            handler(.failed(cameraError))
            return {}
        }
        let id = startedCameras
        startedCameras += 1
        runningCameras[id] = (request, handler)
        return { [self] in runningCameras[id] = nil }
    }

    public func createCameraFrameView() -> Widget { CameraFrameWidget() }

    public func setCameraContentMode(of view: Widget, to contentMode: ContentMode) {
        (view as! CameraFrameWidget).contentMode = contentMode
    }

    public func showCameraFrame(_ frame: CameraFrame, in view: Widget) {
        (view as! CameraFrameWidget).frames.append(frame)
    }

    public class CameraFrameWidget: Widget {
        @_spi(Backends) public var frames: [CameraFrame] = []
        @_spi(Backends) public var contentMode: ContentMode?
    }
}
