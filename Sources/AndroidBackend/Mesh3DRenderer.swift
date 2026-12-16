import AndroidBackendShim
import AndroidKit
import Dispatch
import SwiftJava
@_spi(Backends) import SwiftCrossUI

/// The Swift side of `Mesh3DSurfaceCallback.kt`: a `SurfaceHolder.Callback` whose three events
/// go straight to the C renderer.
///
/// `Surface` arrives as a JNI object on the main thread, with that thread's environment, which is
/// exactly what `ANativeWindow_fromSurface` needs; nothing JNI happens on the render thread.
///
/// `Mesh3DSurfaceCallback.kt` 的 Swift 側：一個 `SurfaceHolder.Callback`,三個事件直接交給 C renderer。
/// `Surface` 以 JNI 物件、帶著主執行緒的環境在主執行緒上送達，正是 `ANativeWindow_fromSurface` 所需;
/// 算繪執行緒上不做任何 JNI。
@JavaClass(
    "dev.swiftcrossui.androidbackend.Mesh3DSurfaceCallback",
    implements: AndroidKit.SurfaceHolder.Callback.self
)
class Mesh3DSurfaceCallback: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(renderer: SwiftObject?, environment: JNIEnvironment? = nil)

    @JavaMethod
    func getRenderer() -> SwiftObject?
}

@JavaImplementation("dev.swiftcrossui.androidbackend.Mesh3DSurfaceCallback")
extension Mesh3DSurfaceCallback {
    @JavaMethod
    func swiftSurfaceCreated(_ surface: AndroidKit.Surface?) {
        guard let surface, let renderer = meshRenderer else { return }
        renderer.surfaceCreated(surface)
    }

    @JavaMethod
    func swiftSurfaceChanged(_ width: Int32, _ height: Int32) {
        meshRenderer?.surfaceChanged(width: width, height: height)
    }

    @JavaMethod
    func swiftSurfaceDestroyed() {
        meshRenderer?.surfaceDestroyed()
    }
}

extension Mesh3DSurfaceCallback {
    var meshRenderer: Mesh3DRenderer? {
        getRenderer()?.value() as? Mesh3DRenderer
    }
}

extension AndroidKit.View {
    /// The renderer of a view made by `createMesh3DView`, found through the callback kept as its
    /// tag; nil for every other view.
    /// 由 `createMesh3DView` 建立之 view 的 renderer,經由存為其 tag 的 callback 找到;其他 view 為 nil。
    var mesh3DRenderer: Mesh3DRenderer? {
        getTag()?.as(Mesh3DSurfaceCallback.self)?.meshRenderer
    }
}

/// Where a frame's report goes: kept apart from `Mesh3DRenderer` so the render thread never holds
/// the renderer itself. The renderer's `deinit` joins the render thread before this is released,
/// so the C side's unretained pointer to it is valid for as long as that thread runs.
///
/// 一幀的回報送往何處：與 `Mesh3DRenderer` 分開，讓算繪執行緒永遠不持有 renderer 本身。renderer 的
/// `deinit` 會先 join 算繪執行緒、之後這個物件才被釋放，因此 C 端對它的未保留指標在該執行緒存活期間都有效。
final class Mesh3DFrameSink: @unchecked Sendable {
    @MainActor var onFrame: (@MainActor (Mesh3DFrameInfo) -> Void)?
}

/// One Mesh3DView's renderer: a handle on `scui_mesh3d` (Sources/AndroidBackendShim/mesh3d.c).
///
/// Retained by a `SwiftObject` that `Mesh3DSurfaceCallback` holds, so it lives exactly as long
/// as the view; when Java collects the view, `deinit` stops and joins the render thread (on the
/// finalizer thread, which is why nothing here touches JNI).
///
/// 一個 Mesh3DView 的 renderer:`scui_mesh3d`(Sources/AndroidBackendShim/mesh3d.c)的 handle。由
/// `Mesh3DSurfaceCallback` 持有的 `SwiftObject` 保留，所以與 view 同壽;Java 回收 view 時,`deinit`
/// 停止並 join 算繪執行緒(在 finalizer 執行緒上，因此這裡完全不碰 JNI)。
final class Mesh3DRenderer: @unchecked Sendable {
    private let handle: OpaquePointer?
    let sink: Mesh3DFrameSink

