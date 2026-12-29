/// The configuration of a Liquid Glass effect, as SwiftUI's `Glass`; see
/// ``View/glassEffect(_:in:)``.
///
/// Liquid Glass 效果的設定，即 SwiftUI 的 `Glass`;見 ``View/glassEffect(_:in:)``。
public struct Glass: Equatable, Sendable {
    enum Variant: Hashable, Sendable {
        case regular, clear, identity
    }

    var variant: Variant
    var tintColor: Color?
    var isInteractive = false
    /// Set by the glass button styles, whose button takes the press before the glass can
    /// see it. / 由玻璃按鈕樣式設定：按下的事件由按鈕先取走，玻璃看不到。
    var isPressed = false

    /// Glass that keeps what is on it legible: blurred, with a fill of its own.
    /// 讓其上內容保持可讀的玻璃：帶模糊與自身的填色。
    public static var regular: Glass { Glass(variant: .regular) }
    /// Glass that lets more of the backdrop through. / 透出更多背景的玻璃。
    public static var clear: Glass { Glass(variant: .clear) }
    /// No glass: the content is left as it is. / 沒有玻璃：內容維持原樣。
    public static var identity: Glass { Glass(variant: .identity) }

    /// The same glass tinted with a colour, or with none for `nil`.
    /// 以某個顏色染色的同一種玻璃；`nil` 則不染色。
    public func tint(_ color: Color?) -> Glass {
        var glass = self
        glass.tintColor = color
        return glass
    }

    /// The same glass, answering presses with a visible response or not.
    /// 同一種玻璃，並設定是否對按壓做出可見的反應。
    public func interactive(_ isEnabled: Bool = true) -> Glass {
        var glass = self
        glass.isInteractive = isEnabled
        return glass
    }

    func pressed(_ isPressed: Bool) -> Glass {
        var glass = self
        glass.isPressed = isPressed
        return glass
    }
}
