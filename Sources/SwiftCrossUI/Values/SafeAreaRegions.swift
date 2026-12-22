/// The parts of the safe area ``View/ignoresSafeArea(_:edges:)`` can ignore.
///
/// Only the keyboard's. SwiftUI also has `container` (the notch, the status bar)
/// and `all`; every backend here keeps a window's content clear of those bars as
/// a whole, so there is nothing a single view could extend into, and code that
/// asks for them does not compile rather than being accepted without effect.
///
/// ``View/ignoresSafeArea(_:edges:)`` 可以忽略的 safe area 部分。只有鍵盤的部分。SwiftUI 另有 `container`(瀏海、狀態列)與 `all`;
/// 此處每個 backend 都讓整個視窗內容避開那些列，所以單一 view 沒有可以延伸進去的地方，而要求它們的程式碼會無法編譯，而不是
/// 被接受卻毫無作用。
public struct SafeAreaRegions: OptionSet, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// The part the on-screen keyboard covers. 螢幕鍵盤遮住的部分。
    public static let keyboard = SafeAreaRegions(rawValue: 1 << 1)
}
