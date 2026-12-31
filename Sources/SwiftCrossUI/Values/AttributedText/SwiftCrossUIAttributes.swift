import Foundation

extension AttributeScopes {
    /// The text attributes ``TextEditor`` shows and edits in an `AttributedString`, with SwiftUI's names and value types.
    ///
    /// Foundation's own attributes are part of the scope, so a link set on the text survives editing. Attributes of any
    /// other scope survive too: the editor replaces only the characters that changed.
    ///
    /// ``TextEditor`` 在 `AttributedString` 中顯示與編輯的文字屬性，名稱與值的型別同 SwiftUI。範圍內也含 Foundation 自己的屬性，
    /// 所以文字上的連結在編輯後仍然保留。其他 scope 的屬性也會保留：編輯器只取代有變動的字元。
    public struct SwiftCrossUIAttributes: AttributeScope {
        /// The font; text without one uses the environment's. / 字型;沒有設定的文字使用環境的字型。
        public let font: FontAttribute
        /// The colour of the characters. / 字元的顏色。
        public let foregroundColor: ForegroundColorAttribute
        /// The colour behind the characters. / 字元背後的顏色。
        public let backgroundColor: BackgroundColorAttribute
        /// The line under the characters. / 字元底下的線。
        public let underlineStyle: UnderlineStyleAttribute
        /// The line through the characters. / 穿過字元的線。
        public let strikethroughStyle: StrikethroughStyleAttribute
        /// Foundation's attributes. / Foundation 的屬性。
        public let foundation: FoundationAttributes

        public enum FontAttribute: AttributedStringKey {
            public typealias Value = Font
            public static let name = "SwiftCrossUI.Font"
        }

        public enum ForegroundColorAttribute: AttributedStringKey {
            public typealias Value = Color
            public static let name = "SwiftCrossUI.ForegroundColor"
        }

        public enum BackgroundColorAttribute: AttributedStringKey {
            public typealias Value = Color
            public static let name = "SwiftCrossUI.BackgroundColor"
        }

        public enum UnderlineStyleAttribute: AttributedStringKey {
            public typealias Value = Text.LineStyle
            public static let name = "SwiftCrossUI.UnderlineStyle"
        }

        public enum StrikethroughStyleAttribute: AttributedStringKey {
            public typealias Value = Text.LineStyle
            public static let name = "SwiftCrossUI.StrikethroughStyle"
        }
    }

    /// The attributes SwiftCrossUI defines. / SwiftCrossUI 定義的屬性。
    public var swiftCrossUI: SwiftCrossUIAttributes.Type { SwiftCrossUIAttributes.self }
}

extension AttributeDynamicLookup {
    public subscript<T: AttributedStringKey>(
        dynamicMember keyPath: KeyPath<AttributeScopes.SwiftCrossUIAttributes, T>
    ) -> T {
        self[T.self]
    }
}

// The attributes as real members, which Swift prefers to the ones it finds through a scope. On Apple platforms a scope of
// SwiftUI, AppKit or UIKit is visible whenever any imported framework depends on it, and then `text.font = .body` was
// SwiftUI's font there, which this framework cannot show, and `text.foregroundColor = .red` did not compile (2026-12-31).
// Those scopes stay reachable by name, as `text.appKit.foregroundColor`.
//
// 把屬性做成真正的成員,Swift 會優先採用它們，而不是經 scope 找到的。在 Apple 平台上，只要任何已匯入的 framework 依賴 SwiftUI、AppKit 或 UIKit,
// 其 scope 就看得見;那時 `text.font = .body` 在那裡是 SwiftUI 的字型，本框架無法顯示，而 `text.foregroundColor = .red` 無法編譯(2026-12-31)。
// 那些 scope 仍可用名稱取得，如 `text.appKit.foregroundColor`。

extension AttributeContainer {
    public var font: Font? {
        get { self[AttributeScopes.SwiftCrossUIAttributes.FontAttribute.self] }
        set { self[AttributeScopes.SwiftCrossUIAttributes.FontAttribute.self] = newValue }
    }
    public var foregroundColor: Color? {
        get { self[AttributeScopes.SwiftCrossUIAttributes.ForegroundColorAttribute.self] }
        set { self[AttributeScopes.SwiftCrossUIAttributes.ForegroundColorAttribute.self] = newValue }
    }
    public var backgroundColor: Color? {
        get { self[AttributeScopes.SwiftCrossUIAttributes.BackgroundColorAttribute.self] }
        set { self[AttributeScopes.SwiftCrossUIAttributes.BackgroundColorAttribute.self] = newValue }
    }
    public var underlineStyle: Text.LineStyle? {
        get { self[AttributeScopes.SwiftCrossUIAttributes.UnderlineStyleAttribute.self] }
        set { self[AttributeScopes.SwiftCrossUIAttributes.UnderlineStyleAttribute.self] = newValue }
    }
    public var strikethroughStyle: Text.LineStyle? {
        get { self[AttributeScopes.SwiftCrossUIAttributes.StrikethroughStyleAttribute.self] }
        set { self[AttributeScopes.SwiftCrossUIAttributes.StrikethroughStyleAttribute.self] = newValue }
    }
}

