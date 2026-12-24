import Foundation

// One axis convention on every operating system: the device's, not the screen's, so nothing changes
// when the picture turns. With the device in its natural orientation (a phone upright, a laptop open):
//
//   x  to the right      y  up, to the top edge      z  out of the screen, towards the user
//
// Rotation is right-handed: counter-clockwise seen from the end of the axis is positive. The
// accelerometer measures what holds the device up, so at rest it points up: flat on a table, screen
// up, reads (0, 0, +9.81). Android and the W3C do the same; Apple, Windows and the Linux desktop
// report the opposite sign, in g, and are converted.
//
// 每個作業系統上使用同一種座標軸：裝置的軸，不是螢幕的軸，所以畫面旋轉時不會改變。裝置處於自然方向時(手機直立、筆電打開):x 向右、
// y 向上(往上緣)、z 由螢幕指向使用者。旋轉採右手定則：從軸的末端看去逆時針為正。加速度計量測的是撐住裝置的力，所以靜止時指向上方：
// 平放桌上、螢幕朝上時讀到 (0, 0, +9.81)。Android 與 W3C 相同;Apple、Windows 與 Linux 桌面回報相反的正負號、單位為 g,在此換算。

/// Three numbers along the device's axes: x to the right, y up, z out of the
/// screen, whichever way the picture is turned.
/// 沿裝置座標軸的三個數:x 向右、y 向上、z 由螢幕向外，不論畫面如何旋轉。
public struct MotionVector: Equatable, Sendable, CustomStringConvertible {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(x: Double, y: Double, z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    public static let zero = MotionVector(x: 0, y: 0, z: 0)

    public var length: Double { (x * x + y * y + z * z).squareRoot() }

    public static func + (left: MotionVector, right: MotionVector) -> MotionVector {
        MotionVector(x: left.x + right.x, y: left.y + right.y, z: left.z + right.z)
    }

    public static func - (left: MotionVector, right: MotionVector) -> MotionVector {
        MotionVector(x: left.x - right.x, y: left.y - right.y, z: left.z - right.z)
    }

    public static func * (left: MotionVector, right: Double) -> MotionVector {
        MotionVector(x: left.x * right, y: left.y * right, z: left.z * right)
    }

    func cross(_ other: MotionVector) -> MotionVector {
        MotionVector(
            x: y * other.z - z * other.y, y: z * other.x - x * other.z, z: x * other.y - y * other.x)
    }

    public var description: String {
        String(format: "(%.3f, %.3f, %.3f)", x, y, z)
    }
}

/// One reading of the accelerometer (m/s²), the gyroscope (rad/s) or the
/// magnetometer (µT).
/// 加速度計(m/s²)、陀螺儀(rad/s)或磁力計(µT)的一筆讀數。
public struct MotionReading: Equatable, Sendable {
    public var vector: MotionVector
    /// Seconds on the system's sensor clock. Only the difference between two
    /// readings means something; the clock's zero differs between systems.
    /// 系統感測器時鐘上的秒數。只有兩筆讀數的差才有意義；時鐘的零點因系統而異。
    public var timestamp: TimeInterval

    public init(_ vector: MotionVector, timestamp: TimeInterval) {
        self.vector = vector
        self.timestamp = timestamp
    }
}

/// How the device is turned, as a unit quaternion that turns the device's axes
/// into a level frame whose z points straight up. Where that frame's x points is
/// arbitrary, and it drifts slowly: no magnetometer is involved.
/// 裝置的姿態，以單位四元數表示；它把裝置的軸轉到一個水平座標系，其 z 指向正上方。該座標系的 x 指向何方是任意的，而且會緩慢漂移：
/// 其中沒有用到磁力計。
public struct MotionAttitude: Equatable, Sendable {
    public var w: Double
    public var x: Double
    public var y: Double
    public var z: Double

    public init(w: Double, x: Double, y: Double, z: Double) {
        self.w = w
        self.x = x
        self.y = y
        self.z = z
    }

    public static let level = MotionAttitude(w: 1, x: 0, y: 0, z: 0)

    /// A direction on the device, in the level frame. 裝置上的方向，以水平座標系表示。
    public func level(_ vector: MotionVector) -> MotionVector {
        let axis = MotionVector(x: x, y: y, z: z)
        let twice = axis.cross(vector) * 2
        return vector + twice * w + axis.cross(twice)
    }

    /// A direction in the level frame, on the device. 水平座標系中的方向，以裝置的軸表示。
    public func device(_ vector: MotionVector) -> MotionVector {
        MotionAttitude(w: w, x: -x, y: -y, z: -z).level(vector)
    }

    /// Straight up, on the device's axes. 正上方，以裝置的軸表示。
    public var up: MotionVector { device(MotionVector(x: 0, y: 0, z: 1)) }

