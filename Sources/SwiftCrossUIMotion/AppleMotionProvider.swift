#if canImport(CoreMotion) && !os(macOS)
    import CoreMotion
    import Foundation
    @_spi(Backends) import SwiftCrossUI

    #if os(tvOS)
        /// CMMotionManager.h marks the class, and each of its calls, unavailable on tvOS.
        /// CMMotionManager.h 把這個類別及其每個呼叫都標為在 tvOS 上不可用。
        struct AppleMotionProvider: BackendFeatures.DeviceMotionSensors {
            func startMotionUpdates(
                _ request: MotionRequest,
                handler: @escaping @MainActor (MotionSensorEvent) -> Void
            ) -> @MainActor () -> Void {
                handler(
                    .failed(
                        .unavailable(
                            DeviceServiceReport(
                                service: "CMMotionManager", call: "\(request.sensor)",
                                answer: "the class is not on tvOS"))))
                return {}
            }
        }
    #else
        /// Core Motion on iOS. Apple asks for one `CMMotionManager` in an app, and a
        /// manager has one handler for each sensor, so every sequence shares this one:
        /// it runs a sensor at the shortest interval anyone wants, and stops it after
        /// the last has gone. While the app is suspended iOS calls nothing.
        /// iOS 上的 Core Motion。Apple 要求一個 app 只有一個 `CMMotionManager`,而 manager 對每種感測器只有一個 handler,所以每個序列共用
        /// 這一個：它以所有人所要的最短間隔執行感測器，並在最後一個離開後停止。app 暫停時 iOS 不會呼叫任何東西。
        @MainActor
        struct AppleMotionProvider: BackendFeatures.DeviceMotionSensors {
            private typealias Listener = (
                interval: TimeInterval, handler: @MainActor (MotionSensorEvent) -> Void
            )

            private static let manager = CMMotionManager()
            /// Not the main queue: stopping updates cancels everything in the queue it was given.
            /// 不用 main queue:停止更新時會取消所給 queue 中的一切。
            private static let queue: OperationQueue = {
                let queue = OperationQueue()
                queue.maxConcurrentOperationCount = 1
                return queue
            }()
            private static var listeners: [MotionSensorKind: [Int: Listener]] = [:]
            private static var next = 0

            func startMotionUpdates(
                _ request: MotionRequest,
                handler: @escaping @MainActor (MotionSensorEvent) -> Void
            ) -> @MainActor () -> Void {
                let sensor = request.sensor
                let (property, isAvailable) = Self.availability(sensor)
                guard isAvailable else {
                    handler(
                        .failed(
                            .unavailable(
                                DeviceServiceReport(
                                    service: "CMMotionManager", call: property, answer: "false"))))
                    return {}
                }
                let (status, report) = DevicePermission.motionStatus()
                if status == .denied, let report {
                    handler(.failed(.notAuthorized(.denied, report)))
                    return {}
                }
                let id = Self.next
                Self.next += 1
                Self.listeners[sensor, default: [:]][id] = (request.interval, handler)
                Self.run(sensor)
                return {
                    Self.listeners[sensor]?[id] = nil
                    Self.run(sensor)
                }
            }

            private static func availability(_ sensor: MotionSensorKind) -> (String, Bool) {
                switch sensor {
                    case .accelerometer: ("isAccelerometerAvailable", manager.isAccelerometerAvailable)
                    case .gyroscope: ("isGyroAvailable", manager.isGyroAvailable)
                    case .magnetometer:
                        #if os(visionOS)
                            ("isMagnetometerAvailable (not on visionOS)", false)
                        #else
                            ("isMagnetometerAvailable", manager.isMagnetometerAvailable)
                        #endif
                    case .deviceMotion: ("isDeviceMotionAvailable", manager.isDeviceMotionAvailable)
                }
            }

            /// Starts, or keeps, the sensor at the shortest interval wanted; stops it when no one is left.
            /// 以所要的最短間隔啟動或維持感測器；沒有人時停止。
            private static func run(_ sensor: MotionSensorKind) {
                let interval = listeners[sensor]?.values.map(\.interval).min()
                switch sensor {
                    case .accelerometer:
                        guard let interval else { return manager.stopAccelerometerUpdates() }
                        manager.accelerometerUpdateInterval = interval
                        guard !manager.isAccelerometerActive else { return }
                        manager.startAccelerometerUpdates(to: queue) { data, error in
                            deliver(sensor, data.map(event), error)
                        }
                    case .gyroscope:
                        guard let interval else { return manager.stopGyroUpdates() }
                        manager.gyroUpdateInterval = interval
                        guard !manager.isGyroActive else { return }
                        manager.startGyroUpdates(to: queue) { data, error in
                            deliver(sensor, data.map(event), error)
                        }
                    case .magnetometer:
                        #if !os(visionOS)
                            guard let interval else { return manager.stopMagnetometerUpdates() }
                            manager.magnetometerUpdateInterval = interval
                            guard !manager.isMagnetometerActive else { return }
                            manager.startMagnetometerUpdates(to: queue) { data, error in
                                deliver(sensor, data.map(event), error)
                            }
                        #endif
                    case .deviceMotion:
                        guard let interval else { return manager.stopDeviceMotionUpdates() }
                        manager.deviceMotionUpdateInterval = interval
                        guard !manager.isDeviceMotionActive else { return }
                        manager.startDeviceMotionUpdates(to: queue) { data, error in
                            deliver(sensor, data.map(event), error)
                        }
                }
            }

            private nonisolated static func deliver(
                _ sensor: MotionSensorKind, _ event: MotionSensorEvent?, _ error: (any Error)?
            ) {
                let event = event ?? error.map { failure(sensor, $0 as NSError) }
                guard let event else { return }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        for listener in (listeners[sensor] ?? [:]).values { listener.handler(event) }
                    }
                }
            }

            private nonisolated static func failure(
                _ sensor: MotionSensorKind, _ error: NSError
            ) -> MotionSensorEvent {
                let report = DeviceServiceReport(
                    service: "CMMotionManager", call: "start \(sensor) updates",
                    answer: "\(error.domain) \(error.code)")
                let refused = [CMErrorNotAuthorized.rawValue, CMErrorNotEntitled.rawValue]
                return error.domain == CMErrorDomain && refused.contains(UInt32(error.code))
                    ? .failed(.notAuthorized(.denied, report)) : .failed(.failed(report))
            }

            // Core Motion's axes are this library's. Its accelerations are in g and point down at
            // rest, "flat on a table" being z = -1; its gyroscope and magnetometer need nothing.
            // Core Motion 的座標軸與本函式庫相同。它的加速度單位是 g,靜止時指向下方，「平放桌上」是 z = -1;陀螺儀與磁力計不需換算。
            nonisolated static func acceleration(_ value: CMAcceleration) -> MotionVector {
                MotionVector(x: value.x, y: value.y, z: value.z) * -standardGravity
            }

            private nonisolated static func event(_ data: CMAccelerometerData) -> MotionSensorEvent {
                .reading(MotionReading(acceleration(data.acceleration), timestamp: data.timestamp))
            }

            private nonisolated static func event(_ data: CMGyroData) -> MotionSensorEvent {
                let rate = data.rotationRate
                return .reading(
                    MotionReading(
                        MotionVector(x: rate.x, y: rate.y, z: rate.z), timestamp: data.timestamp))
            }

            #if !os(visionOS)
                private nonisolated static func event(_ data: CMMagnetometerData) -> MotionSensorEvent {
                    let field = data.magneticField
                    return .reading(
                        MotionReading(
                            MotionVector(x: field.x, y: field.y, z: field.z),
                            timestamp: data.timestamp))
                }
            #endif

            // CMAttitude's quaternion turns the device's axes into the reference frame, as this library's
            // does: 30 degrees about x (pitch 0.524) puts up at (0, 0.5, 0.866) on the device.
            // CMAttitude 的四元數與本函式庫相同，把裝置的軸轉到參考座標系：繞 x 軸 30 度(pitch 0.524)時，上方在裝置上是 (0, 0.5, 0.866)。
            private nonisolated static func event(_ data: CMDeviceMotion) -> MotionSensorEvent {
                let turned = data.attitude.quaternion
                let rate = data.rotationRate
                return .deviceMotion(
                    DeviceMotion(
                        attitude: MotionAttitude(w: turned.w, x: turned.x, y: turned.y, z: turned.z),
                        rotationRate: MotionVector(x: rate.x, y: rate.y, z: rate.z),
                        gravity: acceleration(data.gravity),
                        userAcceleration: acceleration(data.userAcceleration),
                        timestamp: data.timestamp))
            }
        }
    #endif
#endif
