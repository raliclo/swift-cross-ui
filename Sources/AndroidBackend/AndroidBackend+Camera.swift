import AndroidBackendShim
import AndroidGraphics
import AndroidKit
import AndroidView
import Foundation
import SwiftJava
@_spi(Backends) import SwiftCrossUI

// The camera preview on Android: the NDK's ACameraManager (AndroidBackendShim/camera.c) draws into the surface
// of a TextureView. A TextureView and not a SurfaceView, because its matrix fits, crops, turns and mirrors the
// picture inside the view, and its pixels can be read back.
//
// The picture arrives upright for the device's natural orientation, a front camera's mirrored, and stretched to
// the view; `AndroidCameraView.layOut` does the rest. Android takes the camera from an app in the background, so
// it is closed in onStop and opened again in onStart.
//
// A CameraPreview needs CAMERA in the app's manifest; without it Android refuses without asking.
//
// Android 上的相機預覽:NDK 的 ACameraManager(AndroidBackendShim/camera.c)畫進 TextureView 的 surface。用 TextureView 而不是 SurfaceView,因為它的矩陣能在 view 裡
// 縮放、裁切、旋轉與鏡像畫面，而且像素可以讀回。畫面抵達時相對於裝置的自然方向是正立的，前相機則已鏡像，並被拉伸到整個 view;其餘由 `AndroidCameraView.layOut` 處理。
// Android 會從背景中的 app 收回相機，所以在 onStop 關閉、在 onStart 重新開啟。CameraPreview 需要 app 的 manifest 宣告 CAMERA;沒有宣告時 Android 會不詢問就拒絕。
extension AndroidBackend: BackendFeatures.CameraPermissions {
    private static let permission = "android.permission.CAMERA"
    private static let permissionPreferences = "scui-permissions"

    nonisolated static func report(_ call: String, _ answer: String) -> DeviceServiceReport {
        DeviceServiceReport(service: "ACameraManager", call: call, answer: answer)
    }

    /// Android says "granted" or "not granted"; whether it was ever asked is remembered here.
    /// Android 只說「已授予」或「未授予」;是否問過由這裡記住。
    static func cameraPermission() -> DevicePermissionStatus {
        if activity.checkSelfPermission(permission) == 0 { return .authorized }
        let asked =
            activity.getSharedPreferences(permissionPreferences, 0)?.getBoolean("asked-camera", false)
            ?? false
        return asked ? .denied : .notDetermined
    }

    public func cameraPermissionStatus(completion: @escaping @MainActor (DevicePermissionStatus) -> Void) {
        completion(Self.cameraPermission())
    }

    public func requestCameraPermission(completion: @escaping @MainActor (DevicePermissionStatus) -> Void) {
        guard Self.cameraPermission() != .authorized,
            let array = [Self.permission].getJNIValue(in: Self.env)
        else { return completion(Self.cameraPermission()) }
        if let editor = Self.activity.getSharedPreferences(Self.permissionPreferences, 0)?.edit() {
            _ = editor.putBoolean("asked-camera", true)
            editor.apply()
        }
        let launched = SwiftActivityResults.launch(
            from: Self.activity, .requestPermissions,
            input: JavaObject(javaThis: array, environment: Self.env), environment: Self.env
        ) { _ in
            // checkSelfPermission is the answer; the result map says the same.
            // checkSelfPermission 就是答案；結果 map 說的是同一件事。
            MainActor.assumeIsolated { completion(Self.cameraPermission()) }
        }
        if !launched {
            log("camera: REQUEST_PERMISSIONS has no launcher; nothing was asked")
            completion(Self.cameraPermission())
        }
    }
}

