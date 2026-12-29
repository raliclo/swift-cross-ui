import DummyBackend
import Testing

@testable @_spi(Backends) import SwiftCrossUI

/// The corner rule was measured on SwiftUI (macOS 27); see `Edge.Corner.Style`.
/// 圓角的規則是在 SwiftUI(macOS 27)上量得的；見 `Edge.Corner.Style`。
@MainActor
struct ConcentricRectangleTests {
    /// The radii of `shape` inset in a 300 x 200 container of radius 40.
    /// `shape` 內縮於 300 x 200、半徑 40 的容器時的各個半徑。
    func radii(
        _ shape: ConcentricRectangle,
        leading: Double = 0,
        top: Double = 0,
        trailing: Double = 0,
        bottom: Double = 0
    ) -> [Double] {
        let bounds = Path.Rect(x: 0, y: 0, width: 300 - leading - trailing, height: 200 - top - bottom)
        let radii = shape.radii(
            in: bounds,
            container: (
                Path.Rect(x: -leading, y: -top, width: 300, height: 200),
                RoundedRectangularShapeCorners(all: 40)
            )
        )
        return Edge.Corner.allCases.map { radii[$0] ?? -1 }
    }

    @Test("A corner loses the farther of its two distances from the container's", arguments: [
        (0.0, 0.0, 40.0), (10, 10, 30), (10, 20, 20), (20, 10, 20), (5, 30, 10), (45, 0, 0), (60, 60, 0),
    ])
    func concentric(leading: Double, top: Double, radius: Double) {
        #expect(radii(ConcentricRectangle(), leading: leading, top: top)[0] == radius)
    }

    @Test("Each corner has its own radius; a uniform set takes the largest")
    func uniform() {
        #expect(radii(ConcentricRectangle(), leading: 10) == [30, 40, 30, 40])
        #expect(radii(ConcentricRectangle(corners: .concentric, isUniform: true), leading: 10) == [40, 40, 40, 40])
        let ends = ConcentricRectangle(uniformTopCorners: .concentric, uniformBottomCorners: 5)
        #expect(radii(ends, leading: 10) == [40, 40, 5, 5])
    }

    @Test("A minimum holds where the container is too far; without a container corners are square")
    func minimum() {
        let shape = ConcentricRectangle(corners: .concentric(minimum: 12))
        #expect(radii(shape, leading: 10, top: 10)[0] == 30)
        #expect(radii(shape, leading: 60, top: 60)[0] == 12)
        let bounds = Path.Rect(x: 0, y: 0, width: 100, height: 100)
        #expect(ConcentricRectangle().radii(in: bounds, container: nil).values.allSatisfy { $0 == 0 })
        #expect(ConcentricRectangle(corners: 80).radii(in: bounds, container: nil).values.allSatisfy { $0 == 50 })
    }

    @Test("The shapes a container can have tell their corners")
    func containers() {
        let size = ViewSize(100, 60)
        #expect(RoundedRectangle(cornerRadius: 20).corners(in: size) == RoundedRectangularShapeCorners(all: 20))
        #expect(RoundedRectangle(cornerRadius: 50).corners(in: size) == RoundedRectangularShapeCorners(all: 30))
        #expect(Capsule().corners(in: size) == RoundedRectangularShapeCorners(all: 30))
        #expect(Capsule().corners(in: nil) == nil)
        #expect(Rectangle().corners(in: nil) == RoundedRectangularShapeCorners(all: 0))
    }
}
