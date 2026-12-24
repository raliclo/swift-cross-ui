#if !os(Windows)
    import Foundation
    import GtkCHelpers
    @_spi(Backends) import SwiftCrossUI

    // The desktop's service, iio-sensor-proxy (net.hadess.SensorProxy), has no numbers to give: its
    // accelerometer answers "normal", "left-up" and the like, its compass a heading, and a gyroscope or
    // a magnetometer is not in its interface at all. It gets them from the kernel's IIO devices, whose
    // files in /sys anyone may read, so this reads those, as Chromium does. The proxy is asked only when
    // there is no such device, for the report.
    //
    // Sign: the kernel's mount-matrix document would have +9.81 out of a screen that faces up, and the
    // Linux desktop does the opposite. HID sensor hubs pass on Windows' convention, and the matrices of
    // systemd's 60-sensor.hwdb are made for it ("the Linux/systemd mount-matrices do not follow the W3C
    // axis definitions", Hans de Goede, systemd-devel); iio-sensor-proxy calls a laptop upright when y
    // is negative. So a reading goes through the same matrices as the proxy's, and is then negated.
    //
    // 桌面的服務 iio-sensor-proxy(net.hadess.SensorProxy)沒有數字可給：它的加速度計回答「normal」、「left-up」之類，羅盤回答方位，而陀螺儀與磁力計根本
    // 不在它的介面裡。它的資料來自核心的 IIO 裝置，那些裝置在 /sys 中的檔案任何人都能讀，所以這裡直接讀取，與 Chromium 相同。只有在沒有這種裝置時才詢問
    // proxy,用於 report。正負號：核心的 mount-matrix 文件說螢幕朝上時應為向外 +9.81,而 Linux 桌面的做法相反。HID sensor hub 沿用 Windows 的慣例,systemd 的
    // 60-sensor.hwdb 中的矩陣也是為此而寫(Hans de Goede,systemd-devel);iio-sensor-proxy 在 y 為負時判定筆電直立。所以讀數先經過與 proxy 相同的
    // 矩陣，再取負號。

    /// One three-axis channel of an IIO device. IIO 裝置的一個三軸通道。
    struct IIOSensor {
        enum Problem: Error {
            /// A file, and the errno of reading it. 檔案，以及讀取它的 errno。
            case file(String, Int32)
        }

        static let root = "/sys/bus/iio/devices"

        let sensor: MotionSensorKind
        /// The files of x, y and z, open. x、y、z 的檔案，已開啟。
        private let axes: [FileHandle]
        private let paths: [String]
        private let scale: [Double]
        private let offset: [Double]
        private let matrix: [Double]

        /// "in_accel" and so on, as in the kernel's Documentation/ABI/testing/sysfs-bus-iio.
        /// 「in_accel」等，如核心的 Documentation/ABI/testing/sysfs-bus-iio。
        static func prefix(_ sensor: MotionSensorKind) -> String? {
            switch sensor {
                case .accelerometer: "in_accel"
                case .gyroscope: "in_anglvel"
                case .magnetometer: "in_magn"
                case .deviceMotion: nil
            }
        }

        /// The folder of the device to use, the one in the display before one under the keyboard, and
        /// what else was seen.
        /// 要使用的裝置目錄(螢幕裡的優先於鍵盤下的),以及還看到了什麼。
        static func find(
            _ sensor: MotionSensorKind, root: String = IIOSensor.root, udev: String = "/run/udev/data"
        ) -> (folder: String?, seen: [String]) {
            let devices = ((try? FileManager.default.contentsOfDirectory(atPath: root)) ?? [])
                .filter { $0.hasPrefix("iio:device") }
                .sorted { (Int($0.dropFirst(10)) ?? 0) < (Int($1.dropFirst(10)) ?? 0) }
            let prefix = prefix(sensor) ?? "none"
            let folders = devices.map { "\(root)/\($0)" }.filter {
                FileManager.default.fileExists(atPath: "\($0)/\(prefix)_x_raw")
            }
            let isInBase = { (folder: String) in
                [
                    text("\(folder)/label"), text("\(folder)/location"),
                    property("ACCEL_LOCATION", folder, udev),
                ].contains { $0?.contains("base") == true }
            }
            return (
                folders.first { !isInBase($0) } ?? folders.first,
                devices.map { "\($0) \(text("\(root)/\($0)/name") ?? "?")" }
            )
        }

        init(_ sensor: MotionSensorKind, folder: String, udev: String = "/run/udev/data") throws {
            self.sensor = sensor
            let prefix = Self.prefix(sensor) ?? "none"
            let letters = ["x", "y", "z"]
            paths = letters.map { "\(folder)/\(prefix)_\($0)_raw" }
            axes = try paths.map { path in
                let file = open(path, O_RDONLY | O_CLOEXEC)
                guard file >= 0 else { throw Problem.file(path, errno) }
                return FileHandle(fileDescriptor: file, closeOnDealloc: true)
            }
            // One for all three, or one for each. / 三軸共用一個，或各有一個。
            func numbers(_ name: String, otherwise: Double) -> [Double] {
                letters.map { letter in
                    [("\(prefix)_\(letter)_\(name)"), "\(prefix)_\(name)"]
                        .lazy.compactMap { Self.text("\(folder)/\($0)").flatMap(Double.init) }
                        .first ?? otherwise
                }
            }
            scale = numbers("scale", otherwise: 1)
            offset = numbers("offset", otherwise: 0)
            // iio-sensor-proxy's order; the udev one is for the accelerometer alone.
            // 與 iio-sensor-proxy 的順序相同;udev 的那一個只適用於加速度計。
            matrix =
                [
                    sensor == .accelerometer
                        ? Self.property("ACCEL_MOUNT_MATRIX", folder, udev) : nil,
                    Self.text("\(folder)/mount_matrix"),
                    Self.text("\(folder)/\(prefix)_mount_matrix"),
                    Self.text("\(folder)/in_mount_matrix"),
                ].lazy.compactMap { $0.flatMap(Self.matrix) }.first ?? [1, 0, 0, 0, 1, 0, 0, 0, 1]
        }

        /// A reading, in this library's units and axes. 一筆讀數，使用本函式庫的單位與座標軸。
        func read() throws -> MotionVector {
            let raw = try zip(axes, paths).map { file, path in
                var bytes = [UInt8](repeating: 0, count: 64)
                // From the start, every time: the kernel then asks the sensor again.
                // 每次都從頭讀：核心這時才會再問一次感測器。
                let count = pread(file.fileDescriptor, &bytes, bytes.count - 1, 0)
                guard count > 0,
                    let value = Double(
                        String(decoding: bytes[..<count], as: UTF8.self)
                            .trimmingCharacters(in: .whitespacesAndNewlines))
                else { throw Problem.file(path, count < 0 ? errno : EIO) }
                return value
            }
            let value = zip(zip(raw, offset), scale).map { ($0.0 + $0.1) * $1 }
            func row(_ start: Int) -> Double {
                (0..<3).reduce(0) { $0 + matrix[start + $1] * value[$1] }
            }
            // m/s² and rad/s already; the magnetic field is in gauss, 100 µT.
            // 已經是 m/s² 與 rad/s;磁場的單位是高斯,即 100 µT。
            let unit: Double =
                switch sensor {
                    case .accelerometer: -1
                    case .magnetometer: 100
                    case .gyroscope, .deviceMotion: 1
                }
            return MotionVector(x: row(0), y: row(3), z: row(6)) * unit
        }

        /// "1, 0, 0; 0, 1, 0; 0, 0, 1".
        static func matrix(_ text: String) -> [Double]? {
            let numbers = text.split { ",; \n".contains($0) }.compactMap { Double($0) }
            return numbers.count == 9 && numbers.contains { $0 != 0 } ? numbers : nil
        }

        private static func text(_ path: String) -> String? {
            (try? String(contentsOfFile: path, encoding: .utf8))?
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        /// A property udev gave the device, from its database. udev 給裝置的屬性，讀自它的資料庫。
        private static func property(_ name: String, _ folder: String, _ udev: String) -> String? {
            guard let number = text("\(folder)/dev"), let data = text("\(udev)/c\(number)") else {
                return nil
            }
            return data.split(separator: "\n").first { $0.hasPrefix("E:\(name)=") }
                .map { String($0.dropFirst(name.count + 3)) }
        }
    }
#endif

#if !os(Windows) && !os(macOS)
    @MainActor
    enum LinuxMotionProvider {
        static func start(
            _ request: MotionRequest,
            handler: @escaping @MainActor (MotionSensorEvent) -> Void
        ) -> @MainActor () -> Void {
            let run = LinuxMotionRun(request) { event in
                DispatchQueue.main.async { MainActor.assumeIsolated { handler(event) } }
            }
            run.start()
            return { run.stop() }
        }
    }

    /// Reads the sensors of one request, on a queue of its own: a sensor hub may take milliseconds to
    /// answer. / 讀取一個要求的感測器，在自己的 queue 上:sensor hub 可能要數毫秒才回答。
    private final class LinuxMotionRun: @unchecked Sendable {
        private let request: MotionRequest
        private let send: @Sendable (MotionSensorEvent) -> Void
        private let queue = DispatchQueue(label: "SwiftCrossUI.motion")
        // Only on the queue. / 只在 queue 上使用。
        private var timer: (any DispatchSourceTimer)?
        private var sensors: [IIOSensor] = []
        private var fusion = MotionFusion()
        private var failedSince: TimeInterval?

        init(_ request: MotionRequest, send: @escaping @Sendable (MotionSensorEvent) -> Void) {
            self.request = request
            self.send = send
        }

        func start() {
            queue.async { [self] in
                let kinds: [MotionSensorKind] =
                    request.sensor == .deviceMotion ? [.accelerometer, .gyroscope] : [request.sensor]
                for kind in kinds {
                    let (folder, seen) = IIOSensor.find(kind)
                    guard let folder else { return send(.failed(Self.absent(kind, seen))) }
                    do {
                        sensors.append(try IIOSensor(kind, folder: folder))
                    } catch {
                        return send(.failed(Self.problem(error)))
                    }
                }
                // For the sum of the gyroscope, twenty milliseconds at most; a real hub needs about one for
                // each of the six files. / 為了累加陀螺儀，最多二十毫秒；真正的 hub 讀六個檔案各需約一毫秒。
                let interval =
                    request.sensor == .deviceMotion ? min(request.interval, 0.02) : request.interval
                let timer = DispatchSource.makeTimerSource(queue: queue)
                timer.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(1))
                timer.setEventHandler { [weak self] in self?.read() }
                self.timer = timer
                timer.resume()
            }
        }

        func stop() {
            queue.async { [self] in
                timer?.cancel()
                timer = nil
                sensors = []
            }
        }

        private func read() {
            let now = ProcessInfo.processInfo.systemUptime
            do {
                for sensor in sensors {
                    let reading = MotionReading(try sensor.read(), timestamp: now)
                    if request.sensor != .deviceMotion {
                        send(.reading(reading))
                    } else if sensor.sensor == .accelerometer {
                        fusion.accelerometer(reading)
                    } else if let motion = fusion.gyroscope(reading) {
                        send(.deviceMotion(motion))
                    }
                }
                failedSince = nil
            } catch {
                // Some drivers answer EBUSY while another program reads the device's buffer, for a moment
                // or for good. / 有些 driver 在另一個程式讀取裝置 buffer 時回答 EBUSY,可能是一下子，也可能一直如此。
                let since = failedSince ?? now
                failedSince = since
                guard now - since > 3 else { return }
                timer?.cancel()
                send(.failed(Self.problem(error)))
            }
        }

        private static func problem(_ error: any Error) -> MotionError {
            guard case IIOSensor.Problem.file(let path, let code) = error else {
                return .failed(DeviceServiceReport(service: "IIO", call: "read", answer: "\(error)"))
            }
            let report = DeviceServiceReport(
                service: "IIO", call: "read \(path)", answer: String(cString: strerror(code)))
            return code == EACCES || code == EPERM ? .notAuthorized(.denied, report) : .failed(report)
        }

        /// No such device, and what the kernel and the desktop's service say about it.
        /// 沒有這種裝置，以及核心與桌面服務對此的說法。
        private static func absent(_ sensor: MotionSensorKind, _ seen: [String]) -> MotionError {
            var call = "\(IIOSensor.root)/*/\(IIOSensor.prefix(sensor) ?? "")_x_raw"
            var answer = seen.isEmpty ? "no IIO device" : "none of \(seen.joined(separator: ", "))"
            let property: String? =
                switch sensor {
                    case .accelerometer: "HasAccelerometer"
                    case .magnetometer: "HasCompass"
                    case .gyroscope, .deviceMotion: nil
                }
            var hasOne: Int32 = 0
            if let property {
                var text = [CChar](repeating: 0, count: 256)
                hasOne = scui_sensor_proxy_has(property, &text, Int32(text.count))
                call += ", iio-sensor-proxy \(property)"
                answer += ", \(text.withUnsafeBufferPointer { String(cString: $0.baseAddress!) })"
            }
            let report = DeviceServiceReport(service: "IIO", call: call, answer: answer)
            // The proxy has one and the kernel's IIO does not: an old input device, orientation only.
            // proxy 有而核心的 IIO 沒有：舊式的輸入裝置，只有方向。
            return hasOne == 1 ? .failed(report) : .unavailable(report)
        }
    }
#endif
