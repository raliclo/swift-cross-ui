@_spi(Backends) import DummyBackend
import Foundation
@testable @_spi(Backends) import SwiftCrossUI
@testable import SwiftCrossUIMotion
import Testing

#if canImport(GtkBackend)
    @testable import GtkBackend
#endif

// Motion above the backend, the arithmetic of the attitude, and the sensors a test can stand in for:
// files like the kernel's, reports like a MacBook's.
// Serialized: MotionServices is one per app.
// backend 之上的動作感測、姿態的運算，以及測試可以替代的感測器：與核心相同的檔案、與 MacBook 相同的 report。依序執行:MotionServices 每個 app 只有一份。
@MainActor
@Suite("Motion", .serialized)
struct MotionTests {
    func backend() -> DummyBackend {
        let backend = DummyBackend()
        MotionServices.install(backend)
        MotionServices.activity = MotionServices.Activity()
        return backend
    }

    func wait(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    func reading(_ x: Double, _ y: Double, _ z: Double, _ time: Double) -> MotionReading {
        MotionReading(MotionVector(x: x, y: y, z: z), timestamp: time)
    }

    func close(_ left: MotionVector, _ right: MotionVector, _ within: Double = 0.01) -> Bool {
        (left - right).length < within
    }

    @Test("A sequence starts one sensor, holds it to the interval, and stops when its task is cancelled")
    func sequence() async throws {
        let backend = backend()
        var received: [Double] = []
        let task = Task { @MainActor in
            for try await reading in MotionUpdates(.gyroscope, interval: 0.1) {
                received.append(reading.vector.x)
            }
        }
        await wait { !backend.runningMotionUpdates.isEmpty }
        let running = try #require(backend.runningMotionUpdates[0])
        #expect(running.request == MotionRequest(.gyroscope, interval: 0.1))
        // Five times as fast as asked for. / 比要求的快五倍。
        for index in 0..<50 { running.send(.reading(reading(Double(index), 0, 0, Double(index) * 0.02))) }
        await wait { received.count >= 10 }
        #expect(received == stride(from: 0.0, to: 50, by: 5).map { $0 })
        task.cancel()
        await wait { backend.runningMotionUpdates.isEmpty }
        #expect(MotionServices.activity == .init(started: 1, stopped: 1, eventsAfterStop: 0))
        running.send(.reading(reading(0, 0, 0, 9)))
        #expect(MotionServices.activity.eventsAfterStop == 1)
        #expect(received.count == 10)
    }

    @Test("Refused, absent and failed stay three different answers")
    func errors() async {
        let report = DeviceServiceReport(service: "test", call: "call", answer: "answer")
        for error in [
            MotionError.notAuthorized(.denied, report), .unavailable(report), .failed(report),
        ] {
            let backend = backend()
            backend.motionError = error
            defer { withExtendedLifetime(backend) {} }
            await #expect(throws: error) {
                for try await _ in MotionUpdates(.deviceMotion) {}
            }
            #expect(MotionServices.activity.started == MotionServices.activity.stopped)
        }
    }

    @Test("A pacer keeps the average, and survives a clock that goes back")
    func pacer() {
        // A 66.7 Hz sensor, asked for 50 Hz. / 66.7 Hz 的感測器，要求 50 Hz。
        var pacer = MotionPacer(interval: 0.02)
        let passed = (0..<667).filter { pacer.passes(Double($0) * 0.015) }.count
        #expect((480...505).contains(passed))
        let early = pacer.passes(9.99)
        #expect(!early)
        let back = (0..<5).map { pacer.passes(1 + Double($0) * 0.02) }
        #expect(back.allSatisfy { $0 })
    }

    @Test("An attitude turns the device's axes into a level frame")
    func attitude() {
        // Top edge raised by 30 degrees: the turn is +30 about x, as Core Motion's pitch.
        // 上緣抬高 30 度：繞 x 軸 +30 度，與 Core Motion 的 pitch 相同。
        let raised = MotionAttitude(w: cos(.pi / 12), x: sin(.pi / 12), y: 0, z: 0)
        #expect(close(raised.level(MotionVector(x: 0, y: 1, z: 0)), MotionVector(x: 0, y: 0.866, z: 0.5)))
        #expect(close(raised.up, MotionVector(x: 0, y: 0.5, z: 0.866)))
        for up in [(0.3, -0.5, 0.812), (0, 0, -1), (-0.6, 0, -0.8), (0, 0, 1)] {
            let vector = MotionVector(x: up.0, y: up.1, z: up.2)
            #expect(close(MotionFusion.tilt(vector).up, vector))
        }
    }

