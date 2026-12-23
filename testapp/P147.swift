import DefaultBackend
import Foundation
@_spi(Backends) import SwiftCrossUI
import SwiftCrossUILocation

// P147: the device's location -- the permission, one location, a stream with a distance filter, and a
// stream that stops when its task is cancelled.
//
// `-p147 route`: something outside the app (test_support/p147_route.zsh) moves the device round a
// fixed route of four public places in London, two pairs five metres apart, one step every two
// seconds. Then:
//   1. permission: request() says authorized.
//   2. currentLocation() is a place on the route.
//   3. two streams at once: without a filter, both ends of the route arrive, and moves of a few
//      metres too; with a 500 m filter, only moves from one end to the other.
//   4. the first stream's task is cancelled. For eight seconds it gets nothing and the system sends
//      it nothing, while the second still receives, so there was something to receive.
//   5. the second is cancelled: every service started has been stopped.
// `-p147 unasked`: before the user was asked. The status says so, and a stream throws
//   .notAuthorized(.notDetermined) without asking. Nothing is shown and no position is read.
// `-p147 allowed`: request() says authorized and a stream is let in, whether or not the machine then
//   knows where it is. For a system that cannot be told where it is (macOS).
// `-p147 refused`: request() says denied, and a stream throws .notAuthorized(.denied).
// `-p147 off`: .servicesDisabled. `-p147 unavailable`: .unavailable, with what was asked.
// Without an argument: buttons, for a person.
//
// Only places on the route are logged by name. A position that is not on the route is somebody's
// real one, and is reported as "off the route" and never written down.
//
// Logs "P147 PASS (...)" or "P147 FAIL (...)".
//
// P147:裝置的位置——權限、單一位置、帶距離篩選的串流，以及 task 取消時會停止的串流。`-p147 route`:由 app 之外的東西
// (test_support/p147_route.zsh)讓裝置沿固定路線移動，路線是倫敦四個公開地點，兩對各相距五公尺，每兩秒一步。接著檢查上列 1 到 5。
// `-p147 unasked`:尚未詢問使用者時，狀態如實回答，串流不詢問就丟出 .notAuthorized(.notDetermined);不顯示任何東西，也不讀取位置。
// `-p147 refused`:request() 回答 denied,串流丟出 .notAuthorized(.denied)。`-p147 off` 與 `-p147 unavailable` 各檢查對應的錯誤。
// 沒有引數時是給人用的按鈕。只有路線上的地點會以名稱記錄。不在路線上的位置是某人的真實位置，只回報為「off the route」,絕不寫下。
//
// Build this file as a standalone app target.

enum P147 {
    static let title = "P147 Location"

    /// The route of test_support/p147_route.zsh; keep both the same.
    /// test_support/p147_route.zsh 的路線；兩邊必須相同。
    static let route: [(name: String, place: Location)] = [
        ("square", Location(latitude: 51.50800, longitude: -0.12800)),
        ("square+5m", Location(latitude: 51.50805, longitude: -0.12800)),
        ("cathedral", Location(latitude: 51.51380, longitude: -0.09840)),
        ("cathedral+5m", Location(latitude: 51.51385, longitude: -0.09840)),
    ]

    static var mode: String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "-p147"), index + 1 < arguments.count else {
            return nil
        }
        return arguments[index + 1]
    }

    /// The nearest place on the route, if within 30 m. / 30 公尺以內最近的路線地點。
    static func name(_ location: Location) -> String? {
        let nearest = route.min { $0.place.distance(to: location) < $1.place.distance(to: location) }!
        return nearest.place.distance(to: location) < 30 ? nearest.name : nil
    }

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p147-debug-events.log")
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

/// What one stream received. / 一個串流收到的東西。
@MainActor
final class P147Stream {
    let name: String
    var locations: [Location] = []
    var error: String?
    var task: Task<Void, Never>?

    init(_ name: String, _ updates: LocationUpdates) {
        self.name = name
        task = Task { @MainActor in
            do {
                for try await location in updates {
                    self.locations.append(location)
                    P147.log("P147 \(name) \(self.locations.count): \(P147.name(location) ?? "off the route")")
                }
            } catch {
                self.error = "\(error)"
                P147.log("P147 \(name) threw \(error)")
            }
        }
    }

    /// Metres between one location and the next. / 相鄰兩筆位置之間的公尺數。
    var moves: [Double] { zip(locations, locations.dropFirst()).map { $0.distance(to: $1) } }
}

@main
struct P147App: App {
    var body: some Scene {
        WindowGroup(P147.title) {
            P147View()
        }
        .defaultSize(width: 560, height: 420)
    }
}