extension AndroidBackend: BackendFeatures.CameraPreviews {
    public func createCameraPreview() -> Widget {
        let view = AndroidView.TextureView(Self.activity, environment: Self.env)
        // What the picture does not cover shows what is behind. / 畫面沒有蓋到的部分露出後方的內容。
        view.setOpaque(false)
        let camera = AndroidCameraView(view)
        let callback = SwiftCallback(environment: Self.env) { event, arguments in
            // From the main thread, like every callback of a view. / 與 view 的每個 callback 相同，來自主執行緒。
            nonisolated(unsafe) let first = arguments.first ?? nil
            MainActor.assumeIsolated {
                switch event {
                    case .surfaceTextureAvailable:
                        camera.texture = first?.as(AndroidGraphics.SurfaceTexture.self)
                        camera.open()
                    case .surfaceTextureSizeChanged: camera.layOut()
                    case .surfaceTextureDestroyed:
                        camera.close()
                        camera.texture = nil
                    case .surfaceTextureUpdated: camera.updated()
                    default: break
                }
            }
            return nil
        }
        view.setSurfaceTextureListener(callback.as(AndroidView.TextureView.SurfaceTextureListener.self))
        view.setTag(SwiftObject(camera, environment: Self.env).as(JavaObject.self))
        return view.as(AndroidKit.View.self)!
    }

    public func setCameraContentMode(ofPreview view: Widget, to contentMode: ContentMode) {
        guard let camera = view.cameraView else { return }
        camera.contentMode = contentMode
        camera.layOut()
    }

    public func startCameraPreview(
        in view: Widget, _ request: CameraRequest,
        handler: @escaping @MainActor (CameraEvent) -> Void
    ) -> @MainActor () -> Void {
        guard let camera = view.cameraView else { return {} }
        let position =
            switch request.position {
                case .back: ANDROID_CAMERA_BACK
                case .front: ANDROID_CAMERA_FRONT
                case .unspecified: ANDROID_CAMERA_ANYWHERE
            }
        var facts = android_camera_facts()
        let answer = AndroidCameraAnswer()
        let found = android_camera_find(
            Int32(position), &facts,
            { context, status, call, text in
                guard let context else { return }
                Unmanaged<AndroidCameraAnswer>.fromOpaque(context).takeUnretainedValue()
                    .set(status, call, text)
            }, Unmanaged.passUnretained(answer).toOpaque())
        guard found == 0 else {
            handler(.failed(answer.error))
            return {}
        }
        let permission = Self.cameraPermission()
        guard permission == .authorized else {
            handler(
                .failed(.notAuthorized(permission, Self.report("checkSelfPermission(CAMERA)", "-1"))))
            return {}
        }
        camera.start(facts, isMirrored: request.isMirrored, handler: handler)
        CameraActivityListener.add(camera)
        return {
            CameraActivityListener.remove(camera)
            camera.stop()
        }
    }
}

/// One answer of the C side, kept until it is read. C 那一側的一個回答，保留到讀取為止。
final class AndroidCameraAnswer: @unchecked Sendable {
    private var status: Int32 = 0
    private var report = AndroidBackend.report("", "")

    func set(_ status: Int32, _ call: UnsafePointer<CChar>?, _ answer: UnsafePointer<CChar>?) {
        self.status = status
        report = AndroidBackend.report(
            call.map { String(cString: $0) } ?? "", answer.map { String(cString: $0) } ?? "")
    }

    var error: CameraError { Self.error(status, report) }

    static func error(_ status: Int32, _ report: DeviceServiceReport) -> CameraError {
        switch Int(status) {
            case ANDROID_CAMERA_UNAVAILABLE: .unavailable(report)
            case ANDROID_CAMERA_DENIED: .notAuthorized(.denied, report)
            default: .failed(report)
        }
    }
}

extension AndroidKit.View {
    /// The camera of a view made by `createCameraPreview`; nil for every other view.
    /// 由 `createCameraPreview` 建立之 view 的相機；其他 view 為 nil。
    var cameraView: AndroidCameraView? {
        getTag()?.as(SwiftObject.self)?.value() as? AndroidCameraView
    }
}

