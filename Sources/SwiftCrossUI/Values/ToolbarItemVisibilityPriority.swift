/// Which toolbar items stay when a toolbar runs out of room.
///
/// Items of a lower priority move to the overflow menu first; among equals the last one goes first. Set with
/// ``ToolbarContent/visibilityPriority(_:)``.
///
/// 工具列空間不足時哪些項目留下。優先度較低的項目先移到溢位選單；相同時由最後一個先移。以
/// ``ToolbarContent/visibilityPriority(_:)`` 設定。
public struct ToolbarItemVisibilityPriority: Hashable, Comparable, Sendable {
    /// `NSToolbarItem.VisibilityPriority`'s scale, so AppKit takes it as it is.
    /// 採用 `NSToolbarItem.VisibilityPriority` 的刻度，AppKit 可直接使用。
    @_spi(Backends) public var rawValue: Int

    private init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let automatic = Self(rawValue: 0)
    public static let low = Self(rawValue: -1000)
    public static let high = Self(rawValue: 1000)

    /// A priority just below `other`. 恰低於 `other` 的優先度。
    public init(lowerThan other: Self) {
        rawValue = other.rawValue - 1
    }

    /// A priority just above `other`. 恰高於 `other` 的優先度。
    public init(higherThan other: Self) {
        rawValue = other.rawValue + 1
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
