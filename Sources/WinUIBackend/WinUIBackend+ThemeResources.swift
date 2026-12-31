import SwiftCrossUI
import UWP
import WinUI

extension WinUIBackend {
    /// A Fluent brush that this backend sets itself, in the window's colour scheme.
    ///
    /// `Application.resources` answers for the application's own theme, the system's. Under a
    /// `preferredColorScheme` that differs it gives the other scheme's colour: measured
    /// 2026-12-31 on a dark system, every key below read the dark value for both schemes, and
    /// no themed dictionary with these keys is reachable from there. So the resource is used
    /// when the themes agree, and Fluent's published value when they do not. The dark values
    /// here equal what was measured.
    ///
    /// 由此 backend 自行設定的 Fluent 筆刷，依視窗的配色取得。
    ///
    /// `Application.resources` 依 app 自己的主題(即系統主題)回答。`preferredColorScheme` 與系統不同時，得到的是另一種配色的
    /// 顏色:2026-12-31 在深色系統上實測，下列每個 key 不論要求哪種配色都讀到深色值，而且從那裡找不到含有這些 key 的主題字典。
    /// 因此兩者一致時使用資源，不一致時使用 Fluent 公布的值。此處的深色值與實測相同。
    enum ThemeBrush: String {
        case sidebarPane = "NavigationViewDefaultPaneBackground"
        case critical = "SystemFillColorCriticalBrush"
        case focusStroke = "FocusStrokeColorOuterBrush"

        fileprivate func colour(for colorScheme: ColorScheme) -> UWP.Color {
            switch (self, colorScheme) {
                // The pane is an acrylic brush; this is its fallback colour.
                // 側欄是 acrylic 筆刷；這是它的 fallback 色。
                case (.sidebarPane, .light): UWP.Color(a: 0xFF, r: 0xF9, g: 0xF9, b: 0xF9)
                case (.sidebarPane, .dark): UWP.Color(a: 0xFF, r: 0x2C, g: 0x2C, b: 0x2C)
                case (.critical, .light): UWP.Color(a: 0xFF, r: 0xC4, g: 0x2B, b: 0x1C)
                case (.critical, .dark): UWP.Color(a: 0xFF, r: 0xFF, g: 0x99, b: 0xA4)
                case (.focusStroke, .light): UWP.Color(a: 0xE4, r: 0, g: 0, b: 0)
                case (.focusStroke, .dark): UWP.Color(a: 0xFF, r: 0xFF, g: 0xFF, b: 0xFF)
            }
        }
    }

    static func themeBrush(_ brush: ThemeBrush, for colorScheme: ColorScheme) -> WinUI.Brush {
        if let application = WinUI.Application.current,
            application.requestedTheme == (colorScheme == .dark ? .dark : .light),
            let themed = application.resources?.lookup(brush.rawValue) as? WinUI.Brush
        {
            return themed
        }
        let solid = SolidColorBrush()
        solid.color = brush.colour(for: colorScheme)
        return solid
    }
}
