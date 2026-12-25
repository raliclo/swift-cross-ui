#if os(iOS)
    @_spi(Backends) import SwiftCrossUI
    import UIKit

    /// iOS's own camera screen, `UIImagePickerController` with the source `.camera`:
    /// it has the shutter, the choice of camera, Retake and Use Photo, and asks for
    /// the permission itself.
    /// iOS 自己的相機畫面，來源為 `.camera` 的 `UIImagePickerController`:它有快門、相機切換、「重拍」與「使用照片」,並自行要求權限。
    @MainActor
    final class AppleCameraPicker: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private nonisolated static let service = "UIImagePickerController"
        /// Alive from `present` to the end; the picker holds its delegate weakly.
        /// 從 `present` 活到結束；picker 只弱引用它的 delegate。
        private static var open: Set<AppleCameraPicker> = []

        private let picker = UIImagePickerController()
        private let onFinished: @MainActor (Result<CapturedMedia?, CameraError>) -> Void

        private init(onFinished: @escaping @MainActor (Result<CapturedMedia?, CameraError>) -> Void) {
            self.onFinished = onFinished
        }

        /// Returns what closes it. 回傳用來關閉它的 closure。
        static func present(
            window: Any?,
            onFinished: @escaping @MainActor (Result<CapturedMedia?, CameraError>) -> Void
        ) -> @MainActor () -> Void {
            func report(_ call: String, _ answer: String) -> DeviceServiceReport {
                DeviceServiceReport(service: service, call: call, answer: answer)
            }
            guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
                onFinished(.failure(.unavailable(report("isSourceTypeAvailable(.camera)", "false"))))
                return {}
            }
            // The picker shows a black picture when the user has said no. / 使用者已拒絕時,picker 只會顯示黑畫面。
            guard AppleCamera.permission() != .denied else {
                onFinished(
                    .failure(
                        .notAuthorized(
                            .denied, report("AVCaptureDevice.authorizationStatus(for: .video)", "denied"))))
                return {}
            }
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            guard
                var top = (window as? UIWindow ?? scenes.flatMap(\.windows).first(where: \.isKeyWindow))?
                    .rootViewController
            else {
                onFinished(.failure(.failed(report("present", "no window to present it in"))))
                return {}
            }
            while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
            let camera = AppleCameraPicker(onFinished: onFinished)
            open.insert(camera)
            camera.picker.sourceType = .camera
            camera.picker.delegate = camera
            camera.picker.modalPresentationStyle = .fullScreen
            top.present(camera.picker, animated: true)
            return { [weak camera] in camera?.finish(.success(nil)) }
        }

        private func finish(_ result: Result<CapturedMedia?, CameraError>) {
            guard Self.open.remove(self) != nil else { return }
            picker.presentingViewController?.dismiss(animated: true) { [onFinished] in onFinished(result) }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            finish(.success(nil))
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            func failed(_ answer: String) {
                finish(
                    .failure(
                        .failed(
                            DeviceServiceReport(
                                service: Self.service, call: "didFinishPickingMediaWithInfo", answer: answer))))
            }
            // The turn of the picture goes into the file's EXIF. / 畫面的方向會寫入檔案的 EXIF。
            guard let data = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.9) else {
                return failed("no image")
            }
            do {
                let file = try CapturedMedia.newFile(extension: "jpg")
                try data.write(to: file)
                finish(.success(CapturedMedia(url: file, mimeType: "image/jpeg")))
            } catch {
                failed("\(error)")
            }
        }
    }
#endif