struct P147View: View {
    @State var status = "Ready"
    @State var updates: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(P147.title)
            Text(status)
            HStack {
                Button("Ask") {
                    Task { @MainActor in
                        status = "\(await DevicePermission.location(.whenInUse).request())"
                    }
                }
                Button("Start") {
                    updates?.cancel()
                    updates = Task { @MainActor in
                        do {
                            for try await location in LocationUpdates(distanceFilter: 10) {
                                status = "a location, accurate to \(Int(location.horizontalAccuracy ?? 0)) m"
                            }
                        } catch {
                            status = "\(error)"
                        }
                    }
                }
                Button("Stop") {
                    updates?.cancel()
                    status = "Stopped"
                }
            }
        }
        .padding(16)
        .onAppear {
            guard let mode = P147.mode else { return }
            status = "Running \(mode)"
            Task { @MainActor in
                var failures: [String] = []
                switch mode {
                    case "route": await route(&failures)
                    case "unasked": await error(&failures, asking: false, expect: mode)
                    case "allowed": await allowed(&failures)
                    case "refused", "off", "unavailable":
                        await error(&failures, asking: true, expect: mode)
                    default: failures.append("no mode \(mode)")
                }
                let verdict =
                    failures.isEmpty
                    ? "P147 PASS (\(mode))" : "P147 FAIL (\(failures.joined(separator: "; ")))"
                P147.log(verdict)
                status = verdict
            }
        }
    }

    func sleep(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    @MainActor
    func route(_ failures: inout [String]) async {
        let permission = DevicePermission.location(.whenInUse)
        P147.log("P147 status before asking: \(await permission.status())")
        let answer = await permission.request()
        P147.log("P147 request: \(answer)")
        if answer != .authorized { failures.append("permission is \(answer)") }

        do {
            let location = try await LocationUpdates().currentLocation(timeout: 30)
            let name = P147.name(location)
            P147.log(
                "P147 current: \(name ?? "off the route"), accuracy \(location.horizontalAccuracy ?? -1) m, \(Int(-location.timestamp.timeIntervalSinceNow)) s old")
            if name == nil { failures.append("currentLocation is off the route") }
        } catch {
            failures.append("currentLocation threw \(error)")
            return
        }

        let every = P147Stream("every", LocationUpdates())
        let far = P147Stream("far", LocationUpdates(distanceFilter: 500))
        await sleep(20)
        for stream in [every, far] {
            if let error = stream.error { failures.append("\(stream.name) threw \(error)") }
            if stream.locations.contains(where: { P147.name($0) == nil }) {
                failures.append("\(stream.name) was off the route")
            }
            // Both ends: what arrives is what was injected, step by step.
            // 路線的兩端：抵達的就是一步步注入的內容。
            if !stream.moves.contains(where: { $0 > 1000 }) {
                failures.append("\(stream.name) never went from one end to the other")
            }
        }
        if !every.moves.contains(where: { $0 < 100 }) {
            failures.append("every got no move of a few metres")
        }
        if let short = far.moves.min(), short < 450 {
            failures.append("far got a move of \(Int(short)) m, filter 500 m")
        }

        P147.log("P147 cancelling every after \(every.locations.count)")
        every.task?.cancel()
        // One already on its way may still land. / 已在途中的一筆仍可能抵達。
        await sleep(1)
        let (received, control) = (every.locations.count, far.locations.count)
        let late = LocationServices.activity.eventsAfterStop
        await sleep(9)
        let activity = LocationServices.activity
        P147.log(
            "P147 after cancelling: every +\(every.locations.count - received), far +\(far.locations.count - control), \(activity)")
        if every.locations.count != received { failures.append("the cancelled stream still received") }
        if activity.eventsAfterStop != late {
            failures.append("the system sent \(activity.eventsAfterStop - late) events to a stopped stream")
        }
        if far.locations.count == control {
            failures.append("nothing moved while every was cancelled, so its silence proves nothing")
        }
        if activity.started - activity.stopped != 1 {
            failures.append("\(activity.started - activity.stopped) services run for 1 stream")
        }

        far.task?.cancel()
        await sleep(1)
        let end = LocationServices.activity
        P147.log("P147 all stopped: \(end)")
        if end.started != end.stopped {
            failures.append("\(end.started) services started, \(end.stopped) stopped")
        }
        // Time for a script to ask the system who still wants the location (dumpsys, GeoClue).
        // 讓腳本有時間詢問系統還有誰要位置(dumpsys、GeoClue)。
        await sleep(5)
    }

    @MainActor
    func allowed(_ failures: inout [String]) async {
        let permission = DevicePermission.location(.whenInUse)
        P147.log("P147 status before asking: \(await permission.status())")
        let answer = await permission.request()
        P147.log("P147 request: \(answer), status \(await permission.status())")
        if answer != .authorized { failures.append("request() is \(answer)") }
        do {
            _ = try await LocationUpdates().currentLocation(timeout: 15)
            P147.log("P147 the machine knows where it is")
        } catch LocationError.timedOut(let report) {
            P147.log("P147 let in, and no position: \(report)")
        } catch {
            failures.append("the stream threw \(error)")
        }
        let activity = LocationServices.activity
        P147.log("P147 \(activity)")
        if activity.started != 1 { failures.append("no service was started") }
    }

    /// A stream that must throw, and which error. / 必須丟出錯誤的串流，以及是哪個錯誤。
    @MainActor
    func error(_ failures: inout [String], asking: Bool, expect: String) async {
        let permission = DevicePermission.location(.whenInUse)
        let before = await permission.status()
        P147.log("P147 status before asking: \(before)")
        if expect == "unasked", before != .notDetermined { failures.append("status is \(before)") }
        if asking {
            let answer = await permission.request()
            P147.log("P147 request: \(answer)")
            switch (expect, answer) {
                case ("refused", .denied), ("unavailable", .unavailable), ("off", _): break
                default: failures.append("request() is \(answer)")
            }
        }
        do {
            for try await location in LocationUpdates() {
                failures.append("got a location (\(P147.name(location) ?? "off the route"))")
                break
            }
        } catch let error as LocationError {
            P147.log("P147 stream threw \(error)")
            let thrown: String
            let report: DeviceServiceReport?
            switch error {
                case .notAuthorized(.notDetermined, let said): (thrown, report) = ("unasked", said)
                case .notAuthorized(.denied, let said): (thrown, report) = ("refused", said)
                case .servicesDisabled(let said): (thrown, report) = ("off", said)
                case .unavailable(let said): (thrown, report) = ("unavailable", said)
                default: (thrown, report) = ("\(error)", nil)
            }
            if thrown != expect { failures.append("threw \(thrown), expected \(expect)") }
            if let report, report.call.isEmpty || report.answer.isEmpty {
                failures.append("an error that does not say what was asked")
            }
        } catch {
            failures.append("threw \(error)")
        }
    }
}
