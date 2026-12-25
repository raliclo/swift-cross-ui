/// The backend's camera, for the module SwiftCrossUICamera, whose
/// `DevicePermission.camera` has no environment to find it in.
/// backend 的相機，供 SwiftCrossUICamera 模組使用；它的 `DevicePermission.camera` 沒有可以找到它的 environment。
@MainActor
@_spi(Backends) public enum CameraServices {
    public static var backend: (any BackendFeatures.CameraPermissions)?
    public static var backendName = "no backend"

    /// Called by the app at start. app 啟動時呼叫。
    static func install(_ backend: some BaseAppBackend) {
        backendName = "\(type(of: backend))"
        self.backend = backend as? any BackendFeatures.CameraPermissions
    }

    /// What the cameras were asked to do, for tests of "off when nobody looks".
    /// 要求相機做了什麼，供「沒有人看時就關閉」的測試使用。
    public struct Activity: Equatable, Sendable {
        public var started = 0
        public var stopped = 0
        /// Events that a stopped camera still sent. One can be on its way when a
        /// camera is stopped; more means that it was not.
        /// 已停止的相機仍送出的事件。停止時可能有一個正在途中；更多則表示它沒有停止。
        public var eventsAfterStop = 0
    }

    public static var activity = Activity()
}

// A backend has one of three ways to show a camera, and SwiftCrossUICamera takes the first it finds:
// CameraPreviews (Android: the camera draws on the view itself), CameraLayerViews (AppKit, UIKit: a layer made
// by that module, so that no backend links AVFoundation) or CameraFrameViews (WinUI and GTK: pictures through this
// process, from CameraFrameSources or, on macOS, from that module).
// backend 有三種方式之一來顯示相機,SwiftCrossUICamera 採用第一個找到的:CameraPreviews(Android:相機直接畫在 view 上)、CameraLayerViews(AppKit、UIKit:由該模組
// 建立的 layer,所以沒有 backend 會連結 AVFoundation),或 CameraFrameViews(WinUI 與 GTK:畫面經過此行程，來自 CameraFrameSources,在 macOS 上則來自該模組)。
extension BackendFeatures {
    /// Whether the app may use the camera. AndroidBackend, WinUIBackend and
    /// GtkBackend (Windows, Linux) implement it; on Apple's systems the module
    /// SwiftCrossUICamera asks AVFoundation itself, whatever the backend.
    /// app 可否使用相機。AndroidBackend、WinUIBackend 與 GtkBackend(Windows、Linux)實作它；在 Apple 的系統上，不論 backend 為何，都由
    /// SwiftCrossUICamera 模組自己詢問 AVFoundation。
    @MainActor
    public protocol CameraPermissions {
        /// Without asking the user. 不詢問使用者。
        func cameraPermissionStatus(completion: @escaping @MainActor (DevicePermissionStatus) -> Void)
        func requestCameraPermission(completion: @escaping @MainActor (DevicePermissionStatus) -> Void)
    }

    /// A camera whose pictures pass through this process: WinUIBackend and
    /// GtkBackend (Windows, Linux).
    /// 畫面會經過此行程的相機:WinUIBackend 與 GtkBackend(Windows、Linux)。
    @MainActor
    public protocol CameraFrameSources {
        /// Starts the camera and returns what stops it. It does not ask the user
        /// for permission, but fails with `.notAuthorized`. `handler` is called on
        /// the main actor.
        /// 啟動相機，回傳用來停止它的 closure。不會向使用者要求權限，而是以 `.notAuthorized` 失敗。`handler` 在 main actor 上呼叫。
        func startCamera(
            _ request: CameraRequest, handler: @escaping @MainActor (CameraEvent) -> Void
        ) -> @MainActor () -> Void
    }

    /// A view that shows one ``CameraFrame`` after another: WinUIBackend and
    /// GtkBackend, on every OS.
    /// 逐張顯示 ``CameraFrame`` 的 view:WinUIBackend 與 GtkBackend,在每個 OS 上。
    @MainActor
    public protocol CameraFrameViews: Core {
        func createCameraFrameView() -> Widget
        func setCameraContentMode(of view: Widget, to contentMode: ContentMode)
        func showCameraFrame(_ frame: CameraFrame, in view: Widget)
    }

    /// A view that shows one `CALayer`, which fills it: AppKitBackend and
    /// UIKitBackend.
    /// 顯示一個填滿它的 `CALayer` 的 view:AppKitBackend 與 UIKitBackend。
    @MainActor
    public protocol CameraLayerViews: Core {
        func createCameraLayerView() -> Widget
        /// `nil` takes it away. `nil` 會移除它。
        func setCameraLayer(_ layer: AnyObject?, of view: Widget)
    }

    /// A view that the camera draws on itself: AndroidBackend.
    /// 相機自己畫在上面的 view:AndroidBackend。
    @MainActor
    public protocol CameraPreviews: Core {
        func createCameraPreview() -> Widget
        func setCameraContentMode(ofPreview view: Widget, to contentMode: ContentMode)
        /// As `startCamera(_:handler:)`, without frames.
        /// 與 `startCamera(_:handler:)` 相同，但不送出畫面。
        func startCameraPreview(
            in view: Widget, _ request: CameraRequest,
            handler: @escaping @MainActor (CameraEvent) -> Void
        ) -> @MainActor () -> Void
    }

    /// The system's own camera app takes the photo: AndroidBackend. Elsewhere
    /// SwiftCrossUICamera shows `UIImagePickerController` (iOS) or a sheet of its
    /// own with a preview (macOS, Windows, Linux).
    /// 由系統自己的相機 app 拍照:AndroidBackend。在其他地方,SwiftCrossUICamera 顯示 `UIImagePickerController`(iOS),或自己帶有預覽的 sheet(macOS、
    /// Windows、Linux)。
    @MainActor
    public protocol MediaCaptures: Core {
        /// Returns what closes the camera app. `onFinished` is called once; `nil`
        /// when the user took nothing.
        /// 回傳用來關閉相機 app 的 closure。`onFinished` 呼叫一次；使用者沒有拍照時為 `nil`。
        func captureMedia(
            window: Window?,
            onFinished: @escaping @MainActor (Result<CapturedMedia?, CameraError>) -> Void
        ) -> @MainActor () -> Void
    }
}
