import Foundation

/// The backend's location service, for the module SwiftCrossUILocation, whose
/// `LocationUpdates` has no environment to find it in.
/// backend 的定位服務，供 SwiftCrossUILocation 模組使用；它的 `LocationUpdates` 沒有可以找到它的 environment。
@MainActor
@_spi(Backends) public enum LocationServices {
    public static var backend: (any BackendFeatures.DeviceLocations)?
    public static var backendName = "no backend"
    public static var lastAnswer = "none"

    /// Called by the app at start. app 啟動時呼叫。
    @_spi(Backends)
    public static func install(_ backend: some BaseAppBackend) {
        backendName = "\(type(of: backend))"
        self.backend = backend as? any BackendFeatures.DeviceLocations
    }

    /// What the backend was asked to run, for tests of "stops when cancelled".
    /// 要求 backend 執行了什麼，供「取消即停止」的測試使用。
    public struct Activity: Equatable, Sendable {
        /// Updates started and stopped in the operating system.
        /// 在作業系統中啟動與停止的更新次數。
        public var started = 0
        public var stopped = 0
        /// Locations or errors the system sent to updates already stopped.
        /// Stays 0 when stopping works.
        /// 系統送給已停止之更新的位置或錯誤。停止有效時保持為 0。
        public var eventsAfterStop = 0
    }

    public static var activity = Activity()
}

extension BackendFeatures {
    /// The location service, used by `LocationUpdates` and
    /// `DevicePermission.location` of the module SwiftCrossUILocation.
    ///
    /// AndroidBackend, WinUIBackend and GtkBackend (Windows, Linux) implement it.
    /// On Apple's systems that module calls Core Location itself, whatever the
    /// backend: a conformance in AppKitBackend or UIKitBackend would link
    /// `CLLocationManager` into every app, and Apple's QA1937 asks an app that
    /// holds it for a purpose string.
    ///
    /// 定位服務，由 SwiftCrossUILocation 模組的 `LocationUpdates` 與 `DevicePermission.location` 使用。AndroidBackend、
    /// WinUIBackend 與 GtkBackend(Windows、Linux)實作它。在 Apple 的系統上由該模組自己呼叫 Core Location,不論 backend
    /// 為何:AppKitBackend 或 UIKitBackend 若有 conformance,`CLLocationManager` 會連結進每個 app,而 Apple 的 QA1937 要求含有它
    /// 的 app 提供用途說明。
    @MainActor
    public protocol DeviceLocations {
        /// For messages, e.g. "CLLocationManager". 供訊息使用。
        var locationServiceName: String { get }

        func locationPermissionStatus(
            _ access: LocationAccess,
            completion: @escaping @MainActor (DevicePermissionStatus) -> Void
        )

        /// Asks the user where that is possible, and completes once with the
        /// answer. 在可行時詢問使用者，並以答案完成一次。
        func requestLocationPermission(
            _ access: LocationAccess,
            completion: @escaping @MainActor (DevicePermissionStatus) -> Void
        )

        /// Starts the service and returns what stops it. `handler` is called on
        /// the main actor; after ``LocationEvent/failed(_:)`` nothing more is
        /// sent. Must not ask for permission where the system can say
        /// "not determined" without asking.
        /// 啟動服務，回傳用來停止它的 closure。`handler` 在 main actor 上呼叫；``LocationEvent/failed(_:)`` 之後不再送出任何東西。
        /// 在系統能不詢問就回答「未決定」的地方，不可以要求權限。
        func startLocationUpdates(
            _ request: LocationRequest,
            handler: @escaping @MainActor (LocationEvent) -> Void
        ) -> @MainActor () -> Void
    }
}

/// What a backend sends a running `LocationUpdates`.
/// backend 送給執行中之 `LocationUpdates` 的內容。
/// Only backends need it. 只有 backend 需要它。
public enum LocationEvent: Equatable, Sendable {
    case location(Location)
    /// No location yet, and why; the service goes on. 尚無位置及其原因；服務繼續執行。
    case waiting(String)
    case failed(LocationError)
}
