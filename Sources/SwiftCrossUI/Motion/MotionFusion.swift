import Foundation

/// Standard gravity, m/s²: what a system means by 1 g. 標準重力,m/s²:系統所說的 1 g。
@_spi(Backends) public let standardGravity = 9.80665

/// Makes ``DeviceMotion`` where the operating system has no such reading: from
/// its attitude, gyroscope and accelerometer (Android, Windows), or from the
/// last two alone (Linux, macOS).
///
/// Alone, the attitude is the gyroscope's rate added up, turned gently towards
/// the accelerometer's up: the gyroscope is right for moments, the accelerometer
/// on average. That is Mahony's complementary filter with its proportional term.
///
/// 在作業系統沒有這種讀數的地方產生 ``DeviceMotion``:由它的姿態、陀螺儀與加速度計(Android、Windows),或只由後兩者(Linux、macOS)。只有
/// 後兩者時，姿態是陀螺儀角速度的累加，再緩緩轉向加速度計所指的上方：陀螺儀短時間內準確，加速度計則是平均準確。這是只取比例項的 Mahony 互補濾波器。
@_spi(Backends)
public struct MotionFusion: Sendable {
    /// Per second: an error in tilt shrinks to a third in one second.
    /// 每秒：傾斜的誤差一秒內縮小到三分之一。
    static let correction = 1.0

    private var attitude: MotionAttitude?
    private var acceleration: MotionVector?
    private var rotationRate: MotionVector?
    private var last: TimeInterval?

    public init() {}

    public mutating func accelerometer(_ reading: MotionReading) {
        acceleration = reading.vector
    }

    /// The gyroscope, where the system gives the attitude itself.
    /// 陀螺儀的讀數，用於系統自己提供姿態的地方。
    public mutating func rotation(_ reading: MotionReading) -> DeviceMotion? {
        rotationRate = reading.vector
        return motion(reading.timestamp)
    }

    /// The system's own attitude; `nil` until both other sensors have answered.
    /// 系統自己的姿態；另外兩個感測器都有回答之前為 `nil`。
    public mutating func attitude(
        _ attitude: MotionAttitude, timestamp: TimeInterval
    ) -> DeviceMotion? {
        self.attitude = attitude.normalized
        return motion(timestamp)
    }

    /// The gyroscope, where the attitude has to be worked out; `nil` until the
    /// accelerometer has answered. 陀螺儀的讀數，用於必須自行推算姿態的地方；加速度計有回答之前為 `nil`。
    public mutating func gyroscope(_ reading: MotionReading) -> DeviceMotion? {
        guard let acceleration else { return nil }
        rotationRate = reading.vector
        // A pause (a sleeping computer) is not a second of turning. / 停頓(電腦睡眠)不是持續一秒的轉動。
        let elapsed = min(max(0, reading.timestamp - (last ?? reading.timestamp)), 0.2)
        last = reading.timestamp
        let length = acceleration.length
        let measured = length > 0 ? acceleration * (1 / length) : nil
        guard let attitude else {
            self.attitude = measured.map(Self.tilt) ?? .level
            return motion(reading.timestamp)
        }
        var rate = reading.vector
        if let measured {
            // Trusted less the further it is from 1 g: then it is measuring a push as well.
            // 離 1 g 越遠越不採信：此時它也量到了推力。
            let trust = max(0, 1 - abs(length / standardGravity - 1) * 2)
            rate = measured.cross(attitude.up) * (Self.correction * trust) + rate
        }
        let half = elapsed / 2
        let step = attitude * MotionAttitude(w: 0, x: rate.x * half, y: rate.y * half, z: rate.z * half)
        self.attitude =
            MotionAttitude(
                w: attitude.w + step.w, x: attitude.x + step.x, y: attitude.y + step.y,
                z: attitude.z + step.z
            ).normalized
        return motion(reading.timestamp)
    }

    /// The shortest turn that makes `up` point up. 讓 `up` 指向上方的最短轉動。
    static func tilt(_ up: MotionVector) -> MotionAttitude {
        // Upside down there are many; about x is as good as any. / 上下顛倒時有很多種；繞 x 軸與其他的一樣好。
        guard up.z > -0.999_999 else { return MotionAttitude(w: 0, x: 1, y: 0, z: 0) }
        let axis = up.cross(MotionVector(x: 0, y: 0, z: 1))
        return MotionAttitude(w: 1 + up.z, x: axis.x, y: axis.y, z: axis.z).normalized
    }

    private func motion(_ timestamp: TimeInterval) -> DeviceMotion? {
        guard let attitude, let acceleration, let rotationRate else { return nil }
        let gravity = attitude.up * standardGravity
        return DeviceMotion(
            attitude: attitude, rotationRate: rotationRate, gravity: gravity,
            userAcceleration: acceleration - gravity, timestamp: timestamp)
    }
}

/// Holds readings to the interval that was asked for: Android and Windows send
/// them faster when another app wants that, and one Apple manager serves every
/// sequence of the app at the shortest interval.
/// 讓讀數維持所要求的間隔：其他 app 需要時,Android 與 Windows 會送得更快；而在 Apple 上，同一個 manager 以最短的間隔服務 app 的每個序列。
@_spi(Backends)
public struct MotionPacer: Sendable {
    private let interval: TimeInterval
    private var due: TimeInterval?

    public init(interval: TimeInterval) {
        self.interval = interval
    }

    /// Whether to pass on a reading taken at `timestamp`. 是否轉送在 `timestamp` 取得的讀數。
    public mutating func passes(_ timestamp: TimeInterval) -> Bool {
        // The clock went back (Windows stamps with the time of day): start over.
        // 時鐘倒退了(Windows 以當日時間標記)：重新開始。
        guard let due, timestamp > due - interval * 4 else {
            self.due = timestamp + interval
            return true
        }
        guard timestamp >= due - interval * 0.1 else { return false }
        // On the grid, so that the average holds; a late one starts a new grid.
        // 維持在格線上，平均才會正確；太晚的一筆會開始新的格線。
        self.due = timestamp - due < interval ? due + interval : timestamp + interval
        return true
    }
}
