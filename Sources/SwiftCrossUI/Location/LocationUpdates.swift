import Foundation

/// The device's location as it changes: an `AsyncSequence`.
///
/// ```swift
/// guard await DevicePermission.location(.whenInUse).request() == .authorized else { return }
/// for try await location in LocationUpdates(accuracy: .best, distanceFilter: 25) {
///     show(location)
/// }
/// ```
///
/// The operating system's location service runs while the sequence is being
/// iterated, and stops when the loop ends or its task is cancelled, as a
/// `.task` is when its view goes away. The sequence throws ``LocationError``
/// and never asks for permission itself (``DevicePermission/request()`` does);
/// on Linux GeoClue or the portal may ask when it starts.
///
/// | OS | Service |
/// | --- | --- |
/// | iOS, macOS (AppKit and GTK) | `CLLocationManager` |
/// | Android | `LocationManager` (`FUSED_PROVIDER`; no Play Services) |
/// | Windows (WinUI and GTK) | `Windows.Devices.Geolocation.Geolocator` |
/// | Linux (GTK) | GeoClue; in a sandbox, the desktop portal's `Location` |
///
/// 裝置位置的變化，以 `AsyncSequence` 呈現。迭代期間作業系統的定位服務才會執行，迴圈結束或其 task 被取消時就停止(view 消失時
/// `.task` 會被取消)。此序列會丟出 ``LocationError``,本身不要求權限(由 ``DevicePermission/request()`` 要求);Linux 上的
/// GeoClue 或 portal 可能在啟動時詢問。各系統使用的服務見上表。
public struct LocationUpdates: AsyncSequence, Sendable {
    public typealias Element = Location

    /// How precise the locations have to be. 位置需要多精確。
    public var accuracy: LocationAccuracy
    /// Metres to move before the next element; 0 for every update the system
    /// has. 移動多少公尺才有下一個元素;0 表示系統的每一筆更新。
    public var distanceFilter: Double

    public init(accuracy: LocationAccuracy = .best, distanceFilter: Double = 0) {
        self.accuracy = accuracy
        self.distanceFilter = distanceFilter.isFinite ? Swift.max(0, distanceFilter) : 0
    }

    public struct AsyncIterator: AsyncIteratorProtocol {
        var iterator: AsyncThrowingStream<Location, any Error>.AsyncIterator

        public mutating func next() async throws -> Location? {
            try await iterator.next()
        }
    }

    public func makeAsyncIterator() -> AsyncIterator {
        let request = LocationRequest(accuracy: accuracy, distanceFilter: distanceFilter)
        // A slow reader keeps the newest 64 and never blocks the system's service.
        // 讀取較慢時保留最新的 64 筆，絕不卡住系統的服務。
        let stream = AsyncThrowingStream<Location, any Error>(
            bufferingPolicy: .bufferingNewest(64)
        ) { continuation in
            Task { @MainActor in
                let session = LocationSession(continuation)
                continuation.onTermination = { _ in
                    Task { @MainActor in session.stop() }
                }
                session.start(request)
            }
        }
        return AsyncIterator(iterator: stream.makeAsyncIterator())
    }

    /// One location: the first the service gives for this accuracy.
    ///
    /// - Parameter timeout: Seconds to wait. An indoor GPS may never answer;
    ///   ``LocationError/timedOut(_:)`` is thrown then.
    ///
    /// 一筆位置：服務依此精確度給出的第一筆。`timeout` 為等待秒數；室內的 GPS 可能永遠沒有回答，屆時丟出
    /// ``LocationError/timedOut(_:)``。
    public func currentLocation(timeout: TimeInterval = 30) async throws -> Location {
        var updates = self
        updates.distanceFilter = 0
        let sequence = updates
        return try await withThrowingTaskGroup(of: Location?.self) { group in
            group.addTask {
                for try await location in sequence { return location }
                return nil
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(Swift.max(0, timeout) * 1_000_000_000))
                return nil
            }
            defer { group.cancelAll() }
            if let first = try await group.next(), let location = first { return location }
            try Task.checkCancellation()
            throw LocationError.timedOut(
                DeviceServiceReport(
                    service: await LocationServices.serviceName,
                    call: "start updates, accuracy \(accuracy)",
                    answer: "nothing in \(timeout) s; last answer: \(await LocationServices.lastAnswer)"))
        }
    }
}

/// One iteration of a ``LocationUpdates``: what is running in the backend for
/// it. 一次 ``LocationUpdates`` 的迭代：為它在 backend 中執行的東西。
@MainActor
private final class LocationSession {
    private let continuation: AsyncThrowingStream<Location, any Error>.Continuation
    private var stopUpdates: (@MainActor () -> Void)?
    private var isStopped = false
    private var distanceFilter = 0.0
    private var last: Location?

    init(_ continuation: AsyncThrowingStream<Location, any Error>.Continuation) {
        self.continuation = continuation
    }