    var normalized: MotionAttitude {
        let length = (w * w + x * x + y * y + z * z).squareRoot()
        guard length > 0 else { return .level }
        return MotionAttitude(w: w / length, x: x / length, y: y / length, z: z / length)
    }

    static func * (left: MotionAttitude, right: MotionAttitude) -> MotionAttitude {
        MotionAttitude(
            w: left.w * right.w - left.x * right.x - left.y * right.y - left.z * right.z,
            x: left.w * right.x + left.x * right.w + left.y * right.z - left.z * right.y,
            y: left.w * right.y - left.x * right.z + left.y * right.w + left.z * right.x,
            z: left.w * right.z + left.x * right.y - left.y * right.x + left.z * right.w)
    }
}

/// What the accelerometer and the gyroscope say together.
/// 加速度計與陀螺儀合起來的結果。
public struct DeviceMotion: Equatable, Sendable {
    public var attitude: MotionAttitude
    /// rad/s. 弧度每秒。
    public var rotationRate: MotionVector
    /// The part of the acceleration that holds the device up: 9.81 m/s²,
    /// pointing up. 加速度中撐住裝置的部分:9.81 m/s²,指向上方。
    public var gravity: MotionVector
    /// The rest, m/s²: what the user does to the device. The accelerometer reads
    /// the sum of the two. 其餘部分,m/s²:使用者施加在裝置上的。加速度計讀到的是兩者之和。
    public var userAcceleration: MotionVector
    /// As in ``MotionReading/timestamp``. 同 ``MotionReading/timestamp``。
    public var timestamp: TimeInterval

    public init(
        attitude: MotionAttitude,
        rotationRate: MotionVector,
        gravity: MotionVector,
        userAcceleration: MotionVector,
        timestamp: TimeInterval
    ) {
        self.attitude = attitude
        self.rotationRate = rotationRate
        self.gravity = gravity
        self.userAcceleration = userAcceleration
        self.timestamp = timestamp
    }
}

/// Why there are no readings. 沒有讀數的原因。
public enum MotionError: Error, Equatable, CustomStringConvertible {
    /// The sensor is there and the app may not read it.
    /// 有感測器，但 app 不可讀取。
    case notAuthorized(DevicePermissionStatus, DeviceServiceReport)
    /// The device has no such sensor. 裝置沒有這個感測器。
    case unavailable(DeviceServiceReport)
    /// The sensor is there and failed. 有感測器，但失敗了。
    case failed(DeviceServiceReport)
    /// The backend in use has no motion sensors: only backends outside the
    /// shipped five (Curses, LVGL, Qt) say this.
    /// 使用中的 backend 沒有動作感測器：只有已發布的五個以外的 backend 會如此回報。
    case unsupported(backend: String)

    public var description: String {
        switch self {
            case .notAuthorized(let status, let report): "motion permission is \(status) -- \(report)"
            case .unavailable(let report): "no such motion sensor -- \(report)"
            case .failed(let report): "motion sensor failed -- \(report)"
            case .unsupported(let backend): "\(backend) has no motion sensors"
        }
    }
}

/// Only backends need it. 只有 backend 需要它。
public enum MotionSensorKind: String, CaseIterable, Sendable {
    case accelerometer, gyroscope, magnetometer, deviceMotion
}

/// What a `MotionUpdates` asks a backend for. `MotionUpdates` 向 backend 提出的要求。
/// Only backends need it. 只有 backend 需要它。
public struct MotionRequest: Equatable, Sendable {
    /// The fastest an app gets without a special permission on Android.
    /// 在 Android 上 app 不需特別權限所能得到的最快速度。
    public static let shortestInterval: TimeInterval = 0.005

    public var sensor: MotionSensorKind
    /// Seconds between readings. 兩筆讀數之間的秒數。
    public var interval: TimeInterval

    public init(_ sensor: MotionSensorKind, interval: TimeInterval) {
        self.sensor = sensor
        self.interval =
            interval.isFinite ? max(Self.shortestInterval, interval) : Self.shortestInterval
    }
}

/// What a backend sends a running `MotionUpdates`.
/// backend 送給執行中之 `MotionUpdates` 的內容。
/// Only backends need it. 只有 backend 需要它。
public enum MotionSensorEvent: Equatable, Sendable {
    /// Of the accelerometer, gyroscope or magnetometer, in this library's units
    /// and axes. 加速度計、陀螺儀或磁力計的讀數，使用本函式庫的單位與座標軸。
    case reading(MotionReading)
    case deviceMotion(DeviceMotion)
    /// Nothing yet, and why; the sensor goes on. 尚無讀數及其原因；感測器繼續執行。
    case waiting(String)
    case failed(MotionError)

    @_spi(Backends) public var timestamp: TimeInterval? {
        switch self {
            case .reading(let reading): reading.timestamp
            case .deviceMotion(let motion): motion.timestamp
            case .waiting, .failed: nil
        }
    }
}
