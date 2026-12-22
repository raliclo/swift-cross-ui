import Foundation

/// Where the device is, as the operating system reported it.
/// 裝置的位置，如作業系統所回報。
public struct Location: Equatable, Sendable {
    /// Degrees north, WGS 84. 北緯度數,WGS 84。
    public var latitude: Double
    /// Degrees east, WGS 84. 東經度數,WGS 84。
    public var longitude: Double
    /// Radius of uncertainty in metres; `nil` when the system gave none.
    /// 不確定半徑，單位公尺；系統沒有給時為 `nil`。
    public var horizontalAccuracy: Double?
    /// Metres; `nil` when unknown. 公尺；未知時為 `nil`。
    public var altitude: Double?
    /// Metres; `nil` when unknown. 公尺；未知時為 `nil`。
    public var verticalAccuracy: Double?
    /// Metres per second; `nil` when unknown. 公尺每秒；未知時為 `nil`。
    public var speed: Double?
    /// Degrees clockwise from true north; `nil` when unknown.
    /// 由正北起算的順時針度數；未知時為 `nil`。
    public var course: Double?
    /// When the position was determined. 位置測定的時間。
    public var timestamp: Date

    public init(
        latitude: Double,
        longitude: Double,
        horizontalAccuracy: Double? = nil,
        altitude: Double? = nil,
        verticalAccuracy: Double? = nil,
        speed: Double? = nil,
        course: Double? = nil,
        timestamp: Date = Date()
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.horizontalAccuracy = horizontalAccuracy
        self.altitude = altitude
        self.verticalAccuracy = verticalAccuracy
        self.speed = speed
        self.course = course
        self.timestamp = timestamp
    }

    /// Metres to `other` along the Earth's surface (a sphere: within 0.6 % of
    /// the ellipsoid). 沿地表到 `other` 的公尺數(以球體計：與橢球相差 0.6 % 以內)。
    public func distance(to other: Location) -> Double {
        let radians = Double.pi / 180
        let latitudes = (latitude * radians, other.latitude * radians)
        let halfLatitude = sin((latitudes.1 - latitudes.0) / 2)
        let halfLongitude = sin((other.longitude - longitude) * radians / 2)
        let square =
            halfLatitude * halfLatitude
            + cos(latitudes.0) * cos(latitudes.1) * halfLongitude * halfLongitude
        return 2 * 6_371_008.8 * asin(min(1, square.squareRoot()))
    }
}

/// How precise a location has to be. Less precise costs less battery, and lets
/// a phone answer from Wi-Fi or cells instead of GPS.
/// 位置需要多精確。較不精確就較省電，並讓手機以 Wi-Fi 或基地台回答，而不是 GPS。
public struct LocationAccuracy: Equatable, Sendable, CustomStringConvertible {
    /// Metres; 0 for the best the device has. 公尺;0 表示裝置所能提供的最佳值。
    public let meters: Double

    /// The best the device has. 裝置所能提供的最佳值。
    public static let best = LocationAccuracy(meters: 0)
    /// Within about ten metres. 約十公尺以內。
    public static let nearestTenMeters = LocationAccuracy(meters: 10)
    /// Within about a hundred metres: a city block. 約一百公尺以內：一個街區。
    public static let hundredMeters = LocationAccuracy(meters: 100)
    /// Within about a kilometre. 約一公里以內。
    public static let kilometer = LocationAccuracy(meters: 1000)

    /// Within `meters` metres. `meters` 公尺以內。
    public static func meters(_ meters: Double) -> LocationAccuracy {
        LocationAccuracy(meters: meters.isFinite ? max(0, meters) : 0)
    }

    public var description: String { meters == 0 ? "best" : "\(meters) m" }
}

/// When an app may use the location. 何時可以使用位置。
public enum LocationAccess: Equatable, Sendable {
    /// While the app is in use. app 使用中。
    case whenInUse
    /// In the background too. 也包括在背景。
    case always
}

/// Why there is no location. 沒有位置的原因。
public enum LocationError: Error, Equatable, CustomStringConvertible {
    /// The app may not use the location: not asked yet
    /// (``DevicePermissionStatus/notDetermined``; call
    /// ``DevicePermission/request()``), or refused.
    /// app 不可使用位置：尚未詢問(``DevicePermissionStatus/notDetermined``;請呼叫 ``DevicePermission/request()``),或被拒絕。
    case notAuthorized(DevicePermissionStatus, DeviceServiceReport)
    /// The user turned the location service of the whole device off.
    /// 使用者關閉了整台裝置的定位服務。
    case servicesDisabled(DeviceServiceReport)
    /// The device has no location service. 裝置沒有定位服務。
    case unavailable(DeviceServiceReport)
    /// No location came in time. 時限內沒有位置。
    case timedOut(DeviceServiceReport)
    /// The service is there and failed. 有服務，但失敗了。
    case failed(DeviceServiceReport)
    /// The backend in use has no location: only backends outside the shipped
    /// five (Curses, LVGL, Qt) say this.
    /// 使用中的 backend 沒有位置功能：只有已發布的五個以外的 backend 會如此回報。
    case unsupported(backend: String)

    public var description: String {
        switch self {
            case .notAuthorized(let status, let report): "location permission is \(status) -- \(report)"
            case .servicesDisabled(let report): "location services are off -- \(report)"
            case .unavailable(let report): "no location service -- \(report)"
            case .timedOut(let report): "no location in time -- \(report)"
            case .failed(let report): "location failed -- \(report)"
            case .unsupported(let backend): "\(backend) has no location"
        }
    }
}

/// What a ``LocationUpdates`` asks a backend for. ``LocationUpdates`` 向 backend 提出的要求。
/// Only backends need it. 只有 backend 需要它。
public struct LocationRequest: Equatable, Sendable {
    public var accuracy: LocationAccuracy
    /// Metres to move before the next update; 0 for every update.
    /// 移動多少公尺才有下一筆更新;0 表示每一筆都要。
    public var distanceFilter: Double

    public init(accuracy: LocationAccuracy, distanceFilter: Double) {
        self.accuracy = accuracy
        self.distanceFilter = distanceFilter
    }
}
