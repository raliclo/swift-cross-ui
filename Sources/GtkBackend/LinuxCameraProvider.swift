#if !os(macOS) && !os(Windows)
    import Foundation
    import GtkCHelpers
    @_spi(Backends) import SwiftCrossUI

    /// The camera on Linux and WSL: GStreamer over PipeWire or V4L2, and in a
    /// sandbox the desktop portal. See `gtk_camera.c`.
    /// Linux 與 WSL 上的相機:PipeWire 或 V4L2 之上的 GStreamer,在 sandbox 中則經由桌面 portal。見 `gtk_camera.c`。
    @MainActor
    enum LinuxCameraProvider {
        /// The portal says nothing before it is asked, so this is its last answer. Without a sandbox nothing
        /// asks, and the files of the camera decide when it is opened.
        /// portal 在被詢問之前什麼都不說，所以這是它的最後一個回答。沒有 sandbox 時沒有人會詢問，由相機的檔案權限在開啟時決定。
        static private(set) var permission: DevicePermissionStatus =
            scui_camera_uses_portal() != 0 ? .notDetermined : .authorized

        static func request(completion: @escaping @MainActor (DevicePermissionStatus) -> Void) {
            guard scui_camera_uses_portal() != 0 else { return completion(permission) }
            var stop: (@MainActor () -> Void)?
            stop = run { scui_camera_ask($0, $1) } event: { status, _, report in
                note(status, report)
                stop?()
                completion(permission)
            }
        }

        static func start(
            _ request: CameraRequest, handler: @escaping @MainActor (CameraEvent) -> Void
        ) -> @MainActor () -> Void {
            let position =
                switch request.position {
                    case .front: SCUI_CAMERA_FRONT
                    case .back: SCUI_CAMERA_BACK
                    case .unspecified: SCUI_CAMERA_ANYWHERE
                }
            let mirror: Int32 = request.isMirrored.map { $0 ? 1 : 0 } ?? -1
            return run { scui_camera_start(Int32(position), mirror, $0, $1) } event: { status, frame, report in
                note(status, report)
                switch Int(status) {
                    case SCUI_CAMERA_FRAME:
                        if let frame { handler(.frame(frame)) }
                    case SCUI_CAMERA_UNAVAILABLE: handler(.failed(.unavailable(report)))
                    case SCUI_CAMERA_DENIED: handler(.failed(.notAuthorized(.denied, report)))
                    default: handler(.failed(.failed(report)))
                }
            }
        }

        private static func note(_ status: Int32, _ report: DeviceServiceReport) {
            guard scui_camera_uses_portal() != 0 else { return }
            switch Int(status) {
                case SCUI_CAMERA_FRAME, SCUI_CAMERA_ALLOWED: permission = .authorized
                case SCUI_CAMERA_DENIED: permission = .denied
                case SCUI_CAMERA_UNAVAILABLE: permission = .unavailable(report)
                default: break
            }
        }

        private static func run(
            _ start: (scui_camera_event, UnsafeMutableRawPointer?) -> OpaquePointer?,
            event: @escaping NativeCameras.Event
        ) -> @MainActor () -> Void {
            NativeCameras.run({ context in
                let camera = start(
                    // @Sendable: called on the camera's thread. / 在相機的執行緒上呼叫。
                    { @Sendable context, status, picture, call, answer in
                        NativeCameras.send(
                            context, status, picture.map { CameraFrame($0.pointee) },
                            DeviceServiceReport(
                                service: scui_camera_uses_portal() != 0 ? "xdg-desktop-portal" : "GStreamer",
                                call: call.map { String(cString: $0) } ?? "",
                                answer: answer.map { String(cString: $0) } ?? ""))
                    }, context)
                return ({ scui_camera_next(camera) }, { scui_camera_stop(camera) })
            }, event: event)
        }
    }

    extension CameraFrame {
        fileprivate init(_ picture: scui_camera_frame) {
            let position: CameraPosition =
                switch Int(picture.position) {
                    case SCUI_CAMERA_FRONT: .front
                    case SCUI_CAMERA_BACK: .back
                    default: .unspecified
                }
            self.init(
                name: picture.name, position: position, isMirrored: picture.mirrored != 0,
                width: picture.width, height: picture.height, pixels: picture.pixels)
        }
    }
#endif
