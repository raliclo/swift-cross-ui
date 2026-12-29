extension View {
    /// Sets the text size within this view, whatever the user's setting is. SwiftUI's `dynamicTypeSize(_:)`.
    ///
    /// Text in a text style, such as ``Font/body``, follows it; ``Font/system(size:weight:design:)`` does not. macOS's
    /// SwiftUI ignores the modifier; here it works on every backend.
    ///
    /// 設定此 view 之內的文字大小，不論使用者的設定為何，即 SwiftUI 的 `dynamicTypeSize(_:)`。使用文字樣式(例如 ``Font/body``)的文字會跟隨，``Font/system(size:weight:design:)`` 則不會。
    /// macOS 的 SwiftUI 會忽略這個 modifier;在這裡它於每個 backend 都有效。
    public func dynamicTypeSize(_ size: DynamicTypeSize) -> some View {
        environment(\.dynamicTypeSize, size)
    }

    /// Keeps the text size within this view in `range`, such as `...DynamicTypeSize.xxxLarge`. A size in the range is
    /// left as it is. / 讓此 view 之內的文字大小保持在 `range` 內，例如 `...DynamicTypeSize.xxxLarge`。已在範圍內的大小不變。
    public func dynamicTypeSize<T: RangeExpression>(
        _ range: T
    ) -> some View where T.Bound == DynamicTypeSize {
        let allowed = DynamicTypeSize.allCases.filter { range.contains($0) }
        return EnvironmentModifier(self) { environment in
            guard let smallest = allowed.first, let largest = allowed.last else { return environment }
            let current = environment.dynamicTypeSize
            if current < smallest { return environment.with(\.dynamicTypeSize, smallest) }
            if current > largest { return environment.with(\.dynamicTypeSize, largest) }
            return environment
        }
    }
}

extension EnvironmentValues {
    /// The user's text size, or the one ``View/dynamicTypeSize(_:)`` gave. Android, Windows and GNOME have a factor
    /// and not steps; this is then the nearest step.
    /// 使用者的文字大小，或 ``View/dynamicTypeSize(_:)`` 所給的。Android、Windows 與 GNOME 給的是倍率而不是級數，此時為最接近的一級。
    public var dynamicTypeSize: DynamicTypeSize {
        get { textSizeSetting.dynamicTypeSize }
        set { textSizeSetting = TextSizeSetting(newValue) }
    }

    /// What ``dynamicTypeSize`` is made of. Set by backends with ``followingTextSize(of:)``.
    /// ``dynamicTypeSize`` 的來源。由 backend 以 ``followingTextSize(of:)`` 設定。
    @Entry var textSizeSetting = TextSizeSetting.standard
}
