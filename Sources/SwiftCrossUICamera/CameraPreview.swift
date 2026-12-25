@_spi(Backends) import SwiftCrossUI

/// Which camera a ``CameraPreview`` shows, and how.
/// ``CameraPreview`` 顯示哪一個相機，以及如何顯示。
public struct CameraSession: Hashable, Sendable {
    /// The side wanted. A device with no camera there shows the one it has.
    /// 所要的那一面。那裡沒有相機的裝置會顯示它有的那一個。
    public var position: CameraPosition
    /// `nil`, as phones do it: the front camera is a mirror and the others are
    /// not. Only the preview is ever mirrored, never a photo.
    /// `nil` 與手機的做法相同：前相機如同鏡子，其他則否。只有預覽會鏡像，照片永遠不會。
    public var isMirrored: Bool?

    public init(position: CameraPosition = .back, isMirrored: Bool? = nil) {
        self.position = position
        self.isMirrored = isMirrored
    }
}

/// How far a ``CameraPreview`` is. ``CameraPreview`` 進行到哪裡。
public enum CameraPhase: Equatable, Sendable {
    case starting
    case running(CameraInfo)
    /// The preview stays empty; it starts again when its session changes or it
    /// comes back to the screen.
    /// 預覽保持空白；session 改變或再次出現在畫面上時會重新啟動。
    case failed(CameraError)
}

/// What the camera sees, live.
///
/// ```swift
/// import SwiftCrossUICamera
///
/// if isAllowed {
///     CameraPreview(session: CameraSession(position: .front)) { phase in
///         if case .failed(let error) = phase { message = "\(error)" }
///     }
///     .frame(width: 480, height: 270)
/// } else {
///     Button("Use the camera") {
///         Task { isAllowed = await DevicePermission.camera.request() == .authorized }
///     }
/// }
/// ```
///
/// The camera is on while the view is on the screen, and off when it goes away.
/// A phone's system also closes it while the app is in the background. The view
/// does not ask for permission; without it the phase is
/// `.failed(.notAuthorized)`, and on a device without a camera
/// `.failed(.unavailable)`.
///
/// | OS | Camera |
/// | --- | --- |
/// | iOS, macOS (AppKit) | `AVCaptureSession` and its preview layer |
/// | macOS (GTK) | `AVCaptureSession`, its pictures drawn by GTK |
/// | Android | `ACameraManager` (NDK) on a `TextureView` |
/// | Windows (WinUI and GTK) | Media Foundation's source reader |
/// | Linux (GTK) | GStreamer over PipeWire or V4L2; in a sandbox the portal `Camera` |
///
/// 相機所見的即時畫面。view 在畫面上時相機開啟，消失時關閉。手機的系統在 app 進入背景時也會關閉它。這個 view 不會要求權限；沒有權限時階段為 `.failed(.notAuthorized)`,在沒有相機的
/// 裝置上為 `.failed(.unavailable)`。各系統所用的相機見上表。
public struct CameraPreview: View {
    private let session: CameraSession
    private let contentMode: ContentMode
    private let onPhaseChange: (@MainActor (CameraPhase) -> Void)?
    @State private var camera = RunningCamera()

    /// - Parameters:
    ///   - contentMode: `.fit` shows the whole picture, `.fill` covers the view
    ///     and cuts off what is too much.
    ///
    /// `contentMode`:`.fit` 顯示整個畫面，`.fill` 填滿 view 並裁掉多餘的部分。
    public init(
        session: CameraSession = CameraSession(),
        contentMode: ContentMode = .fit,
        onPhaseChange: (@MainActor (CameraPhase) -> Void)? = nil
    ) {
        self.session = session
        self.contentMode = contentMode
        self.onPhaseChange = onPhaseChange
    }

    public var body: some View {
        CameraPicture(camera: camera, contentMode: contentMode)
            .task(id: session) {
                onPhaseChange?(.starting)
                await camera.run(session) { onPhaseChange?($0) }
            }
    }
}

/// The widget alone, of a camera started elsewhere. 只有 widget;相機由別處啟動。
struct CameraPicture: View {
    var camera: RunningCamera
    var contentMode: ContentMode

    var body: some View {
        BackendWidget(idealSize: SIMD2(320, 240)) { backend in
            camera.makeWidget(backend)
        } update: { widget, _ in
            camera.update(widget, contentMode)
        }
    }
}