    init() {
        let sink = Mesh3DFrameSink()
        self.sink = sink
        handle = scui_mesh3d_create(
            { context, report in
                // On the render thread: copy, then report on the main thread, as the Kotlin
                // renderer did with mainHandler.post. onFrame's callers read view state.
                // 在算繪執行緒上：先複製，再於主執行緒回報，與 Kotlin renderer 用 mainHandler.post 相同。
                guard let context, let report else { return }
                let target = Unmanaged<Mesh3DFrameSink>.fromOpaque(context).takeUnretainedValue()
                let info = Mesh3DFrameInfo(report.pointee)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { target.onFrame?(info) }
                }
            },
            Unmanaged.passUnretained(sink).toOpaque()
        )
        if handle == nil {
            logger.warning(
                """
                render warning (the app keeps running; this Mesh3DView stays empty): its render \
                thread could not be started. What to change: fewer threads in the process.
                """
            )
        }
    }

    deinit {
        scui_mesh3d_destroy(handle)
    }

    func surfaceCreated(_ surface: AndroidKit.Surface) {
        _ = scui_mesh3d_surface_created(
            handle,
            UnsafeMutableRawPointer(surface.javaEnvironment),
            UnsafeMutableRawPointer(surface.javaThis)
        )
    }

    func surfaceChanged(width: Int32, height: Int32) {
        scui_mesh3d_surface_changed(handle, width, height)
    }

    func surfaceDestroyed() {
        scui_mesh3d_surface_destroyed(handle)
    }

    // swiftlint:disable:next function_parameter_count
    func setGeometry(
        vertices: [Float],
        indices: [Int32],
        modes: [Int32],
        starts: [Int32],
        counts: [Int32],
        pointSizes: [Float],
        flags: [Int32]
    ) {
        vertices.withUnsafeBufferPointer { vertices in
            indices.withUnsafeBufferPointer { indices in
                modes.withUnsafeBufferPointer { modesPointer in
                    starts.withUnsafeBufferPointer { starts in
                        counts.withUnsafeBufferPointer { counts in
                            pointSizes.withUnsafeBufferPointer { pointSizes in
                                flags.withUnsafeBufferPointer { flags in
                                    scui_mesh3d_set_geometry(
                                        handle,
                                        vertices.baseAddress, vertices.count,
                                        indices.baseAddress, indices.count,
                                        modesPointer.baseAddress, starts.baseAddress,
                                        counts.baseAddress, pointSizes.baseAddress,
                                        flags.baseAddress, modes.count
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// Sixteen floats per mesh in each, column-major, already multiplied.
    /// 每個 mesh 各十六個 float,以行為主、已乘好。
    func setMatrices(_ mvps: [Float], _ normals: [Float]) {
        let meshes = min(mvps.count, normals.count) / 16
        mvps.withUnsafeBufferPointer { mvps in
            normals.withUnsafeBufferPointer { normals in
                scui_mesh3d_set_matrices(handle, mvps.baseAddress, normals.baseAddress, meshes)
            }
        }
    }

    func setLight(_ x: Float, _ y: Float, _ z: Float) {
        scui_mesh3d_set_light(handle, x, y, z)
    }

    func setBackground(_ r: Float, _ g: Float, _ b: Float, _ a: Float) {
        scui_mesh3d_set_background(handle, r, g, b, a)
    }

    func setMeasureRenderTime(_ on: Bool) {
        scui_mesh3d_set_measure_render_time(handle, on ? 1 : 0)
    }

    func redraw() {
        scui_mesh3d_request_render(handle)
    }

    /// The pixels of a frame drawn for the purpose, RGBA, top row first.
    ///
    /// **`View.draw(Canvas)` cannot do this and returns a blank box instead of failing.** A
    /// `SurfaceView`'s content lives on a separate surface that the window compositor owns, and
    /// the view itself punches a hole in the layout; a canvas snapshot of it is the hole. So
    /// `AndroidBackend+WidgetSnapshots.swift` asks here first, as AppKitBackend checks for
    /// `Mesh3DMetalView` before `cacheDisplay`. Two seconds at most, as before: a surface not yet
    /// created never draws, and a snapshot that hangs the UI thread is worse than none.
    ///
    /// 為此畫出的一幀的像素,RGBA、第一列在最上。**`View.draw(Canvas)` 做不到，而且回傳空盒子而不是失敗。**
    /// `SurfaceView` 的內容住在視窗合成器持有的獨立 surface 上,view 本身只是版面上的洞;對它做 canvas 快照拿到
    /// 的就是洞。因此 `AndroidBackend+WidgetSnapshots.swift` 先問這裡。最多兩秒，與先前相同。
    func snapshot() -> WidgetSnapshot? {
        var width: Int32 = 0
        var height: Int32 = 0
        guard let pixels = scui_mesh3d_snapshot(handle, 2000, &width, &height) else { return nil }
        defer { scui_mesh3d_free_pixels(pixels) }
        let count = Int(width) * Int(height) * 4
        guard count > 0 else { return nil }
        return WidgetSnapshot(
            width: Int(width),
            height: Int(height),
            rgbaData: Array(UnsafeBufferPointer(start: pixels, count: count))
        )
    }
}

extension Mesh3DFrameInfo {
    fileprivate init(_ report: scui_mesh3d_report) {
        let renderer = withUnsafeBytes(of: report.renderer) { bytes in
            // NUL-terminated: snprintf in mesh3d.c always writes one. / 以 NUL 結尾:mesh3d.c 的 snprintf 一定會寫入。
            String(cString: bytes.assumingMemoryBound(to: CChar.self).baseAddress!)
        }
        self.init(
            renderer: renderer,
            drawableSize: SIMD2(Int(report.drawable_width), Int(report.drawable_height)),
            frameCount: Int(report.frame_count),
            renderMicros: report.render_micros >= 0 ? Int(report.render_micros) : nil
        )
    }
}
