#if os(macOS) || os(iOS)
    import AVFoundation
    @_spi(Backends) import SwiftCrossUI

    /// The camera of iOS and macOS, whatever the backend: an `AVCaptureSession`,
    /// shown by its own preview layer (AppKit, UIKit) or sent on as pictures (GTK,
    /// which has no place for a `CALayer`).
    /// iOS 與 macOS 的相機，不論 backend 為何：一個 `AVCaptureSession`,由它自己的 preview layer 顯示(AppKit、UIKit),或以畫面送出(GTK 沒有放 `CALayer` 的地方)。
    @MainActor
    final class AppleCamera {
        private nonisolated static let service = "AVCaptureSession"

        let layer = AVCaptureVideoPreviewLayer()
        private let device: AVCaptureDevice
        private let isMirrored: Bool
        private let handler: @MainActor (CameraEvent) -> Void
        private let capture = Capture()
        private var observers: [any NSObjectProtocol] = []
        #if os(iOS)
            private var rotation: AVCaptureDevice.RotationCoordinator?
            private var rotationObserver: NSKeyValueObservation?
        #endif

        // MARK: Asking

        static func permission() -> DevicePermissionStatus {
            switch AVCaptureDevice.authorizationStatus(for: .video) {
                case .authorized: .authorized
                case .notDetermined: .notDetermined
                default: .denied  // .denied, .restricted
            }
        }

        static func requestPermission() async -> DevicePermissionStatus {
            _ = await AVCaptureDevice.requestAccess(for: .video)
            return permission()
        }

        nonisolated static func device(_ position: CameraPosition) -> AVCaptureDevice? {
            let wanted: AVCaptureDevice.Position =
                switch position {
                    case .back: .back
                    case .front: .front
                    case .unspecified: .unspecified
                }
            let found = AVCaptureDevice.DiscoverySession(
                deviceTypes: [.builtInWideAngleCamera, .external], mediaType: .video,
                position: .unspecified
            ).devices
            // On a Mac the user's choice of camera comes before the first in the list. Only when it is in the list: the
            // iOS simulator names one that has no name and does not run (Xcode 27.1, 2026-12-25).
            // 在 Mac 上，使用者選定的相機優先於清單中的第一個。只在它位於清單中時才算:iOS 模擬器會給出一個沒有名稱、也無法執行的相機(Xcode 27.1,2026-12-25)。
            return found.first { wanted != .unspecified && $0.position == wanted }
                ?? found.first { $0.uniqueID == AVCaptureDevice.systemPreferredCamera?.uniqueID } ?? found.first
        }

        /// `nil` after `handler` was told why. 已告訴 `handler` 原因時為 `nil`。
        init?(
            _ request: CameraRequest, sendsFrames: Bool,
            handler: @escaping @MainActor (CameraEvent) -> Void
        ) {
            guard let device = Self.device(request.position) else {
                handler(
                    .failed(
                        .unavailable(
                            DeviceServiceReport(
                                service: "AVCaptureDevice", call: "DiscoverySession(video).devices",
                                answer: "0 devices"))))
                return nil
            }
            let permission = Self.permission()
            guard permission == .authorized else {
                handler(
                    .failed(
                        .notAuthorized(
                            permission,
                            DeviceServiceReport(
                                service: "AVCaptureDevice",
                                call: "authorizationStatus(for: .video), for \(device.localizedName)",
                                answer: "\(AVCaptureDevice.authorizationStatus(for: .video).rawValue)"))))
                return nil
            }
            self.device = device
            self.handler = handler
            isMirrored = request.mirrors(Self.position(device))
            if sendsFrames {
                capture.frames = FrameReceiver(name: device.localizedName, position: Self.position(device)) {
                    handler($0)
                }
            }
        }

        private static func position(_ device: AVCaptureDevice) -> CameraPosition {
            switch device.position {
                case .back: .back
                case .front: .front
                default: .unspecified
            }
        }

        // MARK: Running

        func start() {
            layer.session = capture.session
            observe()
            let (capture, device, isMirrored) = (capture, UncheckedBox(device), isMirrored)
            capture.queue.async {
                let answer = capture.open(device.value, isMirrored: isMirrored)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self.opened(answer) }
                }
            }
        }

        private func opened(_ answer: DeviceServiceReport?) {
            if let answer { return handler(.failed(.failed(answer))) }
            mirrorLayer()
            #if os(iOS)
                turnWithDevice()
            #endif
            guard capture.frames == nil else { return }  // the first picture says it / 由第一張畫面說明
            sendRunning()
        }

        private func sendRunning() {
            let size = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
            var (width, height) = (Int(size.width), Int(size.height))
            #if os(iOS)
                if (layer.connection?.videoRotationAngle ?? 0).truncatingRemainder(dividingBy: 180) != 0 {
                    swap(&width, &height)
                }
            #endif
            handler(
                .running(
                    CameraInfo(
                        name: device.localizedName, position: Self.position(device), width: width,
                        height: height, isMirrored: isMirrored)))
        }

        private func mirrorLayer() {
            guard let connection = layer.connection, connection.isVideoMirroringSupported else { return }
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = isMirrored
        }

        #if os(iOS)
            /// Keeps the picture upright however the device is held. 不論裝置如何拿著，畫面都保持正立。
            private func turnWithDevice() {
                let rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
                self.rotation = rotation
                rotationObserver = rotation.observe(
                    \.videoRotationAngleForHorizonLevelPreview, options: [.initial]
                ) { [weak self] rotation, _ in
                    let angle = rotation.videoRotationAngleForHorizonLevelPreview
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            guard let self, let connection = self.layer.connection,
                                connection.isVideoRotationAngleSupported(angle)
                            else { return }
                            connection.videoRotationAngle = angle
                            self.sendRunning()
                        }
                    }
                }
            }
        #endif

        func show(_ contentMode: ContentMode) {
            layer.videoGravity = contentMode == .fill ? .resizeAspectFill : .resizeAspect
        }

        private func observe() {
            func on(
                _ name: Notification.Name, _ object: AnyObject, _ answer: @escaping @Sendable (Notification) -> String
            ) {
                observers.append(
                    NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) {
                        [weak self] note in
                        let report = DeviceServiceReport(
                            service: Self.service, call: name.rawValue, answer: answer(note))
                        MainActor.assumeIsolated { self?.handler(.failed(.failed(report))) }
                    })
            }
            on(AVCaptureSession.runtimeErrorNotification, capture.session) { note in
                "\(note.userInfo?[AVCaptureSessionErrorKey] ?? "no error")"
            }
            on(AVCaptureDevice.wasDisconnectedNotification, device) { _ in "the camera is gone" }
        }

        func stop() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            #if os(iOS)
                rotationObserver = nil
                rotation = nil
            #endif
            let capture = capture
            capture.queue.async { capture.session.stopRunning() }
        }

        // MARK: A photo

        func takePhoto() async throws -> Data {
            try await capture.takePhoto()
        }
    }

    /// The session and what is used on its queue. session 以及在它的 queue 上使用的東西。
    private final class Capture: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
        let session = AVCaptureSession()
        let queue = DispatchQueue(label: "SwiftCrossUI camera")
        /// Set before the session opens. 在 session 開啟之前設定。
        var frames: FrameReceiver?
        private let photos = AVCapturePhotoOutput()
        private var photo: CheckedContinuation<Data, any Error>?

        /// What went wrong, or `nil` when it runs. 出了什麼問題；執行中則為 `nil`。
        func open(_ device: AVCaptureDevice, isMirrored: Bool) -> DeviceServiceReport? {
            func report(_ call: String, _ answer: String) -> DeviceServiceReport {
                DeviceServiceReport(service: "AVCaptureSession", call: call, answer: answer)
            }
            let input: AVCaptureDeviceInput
            do {
                input = try AVCaptureDeviceInput(device: device)
            } catch {
                return report("AVCaptureDeviceInput(\(device.localizedName))", "\(error)")
            }
            session.beginConfiguration()
            session.sessionPreset = session.canSetSessionPreset(.high) ? .high : .medium
            guard session.canAddInput(input) else {
                session.commitConfiguration()
                return report("canAddInput(\(device.localizedName))", "false")
            }
            session.addInput(input)
            if session.canAddOutput(photos) { session.addOutput(photos) }
            if let frames, session.canAddOutput(frames.output) {
                session.addOutput(frames.output)
                if let connection = frames.output.connection(with: .video),
                    connection.isVideoMirroringSupported
                {
                    connection.automaticallyAdjustsVideoMirroring = false
                    connection.isVideoMirrored = isMirrored
                    frames.isMirrored = isMirrored
                }
            }
            session.commitConfiguration()
            session.startRunning()
            return session.isRunning ? nil : report("startRunning()", "isRunning is false")
        }

        func takePhoto() async throws -> Data {
            try await withCheckedThrowingContinuation { continuation in
                queue.async { [self] in
                    guard photo == nil, photos.connection(with: .video)?.isActive == true else {
                        continuation.resume(
                            throwing: CameraError.failed(
                                DeviceServiceReport(
                                    service: "AVCapturePhotoOutput", call: "connection(with: .video)",
                                    answer: photo == nil ? "not active" : "a photo is being taken")))
                        return
                    }
                    photo = continuation
                    photos.capturePhoto(
                        with: AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg]),
                        delegate: self)
                }
            }
        }

        func photoOutput(
            _ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto,
            error: (any Error)?
        ) {
            let data = photo.fileDataRepresentation()
            queue.async { [self] in
                let waiting = self.photo
                self.photo = nil
                if let data, error == nil {
                    waiting?.resume(returning: data)
                } else {
                    waiting?.resume(
                        throwing: CameraError.failed(
                            DeviceServiceReport(
                                service: "AVCapturePhotoOutput", call: "capturePhoto",
                                answer: error.map { "\($0)" } ?? "no data")))
                }
            }
        }
    }

    /// Pictures of the session, one at a time, on the main actor. session 的畫面，一次一張，送到 main actor。
    final class FrameReceiver: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
        let output = AVCaptureVideoDataOutput()
        var isMirrored = false
        private let name: String
        private let position: CameraPosition
        private let mailbox = CameraMailbox()
        private let send: @MainActor (CameraEvent) -> Void

        init(name: String, position: CameraPosition, send: @escaping @MainActor (CameraEvent) -> Void) {
            self.name = name
            self.position = position
            self.send = send
            super.init()
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: DispatchQueue(label: "SwiftCrossUI camera pictures"))
        }

        func captureOutput(
            _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
            from connection: AVCaptureConnection
        ) {
            guard let picture = CMSampleBufferGetImageBuffer(sampleBuffer), mailbox.claim() else { return }
            guard let frame = Self.frame(picture, name: name, position: position, isMirrored: isMirrored) else {
                mailbox.emptied()
                return
            }
            DispatchQueue.main.async { [self] in
                MainActor.assumeIsolated { send(.frame(frame)) }
                mailbox.emptied()
            }
        }

        /// The rows of a pixel buffer without their padding. 去除填充之後的 pixel buffer 各列。
        static func frame(
            _ picture: CVPixelBuffer, name: String, position: CameraPosition, isMirrored: Bool
        ) -> CameraFrame? {
            guard CVPixelBufferLockBaseAddress(picture, .readOnly) == kCVReturnSuccess else { return nil }
            defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
            guard let base = CVPixelBufferGetBaseAddress(picture) else { return nil }
            let (width, height) = (CVPixelBufferGetWidth(picture), CVPixelBufferGetHeight(picture))
            let stride = CVPixelBufferGetBytesPerRow(picture)
            let pixels = [UInt8](unsafeUninitializedCapacity: width * height * 4) { buffer, count in
                for row in 0..<height {
                    memcpy(buffer.baseAddress! + row * width * 4, base + row * stride, width * 4)
                }
                count = width * height * 4
            }
            return CameraFrame(
                info: CameraInfo(
                    name: name, position: position, width: width, height: height, isMirrored: isMirrored),
                pixels: pixels)
        }
    }

    /// Hands pictures from the camera's thread to the main one, and drops those
    /// that come while the last is still being shown.
    /// 把畫面從相機的執行緒交給主執行緒，並丟棄上一張仍在顯示時到達的畫面。
    private final class CameraMailbox: @unchecked Sendable {
        private let lock = NSLock()
        private var isBusy = false

        /// Whether a picture may be sent now; ``emptied()`` follows once it was shown.
        /// 現在是否可以送出畫面；顯示之後要呼叫 ``emptied()``。
        func claim() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard !isBusy else { return false }
            isBusy = true
            return true
        }

        func emptied() {
            lock.lock()
            isBusy = false
            lock.unlock()
        }
    }

    /// AVFoundation's objects may be used from any thread, and are not all marked so.
    /// AVFoundation 的物件可以在任何執行緒上使用，只是沒有全部如此標示。
    private struct UncheckedBox<Value>: @unchecked Sendable {
        let value: Value
        init(_ value: Value) { self.value = value }
    }
#endif
