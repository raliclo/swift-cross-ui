#if os(Windows)
    import Foundation
    import WindowsDeviceServices

    /// Motion on Windows, shared by WinUIBackend and GtkBackend:
    /// `Windows.Devices.Sensors`. See `WindowsDeviceServices/motion.c`.
    /// Windows 的動作感測器，由 WinUIBackend 與 GtkBackend 共用:`Windows.Devices.Sensors`。見 `WindowsDeviceServices/motion.c`。
    @MainActor
    @_spi(Backends)
    public enum WindowsMotionProvider {
        public nonisolated static let service = "Windows.Devices.Sensors"

        private typealias Handler = @MainActor (Int32, [Double], Double, DeviceServiceReport) -> Void

        /// Running sensors by number: an event may be on its way to the main queue when its sensor stops.
        /// 以編號記錄執行中的感測器：感測器停止時，可能已有事件正在前往 main queue 的途中。
        private static var running: [UInt: Handler] = [:]
        private static var next: UInt = 1

        public static func start(
            _ request: MotionRequest,
            handler: @escaping @MainActor (MotionSensorEvent) -> Void
        ) -> @MainActor () -> Void {
            guard request.sensor == .deviceMotion else {
                let kind =
                    switch request.sensor {
                        case .gyroscope: SCUI_WIN_MOTION_GYROMETER
                        case .magnetometer: SCUI_WIN_MOTION_MAGNETOMETER
                        case .accelerometer, .deviceMotion: SCUI_WIN_MOTION_ACCELEROMETER
                    }
                return run(kind, request.interval) { status, values, time, report in
                    handler(event(request.sensor, status, values, time, report))
                }
            }
            return startDeviceMotion(request, handler: handler)
        }

        /// Windows' orientation with the two raw sensors; without one, the two raw sensors alone.
        /// Windows 的姿態加上兩個原始感測器；沒有姿態感測器時，只用兩個原始感測器。
        private static func startDeviceMotion(
            _ request: MotionRequest,
            handler: @escaping @MainActor (MotionSensorEvent) -> Void
        ) -> @MainActor () -> Void {
            var fusion = MotionFusion()
            var hasOrientation = true
            var hasFailed = false
            let interval = min(request.interval, 0.01)
            func part(_ sensor: MotionSensorKind) -> @MainActor () -> Void {
                start(MotionRequest(sensor, interval: interval)) { event in
                    switch event {
                        case .reading(let reading) where sensor == .accelerometer:
                            fusion.accelerometer(reading)
                        case .reading(let reading):
                            let motion =
                                hasOrientation
                                ? fusion.rotation(reading) : fusion.gyroscope(reading)
                            if let motion { handler(.deviceMotion(motion)) }
                        case .failed where hasFailed: break
                        default:
                            if case .failed = event { hasFailed = true }
                            handler(event)
                    }
                }
            }
            let stops = [
                part(.accelerometer), part(.gyroscope),
                run(SCUI_WIN_MOTION_ORIENTATION, request.interval) { status, values, time, report in
                    guard Int(status) == Int(SCUI_WIN_MOTION_READING) else {
                        hasOrientation = false
                        return
                    }
                    // It turns the device's axes into a level frame, as this library's does.
                    // 它把裝置的軸轉到水平座標系，與本函式庫相同。
                    let attitude = MotionAttitude(
                        w: values[3], x: values[0], y: values[1], z: values[2])
                    if let motion = fusion.attitude(attitude, timestamp: time) {
                        handler(.deviceMotion(motion))
                    }
                },
            ]
            return { stops.forEach { $0() } }
        }

        private static func event(
            _ sensor: MotionSensorKind, _ status: Int32, _ values: [Double], _ time: Double,
            _ report: DeviceServiceReport
        ) -> MotionSensorEvent {
            switch Int(status) {
                case Int(SCUI_WIN_MOTION_READING):
                    // "The accelerometer would read -1 G on the Z axis" face up, and degrees per second.
                    // 螢幕朝上時「加速度計在 Z 軸讀到 -1 G」;陀螺儀的單位是度每秒。
                    let unit =
                        switch sensor {
                            case .accelerometer: -standardGravity
                            case .gyroscope: Double.pi / 180
                            case .magnetometer, .deviceMotion: 1.0
                        }
                    let vector = MotionVector(x: values[0], y: values[1], z: values[2]) * unit
                    return .reading(MotionReading(vector, timestamp: time))
                case Int(SCUI_WIN_MOTION_UNAVAILABLE): return .failed(.unavailable(report))
                case Int(SCUI_WIN_MOTION_DENIED): return .failed(.notAuthorized(.denied, report))
                default: return .failed(.failed(report))
            }
        }

        private static func run(
            _ kind: some BinaryInteger, _ interval: TimeInterval, handler: @escaping Handler
        ) -> @MainActor () -> Void {
            let id = next
            next += 1
            running[id] = handler
            var handle = scui_win_motion_start(
                Int32(kind), UInt32(interval * 1000),
                // @Sendable: called on a worker thread; see WindowsSensoryFeedbackProvider.
                // @Sendable:會在 worker 執行緒上呼叫；見 WindowsSensoryFeedbackProvider。
                { @Sendable context, status, values, time, call, answer in
                    let id = UInt(bitPattern: context)
                    let numbers = values.map { Array(UnsafeBufferPointer(start: $0, count: 4)) } ?? []
                    let report = DeviceServiceReport(
                        service: WindowsMotionProvider.service,
                        call: call.map { String(cString: $0) } ?? "",
                        answer: answer.map { String(cString: $0) } ?? "")
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            guard let handler = WindowsMotionProvider.running[id] else {
                                MotionServices.activity.eventsAfterStop += 1
                                return
                            }
                            handler(status, numbers, time, report)
                        }
                    }
                },
                UnsafeMutableRawPointer(bitPattern: id)
            )
            return {
                guard let stopping = handle else { return }
                handle = nil
                running[id] = nil
                scui_win_motion_stop(stopping)
            }
        }
    }
#endif
