/// A number that grows and shrinks with the text size, for spacing and images beside text. SwiftUI's `ScaledMetric`.
///
/// ```swift
/// @ScaledMetric(relativeTo: .title) var iconSize = 24.0
/// ```
///
/// It is the value it was given at ``DynamicTypeSize/large``. Like ``Environment``, it must not be read before the
/// view's `body`.
///
/// 隨文字大小增減的數值，用於文字旁的間距與圖片，即 SwiftUI 的 `ScaledMetric`。在 ``DynamicTypeSize/large`` 時就是所給的值。與 ``Environment`` 相同，不可在 view 的 `body` 之前讀取。
@propertyWrapper
public struct ScaledMetric<Value: BinaryFloatingPoint>: DynamicProperty {
    private let base: Value
    private let textStyle: Font.TextStyle
    private let scale = Box(1.0)

    public init(wrappedValue: Value, relativeTo textStyle: Font.TextStyle) {
        base = wrappedValue
        self.textStyle = textStyle
    }

    /// Relative to ``Font/TextStyle/body``. / 以 ``Font/TextStyle/body`` 為準。
    public init(wrappedValue: Value) {
        self.init(wrappedValue: wrappedValue, relativeTo: .body)
    }

    public var wrappedValue: Value {
        base * Value(scale.value)
    }

    public func update(with environment: EnvironmentValues, previousValue: ScaledMetric<Value>?) {
        scale.value = environment.textSizeSetting.metricScale(of: textStyle)
    }
}