/// The state behind one preview's TextureView. 一個預覽的 TextureView 背後的狀態。
final class AndroidCameraView: @unchecked Sendable {
    private let weakView: JavaWeakReference
    private var view: AndroidView.TextureView? { weakView.get()?.as(AndroidView.TextureView.self) }
    @MainActor var texture: AndroidGraphics.SurfaceTexture?
    @MainActor var contentMode = ContentMode.fit
    @MainActor private var facts: android_camera_facts?
    @MainActor private var isMirrored: Bool?
    @MainActor private var handler: (@MainActor (CameraEvent) -> Void)?
    @MainActor private var camera: OpaquePointer?
    @MainActor private var hasPicture = false
    /// Counts the openings: an event of an earlier one may be on its way to the main queue.
    /// 計算開啟次數：較早一次的事件可能正在前往 main queue 的途中。
    @MainActor private var opening = 0

    @MainActor
    init(_ view: AndroidView.TextureView) {
        weakView = JavaWeakReference(view, environment: AndroidBackend.env)
    }

    @MainActor
    func start(
        _ facts: android_camera_facts, isMirrored: Bool?,
        handler: @escaping @MainActor (CameraEvent) -> Void
    ) {
        self.facts = facts
        self.isMirrored = isMirrored
        self.handler = handler
        open()
    }

    @MainActor
    func stop() {
        handler = nil
        close()
        facts = nil
    }

    /// Once there are both a camera wanted and a surface to draw on. 當「要顯示的相機」與「可以畫的 surface」都具備時。
    @MainActor
    func open() {
        guard camera == nil, handler != nil, let texture, var facts else { return }
        opening += 1
        hasPicture = false
        texture.setDefaultBufferSize(facts.width, facts.height)
        layOut()
        let surface = AndroidView.Surface(texture, environment: AndroidBackend.env)
        let context = Unmanaged.passRetained(Opening(self, opening))
        self.context = context
        camera = withUnsafeBytes(of: &facts.id) { id in
            android_camera_open(
                id.assumingMemoryBound(to: CChar.self).baseAddress,
                UnsafeMutableRawPointer(surface.javaEnvironment),
                UnsafeMutableRawPointer(surface.javaThis),
                // @Sendable: from the camera's own thread. / 來自相機自己的執行緒。
                { @Sendable context, status, call, answer in
                    guard let context, status < 0 else { return }  // a picture says "running" / 由畫面說明「執行中」
                    let opening = Unmanaged<Opening>.fromOpaque(context).takeUnretainedValue()
                    let error = AndroidCameraAnswer()
                    error.set(status, call, answer)
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated { opening.view.failed(error.error, in: opening.number) }
                    }
                }, context.toOpaque())
        }
        surface.release()  // the window has its own reference / window 有自己的參照
    }

    @MainActor private var context: Unmanaged<Opening>?

    private final class Opening: Sendable {
        let view: AndroidCameraView
        let number: Int
        init(_ view: AndroidCameraView, _ number: Int) {
            self.view = view
            self.number = number
        }
    }

    @MainActor
    func close() {
        guard let camera else { return }
        self.camera = nil
        opening += 1
        android_camera_close(camera)
        context?.release()
        context = nil
    }

    @MainActor
    private func failed(_ error: CameraError, in opening: Int) {
        guard self.opening == opening else { return }
        handler?(.failed(error))
    }

    /// A picture is on the view. / 畫面已在 view 上。
    @MainActor
    func updated() {
        guard camera != nil, !hasPicture else { return }
        hasPicture = true
        layOut()
        if let info { handler?(.running(info)) }
    }

    @MainActor
    private var info: CameraInfo? {
        guard let facts else { return nil }
        let size = shownSize(facts)
        let position: CameraPosition =
            switch Int(facts.position) {
                case ANDROID_CAMERA_FRONT: .front
                case ANDROID_CAMERA_BACK: .back
                default: .unspecified
            }
        let id = withUnsafeBytes(of: facts.id) {
            String(cString: $0.assumingMemoryBound(to: CChar.self).baseAddress!)
        }
        return CameraInfo(
            name: "camera \(id)", position: position, width: Int(size.x), height: Int(size.y),
            isMirrored: isMirrored ?? (position == .front))
    }

    /// Quarter turns of the screen from the device's natural orientation. 螢幕相對於裝置自然方向轉了幾個 90 度。
    @MainActor
    private var rotation: Int32 { view?.getDisplay()?.getRotation() ?? 0 }

    /// The picture's size in the natural orientation, and as it is seen now. 畫面在自然方向時的尺寸，以及現在看到的尺寸。
    private func naturalSize(_ facts: android_camera_facts) -> SIMD2<Float> {
        let size = SIMD2(Float(facts.width), Float(facts.height))
        return facts.orientation % 180 == 0 ? size : SIMD2(size.y, size.x)
    }

    @MainActor
    private func shownSize(_ facts: android_camera_facts) -> SIMD2<Float> {
        let size = naturalSize(facts)
        return rotation % 2 == 0 ? size : SIMD2(size.y, size.x)
    }

    /// Undoes the stretching to the view, turns the picture as the screen is turned, and mirrors it when asked for
    /// other than Android does by itself. 取消拉伸到整個 view 的效果、依螢幕方向旋轉畫面，並在要求與 Android 自己的做法不同時鏡像。
    @MainActor
    func layOut() {
        guard let view, let facts else { return }
        let size = SIMD2(Float(view.getWidth()), Float(view.getHeight()))
        guard size.x > 0, size.y > 0 else { return }
        let (natural, shown) = (naturalSize(facts), shownSize(facts))
        let ratios = size / shown
        let scale = contentMode == .fill ? max(ratios.x, ratios.y) : min(ratios.x, ratios.y)
        let center = size / 2
        let matrix = AndroidGraphics.Matrix(environment: AndroidBackend.env)
        matrix.setScale(natural.x * scale / size.x, natural.y * scale / size.y, center.x, center.y)
        _ = matrix.postRotate(Float(-90 * rotation), center.x, center.y)
        let isFront = Int(facts.position) == ANDROID_CAMERA_FRONT
        if let isMirrored, isMirrored != isFront {
            _ = matrix.postScale(-1, 1, center.x, center.y)
        }
        view.setTransform(matrix)
    }

    /// The picture where it is in `widget`, if it is in it: `getBitmap` gives it without the view's matrix.
    /// 畫面在 `widget` 中的位置(如果在其中的話):`getBitmap` 給的是未套用 view 矩陣的畫面。
    @MainActor
    func draw(on canvas: AndroidGraphics.Canvas, of widget: AndroidKit.View) {
        guard let view, view.isAvailable(), hasPicture else { return }
        var offset = SIMD2<Float>(0, 0)
        var next = view.as(AndroidKit.View.self)
        while let child = next, !child.equals(widget) {
            offset += SIMD2(Float(child.getLeft()), Float(child.getTop()))
            next = child.getParent()?.as(AndroidKit.View.self)
        }
        guard next != nil, let bitmap = view.getBitmap(view.getWidth(), view.getHeight()),
            let matrix = view.getTransform(nil)
        else { return }
        _ = matrix.postTranslate(offset.x, offset.y)
        canvas.drawBitmap(bitmap, matrix, nil)
    }
}