extension AttributedString {
    public var font: Font? {
        get { self[AttributeScopes.SwiftCrossUIAttributes.FontAttribute.self] }
        set { self[AttributeScopes.SwiftCrossUIAttributes.FontAttribute.self] = newValue }
    }
    public var foregroundColor: Color? {
        get { self[AttributeScopes.SwiftCrossUIAttributes.ForegroundColorAttribute.self] }
        set { self[AttributeScopes.SwiftCrossUIAttributes.ForegroundColorAttribute.self] = newValue }
    }
    public var backgroundColor: Color? {
        get { self[AttributeScopes.SwiftCrossUIAttributes.BackgroundColorAttribute.self] }
        set { self[AttributeScopes.SwiftCrossUIAttributes.BackgroundColorAttribute.self] = newValue }
    }
    public var underlineStyle: Text.LineStyle? {
        get { self[AttributeScopes.SwiftCrossUIAttributes.UnderlineStyleAttribute.self] }
        set { self[AttributeScopes.SwiftCrossUIAttributes.UnderlineStyleAttribute.self] = newValue }
    }
    public var strikethroughStyle: Text.LineStyle? {
        get { self[AttributeScopes.SwiftCrossUIAttributes.StrikethroughStyleAttribute.self] }
        set { self[AttributeScopes.SwiftCrossUIAttributes.StrikethroughStyleAttribute.self] = newValue }
    }
}

extension AttributedSubstring {
    public var font: Font? {
        get { self[AttributeScopes.SwiftCrossUIAttributes.FontAttribute.self] }
        set { self[AttributeScopes.SwiftCrossUIAttributes.FontAttribute.self] = newValue }
    }
    public var foregroundColor: Color? {
        get { self[AttributeScopes.SwiftCrossUIAttributes.ForegroundColorAttribute.self] }
        set { self[AttributeScopes.SwiftCrossUIAttributes.ForegroundColorAttribute.self] = newValue }
    }
    public var backgroundColor: Color? {
        get { self[AttributeScopes.SwiftCrossUIAttributes.BackgroundColorAttribute.self] }
        set { self[AttributeScopes.SwiftCrossUIAttributes.BackgroundColorAttribute.self] = newValue }
    }
    public var underlineStyle: Text.LineStyle? {
        get { self[AttributeScopes.SwiftCrossUIAttributes.UnderlineStyleAttribute.self] }
        set { self[AttributeScopes.SwiftCrossUIAttributes.UnderlineStyleAttribute.self] = newValue }
    }
    public var strikethroughStyle: Text.LineStyle? {
        get { self[AttributeScopes.SwiftCrossUIAttributes.StrikethroughStyleAttribute.self] }
        set { self[AttributeScopes.SwiftCrossUIAttributes.StrikethroughStyleAttribute.self] = newValue }
    }
}

extension DiscontiguousAttributedSubstring {
    public var font: Font? {
        get { self[AttributeScopes.SwiftCrossUIAttributes.FontAttribute.self] }
        set { self[AttributeScopes.SwiftCrossUIAttributes.FontAttribute.self] = newValue }
    }
    public var foregroundColor: Color? {
        get { self[AttributeScopes.SwiftCrossUIAttributes.ForegroundColorAttribute.self] }
        set { self[AttributeScopes.SwiftCrossUIAttributes.ForegroundColorAttribute.self] = newValue }
    }
    public var backgroundColor: Color? {
        get { self[AttributeScopes.SwiftCrossUIAttributes.BackgroundColorAttribute.self] }
        set { self[AttributeScopes.SwiftCrossUIAttributes.BackgroundColorAttribute.self] = newValue }
    }
    public var underlineStyle: Text.LineStyle? {
        get { self[AttributeScopes.SwiftCrossUIAttributes.UnderlineStyleAttribute.self] }
        set { self[AttributeScopes.SwiftCrossUIAttributes.UnderlineStyleAttribute.self] = newValue }
    }
    public var strikethroughStyle: Text.LineStyle? {
        get { self[AttributeScopes.SwiftCrossUIAttributes.StrikethroughStyleAttribute.self] }
        set { self[AttributeScopes.SwiftCrossUIAttributes.StrikethroughStyleAttribute.self] = newValue }
    }
}

extension AttributedString.Runs.Run {
    public var font: Font? { self[AttributeScopes.SwiftCrossUIAttributes.FontAttribute.self] }
    public var foregroundColor: Color? { self[AttributeScopes.SwiftCrossUIAttributes.ForegroundColorAttribute.self] }
    public var backgroundColor: Color? { self[AttributeScopes.SwiftCrossUIAttributes.BackgroundColorAttribute.self] }
    public var underlineStyle: Text.LineStyle? { self[AttributeScopes.SwiftCrossUIAttributes.UnderlineStyleAttribute.self] }
    public var strikethroughStyle: Text.LineStyle? { self[AttributeScopes.SwiftCrossUIAttributes.StrikethroughStyleAttribute.self] }
}

/// `AttributeContainer().font(.body).foregroundColor(.red)`, as Foundation's builder reads.
/// `AttributeContainer().font(.body).foregroundColor(.red)`,寫法同 Foundation 的 builder。
extension AttributeContainer {
    public func font(_ value: Font) -> AttributeContainer {
        var attributes = self
        attributes.font = value
        return attributes
    }
    public func foregroundColor(_ value: Color) -> AttributeContainer {
        var attributes = self
        attributes.foregroundColor = value
        return attributes
    }
    public func backgroundColor(_ value: Color) -> AttributeContainer {
        var attributes = self
        attributes.backgroundColor = value
        return attributes
    }
    public func underlineStyle(_ value: Text.LineStyle) -> AttributeContainer {
        var attributes = self
        attributes.underlineStyle = value
        return attributes
    }
    public func strikethroughStyle(_ value: Text.LineStyle) -> AttributeContainer {
        var attributes = self
        attributes.strikethroughStyle = value
        return attributes
    }
}
