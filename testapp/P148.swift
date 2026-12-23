import DefaultBackend
import Foundation
import SwiftCrossUI
import SwiftCrossUIAuthentication

// P148: authenticating the device's owner -- a success, a rejection and a cancellation give different
// answers, and a device without a sensor, a finger or a passcode says which.
//
// `-p148 STEP,STEP,...` runs steps in order; every answer is logged with what the system was asked and
// said. A step is WHAT=OUTCOME:
//   biometrics=OUTCOME   authenticate with .biometrics
//   both=OUTCOME         authenticate with .biometricsOrPasscode
//   both=appCancels      the same, and the app cancels the task after two seconds
//   type=fingerprint     what biometryType must be
//   query                ask what can be used; what cannot must fail to authenticate with the same
//                        error, and what can is not tried. Shows nothing.
// OUTCOME: biometricsMatched, passcodeMatched, matched (the system does not say which), rejected,
// cancelled, lockedOut, notEnrolled, passcodeNotSet, unavailable, notAuthorized, failed; `/` between
// two that will both do.
//
// "P148 ASKING <n> <what>" is logged when the system's dialog has been asked for, so that a script can
// give it a finger, a face or a password (test_support/p148_*.zsh).
//
// Without an argument: buttons, for a person. Logs "P148 PASS (...)" or "P148 FAIL (...)".
//
// P148:驗證裝置的主人——成功、拒絕與取消各有不同的回答，沒有感測器、沒有登錄指紋或沒有密碼的裝置也會說出是哪一種。
// `-p148 STEP,STEP,...` 依序執行各步驟，並記下每個回答：問了系統什麼、它說了什麼。步驟的寫法與結果名稱見上方英文。`query` 只詢問可以使用
// 什麼：不能用的，驗證必須以同一個錯誤失敗；能用的不會嘗試；不顯示任何東西。已要求系統的對話框時會記下「P148 ASKING <n> <what>」,
// 讓腳本給它指紋、臉部或密碼。沒有引數時是給人用的按鈕。
//
// Build this file as a standalone app target.

enum P148 {
    static let title = "P148 Authentication"
    static let reason = "P148 asks who you are"

    static var steps: [String]? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "-p148"), index + 1 < arguments.count else {
            return nil
        }
        return arguments[index + 1].split(separator: ",").map(String.init)
    }

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        let path = URL(
            fileURLWithPath: ProcessInfo.processInfo.environment["SCUI_DEBUG_EVENTS_DIR"]
                ?? FileManager.default.currentDirectoryPath
        ).appendingPathComponent("p148-debug-events.log")
        let data = Data("\(Date()) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: path)
        }
    }

    static func name(_ error: AuthenticationError) -> String {
        switch error {
            case .rejected: "rejected"
            case .cancelled: "cancelled"
            case .lockedOut: "lockedOut"
            case .notEnrolled: "notEnrolled"
            case .passcodeNotSet: "passcodeNotSet"
            case .notAuthorized: "notAuthorized"
            case .unavailable: "unavailable"
            case .failed: "failed"
            case .unsupported: "unsupported"
        }
    }
}

@main
struct P148App: App {
    var body: some Scene {
        WindowGroup(P148.title) {
            P148View()
        }
        .defaultSize(width: 560, height: 420)
    }
}

struct P148View: View {
    @Environment(\.authenticate) var authenticate

    @State var status = "Ready"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(P148.title)
            Text(status)
            HStack {
                Button("Biometrics") { ask(.biometrics) }
                Button("Biometrics or passcode") { ask(.biometricsOrPasscode) }
            }
        }
        .padding(16)
        .onAppear {
            guard let steps = P148.steps else { return }
            status = "Running"
            Task { @MainActor in
                // The window has to be in front before a system dialog can belong to it.
                // 視窗必須先在前景，系統對話框才能屬於它。
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                await run(steps)
            }
        }
    }

    func ask(_ policy: AuthenticationPolicy) {
        Task { @MainActor in status = "\(await outcome(policy))" }
    }

    @MainActor
    func outcome(_ policy: AuthenticationPolicy) async -> (name: String, detail: String) {
        do {
            let result = try await authenticate(P148.reason, policy: policy)
            switch result.method {
                case .biometrics(let type): return ("biometricsMatched", "\(type), \(result.report)")
                case .passcode: return ("passcodeMatched", "\(result.report)")
                case .unspecified: return ("matched", "\(result.report)")
            }
        } catch let error as AuthenticationError {
            return (P148.name(error), "\(error)")
        } catch {
            return ("\(error)", "")
        }
    }

    @MainActor
    func run(_ steps: [String]) async {
        var failures: [String] = []

        let biometrics = await authenticate.availability(of: .biometrics)
        let both = await authenticate.availability(of: .biometricsOrPasscode)
        for (name, answer) in [("biometrics", biometrics), ("both", both)] {
            P148.log(
                "P148 availability \(name): \(answer.error.map(P148.name) ?? "available"), type \(answer.biometryType.rawValue) -- \(answer.report)")
            if answer.report.call.isEmpty || answer.report.answer.isEmpty {
                failures.append("availability of \(name) does not say what was asked")
            }
        }
        if case .unavailable? = biometrics.error, biometrics.biometryType != .none {
            failures.append("no biometric hardware, yet type \(biometrics.biometryType.rawValue)")
        }

        var number = 0  // dialogs asked for so far / 到目前為止要求過的對話框數
        for step in steps {
            let parts = step.split(separator: "=", maxSplits: 1).map(String.init)
            let expected = parts.count > 1 ? parts[1] : ""
            switch parts[0] {
                case "type":
                    let type = await authenticate.biometryType
                    P148.log("P148 biometryType \(type.rawValue)")
                    if type.rawValue != expected {
                        failures.append("biometryType is \(type.rawValue), not \(expected)")
                    }
                case "query":
                    for (policy, answer) in [
                        (AuthenticationPolicy.biometrics, biometrics), (.biometricsOrPasscode, both),
                    ] {
                        guard let error = answer.error else { continue }
                        let result = await outcome(policy)
                        P148.log("P148 \(policy) anyway: \(result.name) -- \(result.detail)")
                        if result.name != P148.name(error) {
                            failures.append(
                                "\(policy) is \(P148.name(error)), authenticating \(result.name)")
                        }
                    }
                case "biometrics", "both":
                    let policy: AuthenticationPolicy =
                        parts[0] == "both" ? .biometricsOrPasscode : .biometrics
                    number += 1
                    P148.log("P148 ASKING \(number) \(parts[0])")
                    let asking = Task { @MainActor in await outcome(policy) }
                    var accepted = expected.split(separator: "/").map(String.init)
                    if expected == "appCancels" {
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        asking.cancel()
                        accepted = ["cancelled"]
                    }
                    let result = await asking.value
                    P148.log("P148 ANSWER \(number) \(step): \(result.name) -- \(result.detail)")
                    if !accepted.contains(result.name) {
                        failures.append("\(step) was \(result.name)")
                    }
                    // The system closes its dialog before the next one can open.
                    // 系統要先關閉對話框，下一個才能開啟。
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                default: failures.append("no step \(step)")
            }
        }

        let verdict =
            failures.isEmpty
            ? "P148 PASS (\(steps.joined(separator: ", ")))"
            : "P148 FAIL (\(failures.joined(separator: "; ")))"
        P148.log(verdict)
        status = verdict
    }
}
