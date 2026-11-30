import Foundation
#if canImport(Darwin)
    import Synchronization
#else
    import Mutex
#endif
import Logging

private struct SourceLocation: Hashable {
    let file: String
    let line: UInt
}
private let warnedSourceLocations: Mutex<Set<SourceLocation>> = Mutex([])

extension Logger {
    func warnOnce(
        _ message: @autoclosure () -> Logger.Message,
        metadata: @autoclosure () -> Logger.Metadata? = nil,
        file: String = #fileID,
        function: String = #function,
        line: UInt = #line
    ) {
        let shouldWarn = warnedSourceLocations.withLock { sourceLocations in
            sourceLocations.insert(.init(file: file, line: line)).inserted
        }
        guard shouldWarn else { return }

        // Message evaluation and log handlers may log again. Keep them outside the lock.
        // 訊息求值與日誌處理器可能再次記錄日誌，必須在鎖外執行。
        warning(
            message(),
            metadata: metadata(),
            file: file,
            function: function,
            line: line
        )
    }
}
