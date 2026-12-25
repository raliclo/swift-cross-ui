#if os(Windows)
    import WindowsDeviceServices

    /// The camera on Windows, shared by WinUIBackend and GtkBackend: Media
    /// Foundation. See `WindowsDeviceServices/camera.c`.
    /// Windows 的相機，由 WinUIBackend 與 GtkBackend 共用:Media Foundation。見 `WindowsDeviceServices/camera.c`。
    @MainActor
    @_spi(Backends)
    public enum WindowsCameraProvider {
        /// The switch in Settings; Windows asks a desktop app's user nothing.
        /// 設定中的開關;Windows 不會向桌面 app 的使用者詢問任何事。
        public static func permission() -> (DevicePermissionStatus, DeviceServiceReport) {
            var answer = [CChar](repeating: 0, count: 128)
            let status = scui_win_camera_access(&answer, Int32(answer.count))
            let report = DeviceServiceReport(
                service: "AppCapability(\"webcam\")", call: "CheckAccess()",
                answer: answer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) })
            switch Int(status) {
                case SCUI_WIN_ACCESS_ALLOWED: return (.authorized, report)
                case SCUI_WIN_ACCESS_NOT_ASKED: return (.notDetermined, report)
                default: return (.denied, report)
            }
        }

        public static func start(
            _ request: CameraRequest, handler: @escaping @MainActor (CameraEvent) -> Void
        ) -> @MainActor () -> Void {
            let position =
                switch request.position {
                    case .front: SCUI_WIN_CAMERA_FRONT
                    case .back: SCUI_WIN_CAMERA_BACK
                    case .unspecified: SCUI_WIN_CAMERA_ANYWHERE
                }
            let mirror: Int32 = request.isMirrored.map { $0 ? 1 : 0 } ?? -1
            return NativeCameras.run { context in
                let camera = scui_win_camera_start(
                    Int32(position), mirror,
                    // @Sendable: called on the camera's thread; see WindowsSensoryFeedbackProvider.
                    // @Sendable:在相機的執行緒上呼叫；見 WindowsSensoryFeedbackProvider。
                    { @Sendable context, status, picture, call, answer in
                        NativeCameras.send(
                            context, status, picture.map { CameraFrame($0.pointee) },
                            DeviceServiceReport(
                                service: "Media Foundation",
                                call: call.map { String(cString: $0) } ?? "",
                                answer: answer.map { String(cString: $0) } ?? ""))
                    }, context)
                return ({ scui_win_camera_next(camera) }, { scui_win_camera_stop(camera) })
            } event: { status, frame, report in
                switch Int(status) {
                    case SCUI_WIN_CAMERA_FRAME:
                        if let frame { handler(.frame(frame)) }
                    case SCUI_WIN_CAMERA_UNAVAILABLE: handler(.failed(.unavailable(report)))
                    case SCUI_WIN_CAMERA_DENIED: handler(.failed(.notAuthorized(.denied, report)))
                    default: handler(.failed(.failed(report)))
                }
            }
        }
    }

    extension CameraFrame {
        fileprivate init(_ picture: scui_win_camera_frame) {
            let position: CameraPosition =
                switch Int(picture.position) {
                    case SCUI_WIN_CAMERA_FRONT: .front
                    case SCUI_WIN_CAMERA_BACK: .back
                    default: .unspecified
                }
            self.init(
                name: picture.name, position: position, isMirrored: picture.mirrored != 0,
                width: picture.width, height: picture.height, pixels: picture.pixels)
        }
    }
#endif
