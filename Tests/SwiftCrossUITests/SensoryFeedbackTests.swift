import DummyBackend
import Foundation
import Testing

@_spi(Backends) @testable import SwiftCrossUI

#if os(macOS)
    import AppKitBackend
#endif

@Suite("Sensory feedback")
@MainActor
struct SensoryFeedbackTests {
    @Test("Every shipped host backend and DummyBackend implements it")
    func conformances() {
        #expect(DummyBackend() is any BackendFeatures.SensoryFeedbacks)
        #expect(DummyBackend() is any BackendFeatures.ShareSheets)
        #if os(macOS)
            #expect((AppKitBackend.self as Any) is any BackendFeatures.SensoryFeedbacks.Type)
            #expect((AppKitBackend.self as Any) is any BackendFeatures.ShareSheets.Type)
        #endif
    }

    @Test("The action plays through the backend and returns its report")
    func action() async throws {
        let backend = DummyBackend()
        let environment = EnvironmentValues(backend: backend)
        let report = try await environment.playSensoryFeedback(.success)
        #expect(report.service == "DummyBackend")
        #expect(backend.playedSensoryFeedback == [.success])
    }

    @Test("Intensity is clamped to 0...1, and NaN is 0")
    func intensity() {
        #expect(SensoryFeedback.impact(intensity: 7) == .impact(intensity: 1))
        #expect(SensoryFeedback.impact(intensity: -1) == .impact(intensity: 0))
        #expect(SensoryFeedback.impact(intensity: .nan) == .impact(intensity: 0))
        #expect(SensoryFeedback.impact(weight: .light) != .impact(weight: .heavy))
        #expect(SensoryFeedback.impact(flexibility: .solid) != .impact(weight: .medium))
        #expect(SensoryFeedback.impact == .impact(weight: .medium, intensity: 1))
    }

    @Test("Every feedback has a pulse a motor can play")
    func pulses() {
        let all: [SensoryFeedback] = [
            .success, .warning, .error, .selection, .increase, .decrease, .start, .stop,
            .alignment, .levelChange, .pathComplete, .impact,
        ]
        for feedback in all {
            #expect(feedback.pulses.contains { $0.strength > 0 })
            #expect(feedback.pulses.allSatisfy { (0...1).contains($0.strength) })
            #expect(feedback.pulses.allSatisfy { (1...1000).contains($0.milliseconds) })
        }
    }
}

@Suite("Share")
@MainActor
struct ShareTests {
    let backend = DummyBackend()

    var share: ShareAction { EnvironmentValues(backend: backend).share }

    @Test("The request sorts text, links and files")
    func request() {
        let link = URL(string: "https://example.com")!
        let file = URL(fileURLWithPath: "/tmp/a.txt")
        let request = ShareRequest(
            items: [.url(link), .text("one"), .url(file)], subject: nil, message: "hello")
        #expect(request.links == [link])
        #expect(request.files == [file])
        #expect(request.text == "hello\none")
        #expect(request.title == "https://example.com")
        #expect(ShareRequest(items: [.url(file)]).title == "a.txt")
        #expect(ShareRequest(items: [.url(file)]).text == nil)
        #expect(ShareRequest(items: [.text("a")], subject: "S").title == "S")
    }

    @Test("Closing the sheet ends the share as cancelled")
    func dismissal() async throws {
        let result = try await share("text", subject: "S") { sheet in
            Task { @MainActor in sheet.dismiss() }
        }
        #expect(result == .cancelled)
        #expect(
            backend.shareRequests.map(\.request) == [
                ShareRequest(items: [.text("text")], subject: "S")
            ])
        #expect(backend.shareRequests.first?.hasAnchor == false)
    }

    @Test("Cancelling the task closes the sheet")
    func cancellation() async throws {
        let share = share
        let task = Task { @MainActor in try await share("text") }
        while backend.shareRequests.isEmpty { await Task.yield() }
        task.cancel()
        #expect(try await task.value == .cancelled)
    }

    @Test("Nothing to share and a missing file fail without a sheet")
    func refusals() async {
        let missing = URL(fileURLWithPath: "/nonexistent/p144.txt")
        await #expect(throws: ShareError.nothingToShare) { try await share(items: []) }
        await #expect(throws: ShareError.unreadableFile(missing)) { try await share(missing) }
        #expect(backend.shareRequests.isEmpty)
    }
}
