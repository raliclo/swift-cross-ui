import CGtk
import Gtk
import GtkCHelpers
@_spi(Backends) import SwiftCrossUI

// The camera follows the OS, not GTK (plan-android-jni.md section 6): Media Foundation on Windows (shared with
// WinUIBackend), GStreamer on Linux and WSL (LinuxCameraProvider), and on macOS the module SwiftCrossUICamera.
// Whoever has the camera, its pictures are shown here.
// 相機跟著作業系統，而不是 GTK(plan-android-jni.md 第 6 節):Windows 上是 Media Foundation(與 WinUIBackend 共用),Linux 與 WSL 上是 GStreamer(LinuxCameraProvider),macOS 上是
// SwiftCrossUICamera 模組。不論相機由誰執行，畫面都在這裡顯示。
extension GtkBackend: BackendFeatures.CameraFrameViews {
    public func createCameraFrameView() -> Widget {
        let picture = Gtk.Picture()
        picture.canShrink = true
        return picture
    }

    public func setCameraContentMode(of view: Widget, to contentMode: ContentMode) {
        gtk_picture_set_content_fit(
            (view as! Gtk.Picture).opaquePointer,
            contentMode == .fill ? GTK_CONTENT_FIT_COVER : GTK_CONTENT_FIT_CONTAIN)
    }

    public func showCameraFrame(_ frame: CameraFrame, in view: Widget) {
        let (width, height) = (frame.info.width, frame.info.height)
        guard width > 0, height > 0, frame.pixels.count >= width * height * 4 else { return }
        // Copied by g_bytes_new; the texture keeps the bytes, and the picture the texture.
        // 由 g_bytes_new 複製；texture 持有位元組，picture 持有 texture。
        let bytes = frame.pixels.withUnsafeBytes { g_bytes_new($0.baseAddress, gsize(width * height * 4)) }
        let texture = gdk_memory_texture_new(
            Int32(width), Int32(height), GDK_MEMORY_B8G8R8A8, bytes, gsize(width * 4))!
        (view as! Gtk.Picture).setPaintable(texture)
        g_object_unref(UnsafeMutableRawPointer(texture))
        g_bytes_unref(bytes)
    }
}

#if !os(macOS)
    extension GtkBackend: BackendFeatures.CameraPermissions, BackendFeatures.CameraFrameSources {
        public func cameraPermissionStatus(
            completion: @escaping @MainActor (DevicePermissionStatus) -> Void
        ) {
            #if os(Windows)
                completion(WindowsCameraProvider.permission().0)
            #else
                completion(LinuxCameraProvider.permission)
            #endif
        }

        public func requestCameraPermission(
            completion: @escaping @MainActor (DevicePermissionStatus) -> Void
        ) {
            #if os(Windows)
                completion(WindowsCameraProvider.permission().0)
            #else
                LinuxCameraProvider.request(completion: completion)
            #endif
        }

        public func startCamera(
            _ request: CameraRequest, handler: @escaping @MainActor (CameraEvent) -> Void
        ) -> @MainActor () -> Void {
            #if os(Windows)
                WindowsCameraProvider.start(request, handler: handler)
            #else
                LinuxCameraProvider.start(request, handler: handler)
            #endif
        }
    }
#endif
