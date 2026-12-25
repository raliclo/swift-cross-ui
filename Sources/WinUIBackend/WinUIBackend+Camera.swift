import Foundation
@_spi(Backends) import SwiftCrossUI
import WinUI

// Media Foundation, shared with GtkBackend on Windows (WindowsCameraProvider); its pictures go into a WriteableBitmap.
// Media Foundation,與 Windows 上的 GtkBackend 共用(WindowsCameraProvider);畫面放進 WriteableBitmap。
extension WinUIBackend: BackendFeatures.CameraPermissions, BackendFeatures.CameraFrameSources {
    public func cameraPermissionStatus(completion: @escaping @MainActor (DevicePermissionStatus) -> Void) {
        completion(WindowsCameraProvider.permission().0)
    }

    public func requestCameraPermission(completion: @escaping @MainActor (DevicePermissionStatus) -> Void) {
        completion(WindowsCameraProvider.permission().0)
    }

    public func startCamera(
        _ request: CameraRequest, handler: @escaping @MainActor (CameraEvent) -> Void
    ) -> @MainActor () -> Void {
        WindowsCameraProvider.start(request, handler: handler)
    }
}

extension WinUIBackend: BackendFeatures.CameraFrameViews {
    public func createCameraFrameView() -> Widget {
        WinUI.Image()
    }

    public func setCameraContentMode(of view: Widget, to contentMode: ContentMode) {
        (view as! WinUI.Image).stretch = contentMode == .fill ? .uniformToFill : .uniform
    }

    public func showCameraFrame(_ frame: CameraFrame, in view: Widget) {
        let image = view as! WinUI.Image
        let (width, height) = (Int32(frame.info.width), Int32(frame.info.height))
        guard width > 0, height > 0 else { return }
        let bitmap: WriteableBitmap
        if let existing = image.source as? WriteableBitmap, existing.pixelWidth == width,
            existing.pixelHeight == height
        {
            bitmap = existing
        } else {
            bitmap = WriteableBitmap(width, height)
            image.source = bitmap
        }
        guard let pixels = bitmap.pixelBuffer, let buffer = try? pixels.buffer else {
            logger.warning("camera: WriteableBitmap.pixelBuffer has no memory; a picture was not shown")
            return
        }
        memcpy(buffer, frame.pixels, min(Int(pixels.length), frame.pixels.count))
        try? bitmap.invalidate()
    }
}
