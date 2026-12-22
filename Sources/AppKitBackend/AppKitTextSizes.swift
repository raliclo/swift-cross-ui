import AppKit

/// What `size(of:whenDisplayedIn:...)` measured, kept by the attributed string it measured.
///
/// A Text is measured many times in one layout pass, and each measurement lays the string
/// out again (WinUI counted about 14 per Text, 2026-12-02). GtkBackend, AndroidBackend and
/// WinUIBackend keep theirs too. The key is the attributed string itself -- its characters
/// and every attribute: font, paragraph style (line spacing, alignment, line break), kern,
/// baseline offset, underline, strikethrough -- with the proposal and which measurement was
/// used, so a new font, Dynamic Type size or style is a new key and nothing has to remember
/// to empty it. The line limit is not in it: it is applied to the measured size afterwards.
///
/// `SCUI_TEXT_CACHE=0` turns it off. `SCUI_TEXT_CACHE_CHECK=1` measures every hit again,
/// logs each size that differs, and the counts every 2 s.
///
/// `size(of:whenDisplayedIn:...)` 量到的結果，以它所量的帶屬性字串為鍵保留。一個 Text 在一輪排版中被量很多次，每次都重新
/// 排版字串(WinUI 算到每個 Text 約 14 次,2026-12-02)。GtkBackend、AndroidBackend 與 WinUIBackend 也各有保留。鍵就是
/// 帶屬性字串本身——字元與每個屬性：字型、段落樣式(行距、對齊、斷行)、字距、基線偏移、底線、刪除線——加上提議尺寸與所用
/// 的量測方式，所以新的字型、動態字級或樣式就是新的鍵，不必記得清空。行數限制不在鍵中：它之後才套用到量得的尺寸上。
/// `SCUI_TEXT_CACHE=0` 關閉；`SCUI_TEXT_CACHE_CHECK=1` 讓每次命中都重量，記下每個不同的尺寸，並每 2 秒記下計數。
@MainActor
enum AppKitTextSizes {
    struct Key: Hashable {
        var string: NSAttributedString
        var width: Int?
        var height: Int?
        /// Which of the backend's measurements was used. / 用的是 backend 的哪一種量測。
        var method: Int
    }

    private static let isEnabled = ProcessInfo.processInfo.environment["SCUI_TEXT_CACHE"] != "0"
    private static let isChecking = ProcessInfo.processInfo.environment["SCUI_TEXT_CACHE_CHECK"] == "1"
    /// 800 texts ask for about 7200 sizes; a limit they pass would empty it in every pass.
    /// 800 段文字約要 7200 個尺寸；上限若低於此，每一輪都會被清空。
    private static let limit = 16384
    private static var sizes: [Key: CGSize] = [:]
    private static var hits = 0
    private static var misses = 0
    private static var differences = 0
    private static var reporting = false

    static func size(_ key: Key, measure: () -> CGSize) -> CGSize {
        guard isEnabled else { return measure() }
        if isChecking, !reporting {
            reporting = true
            scheduleReport()
        }
        if let kept = sizes[key] {
            hits += 1
            guard isChecking else { return kept }
            let measured = measure()
            if measured != kept {
                differences += 1
                log("DIFFERENT kept \(kept) measured \(measured) for \(key.string.string.debugDescription) \(key.width.map(String.init) ?? "-")x\(key.height.map(String.init) ?? "-")")
            }
            return measured
        }
        misses += 1
        if sizes.count >= limit { sizes.removeAll(keepingCapacity: true) }
        let measured = measure()
        sizes[key] = measured
        return measured
    }

    /// Every 2 s while checking: nothing different is only worth something beside how many
    /// were compared. / 檢查期間每 2 秒一次：「沒有不同」要連同比較了多少次才有意義。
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
