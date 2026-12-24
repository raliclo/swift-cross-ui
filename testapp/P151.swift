import DefaultBackend
import Foundation
@_spi(Backends) import SwiftCrossUI
import SwiftCrossUIMotion

// P151: the motion sensors -- accelerometer, gyroscope, magnetometer, and the attitude made of the first
// two -- in m/s², rad/s and µT along one set of axes on every platform.
//
// `-p151 inject`: something outside the app feeds the device's sensors with three poses, over and over:
// A for two seconds, B for two, C for twelve (test_support/p151_inject.zsh on Android, a virtual HID
// sensor hub on Linux, a virtual sensor driver on Windows). Every number of a pose differs from the others
// in size and sign, so a swapped axis, a wrong sign or a wrong unit cannot match. Each injector converts
// to its system's own convention by itself. Then:
//   1. each raw sensor reports A, B and C as they were injected, and hardly anything else.
//   2. device motion: gravity is 9.81 m/s², gravity plus the user's part is the accelerometer's reading, the
//      attitude's "up" is gravity's; and in C, which lies still, gravity is all of it.
//   3. readings come no faster than asked for.
//   4. the accelerometer is read by a view's `.task`. The view goes away: it gets nothing more, the system
//      sends it nothing, and the gyroscope still receives, so there was something to receive.
//   5. the others are cancelled: every sensor started has been stopped.
// `-p151 unavailable`: a device without them. Each of the four throws .unavailable, naming what was asked
//   and what the answer was.
// `-p151 refused`: the accelerometer is there and may not be read: .notAuthorized(.denied), not .unavailable.
// `-p151 hold`: reads the accelerometer for as long as the app runs and logs the count every second, for a
//   check from outside of what happens in the background.
// Without an argument: a button that shows live numbers, for a person.
//
// Logs "P151 PASS (...)" or "P151 FAIL (...)".
//
// P151:動作感測器——加速度計、陀螺儀、磁力計，以及由前兩者算出的姿態——在每個平台上以 m/s²、rad/s、µT 與同一組座標軸表示。`-p151 inject`:由 app 之外的東西
// 反覆餵給裝置的感測器三個姿勢:A 兩秒、B 兩秒、C 十二秒(Android 用 test_support/p151_inject.zsh,Linux 用虛擬 HID sensor hub,Windows 用虛擬感測器 driver)。
// 每個姿勢的每個數字大小與正負都不同，所以座標軸對調、正負號錯誤或單位錯誤都不可能相符。每個注入程式各自換算成該系統的慣例。接著檢查上列 1 到 5。
// `-p151 unavailable`:沒有感測器的裝置，四者各自丟出 .unavailable,並說出問了什麼、回答是什麼。`-p151 refused`:有加速度計但不可讀取:.notAuthorized(.denied),
// 而不是 .unavailable。`-p151 hold`:app 執行期間一直讀取加速度計，每秒記錄筆數，供外部檢查背景中的行為。沒有引數時是顯示即時數字的按鈕，給人用。
//
// Build this file as a standalone app target.

enum P151 {
    static let title = "P151 Motion sensors"
    static let interval = 0.05

    struct Pose {
        var name: String
        var acceleration, rotation, field: MotionVector
    }

    /// The poses of p151_inject.zsh, p151_uhid.py and p151_windows_driver.ps1; keep them the same.
    /// p151_inject.zsh、p151_uhid.py 與 p151_windows_driver.ps1 的姿勢；各處必須相同。
    static let poses = [
        Pose(
            name: "A", acceleration: MotionVector(x: 1, y: 2, z: 9.5),
            rotation: MotionVector(x: 0.5, y: -1, z: 1.5), field: MotionVector(x: 20, y: -30, z: -45)),
        Pose(
            name: "B", acceleration: MotionVector(x: -3, y: 8, z: -4),
            rotation: MotionVector(x: -1.5, y: 0.5, z: -0.25), field: MotionVector(x: -12, y: 35, z: 22)),
        Pose(
            name: "C", acceleration: MotionVector(x: 2.942, y: -4.903, z: 7.967),
            rotation: .zero, field: MotionVector(x: 5, y: 25, z: -40)),
    ]

    static var mode: String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "-p151"), index + 1 < arguments.count else {
            return nil
        }
        return arguments[index + 1]
    }

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p151-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }
}

/// What one sequence received. / 一個序列收到的東西。
@MainActor
final class P151Stream<Reading: Sendable> {
    let name: String
    let sensor: MotionSensor<Reading>
    let time: (Reading) -> TimeInterval
    var readings: [Reading] = []
    var error: MotionError?
    var task: Task<Void, Never>?

    init(_ name: String, _ sensor: MotionSensor<Reading>, time: @escaping (Reading) -> TimeInterval) {
        self.name = name
        self.sensor = sensor
        self.time = time
    }

    func run() async {
        do {
            for try await reading in MotionUpdates(sensor, interval: P151.interval) {
                readings.append(reading)
            }
        } catch {
            self.error = error as? MotionError
            P151.log("P151 \(name) threw \(error)")
        }
    }

