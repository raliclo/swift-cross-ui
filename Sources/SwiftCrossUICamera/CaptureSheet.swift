#if !os(iOS)
    @_spi(Backends) import SwiftCrossUI

    /// The camera, a button that takes the photo and one that does not.
    ///
    /// macOS has no camera sheet. Windows' `CameraCaptureUI` is for packaged apps,
    /// and starts the Camera app, which can be uninstalled and is not on every
    /// Windows. Linux has a portal for the camera and none for a photo.
    ///
    /// 相機、一個拍照的按鈕與一個不拍的按鈕。macOS 沒有相機 sheet。Windows 的 `CameraCaptureUI` 只供有 package 的 app 使用，而且啟動的是「相機」app,它可以被移除，也不是每個 Windows
    /// 都有。Linux 有相機的 portal,沒有拍照的 portal。
    struct CaptureSheet: View {
        let camera: RunningCamera
        let finish: @MainActor (Result<CapturedMedia?, CameraError>) -> Void
        @State private var isTaking = false

        var body: some View {
            VStack(spacing: 12) {
                CameraPicture(camera: camera, contentMode: .fit)
                    .frame(width: 480, height: 360)
                HStack(spacing: 12) {
                    Button("Cancel") { finish(.success(nil)) }
                    Button("Take Photo") {
                        guard !isTaking else { return }
                        isTaking = true
                        Task { @MainActor in
                            do {
                                finish(.success(try await camera.takePhoto()))
                            } catch {
                                finish(.failure(Self.cameraError(error)))
                            }
                        }
                    }
                }
            }
            .padding(16)
        }

        private static func cameraError(_ error: any Error) -> CameraError {
            error as? CameraError
                ?? .failed(
                    DeviceServiceReport(service: "the photo", call: "write the file", answer: "\(error)"))
        }

        /// Opens the sheet once the camera sends a picture, so that a machine
        /// without one gets an error and no sheet. Returns what closes it.
        /// 相機送出畫面後才開啟 sheet,所以沒有相機的機器得到錯誤而不是 sheet。回傳用來關閉它的 closure。
        static func present(
            in environment: EnvironmentValues,
            onFinished: @escaping @MainActor (Result<CapturedMedia?, CameraError>) -> Void
        ) -> @MainActor () -> Void {
            let camera = RunningCamera()
            var sheet: PresentedSheet?
            var isFinished = false
            func finish(_ result: Result<CapturedMedia?, CameraError>) {
                guard !isFinished else { return }
                isFinished = true
                camera.stop()
                sheet?.dismiss()
                sheet = nil
                onFinished(result)
            }
            camera.start(CameraSession(position: .back, isMirrored: false), on: environment.backend) { phase in
                switch phase {
                    case .starting: break
                    case .running:
                        guard sheet == nil, !isFinished else { return }
                        sheet = PresentedSheet(
                            CaptureSheet(camera: camera) { finish($0) }, in: environment,
                            onDismiss: { finish(.success(nil)) })
                        if sheet == nil, !isFinished {
                            finish(
                                .failure(
                                    .failed(
                                        DeviceServiceReport(
                                            service: "\(type(of: environment.backend))",
                                            call: "present the camera sheet",
                                            answer: "no window to present it over"))))
                        }
                    case .failed(let error): finish(.failure(error))
                }
            }
            return { finish(.success(nil)) }
        }
    }
#endif
