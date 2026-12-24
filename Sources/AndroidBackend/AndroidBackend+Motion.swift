import AndroidBackendShim
import AndroidKit
import Foundation
@_spi(Backends) import SwiftCrossUI

// Motion on Android: the NDK's ASensorManager, no Java. The axes and signs of Android's sensors are
// this library's: m/s², rad/s and µT, (0, 0, +9.81) on a table with the screen up, and a rotation
// vector that turns the device's axes into a level frame.
//
// Android gives an app in the background nothing from these sensors (since Android 9), and leaves them
// running for it; so they are switched off in onStop and on again in onStart. No permission is needed
// down to 5 ms between readings.
//
// Android 上的動作感測器：直接用 NDK 的 ASensorManager,不經過 Java。Android 感測器的座標軸與正負號與本函式庫相同:m/s²、rad/s 與 µT,螢幕朝上放在桌上時為
// (0, 0, +9.81),rotation vector 把裝置的軸轉到水平座標系。自 Android 9 起，背景中的 app 得不到這些感測器的任何資料，感測器卻仍為它執行；所以在 onStop 關閉、
// 在 onStart 重新開啟。讀數間隔在 5 毫秒以上不需要任何權限。
extension AndroidBackend: BackendFeatures.DeviceMotionSensors {
    // ASENSOR_TYPE_ACCELEROMETER and so on, android/sensor.h. / 見 android/sensor.h。
    private static let accelerometer: Int32 = 1
    private static let magneticField: Int32 = 2
    private static let gyroscope: Int32 = 4
    private static let gameRotationVector: Int32 = 15

    private static func types(_ sensor: MotionSensorKind) -> [Int32] {
        switch sensor {
            case .accelerometer: [accelerometer]
            case .gyroscope: [gyroscope]
            case .magnetometer: [magneticField]
            // The rotation vector last, so that the two others have usually answered.
            // rotation vector 放最後，通常另外兩個已經有回答。
            case .deviceMotion: [accelerometer, gyroscope, gameRotationVector]
        }
    }

    public func startMotionUpdates(
        _ request: MotionRequest,
        handler: @escaping @MainActor (MotionSensorEvent) -> Void
    ) -> @MainActor () -> Void {
        let package = Self.activity.getPackageName()
        let types = Self.types(request.sensor)
        func report(_ call: String, _ answer: String) -> DeviceServiceReport {
            DeviceServiceReport(service: "ASensorManager", call: call, answer: answer)
        }
        if let missing = types.first(where: { android_motion_sensor_name(package, $0) == nil }) {
            handler(.failed(.unavailable(report("getDefaultSensor(\(missing))", "NULL"))))
            return {}
        }
        let run = AndroidMotionRun(request.sensor, handler: handler)
        let context = Unmanaged.passRetained(run)
        var error: Int32 = 0
        run.motion = android_motion_start(
            package, types, Int32(types.count), Int32(request.interval * 1_000_000),
            { context, type, values, timestamp in
                let numbers = values.map { values in (0..<4).map { Double(values[$0]) } } ?? []
                let address = UInt(bitPattern: context)
                // From the main thread's looper. / 來自主執行緒的 looper。
                MainActor.assumeIsolated {
                    guard let pointer = UnsafeRawPointer(bitPattern: address) else { return }
                    let run = Unmanaged<AndroidMotionRun>.fromOpaque(pointer).takeUnretainedValue()
                    withExtendedLifetime(run) { run.received(type, numbers, timestamp) }
                }
            },
            context.toOpaque(), &error)
        guard run.motion != nil else {
            context.release()
            let answer = report(
                "registerSensor(\(types), \(request.interval) s)", String(cString: strerror(-error)))
            handler(
                .failed(
                    -error == EPERM || -error == EACCES
                        ? .notAuthorized(.denied, answer) : .failed(answer)))
            return {}
        }
        MotionActivityListener.add(run)
        return {
            guard let motion = run.motion else { return }
            run.motion = nil
            MotionActivityListener.remove(run)
            // No event comes after this. / 此後不會再有事件。
            android_motion_stop(motion)
            context.release()
        }
    }

    /// The sensors of one request. 一個要求的感測器。
    @MainActor
    final class AndroidMotionRun {
        var motion: OpaquePointer?
        private let sensor: MotionSensorKind
        private let handler: @MainActor (MotionSensorEvent) -> Void
        private var fusion = MotionFusion()

        init(_ sensor: MotionSensorKind, handler: @escaping @MainActor (MotionSensorEvent) -> Void) {
            self.sensor = sensor
            self.handler = handler
        }

        func received(_ type: Int32, _ values: [Double], _ timestamp: Int64) {
            let time = Double(timestamp) / 1e9
            let reading = MotionReading(
                MotionVector(x: values[0], y: values[1], z: values[2]), timestamp: time)
            guard sensor == .deviceMotion else { return handler(.reading(reading)) }
            let motion: DeviceMotion? =
                switch type {
                    case AndroidBackend.gyroscope: fusion.rotation(reading)
                    case AndroidBackend.gameRotationVector:
                        fusion.attitude(
                            MotionAttitude(w: values[3], x: values[0], y: values[1], z: values[2]),
                            timestamp: time)
                    default: nil
                }
            if type == AndroidBackend.accelerometer { fusion.accelerometer(reading) }
            if let motion { handler(.deviceMotion(motion)) }
        }
    }
}

/// Switches the sensors off while the app is in the background.
/// app 在背景時關閉感測器。
///
/// `@unchecked Sendable` as `ConfigurationListener` is, for the same reason.
/// `@unchecked Sendable`,理由與 `ConfigurationListener` 相同。
final class MotionActivityListener: ActivityDelegate, @unchecked Sendable {
    @MainActor private static var running: [AndroidBackend.AndroidMotionRun] = []
    @MainActor private static var isInstalled = false

    @MainActor
    static func add(_ run: AndroidBackend.AndroidMotionRun) {
        running.append(run)
        guard !isInstalled, let activity = AndroidBackend.activity.as(FragmentActivity.self) else {
            return
        }
        isInstalled = true
        SwiftCallback.installActivityListener(
            on: activity, delegate: MotionActivityListener(), environment: AndroidBackend.env)
    }

    @MainActor
    static func remove(_ run: AndroidBackend.AndroidMotionRun) {
        running.removeAll { $0 === run }
    }

    func onStart(of _: FragmentActivity, env _: JNIEnvironment?) { pause(0) }
    func onStop(of _: FragmentActivity, env _: JNIEnvironment?) { pause(1) }

    private func pause(_ pause: Int32) {
        MainActor.assumeIsolated {
            for run in Self.running {
                if let motion = run.motion { android_motion_pause(motion, pause) }
            }
        }
    }
}
