/// What a toolbar is made of: ``ToolbarItem`` and ``ToolbarSpacer``, and what
/// ``View/toolbar(content:)`` builds from them.
/// 工具列的組成:``ToolbarItem``、``ToolbarSpacer``,以及 ``View/toolbar(content:)`` 由它們建構出的內容。
public protocol ToolbarContent {
    /// The items this content stands for, in order. 這段內容所代表的項目，依序排列。
    var toolbarItems: [ToolbarItem] { get }
}

extension ToolbarContent {
    /// Sets how long this content stays in a toolbar that runs out of room, before it moves to the overflow menu.
    /// 設定空間不足時，這段內容在移到溢位選單之前能留在工具列多久。
    public func visibilityPriority(_ priority: ToolbarItemVisibilityPriority) -> some ToolbarContent {
        ToolbarContentList(toolbarItems: toolbarItems.map { $0.visibilityPriority(priority) })
    }
}

/// Several pieces of toolbar content, one after another. 依序相接的數段工具列內容。
public struct ToolbarContentList: ToolbarContent {
    public var toolbarItems: [ToolbarItem]
}

/// How a spacer takes up room. 間隔佔用空間的方式。
public struct SpacerSizing: Hashable, Sendable {
    @_spi(Backends) public var isFlexible: Bool

    /// Takes all the room there is. 佔用所有剩餘空間。
    public static let flexible = Self(isFlexible: true)
    /// The platform's own gap between groups of toolbar items. 平台自己在工具列項目群組之間的間距。
    public static let fixed = Self(isFlexible: false)
}

/// A gap between toolbar items, of a fixed width or pushing its neighbours apart.
/// 工具列項目之間的間隔，寬度固定，或把兩側的項目推開。
public struct ToolbarSpacer: ToolbarContent {
    var sizing: SpacerSizing
    var placement: ToolbarItem.Placement

    public init(_ sizing: SpacerSizing = .flexible, placement: ToolbarItem.Placement = .automatic) {
        self.sizing = sizing
        self.placement = placement
    }

    public var toolbarItems: [ToolbarItem] {
        [ToolbarItem(spacer: sizing, placement: placement)]
    }
}

/// Builds the content of ``View/toolbar(content:)``. 建構 ``View/toolbar(content:)`` 的內容。
@resultBuilder
public enum ToolbarContentBuilder {
    public static func buildExpression(_ content: some ToolbarContent) -> ToolbarContentList {
        ToolbarContentList(toolbarItems: content.toolbarItems)
    }

    public static func buildBlock(_ parts: ToolbarContentList...) -> ToolbarContentList {
        buildArray(parts)
    }

    public static func buildArray(_ parts: [ToolbarContentList]) -> ToolbarContentList {
        ToolbarContentList(toolbarItems: parts.flatMap(\.toolbarItems))
    }

    public static func buildOptional(_ part: ToolbarContentList?) -> ToolbarContentList {
        part ?? ToolbarContentList(toolbarItems: [])
    }

    public static func buildEither(first part: ToolbarContentList) -> ToolbarContentList { part }
    public static func buildEither(second part: ToolbarContentList) -> ToolbarContentList { part }
    public static func buildLimitedAvailability(_ part: ToolbarContentList) -> ToolbarContentList { part }
}
