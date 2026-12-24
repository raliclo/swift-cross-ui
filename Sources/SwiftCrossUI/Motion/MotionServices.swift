/// The backend's motion sensors, for the module SwiftCrossUIMotion, whose
/// `MotionUpdates` has no environment to find them in.
/// backend 的動作感測器，供 SwiftCrossUIMotion 模組使用；它的 `MotionUpdates` 沒有可以找到它們的 environment。
@MainActor
@_spi(Backends) public enum MotionServices {
    public static var backend: (any BackendFeatures.DeviceMotionSensors)?
    public static var backendName = "no backend"

    /// Called by the app at start. app 啟動時呼叫。
    static func install(_ backend: some BaseAppBackend) {
        backendName = "\(type(of: backend))"
        self.backend = backend as? any BackendFeatures.DeviceMotionSensors
    }

    /// What the system was asked to run, for tests of "stops when nothing listens".
    /// 要求系統執行了什麼，供「沒有人聽時就停止」的測試使用。
    public struct Activity: Equatable, Sendable {
        public var started = 0
        public var stopped = 0
        /// Readings the system sent to a sequence already stopped. Stays 0 when
        /// stopping works. 系統送給已停止之序列的讀數。停止有效時保持為 0。
        public var eventsAfterStop = 0
    }

    public static var activity = Activity()
}

extension BackendFeatures {
    /// The accelerometer, gyroscope and magnetometer, used by `MotionUpdates` of
    /// the module SwiftCrossUIMotion.
    ///
    /// AndroidBackend, WinUIBackend and GtkBackend (Windows, Linux) implement it.
    /// On Apple's systems that module asks the hardware itself, whatever the
    /// backend: a conformance in UIKitBackend would link Core Motion into every
    /// app.
    ///
    /// 加速度計、陀螺儀與磁力計，由 SwiftCrossUIMotion 模組的 `MotionUpdates` 使用。AndroidBackend、WinUIBackend 與 GtkBackend(Windows、
    /// Linux)實作它。在 Apple 的系統上由該模組自己詢問硬體，不論 backend 為何:UIKitBackend 若有 conformance,Core Motion 會連結進每個 app。
    @MainActor
    public protocol DeviceMotionSensors {
        /// Starts the sensor and returns what stops it. `handler` is called on the
        /// main actor, with readings in the units and axes of ``MotionVector``;
        /// after ``MotionSensorEvent/failed(_:)`` nothing more is sent. Readings may come
        /// faster than asked for.
        /// 啟動感測器，回傳用來停止它的 closure。`handler` 在 main actor 上呼叫，讀數使用 ``MotionVector`` 的單位與座標軸；
        /// ``MotionSensorEvent/failed(_:)`` 之後不再送出任何東西。讀數可能比要求的更快。
        func startMotionUpdates(
            _ request: MotionRequest,
            handler: @escaping @MainActor (MotionSensorEvent) -> Void
        ) -> @MainActor () -> Void
    }
}
