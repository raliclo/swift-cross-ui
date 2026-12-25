import Foundation
import ImageFormats
@_spi(Backends) import SwiftCrossUI

/// The camera of one preview, or of the capture sheet: started, shown in the
/// backend's widget, stopped.
/// 一個預覽或拍照 sheet 的相機：啟動、顯示在 backend 的 widget 中、停止。
@MainActor
final class RunningCamera: SwiftCrossUI.ObservableObject {
    private var backend: (any BaseAppBackend)?
    private var widget: Any?
    private var contentMode = ContentMode.fit
    private var stopCamera: (@MainActor () -> Void)?
    /// Counts the starts, so that an event of the last camera is told from this one's.
    /// 計算啟動次數，才能分辨上一個相機的事件與這一個的。
    private var generation = 0
    private var isRunning = false
    private var lastFrame: CameraFrame?
    #if os(macOS) || os(iOS)
        private var apple: AppleCamera?
    #endif

    nonisolated init() {}

    // MARK: The widget

    func makeWidget(_ backend: any BaseAppBackend) -> Any? {
        self.backend = backend
        func make(_ backend: some BackendFeatures.CameraPreviews) -> Any { backend.createCameraPreview() }
        func make(_ backend: some BackendFeatures.CameraLayerViews) -> Any { backend.createCameraLayerView() }
        func make(_ backend: some BackendFeatures.CameraFrameViews) -> Any { backend.createCameraFrameView() }
        if let backend = backend as? any BackendFeatures.CameraPreviews {
            widget = make(backend)
        } else if let backend = backend as? any BackendFeatures.CameraLayerViews {
            widget = make(backend)
        } else if let backend = backend as? any BackendFeatures.CameraFrameViews {
            widget = make(backend)
        }
        showLayer()
        return widget
    }

    func update(_ widget: Any, _ contentMode: ContentMode) {
        self.contentMode = contentMode
        func update<Backend: BackendFeatures.CameraPreviews>(_ backend: Backend) {
            if let widget = widget as? Backend.Widget {
                backend.setCameraContentMode(ofPreview: widget, to: contentMode)
            }
        }
        func update<Backend: BackendFeatures.CameraFrameViews>(_ backend: Backend) {
            if let widget = widget as? Backend.Widget {
                backend.setCameraContentMode(of: widget, to: contentMode)
            }
        }
        if let backend = backend as? any BackendFeatures.CameraPreviews { update(backend) }
        if let backend = backend as? any BackendFeatures.CameraFrameViews { update(backend) }
        #if os(macOS) || os(iOS)
            apple?.show(contentMode)
        #endif
    }

    private func showLayer() {
        #if os(macOS) || os(iOS)
            func show<Backend: BackendFeatures.CameraLayerViews>(_ backend: Backend) {
                guard let widget = widget as? Backend.Widget else { return }
                backend.setCameraLayer(apple?.layer, of: widget)
            }
            if let backend = backend as? any BackendFeatures.CameraLayerViews { show(backend) }
            apple?.show(contentMode)
        #endif
    }

    private func show(_ frame: CameraFrame) {
        lastFrame = frame
        func show<Backend: BackendFeatures.CameraFrameViews>(_ backend: Backend) {
            if let widget = widget as? Backend.Widget { backend.showCameraFrame(frame, in: widget) }
        }
        if let backend = backend as? any BackendFeatures.CameraFrameViews { show(backend) }
    }

    // MARK: The camera

    /// Runs until the task is cancelled. 執行到 task 被取消為止。
    func run(_ session: CameraSession, _ changed: @escaping @MainActor (CameraPhase) -> Void) async {
        guard let backend, !Task.isCancelled else { return }
        start(session, on: backend, changed)
        let run = generation
        while !Task.isCancelled { try? await Task.sleep(nanoseconds: 3_600_000_000_000) }
        // Another run may have begun already. / 另一次執行可能已經開始。
        if run == generation { stop() }
    }

    func start(
        _ session: CameraSession, on backend: any BaseAppBackend,
        _ changed: @escaping @MainActor (CameraPhase) -> Void
    ) {
        stop()
        self.backend = backend
        generation += 1
        let run = generation
        CameraServices.activity.started += 1
        var info: CameraInfo?
        let request = CameraRequest(position: session.position, isMirrored: session.isMirrored)
        let stopIt = open(request, on: backend) { [weak self] event in
            // Still arriving after stop: at most what was on its way. / 停止之後仍然抵達：至多是正在途中的。
            guard let self, self.generation == run else {
                CameraServices.activity.eventsAfterStop += 1
                return
            }
            switch event {
                case .running(let now):
                    if info != now { changed(.running(now)) }
                    info = now
                case .frame(let frame):
                    self.show(frame)
                    if info != frame.info { changed(.running(frame.info)) }
                    info = frame.info
                case .failed(let error):
                    self.stop()
                    changed(.failed(error))
            }
        }
        // It may have failed before it returned. / 可能在回傳之前就已失敗。
        if generation == run { stopCamera = stopIt } else { stopIt() }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        generation += 1
        stopCamera?()
        stopCamera = nil
        #if os(macOS) || os(iOS)
            apple = nil
            showLayer()
        #endif
        CameraServices.activity.stopped += 1
    }

    private func open(
        _ request: CameraRequest, on backend: any BaseAppBackend,
        _ handler: @escaping @MainActor (CameraEvent) -> Void
    ) -> @MainActor () -> Void {
        isRunning = true
        func open<Backend: BackendFeatures.CameraPreviews>(_ backend: Backend) -> @MainActor () -> Void {
            guard let widget = widget as? Backend.Widget else { return {} }
            return backend.startCameraPreview(in: widget, request, handler: handler)
        }
        if let backend = backend as? any BackendFeatures.CameraPreviews { return open(backend) }
        if let backend = backend as? any BackendFeatures.CameraFrameSources {
            return backend.startCamera(request, handler: handler)
        }
        #if os(macOS) || os(iOS)
            if backend is any BackendFeatures.CameraLayerViews || backend is any BackendFeatures.CameraFrameViews {
                let camera = AppleCamera(
                    request, sendsFrames: !(backend is any BackendFeatures.CameraLayerViews),
                    handler: handler)
                apple = camera
                showLayer()
                camera?.start()
                return { camera?.stop() }
            }
        #elseif os(tvOS) || os(visionOS)
            handler(
                .failed(
                    .unavailable(
                        DeviceServiceReport(
                            service: "AVFoundation", call: "AVCaptureVideoPreviewLayer",
                            answer: "not on this system"))))
            return {}
        #endif
        handler(.failed(.unsupported(backend: "\(type(of: backend))")))
        return {}
    }

    // MARK: A photo

    /// What the camera sees now, in a file, not mirrored. 相機目前所見，存成檔案，不鏡像。
    func takePhoto() async throws -> CapturedMedia {
        #if os(macOS) || os(iOS)
            if let apple {
                let file = try CapturedMedia.newFile(extension: "jpg")
                try await apple.takePhoto().write(to: file)
                return CapturedMedia(url: file, mimeType: "image/jpeg")
            }
        #endif
        guard let frame = lastFrame else {
            throw CameraError.failed(
                DeviceServiceReport(service: "the camera", call: "take a photo", answer: "no picture yet"))
        }
        return try await Task.detached {
            let image = ImageFormats.Image<RGBA>(
                width: frame.info.width, height: frame.info.height, bytes: frame.photoPixels())
            let file = try CapturedMedia.newFile(extension: "png")
            try Data(image.encodeToPNG()).write(to: file)
            return CapturedMedia(url: file, mimeType: "image/png")
        }.value
    }
}
