#if !os(macOS)
    @_spi(Backends) import SwiftCrossUI

    // Motion follows the OS, not GTK (plan-android-jni.md section 6). On macOS the module
    // SwiftCrossUIMotion asks the Mac itself. Otherwise Windows.Devices.Sensors on Windows (shared with
    // WinUIBackend), and the kernel's IIO devices on Linux and WSL (LinuxMotionProvider).
    // 動作感測器跟著作業系統，而不是 GTK(plan-android-jni.md 第 6 節)。macOS 上由 SwiftCrossUIMotion 模組自己詢問 Mac。其他系統:Windows 上是
    // Windows.Devices.Sensors(與 WinUIBackend 共用),Linux 與 WSL 上是核心的 IIO 裝置(LinuxMotionProvider)。
    extension GtkBackend: BackendFeatures.DeviceMotionSensors {
        public func startMotionUpdates(
            _ request: MotionRequest,
            handler: @escaping @MainActor (MotionSensorEvent) -> Void
        ) -> @MainActor () -> Void {
            #if os(Windows)
                WindowsMotionProvider.start(request, handler: handler)
            #else
                LinuxMotionProvider.start(request, handler: handler)
            #endif
        }
    }
#endif
