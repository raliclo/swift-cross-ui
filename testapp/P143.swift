import DefaultBackend
import Foundation
import SwiftCrossUI

// P143: sensoryFeedback plays when its trigger changes and never otherwise, and the system answers
// for every kind of feedback.
//
// Part 1, the modifiers, driven by state: nothing at launch; one event per change of a trigger; none
// for a rebuild that changes no trigger; none when the condition says no; the closure's own choice,
// with the old and new value.
//
// Part 2, the service: every feedback goes through playSensoryFeedback, and each answer is logged with
// the call made and what the system said. All must be played, or -- on a machine without an actuator
// -- all must be .unavailable, naming what was asked. "failed" (haptics turned off, no permission to
// the device) fails the test. On macOS and Linux the hardware is also looked up here, by other means
// than the backend's, and must agree with the answer.
//
// `-p143 played` and `-p143 unavailable` demand one of the two, for a machine whose hardware is known.
// Logs "P143 PASS (...)" or "P143 FAIL (...)".
//
// P143:sensoryFeedback 在 trigger 改變時播放，其他時候都不播放，而且系統對每一種回饋都有回答。
// 第 1 部分是 modifier,由 state 驅動：啟動時沒有；每次 trigger 改變一次；沒有改變 trigger 的重建沒有；條件說不時沒有；closure
// 依舊值與新值自行選擇。第 2 部分是服務：每種回饋都經由 playSensoryFeedback,並記下所做的呼叫與系統的回答。必須全部都播放，或是
// (在沒有致動器的機器上)全部都是 .unavailable 並指名問了什麼。「failed」(觸覺被關閉、沒有裝置權限)算失敗。在 macOS 與 Linux 上
// 也在這裡用 backend 以外的方式查硬體，必須與回答一致。`-p143 played` 與 `-p143 unavailable` 指定必須是哪一種，供已知硬體的機器使用。
//
// Build this file as a standalone app target.

enum P143 {
    static let title = "P143 Sensory feedback"

    static let all: [SensoryFeedback] = [
        .success, .warning, .error, .selection, .increase, .decrease, .start, .stop, .alignment,
        .levelChange, .pathComplete, .impact, .impact(weight: .light), .impact(weight: .heavy),
        .impact(flexibility: .rigid), .impact(flexibility: .soft, intensity: 0.5),
    ]

    /// "played", "unavailable", or nil when either will do. / 「played」、「unavailable」,都可以時為 nil。
    static var demanded: String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "-p143"), index + 1 < arguments.count else {
            return nil
        }
        return arguments[index + 1]
    }

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p143-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    /// Whether this machine has an actuator, asked without the backend; nil where there is no other
    /// way to ask. / 這台機器有沒有致動器，不經由 backend 詢問；沒有其他方法可問時為 nil。
    static func hardware() -> (present: Bool, how: String)? {
        #if os(macOS)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/ioreg")
            process.arguments = ["-r", "-c", "AppleMultitouchDevice", "-l"]
            let output = Pipe()
            process.standardOutput = output
            guard (try? process.run()) != nil else { return nil }
            let text = String(
                decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            return (
                text.contains("\"ActuationSupported\" = Yes"), "ioreg AppleMultitouchDevice"
            )
        #elseif os(Linux)
            let root = "/sys/class/input"
            let events = ((try? FileManager.default.contentsOfDirectory(atPath: root)) ?? [])
                .filter { $0.hasPrefix("event") }
            let vibrating = events.filter { event in
                let text = try? String(
                    contentsOfFile: "\(root)/\(event)/device/capabilities/ff", encoding: .utf8)
                return text.map { !$0.allSatisfy { "0 \n".contains($0) } } ?? false
            }
            return (!vibrating.isEmpty, "\(root): \(vibrating) of \(events.count) have ff bits")
        #else
            return nil
        #endif
    }
}

@main
struct P143App: App {
    var body: some Scene {
        WindowGroup(P143.title) {
            P143View()
        }
        .defaultSize(width: 520, height: 420)
    }
}

struct P143View: View {
    @Environment(\.playSensoryFeedback) var play

