/// A rectangle whose corners follow the corners of the container around it.
///
/// A concentric corner has the container corner's radius less the distance between the two, so the gap between the
/// shapes is even all the way round. The container is the nearest view with ``View/containerShape(_:)``; without one a
/// concentric corner is square, or has its minimum radius.
///
/// ```swift
/// ConcentricRectangle()
///     .fill(.white)
///     .padding(10)
///     .containerShape(RoundedRectangle(cornerRadius: 30))  // corners of radius 20
/// ```
///
/// 圓角跟隨外圍容器圓角的矩形。同心的角，半徑等於容器的角的半徑減去兩者的距離，因此兩個形狀之間的間隙處處相等。容器是最近一個帶
/// ``View/containerShape(_:)`` 的 view;沒有容器時，同心的角是直角，或採用其最小半徑。
public struct ConcentricRectangle: Sendable {
    var corners: RoundedRectangularShapeCorners
    /// Sets of corners that all take the largest radius among them. 每一組角都採用組內最大的半徑。
    var uniformSets: [[Edge.Corner]] = []

    public init() {
        self.init(corners: .concentric)
    }

    /// - Parameter isUniform: Whether all corners take the largest of the four radii.
    ///   四個角是否都採用四個半徑中最大的那個。
    public init(corners: Edge.Corner.Style, isUniform: Bool = false) {
        self.corners = RoundedRectangularShapeCorners(all: corners)
        uniformSets = isUniform ? [Edge.Corner.allCases] : []
    }

    public init(
        topLeadingCorner: Edge.Corner.Style = .concentric,
        topTrailingCorner: Edge.Corner.Style = .concentric,
        bottomLeadingCorner: Edge.Corner.Style = .concentric,
        bottomTrailingCorner: Edge.Corner.Style = .concentric
    ) {
        corners = RoundedRectangularShapeCorners(
            topLeading: topLeadingCorner,
            topTrailing: topTrailingCorner,
            bottomLeading: bottomLeadingCorner,
            bottomTrailing: bottomTrailingCorner
        )
    }

    public init(
        uniformTopCorners: Edge.Corner.Style = .concentric,
        uniformBottomCorners: Edge.Corner.Style = .concentric
    ) {
        corners = RoundedRectangularShapeCorners(
            topLeading: uniformTopCorners,
            topTrailing: uniformTopCorners,
            bottomLeading: uniformBottomCorners,
            bottomTrailing: uniformBottomCorners
        )
        uniformSets = [[.topLeading, .topTrailing], [.bottomLeading, .bottomTrailing]]
    }

    public init(
        uniformLeadingCorners: Edge.Corner.Style = .concentric,
        uniformTrailingCorners: Edge.Corner.Style = .concentric
    ) {
        corners = RoundedRectangularShapeCorners(
            topLeading: uniformLeadingCorners,
            topTrailing: uniformTrailingCorners,
            bottomLeading: uniformLeadingCorners,
            bottomTrailing: uniformTrailingCorners
        )
        uniformSets = [[.topLeading, .bottomLeading], [.topTrailing, .bottomTrailing]]
    }

    public init(
        uniformTopCorners: Edge.Corner.Style = .concentric,
        bottomLeadingCorner: Edge.Corner.Style = .concentric,
        bottomTrailingCorner: Edge.Corner.Style = .concentric
    ) {
        self.init(uniformTopCorners: uniformTopCorners, uniformBottomCorners: .concentric)
        corners.bottomLeading = bottomLeadingCorner
        corners.bottomTrailing = bottomTrailingCorner
        uniformSets = [[.topLeading, .topTrailing]]
    }

    public init(
        uniformBottomCorners: Edge.Corner.Style = .concentric,
        topLeadingCorner: Edge.Corner.Style = .concentric,
        topTrailingCorner: Edge.Corner.Style = .concentric
    ) {
        self.init(uniformTopCorners: .concentric, uniformBottomCorners: uniformBottomCorners)
        corners.topLeading = topLeadingCorner
        corners.topTrailing = topTrailingCorner
        uniformSets = [[.bottomLeading, .bottomTrailing]]
    }

    public init(
        uniformLeadingCorners: Edge.Corner.Style = .concentric,
        topTrailingCorner: Edge.Corner.Style = .concentric,
        bottomTrailingCorner: Edge.Corner.Style = .concentric
    ) {
        self.init(uniformLeadingCorners: uniformLeadingCorners, uniformTrailingCorners: .concentric)
        corners.topTrailing = topTrailingCorner
        corners.bottomTrailing = bottomTrailingCorner
        uniformSets = [[.topLeading, .bottomLeading]]
    }

