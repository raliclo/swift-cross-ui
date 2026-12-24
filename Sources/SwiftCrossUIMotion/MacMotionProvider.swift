#if os(macOS)
    import Foundation
    import IOKit
    import IOKit.hid
    @_spi(Backends) import SwiftCrossUI

    /// Motion on a Mac: the accelerometer and gyroscope behind the sensor
    /// processor (SPU) of MacBooks with Apple silicon, read as HID devices.
    ///
    /// Apple has no public class for them: `CMMotionManager` is marked
    /// `API_UNAVAILABLE(macos)`, and `CMHeadphoneMotionManager`, which macOS does
    /// have, reports the head of whoever wears the AirPods, not the Mac. The IOKit
    /// calls here are public; the devices and their report are Apple's own and
    /// undocumented: page 0xFF00, usage 3 (accelerometer) and 9 (gyroscope), 22
    /// bytes with three little-endian 16.16 numbers from byte 6, in g and degrees
    /// per second, z = -1 g flat on a table. Independent projects agree on that:
    /// olvvier/apple-silicon-accelerometer, nathanielnoyd/gyro-mac and
    /// JabrailShahbazov/macbook-motion. They do not agree on whether an app
    /// without root may switch the sensor on; where macOS refuses, the sequence
    /// throws `.notAuthorized`. A desktop Mac has a sensor processor without these
    /// two, and no Mac lists a magnetometer.
    ///
    /// Mac 上的動作感測器:Apple silicon MacBook 感測處理器(SPU)後面的加速度計與陀螺儀，以 HID 裝置讀取。Apple 沒有為它們提供公開類別:`CMMotionManager`
    /// 標為 `API_UNAVAILABLE(macos)`,而 macOS 上有的 `CMHeadphoneMotionManager` 回報的是配戴 AirPods 者的頭部，不是 Mac。這裡用的 IOKit 呼叫是公開的；
    /// 裝置與其 report 則是 Apple 自己的、沒有文件:page 0xFF00,usage 3(加速度計)與 9(陀螺儀),22 位元組，自第 6 位元組起是三個 little-endian 16.16
    /// 數字，單位 g 與度每秒，平放桌上時 z = -1 g。上列三個獨立專案對此一致。它們對「沒有 root 的 app 能否開啟感測器」說法不一;macOS 拒絕時，序列丟出
    /// `.notAuthorized`。桌上型 Mac 有感測處理器但沒有這兩個感測器，也沒有任何 Mac 列出磁力計。
    @MainActor
    struct MacMotionProvider: BackendFeatures.DeviceMotionSensors {
        nonisolated static let service = "AppleSPUHIDDevice"

        nonisolated static func usage(_ sensor: MotionSensorKind) -> Int? {
            switch sensor {
                case .accelerometer: 3
                case .gyroscope: 9
                case .magnetometer, .deviceMotion: nil
            }
        }

        func startMotionUpdates(
            _ request: MotionRequest,
            handler: @escaping @MainActor (MotionSensorEvent) -> Void
        ) -> @MainActor () -> Void {
            guard request.sensor == .deviceMotion else {
                return Self.start(request, handler: handler)
            }
            var fusion = MotionFusion()
            var hasFailed = false
            // The gyroscope is added up, so it is read often whatever was asked for.
            // 陀螺儀的讀數會被累加，所以不論要求為何都頻繁讀取。
            let interval = min(request.interval, 0.01)
            func part(_ sensor: MotionSensorKind) -> @MainActor () -> Void {
                Self.start(MotionRequest(sensor, interval: interval)) { event in
                    switch event {
                        case .reading(let reading) where sensor == .accelerometer:
                            fusion.accelerometer(reading)
                        case .reading(let reading):
                            if let motion = fusion.gyroscope(reading) { handler(.deviceMotion(motion)) }
                        case .failed where hasFailed: break
                        default:
                            if case .failed = event { hasFailed = true }
                            handler(event)
                    }
                }
            }
            let stops = [part(.accelerometer), part(.gyroscope)]
            return { stops.forEach { $0() } }
        }

        private static func start(
            _ request: MotionRequest, handler: @escaping @MainActor (MotionSensorEvent) -> Void
        ) -> @MainActor () -> Void {
            let devices = services(service)
            defer { devices.forEach { IOObjectRelease($0) } }
            let found = devices.map { (number($0, "PrimaryUsagePage"), number($0, "PrimaryUsage")) }
            let wanted = usage(request.sensor)
            guard let wanted, let index = found.firstIndex(where: { $0 == (0xFF00, wanted) }) else {
                let list = found.map { String(format: "0x%04X/%d", $0.0 ?? 0, $0.1 ?? 0) }
                handler(
                    .failed(
                        .unavailable(
                            DeviceServiceReport(
                                service: service,
                                call: wanted.map { "\(request.sensor), usage 0xFF00/\($0)" }
                                    ?? "\(request.sensor), which has no known usage",
                                answer: list.isEmpty
                                    ? "no sensor processor" : "only \(list.joined(separator: ", "))"))))
                return {}
            }
            let run = MacMotionRun(devices[index], request: request, handler: handler)
            run.start()
            return { run.stop() }
        }

        nonisolated static func services(_ name: String) -> [io_service_t] {
            var iterator: io_iterator_t = 0
            guard
                IOServiceGetMatchingServices(
                    kIOMainPortDefault, IOServiceMatching(name), &iterator) == KERN_SUCCESS
            else { return [] }
            defer { IOObjectRelease(iterator) }
            var result: [io_service_t] = []
            while case let service = IOIteratorNext(iterator), service != 0 { result.append(service) }
            return result
        }

        nonisolated static func number(_ service: io_service_t, _ key: String) -> Int? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Int
        }

        /// The three numbers of a report, as the sensor counts them. report 中的三個數，以感測器的單位表示。
        nonisolated static func numbers(_ report: [UInt8]) -> MotionVector? {
            guard report.count >= 18 else { return nil }
            func value(_ offset: Int) -> Double {
                let bits = (0..<4).reduce(UInt32(0)) { $0 | UInt32(report[offset + $1]) << (8 * $1) }
                return Double(Int32(bitPattern: bits)) / 65536
            }
            return MotionVector(x: value(6), y: value(10), z: value(14))
        }

        /// From g, pointing down at rest, and from degrees per second.
        /// 由 g(靜止時指向下方)與度每秒換算。
        nonisolated static func vector(_ report: [UInt8], of sensor: MotionSensorKind) -> MotionVector? {
            numbers(report).map { $0 * (sensor == .accelerometer ? -standardGravity : .pi / 180) }
        }
    }

    /// One sensor of the SPU, on. 開啟中的一個 SPU 感測器。
    @MainActor
    private final class MacMotionRun {
        /// What wakes the sensor, set on its driver. 用來喚醒感測器、設定在其 driver 上的屬性。
        private static let switches = ["SensorPropertyReportingState", "SensorPropertyPowerState"]

        private let request: MotionRequest
        private var handler: (@MainActor (MotionSensorEvent) -> Void)?
        private let device: IOHIDDevice?
        private nonisolated(unsafe) var driver: io_service_t = 0
        /// The switches as they were before the first run of a sensor, and how many runs it has now.
        /// 感測器第一次執行之前的開關狀態，以及現在有幾個執行中。
        private static var before: [MotionSensorKind: [String: Int]] = [:]
        private static var running: [MotionSensorKind: Int] = [:]
        private var isActive = false
        private var refused: [String] = []
        private var hasReading = false
        private nonisolated(unsafe) let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)

        init(
            _ service: io_service_t, request: MotionRequest,
            handler: @escaping @MainActor (MotionSensorEvent) -> Void
        ) {
            self.request = request
            self.handler = handler
            device = IOHIDDeviceCreate(kCFAllocatorDefault, service)
            var child: io_registry_entry_t = 0
            if IORegistryEntryGetChildEntry(service, kIOServicePlane, &child) == KERN_SUCCESS {
                driver = child
            }
        }

        func start() {
            guard let device else {
                return fail("IOHIDDeviceCreate", "nil", refused: false)
            }
            let opened = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
            guard opened == kIOReturnSuccess else {
                return fail(
                    "IOHIDDeviceOpen", Self.name(opened),
                    refused: [kIOReturnNotPermitted, kIOReturnNotPrivileged].contains(opened))
            }
            let context = Unmanaged.passRetained(self).toOpaque()
            IOHIDDeviceRegisterInputReportWithTimeStampCallback(
                device, buffer, 64,
                { context, _, _, _, _, report, length, time in
                    guard let context else { return }
                    let bytes = Array(UnsafeBufferPointer(start: report, count: length))
                    let address = UInt(bitPattern: context)
                    // On the main queue, below. / 在 main queue 上，見下方。
                    MainActor.assumeIsolated {
                        guard let pointer = UnsafeRawPointer(bitPattern: address) else { return }
                        Unmanaged<MacMotionRun>.fromOpaque(pointer).takeUnretainedValue()
                            .received(bytes, time)
                    }
                }, context)
            IOHIDDeviceSetDispatchQueue(device, .main)
            IOHIDDeviceSetCancelHandler(device) {
                // The last callback has been. / 最後一個 callback 已經結束。
                Unmanaged<MacMotionRun>.fromOpaque(context).release()
            }
            IOHIDDeviceActivate(device)
            for key in Self.switches {
                if Self.running[request.sensor] == nil {
                    Self.before[request.sensor, default: [:]][key] = MacMotionProvider.number(driver, key) ?? 0
                }
                set(key, 1)
            }
            set("ReportInterval", Int(request.interval * 1_000_000))
            Self.running[request.sensor, default: 0] += 1
            isActive = true
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard let self, self.handler != nil, !self.hasReading else { return }
                self.fail(
                    self.refused.isEmpty ? "input reports" : self.refused.joined(separator: ", "),
                    "no report in 3 s", refused: !self.refused.isEmpty)
            }
        }

        private func set(_ key: String, _ value: Int) {
            let answer = IORegistryEntrySetCFProperty(driver, key as CFString, value as CFNumber)
            if answer != KERN_SUCCESS { refused.append("\(key) \(Self.name(answer))") }
        }

        private func received(_ report: [UInt8], _ time: UInt64) {
            guard let vector = MacMotionProvider.vector(report, of: request.sensor) else { return }
            hasReading = true
            var base = mach_timebase_info_data_t()
            mach_timebase_info(&base)
            let seconds = Double(time) * Double(base.numer) / Double(base.denom) / 1e9
            handler?(.reading(MotionReading(vector, timestamp: seconds)))
        }

        private func fail(_ call: String, _ answer: String, refused: Bool) {
            let report = DeviceServiceReport(
                service: MacMotionProvider.service, call: "\(request.sensor): \(call)", answer: answer)
            handler?(.failed(refused ? .notAuthorized(.denied, report) : .failed(report)))
        }

        func stop() {
            guard handler != nil else { return }
            handler = nil
            guard isActive, let device else { return }
            IOHIDDeviceCancel(device)
            Self.running[request.sensor, default: 0] -= 1
            guard Self.running[request.sensor] == 0 else { return }
            Self.running[request.sensor] = nil
            // As it was: another program may have had the sensor on. / 恢復原狀：可能有另一個程式開著感測器。
            for (key, value) in Self.before.removeValue(forKey: request.sensor) ?? [:] where value == 0 {
                _ = IORegistryEntrySetCFProperty(driver, key as CFString, 0 as CFNumber)
            }
        }

        private static func name(_ code: IOReturn) -> String {
            "\(String(cString: mach_error_string(code))) (0x\(String(UInt32(bitPattern: code), radix: 16)))"
        }

        deinit {
            buffer.deallocate()
            if driver != 0 { IOObjectRelease(driver) }
        }
    }
#endif