    @State var saves = 0
    @State var level = 0
    @State var speed = 0
    @State var rebuilds = 0
    @State var status = "Running"
    @State var lines: [String] = []
    @State var recorder = P143Recorder()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(P143.title)
            Text(status)
            Text("saves \(saves), level \(level), speed \(speed), rebuilds \(rebuilds)")
            Button("Save") { saves += 1 }
                .sensoryFeedback(.success, trigger: saves)
            Text("Level \(level)")
                .sensoryFeedback(.impact(weight: .heavy), trigger: level) { old, new in
                    old < new && new % 2 == 0
                }
            Text("Speed \(speed)")
                .sensoryFeedback(trigger: speed) { old, new in
                    new > old ? .increase : new < old - 1 ? .decrease : nil
                }
            ForEach(Array(lines.enumerated()), id: \.offset) { line in
                Text(line.element).font(.system(size: 10))
            }
        }
        .padding(16)
        .onSensoryFeedback { feedback, result in
            recorder.events.append(feedback)
            P143.log("P143 modifier played \(feedback): \(result)")
        }
        .onAppear { Task { @MainActor in await run() } }
    }

    @MainActor
    func run() async {
        var failures: [String] = []

        /// Makes one change and checks which feedbacks it played. / 做一個改變，檢查它播放了哪些回饋。
        func step(
            _ name: String, expect expected: [SensoryFeedback], _ change: @MainActor () -> Void
        ) async {
            recorder.events = []
            change()
            try? await Task.sleep(nanoseconds: 400_000_000)
            let events = recorder.events
            P143.log("P143 step \(name): \(events)")
            if events != expected {
                failures.append("\(name) played \(events), expected \(expected)")
            }
        }

        try? await Task.sleep(nanoseconds: 600_000_000)
        if !recorder.events.isEmpty { failures.append("played \(recorder.events) at launch") }
        await step("trigger", expect: [.success]) { saves += 1 }
        await step("trigger again", expect: [.success]) { saves += 1 }
        await step("rebuild", expect: []) { rebuilds += 1 }
        await step("condition false", expect: []) { level = 1 }
        await step("condition true", expect: [.impact(weight: .heavy)]) { level = 2 }
        await step("condition on the old value", expect: []) { level = 0 }
        await step("closure up", expect: [.increase]) { speed = 5 }
        await step("closure nil", expect: []) { speed = 4 }
        await step("closure down", expect: [.decrease]) { speed = 1 }

        var outcomes: Set<String> = []
        for feedback in P143.all {
            let outcome: String
            var detail = ""
            do {
                let report = try await play(feedback)
                (outcome, detail) = ("played", "\(report)")
                if report.call.isEmpty || report.answer.isEmpty {
                    failures.append("\(feedback) has an empty report")
                }
            } catch let error as SensoryFeedbackError {
                detail = "\(error)"
                switch error {
                    case .unavailable(let report):
                        outcome = "unavailable"
                        if report.call.isEmpty || report.answer.isEmpty {
                            failures.append("\(feedback) is unavailable without saying why")
                        }
                    default: outcome = "failed"
                }
            } catch {
                (outcome, detail) = ("failed", "\(error)")
            }
            // Apart enough to be felt one by one. / 間隔夠開，才能一個一個感覺到。
            try? await Task.sleep(nanoseconds: 300_000_000)
            if outcomes.insert(outcome).inserted { lines.append("\(outcome): \(detail)") }
            P143.log("P143 \(feedback) \(outcome): \(detail)")
            if outcome == "failed" { failures.append("\(feedback): \(detail)") }
        }

        if outcomes.count > 1 { failures.append("mixed outcomes \(outcomes.sorted())") }
        if let demanded = P143.demanded, outcomes != [demanded] {
            failures.append("\(outcomes.sorted()), \(demanded) was demanded")
        }
        if let hardware = P143.hardware() {
            P143.log("P143 hardware: \(hardware.present) by \(hardware.how)")
            if hardware.present != outcomes.contains("played") {
                failures.append(
                    "hardware is \(hardware.present) by \(hardware.how), feedback \(outcomes.sorted())")
            }
        }

        let verdict =
            failures.isEmpty
            ? "P143 PASS (\(P143.all.count) feedbacks \(outcomes.sorted().joined()))"
            : "P143 FAIL (\(failures.joined(separator: "; ")))"
        P143.log(verdict)
        status = verdict
    }
}

@MainActor
final class P143Recorder: SwiftCrossUI.ObservableObject {  // qualified: AppKit brings Combine's too
    var events: [SensoryFeedback] = []
    nonisolated init() {}
}