    func start() -> Self {
        task = Task { @MainActor in await self.run() }
        return self
    }

    /// Readings a second. / 每秒讀數。
    var rate: Double {
        guard let first = readings.first, let last = readings.last, readings.count > 1 else { return 0 }
        return Double(readings.count - 1) / max(0.001, time(last) - time(first))
    }
}

typealias P151Raw = P151Stream<MotionReading>
typealias P151Motion = P151Stream<DeviceMotion>

@main
struct P151App: App {
    var body: some Scene {
        WindowGroup(P151.title) {
            P151View()
        }
        .defaultSize(width: 560, height: 420)
    }
}

/// Reads a sensor for as long as it is on the screen. / 只要在畫面上就讀取感測器。
struct P151Reader: View {
    var stream: P151Raw

    var body: some View {
        Text("Reading the \(stream.name)")
            .task { await stream.run() }
    }
}

/// Live numbers, for a person. / 給人看的即時數字。
struct P151Live: View {
    @State var acceleration = "-"
    @State var rotation = "-"
    @State var field = "-"
    @State var gravity = "-"

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Acceleration, m/s²: \(acceleration)")
                .task { await show(.accelerometer) { acceleration = $0 } }
            Text("Rotation, rad/s: \(rotation)")
                .task { await show(.gyroscope) { rotation = $0 } }
            Text("Magnetic field, µT: \(field)")
                .task { await show(.magnetometer) { field = $0 } }
            Text("Gravity, m/s²: \(gravity)")
                .task {
                    do {
                        for try await motion in MotionUpdates(.deviceMotion) { gravity = "\(motion.gravity)" }
                    } catch { gravity = "\(error)" }
                }
        }
    }

    @MainActor
    func show(_ sensor: MotionSensor<MotionReading>, _ text: @MainActor (String) -> Void) async {
        do {
            for try await reading in MotionUpdates(sensor) { text("\(reading.vector)") }
        } catch { text("\(error)") }
    }
}