/// Gives the camera back while the app is in the background, where Android takes it anyway.
/// app 在背景時歸還相機，反正 Android 也會收回它。
///
/// `@unchecked Sendable` as `ConfigurationListener` is, for the same reason.
/// `@unchecked Sendable`,理由與 `ConfigurationListener` 相同。
final class CameraActivityListener: ActivityDelegate, @unchecked Sendable {
    @MainActor private(set) static var running: [AndroidCameraView] = []
    @MainActor private static var isInstalled = false

    @MainActor
    static func add(_ camera: AndroidCameraView) {
        running.append(camera)
        guard !isInstalled, let activity = AndroidBackend.activity.as(FragmentActivity.self) else { return }
        isInstalled = true
        SwiftCallback.installActivityListener(
            on: activity, delegate: CameraActivityListener(), environment: AndroidBackend.env)
    }

    @MainActor
    static func remove(_ camera: AndroidCameraView) {
        running.removeAll { $0 === camera }
    }

    func onStart(of _: FragmentActivity, env _: JNIEnvironment?) {
        MainActor.assumeIsolated { Self.running.forEach { $0.open() } }
    }

    func onStop(of _: FragmentActivity, env _: JNIEnvironment?) {
        MainActor.assumeIsolated { Self.running.forEach { $0.close() } }
    }
}