    public init(
        uniformTrailingCorners: Edge.Corner.Style = .concentric,
        topLeadingCorner: Edge.Corner.Style = .concentric,
        bottomLeadingCorner: Edge.Corner.Style = .concentric
    ) {
        self.init(uniformLeadingCorners: .concentric, uniformTrailingCorners: uniformTrailingCorners)
        corners.topLeading = topLeadingCorner
        corners.bottomLeading = bottomLeadingCorner
        uniformSets = [[.topTrailing, .bottomTrailing]]
    }

    /// The radius of each corner. 每個角的半徑。
    /// - Parameters:
    ///   - bounds: This rectangle. 此矩形。
    ///   - container: The container's rectangle, in the same coordinates, and its corners.
    ///     容器的矩形(採用相同座標)與它的四個角。
    func radii(
        in bounds: Path.Rect,
        container: (bounds: Path.Rect, corners: RoundedRectangularShapeCorners)?
    ) -> [Edge.Corner: Double] {
        var radii: [Edge.Corner: Double] = [:]
        for corner in Edge.Corner.allCases {
            var containerRadius = 0.0
            var distance = 0.0
            if let container {
                let isLeading = corner == .topLeading || corner == .bottomLeading
                let isTop = corner == .topLeading || corner == .topTrailing
                let x = isLeading ? bounds.x - container.bounds.x : container.bounds.maxX - bounds.maxX
                let y = isTop ? bounds.y - container.bounds.y : container.bounds.maxY - bounds.maxY
                distance = max(x, y, 0)
                containerRadius = container.corners[corner].radius(besideContainerRadius: 0, distance: 0)
            }
            radii[corner] = corners[corner].radius(besideContainerRadius: containerRadius, distance: distance)
        }
        for set in uniformSets {
            let largest = set.compactMap { radii[$0] }.max() ?? 0
            for corner in set {
                radii[corner] = largest
            }
        }
        let limit = max(0, min(bounds.width, bounds.height) / 2)
        return radii.mapValues { min($0, limit) }
    }

    static func path(in bounds: Path.Rect, radii: [Edge.Corner: Double]) -> Path {
        let topLeading = radii[.topLeading] ?? 0
        let topTrailing = radii[.topTrailing] ?? 0
        let bottomLeading = radii[.bottomLeading] ?? 0
        let bottomTrailing = radii[.bottomTrailing] ?? 0
        if Set([topLeading, topTrailing, bottomLeading, bottomTrailing]).count == 1 {
            // The corner curve every other rounded rectangle has. 與其他圓角矩形相同的圓角曲線。
            return RoundedRectangle(cornerRadius: topLeading).path(in: bounds)
        }
        func corner(_ path: Path, center: SIMD2<Double>, radius: Double, from quarter: Double) -> Path {
            guard radius > 0 else { return path }
            return path.addArc(
                center: center,
                radius: radius,
                startAngle: .pi * quarter / 2,
                endAngle: .pi * (quarter == 3 ? 0 : quarter + 1) / 2,
                clockwise: true
            )
        }
        var path = Path()
            .move(to: SIMD2(bounds.x + topLeading, bounds.y))
            .addLine(to: SIMD2(bounds.maxX - topTrailing, bounds.y))
        path = corner(
            path, center: SIMD2(bounds.maxX - topTrailing, bounds.y + topTrailing), radius: topTrailing, from: 3
        )
        .addLine(to: SIMD2(bounds.maxX, bounds.maxY - bottomTrailing))
        path = corner(
            path,
            center: SIMD2(bounds.maxX - bottomTrailing, bounds.maxY - bottomTrailing),
            radius: bottomTrailing,
            from: 0
        )
        .addLine(to: SIMD2(bounds.x + bottomLeading, bounds.maxY))
        path = corner(
            path, center: SIMD2(bounds.x + bottomLeading, bounds.maxY - bottomLeading), radius: bottomLeading, from: 1
        )
        .addLine(to: SIMD2(bounds.x, bounds.y + topLeading))
        return corner(
            path, center: SIMD2(bounds.x + topLeading, bounds.y + topLeading), radius: topLeading, from: 2
        )
    }
}

extension ConcentricRectangle: Shape {
    /// The shape without a container, as a hit region or a mask takes it.
    /// 沒有容器時的形狀，供點擊範圍或遮罩使用。
    public nonisolated func path(in bounds: Path.Rect) -> Path {
        Self.path(in: bounds, radii: radii(in: bounds, container: nil))
    }
}

extension Shape where Self == ConcentricRectangle {
    public static func rect(corners: Edge.Corner.Style, isUniform: Bool = false) -> Self {
        ConcentricRectangle(corners: corners, isUniform: isUniform)
    }
}
