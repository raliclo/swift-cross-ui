import Foundation
@_spi(Backends) import SwiftCrossUI
import UWP

/// What `size(of:)` measured, kept by everything that decides it.
///
/// A Text is measured about 14 times in one layout pass (P132's bench, 2026-12-02), and
/// each measurement sets the shared block's whole style and lays the string out again:
/// 56 and 10 % of an update of 64 texts. GtkBackend and AndroidBackend keep theirs too.
///
/// The line limit is not in the key: it is applied to the measured size afterwards. The
/// colour is not either. What no key can hold empties the cache instead: a window moving to
/// another scale, and the user's text size.
///
/// `SCUI_TEXT_CACHE=0` turns it off. `SCUI_TEXT_CACHE_CHECK=1` measures every hit again and
/// reports each size that differs, and the counts.
///
/// `size(of:)` 量到的結果，以決定它的一切為鍵保留。一個 Text 在一輪排版中約被量 14 次(P132 的 bench,2026-12-02),
/// 每次都設定共用區塊的整套樣式並重新排版字串:64 段文字的一次更新中分別占 56% 與 10%。GtkBackend 與 AndroidBackend
/// 也各有保留。行數限制不在鍵中：它之後才套用到量得的尺寸上。顏色也不在。鍵裝不下的則清空快取：視窗移到另一個縮放比例，
/// 以及使用者的文字大小。`SCUI_TEXT_CACHE=0` 關閉；`SCUI_TEXT_CACHE_CHECK=1` 讓每次命中都重量，並回報每個不同的尺寸與計數。
@MainActor
enum WinUITextSizes {
    struct Key: Hashable {
        var text: String
        var width: Int?
        var height: Int?
        var font: Font.Resolved
        var lineSpacing: Double
        var letterSpacing: Double
        var baselineOffset: Double
        var isUnderlined: Bool
        var isStruckThrough: Bool
        var isSelectable: Bool

        @MainActor
        init(_ text: String, _ width: Int?, _ height: Int?, _ environment: EnvironmentValues) {
            self.text = text
            self.width = width
            self.height = height
            font = environment.resolvedFont
            lineSpacing = environment.lineSpacing
            letterSpacing = environment.resolvedLetterSpacing
            baselineOffset = environment.baselineOffset
            isUnderlined = environment.underlineStyle != nil
            isStruckThrough = environment.strikethroughStyle != nil
            isSelectable = environment.isTextSelectionEnabled
        }
    }

    private static let isEnabled = ProcessInfo.processInfo.environment["SCUI_TEXT_CACHE"] != "0"
    private static let isChecking = ProcessInfo.processInfo.environment["SCUI_TEXT_CACHE_CHECK"] == "1"
    /// 800 texts ask for about 7200 sizes; a limit they pass would empty it in every pass.
    /// 800 段文字約要 7200 個尺寸；上限若低於此，每一輪都會被清空。
    private static let limit = 16384
    private static var sizes: [Key: SIMD2<Int>] = [:]
    private static var hits = 0
    private static var misses = 0
    private static var differences = 0
    /// Kept for its event. / 為了它的事件而保留。
    private static var settings: UWP.UISettings?

    static func empty() {
        sizes.removeAll(keepingCapacity: true)
    }

    static func size(_ key: Key, measure: () -> SIMD2<Int>) -> SIMD2<Int> {
        guard isEnabled else { return measure() }
        if settings == nil {
            let settings = UWP.UISettings()
            settings.textScaleFactorChanged.addHandler { _, _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { empty() } }
            }
            self.settings = settings
            if isChecking { scheduleReport() }
        }

        if let kept = sizes[key] {
            hits += 1
            guard isChecking else { return kept }
            let measured = measure()
            if measured != kept {
                differences += 1
                log("DIFFERENT kept \(kept) measured \(measured) for \(key)")
            }
            return measured
        }
        misses += 1
        if sizes.count >= limit { empty() }
        let measured = measure()
        sizes[key] = measured
        return measured
    }

    /// Every 2 s while checking: nothing different is only worth something beside how
    /// many were compared, and a window that stops updating would never say.
    /// 檢查期間每 2 秒一次：「沒有不同」要連同比較了多少次才有意義，而停止更新的視窗永遠不會說。
    private static func scheduleReport() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            MainActor.assumeIsolated {
                log("hits \(hits) misses \(misses) different \(differences) kept \(sizes.count)")
                scheduleReport()
            }
        }
    }
    private static func log(_ message: String) {
        try? FileHandle.standardError.write(contentsOf: Data("text-cache: \(message)\n".utf8))
    }
}