    func start(_ request: LocationRequest) {
        // Cancelled before it started. / 在開始之前就已取消。
        guard !isStopped else { return }
        guard let backend = LocationServices.backend else {
            continuation.finish(
                throwing: LocationError.unsupported(backend: LocationServices.backendName))
            return
        }
        distanceFilter = request.distanceFilter
        LocationServices.activity.started += 1
        stopUpdates = backend.startLocationUpdates(request) { [weak self] event in
            // Still arriving after stop: the system's service was not stopped.
            // 停止之後仍然抵達：系統的服務沒有停下來。
            guard let self, !self.isStopped else {
                LocationServices.activity.eventsAfterStop += 1
                return
            }
            switch event {
                case .location(let location):
                    LocationServices.lastAnswer = "a location"
                    // The systems filter too, but iOS sends its second location whatever the distance, and
                    // Windows is not asked to (location.c). / 各系統也會篩選，但 iOS 不論距離都會送出第二筆位置，
                    // 而 Windows 沒有被要求篩選(location.c)。
                    if let last = self.last, last.distance(to: location) < self.distanceFilter { break }
                    self.last = location
                    self.continuation.yield(location)
                case .waiting(let answer):
                    LocationServices.lastAnswer = answer
                    logger.debug("location", metadata: ["waiting": "\(answer)"])
                case .failed(let error):
                    self.continuation.finish(throwing: error)
                    self.stop()
            }
        }
        // The backend may have failed before it returned. / backend 可能在回傳之前就已失敗。
        if isStopped { endUpdates() }
    }

    func stop() {
        guard !isStopped else { return }
        isStopped = true
        endUpdates()
    }

    private func endUpdates() {
        guard let stopUpdates else { return }
        self.stopUpdates = nil
        stopUpdates()
        LocationServices.activity.stopped += 1
    }
}

/// The backend's location service, for ``LocationUpdates`` and
/// ``DevicePermission``, which have no environment.
/// backend 的定位服務，供沒有 environment 的 ``LocationUpdates`` 與 ``DevicePermission`` 使用。
@MainActor
@_spi(Backends) public enum LocationServices {
    static var backend: (any BackendFeatures.DeviceLocations)?
    static var backendName = "no backend"
    static var lastAnswer = "none"

    /// Called by the app at start. app 啟動時呼叫。
    @_spi(Backends)
    public static func install(_ backend: some BaseAppBackend) {
        backendName = "\(type(of: backend))"
        self.backend = backend as? any BackendFeatures.DeviceLocations
    }

    static var serviceName: String { backend?.locationServiceName ?? backendName }

    static func permission(
        _ ask: (
            any BackendFeatures.DeviceLocations,
            @escaping @MainActor (DevicePermissionStatus) -> Void
        ) -> Void
    ) async -> DevicePermissionStatus {
        guard let backend else {
            return .unavailable(
                DeviceServiceReport(
                    service: backendName, call: "BackendFeatures.DeviceLocations",
                    answer: "not implemented"))
        }
        return await withCheckedContinuation { continuation in
            ask(backend) { continuation.resume(returning: $0) }
        }
    }

    /// What the backend was asked to run, for tests of "stops when cancelled".
    /// 要求 backend 執行了什麼，供「取消即停止」的測試使用。
    public struct Activity: Equatable, Sendable {
        /// Updates started and stopped in the operating system.
        /// 在作業系統中啟動與停止的更新次數。
        public internal(set) var started = 0
        public internal(set) var stopped = 0
        /// Locations or errors the system sent to updates already stopped.
        /// Stays 0 when stopping works.
        /// 系統送給已停止之更新的位置或錯誤。停止有效時保持為 0。
        public internal(set) var eventsAfterStop = 0
    }

    public internal(set) static var activity = Activity()
}

extension BackendFeatures {
    /// The location service, used by ``LocationUpdates`` and
    /// ``DevicePermission/location(_:)``.
    ///
    /// It follows the operating system, not the UI toolkit:
    /// `AppleLocationProvider` serves AppKit, GTK on macOS and UIKit,
    /// `WindowsLocationProvider` WinUI and GTK on Windows. All five shipped
    /// backends implement it (CLAUDE.md).
    ///
    /// 定位服務，由 ``LocationUpdates`` 與 ``DevicePermission/location(_:)`` 使用。服務跟著作業系統，不跟 UI toolkit:
    /// `AppleLocationProvider` 供 AppKit、macOS 上的 GTK 與 UIKit 使用，`WindowsLocationProvider` 供 WinUI 與 Windows 上的
    /// GTK 使用。已發布的五個 backend 全部實作(CLAUDE.md)。
    @MainActor
    public protocol DeviceLocations: Core {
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

/// What a backend sends a running ``LocationUpdates``.
/// backend 送給執行中之 ``LocationUpdates`` 的內容。
/// Only backends need it. 只有 backend 需要它。
public enum LocationEvent: Equatable, Sendable {
    case location(Location)
    /// No location yet, and why; the service goes on. 尚無位置及其原因；服務繼續執行。
    case waiting(String)
    case failed(LocationError)
}
