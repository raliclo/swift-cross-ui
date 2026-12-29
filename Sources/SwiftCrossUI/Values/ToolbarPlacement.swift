/// A bar that ``View/toolbarVisibility(_:for:)`` shows or hides.
///
/// Not the place of an item in a toolbar, which is ``ToolbarItem/Placement``. SwiftUI's `.tabBar` is not here yet.
/// ``View/toolbarVisibility(_:for:)`` 所顯示或隱藏的列。不是項目在工具列中的位置，那是 ``ToolbarItem/Placement``。
/// SwiftUI 的 `.tabBar` 尚未提供。
public struct ToolbarPlacement: Hashable, Sendable {
    enum Bar: Hashable {
        case top
        case bottom
        case status
    }

    var bar: Bar

    /// The toolbar at the top. 頂端的工具列。
    public static let automatic = Self(bar: .top)
    /// The toolbar at the top, by its name on phones: with it goes the title that ``View/navigationTitle(_:)`` puts there.
    /// 頂端的工具列在手機上的名稱:``View/navigationTitle(_:)`` 放在那裡的標題會一起隱藏。
    public static let navigationBar = Self(bar: .top)
    /// The toolbar at the top, by its name on the desktop. The window keeps its title bar, which holds its close button.
    /// 頂端的工具列在桌面上的名稱。視窗保留標題列，關閉按鈕就在那裡。
    public static let windowToolbar = Self(bar: .top)
    /// The bar of the items placed at ``ToolbarItem/Placement/bottomBar``.
    /// 放在 ``ToolbarItem/Placement/bottomBar`` 的項目所在的列。
    public static let bottomBar = Self(bar: .bottom)
    /// The system's status bar, where an app's window has one: iOS and Android.
    /// 系統狀態列，在 app 視窗有這條列的平台上:iOS 與 Android。
    public static let statusBar = Self(bar: .status)
}

extension PreferenceValues {
    /// The toolbar items whose bar is not hidden. 所在的列沒有被隱藏的工具列項目。
    var visibleToolbarItems: [ToolbarItem] {
        toolbarItems.filter { !hides($0.placement == .bottomBar ? .bottomBar : .automatic) }
    }

    func hides(_ bar: ToolbarPlacement) -> Bool {
        toolbarVisibility[bar] == .hidden
    }
}
