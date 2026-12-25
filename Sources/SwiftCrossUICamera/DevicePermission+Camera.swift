@_spi(Backends) import SwiftCrossUI

extension DevicePermission {
    /// The permission to use the camera.
    ///
    /// `captureMedia` asks for it by itself; a ``CameraPreview`` does not, so an
    /// app asks before it shows one. What an app has to declare: iOS and macOS
    /// `NSCameraUsageDescription`, and in a sandbox or a hardened runtime the
    /// entitlement `com.apple.security.device.camera`; Android `CAMERA`, for a
    /// ``CameraPreview`` only.
    ///
    /// Windows asks a desktop app's user nothing: the answer is the switch in
    /// Settings, Privacy & security, Camera. On Linux only a sandbox asks, through
    /// the desktop portal.
    ///
    /// 使用相機的權限。`captureMedia` 會自己要求;``CameraPreview`` 不會，所以 app 在顯示它之前要先要求。app 需要宣告的內容:iOS 與 macOS 的 `NSCameraUsageDescription`,在 sandbox 或
    /// hardened runtime 下另需 entitlement `com.apple.security.device.camera`;Android 的 `CAMERA`,只有 ``CameraPreview`` 需要。Windows 不會向桌面 app 的使用者
    /// 詢問任何事：答案就是「設定、隱私權與安全性、相機」中的開關。Linux 上只有 sandbox 會經由桌面 portal 詢問。
    public static var camera: DevicePermission {
        DevicePermission("camera", status: { await cameraStatus() }, request: { await askForCamera() })
    }

    @MainActor
    private static func cameraStatus() async -> DevicePermissionStatus {
        #if os(macOS) || os(iOS)
            AppleCamera.permission()
        #else
            await ask { backend, completion in backend.cameraPermissionStatus(completion: completion) }
        #endif
    }

    @MainActor
    private static func askForCamera() async -> DevicePermissionStatus {
        #if os(macOS) || os(iOS)
            await AppleCamera.requestPermission()
        #else
            await ask { backend, completion in backend.requestCameraPermission(completion: completion) }
        #endif
    }

    #if !os(macOS) && !os(iOS)
        @MainActor
        private static func ask(
            _ ask: (
                any BackendFeatures.CameraPermissions, @escaping @MainActor (DevicePermissionStatus) -> Void
            ) -> Void
        ) async -> DevicePermissionStatus {
            guard let backend = CameraServices.backend else {
                return .unavailable(
                    DeviceServiceReport(
                        service: CameraServices.backendName, call: "BackendFeatures.CameraPermissions",
                        answer: "not implemented"))
            }
            return await withCheckedContinuation { continuation in
                ask(backend) { continuation.resume(returning: $0) }
            }
        }
    #endif
}
