/// What the key that submits a text input says, as in SwiftUI.
///
/// `return` and `continue` are Swift keywords; write them as `.return` and
/// `.continue`, which needs no backticks.
///
/// 送出文字輸入的按鍵上所寫的字，與 SwiftUI 相同。`return` 與 `continue` 是 Swift 關鍵字；寫成 `.return` 與 `.continue`
/// 即可，不需要反引號。
public struct SubmitLabel: Hashable, Sendable {
    /// The labels a backend can meet. backend 會遇到的標籤。
    @_spi(Backends)
    public enum Kind: String, CaseIterable, Sendable {
        case done, go, send, join, route, search, `return`, next, `continue`
    }

    @_spi(Backends) public var kind: Kind

    @_spi(Backends) public init(kind: Kind) {
        self.kind = kind
    }

    /// "Done". 「完成」。
    public static let done = SubmitLabel(kind: .done)
    /// "Go". 「前往」。
    public static let go = SubmitLabel(kind: .go)
    /// "Send". 「傳送」。
    public static let send = SubmitLabel(kind: .send)
    /// "Join". 「加入」。
    public static let join = SubmitLabel(kind: .join)
    /// "Route". 「路線」。
    public static let route = SubmitLabel(kind: .route)
    /// "Search". 「搜尋」。
    public static let search = SubmitLabel(kind: .search)
    /// "Return". 「換行」。
    public static let `return` = SubmitLabel(kind: .return)
    /// "Next". 「下一項」。
    public static let next = SubmitLabel(kind: .next)
    /// "Continue". 「繼續」。
    public static let `continue` = SubmitLabel(kind: .continue)

    /// The label in English, for platforms that take a string.
    /// 英文標籤，給接受字串的平台使用。
    @_spi(Backends) public var title: String {
        kind.rawValue.prefix(1).uppercased() + kind.rawValue.dropFirst()
    }
}
