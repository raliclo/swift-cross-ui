#if os(macOS)
    import AppKitBackend
    import MetalKit
    import Testing
    @_spi(Backends) import SwiftCrossUI

    @Suite("Metal snapshot readback")
    @MainActor
    struct MetalSnapshotTests {
        @Test(
            "GPU-rendered colours reach the CPU in RGBA order",
            .enabled(if: MTLCreateSystemDefaultDevice() != nil, "需要 Metal 裝置")
        )
        func renderedBackground() throws {
            let backend = AppKitBackend()
            let widget = backend.createMesh3DView()
            let view = try #require(widget as? MTKView)
            view.isPaused = true
            view.drawableSize = CGSize(width: 16, height: 16)
            // EnvironmentValues(backend:) also makes the backend the shared animation
            // driver's. AppKit has a frame clock, so a test that expects none (an animation
            // that ends at once) failed when it ran after this one; put back what was there.
            // EnvironmentValues(backend:) 也會把 backend 交給共用的動畫驅動器。AppKit 有 frame clock,因此預期沒有
            // clock(動畫立即結束)的測試若在此之後執行就會失敗；結束時還原成原本的 backend。
            let previousBackend = AnimationDriver.shared.backend
            defer { AnimationDriver.shared.backend = previousBackend }
            let environment = EnvironmentValues(backend: backend)

            let samples: [(Color, [UInt8])] = [
                (Color(red: 1, green: 0, blue: 0), [255, 0, 0, 255]),
                (Color(red: 0, green: 0, blue: 1), [0, 0, 255, 255]),
            ]
            for (colour, expected) in samples {
                var scene = Mesh3DScene()
                scene.background = colour
                backend.updateMesh3DView(widget, scene: scene, onFrame: { _ in }, environment: environment)
                let snapshot = try #require(backend.snapshotWidget(widget))
                #expect(snapshot.width == 16)
                #expect(snapshot.height == 16)
                let pixel = Array(snapshot.rgbaData.prefix(4))
                #expect(pixel == expected)
            }
        }
    }
#endif
