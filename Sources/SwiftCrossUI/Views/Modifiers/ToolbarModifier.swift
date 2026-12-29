extension View {
    /// Puts `items` in the toolbar of the window this view is in.
    ///
    /// The items travel up as a preference and the window applies them, which
    /// is how ``View/navigationTitle(_:)`` reaches the window too. Two views
    /// each contributing an item both get one: unlike a title, a toolbar is the
    /// sum of what the content asked for.
    ///
    /// 把 `items` 放進本 view 所在視窗的工具列。
    ///
    /// 這些項目以 preference 的形式向上傳遞,再由視窗套用——``View/navigationTitle(_:)`` 抵達視窗的
    /// 方式也是如此。兩個各自貢獻一個項目的 view 會各得到一個:與標題不同,工具列是「內容所要求
    /// 之物的總和」。
    public func toolbar(_ items: [ToolbarItem]) -> some View {
        PreferenceModifier(self) { preferences, _ in
            // Added to what the content inside asked for, which setting the key would drop.
            // 加在內層內容所要求的項目之後；直接設定該 key 會把它們丟掉。
            var preferences = preferences
            preferences.toolbarItems += items
            return preferences
        }
    }

    /// The single-item spelling, for the common case.
    /// 單一項目的寫法,供最常見的情況使用。
    public func toolbar(_ item: ToolbarItem) -> some View {
        toolbar([item])
    }

    /// Puts items and spacers in the toolbar of the window this view is in.
    ///
    /// ```swift
    /// .toolbar {
    ///     ToolbarItem("Share", systemImage: "share") { share() }
    ///         .visibilityPriority(.high)
    ///     ToolbarItem("Compose", placement: .bottomBar) { compose() }
    ///     ToolbarSpacer(placement: .bottomBar)
    ///     ToolbarItem("Filter", placement: .bottomBar) { filter() }
    /// }
    /// ```
    ///
    /// 把項目與間隔放進本 view 所在視窗的工具列。
    public func toolbar(@ToolbarContentBuilder content: () -> some ToolbarContent) -> some View {
        toolbar(content().toolbarItems)
    }

    /// Shows or hides bars of the window this view is in; the one at the top when none is named. The outermost view that
    /// names a bar decides.
    /// 顯示或隱藏本 view 所在視窗的列；沒有指名時為頂端那一條。由指名該列的最外層 view 決定。
    public func toolbarVisibility(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View {
        PreferenceModifier(self) { preferences, _ in
            var preferences = preferences
            for bar in bars.isEmpty ? [.automatic] : bars {
                preferences.toolbarVisibility[bar] = visibility
            }
            return preferences
        }
    }
}
