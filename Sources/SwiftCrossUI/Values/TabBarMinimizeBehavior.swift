/// When a ``TabView``'s bar shrinks out of the way of scrolling content, as in
/// SwiftUI on iOS 26.
///
/// ``TabView`` 的分頁列何時縮小以讓出空間給捲動內容，與 iOS 26 的 SwiftUI 相同。
public struct TabBarMinimizeBehavior: Hashable, Sendable {
    @_spi(Backends)
    public enum Kind: Sendable {
        case automatic, onScrollDown, onScrollUp, never
    }

    @_spi(Backends) public var kind: Kind

    /// The system decides; an iPhone's bar stays as it is.
    /// 由系統決定;iPhone 的分頁列維持原狀。
    public static let automatic = TabBarMinimizeBehavior(kind: .automatic)
    /// Shrinks when the content scrolls down, and returns when it scrolls up.
    /// 內容向下捲動時縮小，向上捲動時恢復。
    public static let onScrollDown = TabBarMinimizeBehavior(kind: .onScrollDown)
    /// Shrinks when the content scrolls up, and returns when it scrolls down.
    /// 內容向上捲動時縮小，向下捲動時恢復。
    public static let onScrollUp = TabBarMinimizeBehavior(kind: .onScrollUp)
    /// Never shrinks. 永不縮小。
    public static let never = TabBarMinimizeBehavior(kind: .never)
}

extension View {
    /// Sets when the tab bar of the ``TabView``s inside this view minimises.
    ///
    /// As in SwiftUI, this is for the bar along the bottom of an iPhone, from
    /// iOS 26, which is the only bar the system can minimise. A bar along the
    /// top, as on a desktop, does not cover the content and stays.
    ///
    /// 設定此 view 內各 ``TabView`` 的分頁列何時縮小。與 SwiftUI 相同，這是給 iOS 26 起 iPhone 底部的分頁列使用，也是系統唯一能
    /// 縮小的分頁列。位於上方的分頁列(如桌面)不會遮住內容，維持不變。
    ///
    /// - Parameter behavior: When to minimise.
    public func tabBarMinimizeBehavior(_ behavior: TabBarMinimizeBehavior) -> some View {
        environment(\.tabBarMinimizeBehavior, behavior)
    }
}

extension EnvironmentValues {
    /// Set with ``View/tabBarMinimizeBehavior(_:)``.
    @Entry public var tabBarMinimizeBehavior: TabBarMinimizeBehavior = .automatic
}
