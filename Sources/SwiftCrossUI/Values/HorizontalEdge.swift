/// An edge on the horizontal axis; which side of a row
/// ``View/swipeActions(edge:allowsFullSwipe:content:)`` puts its buttons on.
///
/// 水平軸上的一個邊緣;``View/swipeActions(edge:allowsFullSwipe:content:)`` 用它指定按鈕在列的哪一側。
public enum HorizontalEdge: Int8, CaseIterable, Hashable, Sendable, Codable {
    /// The leading edge (the left edge in left to right layouts).
    case leading
    /// The trailing edge (the right edge in left to right layouts).
    case trailing

    /// An efficient set of horizontal edges.
    public struct Set: OptionSet, Hashable, Sendable {
        public let rawValue: Int8

        public init(rawValue: Int8) {
            self.rawValue = rawValue
        }

        public init(_ edge: HorizontalEdge) {
            self.rawValue = 1 << edge.rawValue
        }

        public static let leading = Set(.leading)
        public static let trailing = Set(.trailing)
        public static let all: Set = [.leading, .trailing]
    }
}