struct P151View: View {
    @State var status = "Ready"
    @State var isLive = false
    @State var reader: P151Raw?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(P151.title)
            Text(status)
            if P151.mode == nil {
                Button(isLive ? "Stop" : "Start") { isLive.toggle() }
            }
            if isLive { P151Live() }
            if let reader { P151Reader(stream: reader) }
        }
        .padding(16)
        .onAppear {
            guard let mode = P151.mode else { return }
            status = "Running \(mode)"
            Task { @MainActor in
                var failures: [String] = []
                switch mode {
                    case "inject": await inject(&failures)
                    case "unavailable": await unavailable(&failures)
                    case "refused": await refused(&failures)
                    case "hold": await hold()
                    default: failures.append("no mode \(mode)")
                }
                let verdict =
                    failures.isEmpty
                    ? "P151 PASS (\(mode))" : "P151 FAIL (\(failures.joined(separator: "; ")))"
                P151.log(verdict)
                status = verdict
            }
        }
    }

    func sleep(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    /// Each pose must be among `vectors`, and little else. / 每個姿勢都必須在 `vectors` 中，其他的則很少。
    func check(
        _ name: String, _ vectors: [MotionVector], within: Double, _ pose: (P151.Pose) -> MotionVector,
        _ failures: inout [String]
    ) {
        var counts: [String: Int] = [:]
        var strangers: [MotionVector] = []
        for vector in vectors {
            if let match = P151.poses.first(where: { (pose($0) - vector).length < within }) {
                counts[match.name, default: 0] += 1
            } else {
                strangers.append(vector)
            }
        }
        let list = P151.poses.map { "\($0.name) \(counts[$0.name] ?? 0)" }.joined(separator: ", ")
        P151.log("P151 \(name): \(vectors.count) readings, \(list), others \(strangers.count)")
        for stranger in strangers.prefix(3) { P151.log("P151 \(name) other: \(stranger)") }
        for pose in P151.poses where counts[pose.name] == nil {
            failures.append("\(name) never reported pose \(pose.name)")
        }
        if strangers.count * 5 > vectors.count {
            failures.append("\(name): \(strangers.count) of \(vectors.count) are no pose, e.g. \(strangers[0])")
        }
    }

    @MainActor
    func inject(_ failures: inout [String]) async {
        P151.log("P151 permission: \(await DevicePermission.motion.request())")
        let acceleration = P151Raw("accelerometer", .accelerometer) { $0.timestamp }
        reader = acceleration
        let rotation = P151Raw("gyroscope", .gyroscope) { $0.timestamp }.start()
        let field = P151Raw("magnetometer", .magnetometer) { $0.timestamp }.start()
        let motion = P151Motion("deviceMotion", .deviceMotion) { $0.timestamp }.start()
        // A round is sixteen seconds; wherever this begins, it holds A, B and at least nine seconds of C in a row.
        // 一輪十六秒；不論從哪裡開始，都包含 A、B 與至少連續九秒的 C。
        await sleep(24)

        check("accelerometer", acceleration.readings.map(\.vector), within: 0.15, \.acceleration, &failures)
        check("gyroscope", rotation.readings.map(\.vector), within: 0.03, \.rotation, &failures)
        check("magnetometer", field.readings.map(\.vector), within: 0.6, \.field, &failures)
        check(
            "deviceMotion total", motion.readings.map { $0.gravity + $0.userAcceleration }, within: 0.15,
            \.acceleration, &failures)
        check("deviceMotion rotation", motion.readings.map(\.rotationRate), within: 0.03, \.rotation, &failures)

        for error in [acceleration.error, rotation.error, field.error, motion.error].compactMap({ $0 }) {
            failures.append("threw \(error)")
        }
        for (name, rate) in [
            (acceleration.name, acceleration.rate), (rotation.name, rotation.rate),
            (field.name, field.rate), (motion.name, motion.rate),
        ] {
            P151.log("P151 \(name): \(String(format: "%.1f", rate)) a second")
            if rate > 1.2 / P151.interval { failures.append("\(name) came faster than asked for") }
        }
        if let odd = motion.readings.first(where: {
            abs($0.gravity.length - 9.80665) > 0.05
                || ($0.attitude.up * 9.80665 - $0.gravity).length > 0.05
        }) {
            failures.append("gravity \(odd.gravity) and attitude \(odd.attitude) disagree")
        }
        let still = P151.poses[2].acceleration
        let best = motion.readings.map { ($0.gravity - still).length + $0.userAcceleration.length }.min()
        P151.log("P151 deviceMotion at rest: off by \(String(format: "%.3f", best ?? -1)) m/s²")
        if best == nil || best! > 0.6 { failures.append("gravity never settled in pose C") }

        P151.log("P151 the accelerometer's view goes away after \(acceleration.readings.count)")
        reader = nil
        // One already on its way may still land. / 已在途中的一筆仍可能抵達。
        await sleep(1.5)
        let (received, control) = (acceleration.readings.count, rotation.readings.count)
        let late = MotionServices.activity.eventsAfterStop
        await sleep(5)
        P151.log(
            "P151 after it went: accelerometer +\(acceleration.readings.count - received), gyroscope +\(rotation.readings.count - control), \(MotionServices.activity)")
        if acceleration.readings.count != received { failures.append("the hidden view still received") }
        if MotionServices.activity.eventsAfterStop != late {
            failures.append("the system still sent readings to the hidden view")
        }
        if rotation.readings.count == control {
            failures.append("the gyroscope was silent too, so the silence proves nothing")
        }
        if MotionServices.activity.started - MotionServices.activity.stopped != 3 {
            failures.append("not three sequences left: \(MotionServices.activity)")
        }

        rotation.task?.cancel()
        field.task?.cancel()
        motion.task?.cancel()
        await sleep(1.5)
        P151.log("P151 all stopped: \(MotionServices.activity)")
        if MotionServices.activity.started != MotionServices.activity.stopped {
            failures.append("not all stopped: \(MotionServices.activity)")
        }
        // Time for a script to ask the system who still reads. / 讓腳本有時間詢問系統還有誰在讀取。
        await sleep(4)
    }

    @MainActor
    func unavailable(_ failures: inout [String]) async {
        let raw = [
            P151Raw("accelerometer", .accelerometer) { $0.timestamp }.start(),
            P151Raw("gyroscope", .gyroscope) { $0.timestamp }.start(),
            P151Raw("magnetometer", .magnetometer) { $0.timestamp }.start(),
        ]
        let motion = P151Motion("deviceMotion", .deviceMotion) { $0.timestamp }.start()
        await sleep(4)
        for (name, error) in raw.map({ ($0.name, $0.error) }) + [(motion.name, motion.error)] {
            guard case .unavailable(let report) = error else {
                failures.append("\(name): \(error.map { "\($0)" } ?? "no error"), expected .unavailable")
                continue
            }
            if report.service.isEmpty || report.call.isEmpty || report.answer.isEmpty {
                failures.append("\(name) does not say what was asked and answered")
            }
        }
        let activity = MotionServices.activity
        if activity.started != 4 || activity.stopped != 4 { failures.append("\(activity)") }
    }

    @MainActor
    func refused(_ failures: inout [String]) async {
        let stream = P151Raw("accelerometer", .accelerometer) { $0.timestamp }.start()
        await sleep(4)
        guard case .notAuthorized(.denied, let report) = stream.error, !report.answer.isEmpty else {
            failures.append("\(stream.error.map { "\($0)" } ?? "no error"), expected .notAuthorized")
            return
        }
    }

    @MainActor
    func hold() async {
        let stream = P151Raw("accelerometer", .accelerometer) { $0.timestamp }.start()
        for second in 1...300 {
            await sleep(1)
            P151.log("P151 hold \(second) s: \(stream.readings.count) readings")
        }
    }
}
