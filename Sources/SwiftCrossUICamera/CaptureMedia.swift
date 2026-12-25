import Foundation
@_spi(Backends) import SwiftCrossUI

/// Lets the user take a photo; see ``EnvironmentValues/captureMedia``.
/// 讓使用者拍照;見 ``EnvironmentValues/captureMedia``。
@MainActor
public struct CaptureMediaAction {
    let environment: EnvironmentValues

    /// Shows the camera and returns the photo, or `nil` when the user closed it
    /// without taking one. Asks for the permission where the system wants one.
    /// Throws ``CameraError`` when there is no camera or it cannot be used.
    /// Cancelling the task closes it.
    /// 顯示相機並回傳照片；使用者沒有拍照就關閉時為 `nil`。系統需要權限時會自己要求。沒有相機或相機無法使用時丟出 ``CameraError``。取消 task 會關閉它。
    public func callAsFunction() async throws -> CapturedMedia? {
        let capture = Capture()
        return try await withTaskCancellationHandler {
            try await present(capture)
        } onCancel: {
            Task { @MainActor in capture.cancel() }
        }
    }

    private func present(_ capture: Capture) async throws -> CapturedMedia? {
        func present<Backend: BackendFeatures.MediaCaptures>(_ backend: Backend) async throws -> CapturedMedia? {
            try await capture.run { finish in
                backend.captureMedia(window: environment.window as? Backend.Window, onFinished: finish)
            }
        }
        if let backend = environment.backend as? any BackendFeatures.MediaCaptures {
            return try await present(backend)
        }
        #if os(iOS)
            return try await capture.run { finish in
                AppleCameraPicker.present(window: environment.window, onFinished: finish)
            }
        #else
            // A system that asks does so before the sheet is there. / 會詢問的系統在 sheet 出現之前就先詢問。
            #if os(macOS)
                let isThere = AppleCamera.device(.unspecified) != nil
            #else
                let isThere = true
            #endif
            if isThere { _ = await DevicePermission.camera.request() }
            return try await capture.run { finish in
                CaptureSheet.present(in: environment, onFinished: finish)
            }
        #endif
    }
}

extension EnvironmentValues {
    /// Lets the user take a photo with the device's camera.
    ///
    /// ```swift
    /// import SwiftCrossUICamera
    ///
    /// @Environment(\.captureMedia) var captureMedia
    /// ...
    /// if let photo = try await captureMedia() {
    ///     avatar = photo.url
    /// }
    /// ```
    ///
    /// | OS | Service |
    /// | --- | --- |
    /// | iOS | `UIImagePickerController`, source `.camera` |
    /// | Android | the camera app, `MediaStore.ACTION_IMAGE_CAPTURE` |
    /// | macOS, Windows, Linux | a sheet with a preview; no system UI to take a photo in works in every app there |
    ///
    /// 讓使用者以裝置的相機拍照。各系統的服務見上表;macOS、Windows 與 Linux 上是帶有預覽的 sheet,因為那裡沒有每個 app 都能使用的系統拍照介面。
    @MainActor
    public var captureMedia: CaptureMediaAction {
        CaptureMediaAction(environment: self)
    }
}

/// One capture: ends once, and can be closed from outside. 一次拍照：只結束一次，並可從外部關閉。
@MainActor
private final class Capture {
    typealias Finish = @MainActor (Result<CapturedMedia?, CameraError>) -> Void

    private var close: (@MainActor () -> Void)?
    private var isFinished = false
    private var isCancelled = false

    nonisolated init() {}

    func run(_ start: (@escaping Finish) -> @MainActor () -> Void) async throws -> CapturedMedia? {
        guard !isCancelled else { return nil }
        return try await withCheckedThrowingContinuation { continuation in
            let close = start { [self] result in
                guard !isFinished else { return }
                isFinished = true
                self.close = nil
                continuation.resume(with: result)
            }
            guard !isFinished else { return }
            self.close = close
            if isCancelled { close() }
        }
    }

    func cancel() {
        isCancelled = true
        close?()
    }
}