    @Test("The gyroscope turns the attitude the right way, and the accelerometer corrects it")
    func fusion() throws {
        // A quarter turn in one second, right-handed, about each axis in turn. Gravity follows as it would.
        // 依序繞每一軸在一秒內右手方向轉四分之一圈。重力隨之改變。
        let quarter = Double.pi / 2
        let turns: [(MotionVector, MotionVector)] = [
            (MotionVector(x: quarter, y: 0, z: 0), MotionVector(x: 0, y: 1, z: 0)),
            (MotionVector(x: 0, y: quarter, z: 0), MotionVector(x: -1, y: 0, z: 0)),
            (MotionVector(x: 0, y: 0, z: quarter), MotionVector(x: 0, y: 0, z: 1)),
        ]
        for (rate, up) in turns {
            var fusion = MotionFusion()
            var last: DeviceMotion?
            for step in 0...100 {
                let time = Double(step) / 100
                // What an accelerometer reads in that pose, by plain rotation of "up".
                // 加速度計在該姿勢下的讀數，直接旋轉「上方」得到。
                let angle = -rate.length * time / 2
                let axis = rate * (1 / rate.length * sin(angle))
                let pose = MotionAttitude(w: cos(angle), x: axis.x, y: axis.y, z: axis.z)
                let measured = pose.level(MotionVector(x: 0, y: 0, z: standardGravity))
                fusion.accelerometer(MotionReading(measured, timestamp: time))
                last = fusion.gyroscope(MotionReading(rate, timestamp: time))
            }
            let motion = try #require(last)
            #expect(close(motion.gravity, up * standardGravity, 0.2), "\(motion.gravity) for \(up)")
            #expect(motion.userAcceleration.length < 0.2)
            #expect(motion.rotationRate == rate)
        }
        // Lying still at a tilt, from an attitude that is wrong: up is found again within ten seconds.
        // 傾斜靜置，從錯誤的姿態開始：十秒內重新找到上方。
        var fusion = MotionFusion()
        fusion.accelerometer(reading(1, 2, 9.5, 0))
        _ = fusion.gyroscope(reading(0, 0, 0, 0))
        var last: DeviceMotion?
        for step in 1...500 {
            let time = Double(step) / 50
            fusion.accelerometer(reading(2.942, -4.903, 7.967, time))
            last = fusion.gyroscope(reading(0, 0, 0, time))
        }
        let motion = try #require(last)
        #expect(close(motion.gravity, MotionVector(x: 2.942, y: -4.903, z: 7.967), 0.05))
        #expect(close(motion.gravity + motion.userAcceleration, MotionVector(x: 2.942, y: -4.903, z: 7.967)))
    }

    #if os(macOS)
        @Test("A MacBook's report: offsets, scale and sign")
        func macReport() throws {
            func report(_ values: [Double]) -> [UInt8] {
                [UInt8](repeating: 0xAA, count: 6)
                    + values.flatMap { value in
                        withUnsafeBytes(of: Int32(value * 65536).littleEndian) { Array($0) }
                    } + [0, 0, 0, 0]
            }
            let flat = try #require(MacMotionProvider.vector(report([0, 0, -1]), of: .accelerometer))
            #expect(close(flat, MotionVector(x: 0, y: 0, z: 9.80665)))
            let turning = try #require(MacMotionProvider.vector(report([90, -45, 10]), of: .gyroscope))
            #expect(close(turning, MotionVector(x: 1.5708, y: -0.7854, z: 0.17453)))
            #expect(MacMotionProvider.vector([1, 2, 3], of: .gyroscope) == nil)
        }

        /// This Mac: numbers from a MacBook, or an answer that names what was there.
        /// 這台 Mac:MacBook 會有數字，否則是一個說明那裡有什麼的回答。
        @Test("This Mac has the sensors, or says what it has instead")
        func thisMac() async {
            MotionServices.backend = nil
            for sensor in [MotionSensor<MotionReading>.accelerometer, .gyroscope, .magnetometer] {
                do {
                    for try await reading in MotionUpdates(sensor) {
                        #expect(reading.vector.length > 0)
                        break
                    }
                } catch MotionError.unavailable(let report), MotionError.notAuthorized(_, let report) {
                    #expect(report.service == "AppleSPUHIDDevice")
                    #expect(!report.call.isEmpty && !report.answer.isEmpty)
                    print("this Mac: \(report)")
                } catch {
                    Issue.record("\(error)")
                }
            }
        }
    #endif

