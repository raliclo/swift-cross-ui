import Dispatch
import Foundation
import Logging
import Testing

@testable import SwiftCrossUI

private final class LogMessages: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []

    var values: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func append(_ message: String) {
        lock.lock()
        defer { lock.unlock() }
        storage.append(message)
    }
}

private struct RecordingLogHandler: LogHandler {
    let messages: LogMessages
    var metadata: Logger.Metadata = [:]
    var logLevel: Logger.Level = .trace

    subscript(metadataKey key: String) -> Logger.Metadata.Value? {
        get { metadata[key] }
        set { metadata[key] = newValue }
    }

    func log(event: LogEvent) {
        messages.append(event.message.description)
    }
}

@Suite("Warning deduplication")
struct LoggingTests {
    @Test("Concurrent warnings from the same location are emitted once")
    func concurrentWarnings() {
        let messages = LogMessages()
        let logger = Logger(label: "warning-test") { _ in RecordingLogHandler(messages: messages) }
        let file = UUID().uuidString

        DispatchQueue.concurrentPerform(iterations: 100) { _ in
            logger.warnOnce("warning", file: file, line: 1)
        }

        #expect(messages.values == ["warning"])
        logger.warnOnce("another location", file: file, line: 2)
        #expect(messages.values == ["warning", "another location"])
    }

    @Test("Message evaluation can log recursively and is skipped for duplicate warnings")
    func reentrantMessage() {
        let messages = LogMessages()
        let logger = Logger(label: "warning-test") { _ in RecordingLogHandler(messages: messages) }
        let file = UUID().uuidString
        var evaluations = 0

        func message() -> Logger.Message {
            evaluations += 1
            logger.warnOnce("nested", file: file, line: 2)
            return "outer"
        }

        logger.warnOnce(message(), file: file, line: 1)
        logger.warnOnce(message(), file: file, line: 1)

        #expect(evaluations == 1)
        #expect(messages.values == ["nested", "outer"])
    }
}
