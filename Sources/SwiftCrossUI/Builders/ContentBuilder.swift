/// The builder of closures that make content, under SwiftUI's newer name.
///
/// SwiftUI declares `public typealias ContentBuilder = ViewBuilder` (read from the SDK 27.2 interface), and so does this.
/// SwiftUI's builder also builds toolbar and command content since iOS 27; this ``ViewBuilder`` builds views only, and
/// toolbars, tabs, commands and alert actions keep the builders they have.
///
/// 建構內容的 closure 所用的 builder,採 SwiftUI 較新的名稱。SwiftUI 的宣告就是
/// `public typealias ContentBuilder = ViewBuilder`(讀自 SDK 27.2 的 interface),此處相同。自 iOS 27 起 SwiftUI 的 builder 也能建構
/// 工具列與命令的內容；這裡的 ``ViewBuilder`` 只建構 view,工具列、分頁、命令與 alert 動作沿用各自的 builder。
public typealias ContentBuilder = ViewBuilder