    #if canImport(GtkBackend)
        /// A folder like /sys/bus/iio/devices. 與 /sys/bus/iio/devices 相同的目錄。
        func iio(_ files: [String: String]) throws -> String {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("scui-iio-\(UUID().uuidString)")
            for (name, text) in files {
                let file = root.appendingPathComponent(name)
                try FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data((text + "\n").utf8).write(to: file)
            }
            return root.path
        }

        @Test("IIO: offset, scale, matrix, unit and sign; the display's sensor before the keyboard's")
        func iioSensors() throws {
            let root = try iio([
                "iio:device0/name": "als",
                "iio:device0/in_illuminance_raw": "12",
                "iio:device1/name": "accel_3d", "iio:device1/label": "accel-base",
                "iio:device1/in_accel_x_raw": "1", "iio:device1/in_accel_y_raw": "1",
                "iio:device1/in_accel_z_raw": "1",
                "iio:device10/name": "accel_3d", "iio:device10/dev": "245:3",
                // Lying flat as a HID hub says it, on a sensor turned by a quarter about z.
                // 以 HID hub 的方式表示平放，感測器繞 z 軸轉了四分之一圈。
                "iio:device10/in_accel_x_raw": "90", "iio:device10/in_accel_y_raw": "-10",
                "iio:device10/in_accel_z_raw": "-1010", "iio:device10/in_accel_offset": "10",
                "iio:device10/in_accel_scale": "0.00980665",
                "iio:device10/in_mount_matrix": "1, 0, 0; 0, 1, 0; 0, 0, 1",
                "iio:device10/in_anglvel_x_raw": "10", "iio:device10/in_anglvel_y_raw": "-20",
                "iio:device10/in_anglvel_z_raw": "30", "iio:device10/in_anglvel_x_scale": "0.01",
                "iio:device10/in_anglvel_y_scale": "0.01", "iio:device10/in_anglvel_z_scale": "0.01",
                "iio:device10/in_magn_x_raw": "200", "iio:device10/in_magn_y_raw": "-300",
                "iio:device10/in_magn_z_raw": "-450", "iio:device10/in_magn_scale": "0.001",
                "udev/c245:3": "I:1\nE:ACCEL_LOCATION=display\nE:ACCEL_MOUNT_MATRIX=0, 1, 0; -1, 0, 0; 0, 0, 1",
            ])
            let udev = "\(root)/udev"
            defer { try? FileManager.default.removeItem(atPath: root) }
            func value(_ sensor: MotionSensorKind) throws -> MotionVector {
                let found = IIOSensor.find(sensor, root: root, udev: udev)
                return try IIOSensor(sensor, folder: #require(found.folder), udev: udev).read()
            }
            // (100, 0, -1000) x 0.00980665, through the matrix, negated.
            // (100, 0, -1000) x 0.00980665,經過矩陣，再取負號。
            #expect(close(try value(.accelerometer), MotionVector(x: 0, y: 0.980665, z: 9.80665)))
            #expect(close(try value(.gyroscope), MotionVector(x: 0.1, y: -0.2, z: 0.3)))
            #expect(close(try value(.magnetometer), MotionVector(x: 20, y: -30, z: -45)))
            let empty = IIOSensor.find(.gyroscope, root: "\(root)/none")
            #expect(empty.folder == nil && empty.seen.isEmpty)
        }

        @Test("IIO: a file that may not be read is a refusal, with its name")
        func iioRefusal() throws {
            let root = try iio([
                "iio:device0/in_accel_x_raw": "1", "iio:device0/in_accel_y_raw": "1",
                "iio:device0/in_accel_z_raw": "1",
            ])
            defer { try? FileManager.default.removeItem(atPath: root) }
            chmod("\(root)/iio:device0/in_accel_y_raw", 0)
            // Root may read it all the same. / root 仍然可以讀取。
            guard getuid() != 0 else { return }
            #expect {
                _ = try IIOSensor(.accelerometer, folder: "\(root)/iio:device0")
            } throws: { error in
                guard case IIOSensor.Problem.file(let path, let code) = error else { return false }
                return path.hasSuffix("in_accel_y_raw") && code == EACCES
            }
        }
    #endif
}
