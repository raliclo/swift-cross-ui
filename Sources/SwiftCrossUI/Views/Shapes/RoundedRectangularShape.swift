extension Edge {
    /// A corner of a rectangle. 矩形的一個角。
    public enum Corner: Hashable, CaseIterable, Sendable {
        case topLeading
        case topTrailing
        case bottomLeading
        case bottomTrailing

        /// How a corner is rounded: a fixed radius, or one that shares its center with the container's corner. A number
        /// is a fixed radius. / 角的圓角方式：固定半徑，或與容器的角共用圓心。數字代表固定半徑。
        public struct Style: Hashable, Sendable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral {
            enum Kind: Hashable {
                case fixed(Double)
                case concentric(minimum: Double)
            }

            var kind: Kind

            public static func fixed(_ radius: Double) -> Self {
                Self(kind: .fixed(radius))
            }

            /// Concentric with the container's corner; square where that is too far away.
            /// 與容器的角同心；距離太遠時為直角。
            public static let concentric = Self(kind: .concentric(minimum: 0))

            /// Concentric with the container's corner, with a radius of at least `minimum`.
            /// 與容器的角同心，且半徑不小於 `minimum`。
            public static func concentric(minimum: Self? = nil) -> Self {
                Self(kind: .concentric(minimum: minimum?.radius(besideContainerRadius: 0, distance: 0) ?? 0))
            }

            init(kind: Kind) {
                self.kind = kind
            }

            public init(floatLiteral value: Double) {
                self = .fixed(value)
            }

            public init(integerLiteral value: Int) {
                self = .fixed(Double(value))
            }

            /// - Parameter distance: How far this corner is from the container's, on the axis where it is farther.
            ///   Measured on SwiftUI (macOS 27, ImageRenderer, a container of radius 40): insets of 10 and 20 give a radius
            ///   of 20 either way round, and 45 and 0 give a square corner.
            ///   這個角與容器的角的距離，取較遠的那一軸。在 SwiftUI 上量得(macOS 27、ImageRenderer、容器半徑 40):內縮 10 與 20
            ///   不論哪一軸都得到半徑 20,45 與 0 則得到直角。
            func radius(besideContainerRadius container: Double, distance: Double) -> Double {
                switch kind {
                    case .fixed(let radius): max(0, radius)
                    case .concentric(let minimum): max(minimum, container - distance, 0)
                }
            }
        }
    }
}

/// The corners of a ``RoundedRectangularShape``. ``RoundedRectangularShape`` 的四個角。
public struct RoundedRectangularShapeCorners: Hashable, Sendable {
    public var topLeading: Edge.Corner.Style
    public var topTrailing: Edge.Corner.Style
    public var bottomLeading: Edge.Corner.Style
    public var bottomTrailing: Edge.Corner.Style

    public init(
        topLeading: Edge.Corner.Style = 0,
        topTrailing: Edge.Corner.Style = 0,
        bottomLeading: Edge.Corner.Style = 0,
        bottomTrailing: Edge.Corner.Style = 0
    ) {
        self.topLeading = topLeading
        self.topTrailing = topTrailing
        self.bottomLeading = bottomLeading
        self.bottomTrailing = bottomTrailing
    }

    public init(all style: Edge.Corner.Style) {
        self.init(topLeading: style, topTrailing: style, bottomLeading: style, bottomTrailing: style)
    }

    public subscript(corner: Edge.Corner) -> Edge.Corner.Style {
        switch corner {
            case .topLeading: topLeading
            case .topTrailing: topTrailing
            case .bottomLeading: bottomLeading
            case .bottomTrailing: bottomTrailing
        }
    }
}

/// A rectangle with corners a ``ConcentricRectangle`` inside it can follow; see ``View/containerShape(_:)``.
/// 內部的 ``ConcentricRectangle`` 可以跟隨其圓角的矩形；見 ``View/containerShape(_:)``。
public protocol RoundedRectangularShape: InsettableShape {
    typealias Corners = RoundedRectangularShapeCorners

    /// The corners at a size, or `nil` when they cannot be told without one.
    /// 某個尺寸下的四個角；沒有尺寸就無法得知時為 `nil`。
    nonisolated func corners(in size: ViewSize?) -> Corners?
}

extension Rectangle: RoundedRectangularShape {
    public nonisolated func corners(in size: ViewSize?) -> Corners? {
        Corners()
    }
}

extension RoundedRectangle: RoundedRectangularShape {
    public nonisolated func corners(in size: ViewSize?) -> Corners? {
        let limit = size.map { min($0.width, $0.height) / 2 } ?? .infinity
        return Corners(all: .fixed(min(cornerRadius, limit)))
    }
}

extension Capsule: RoundedRectangularShape {
    public nonisolated func corners(in size: ViewSize?) -> Corners? {
        size.map { Corners(all: .fixed(min($0.width, $0.height) / 2)) }
    }
}

extension Circle: RoundedRectangularShape {
    public nonisolated func corners(in size: ViewSize?) -> Corners? {
        size.map { Corners(all: .fixed(min($0.width, $0.height) / 2)) }
    }
}
