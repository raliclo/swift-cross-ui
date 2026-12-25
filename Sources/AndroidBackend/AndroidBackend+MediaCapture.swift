import AndroidKit
import Foundation
import SwiftJava
@_spi(Backends) import SwiftCrossUI

// A photo on Android: the device's camera app, MediaStore.ACTION_IMAGE_CAPTURE, started for a result. It writes to
// a content:// URI of this app's FileProvider, the one the share sheet uses (AndroidBackend+ShareSheet.swift), and
// the app's manifest must declare that provider. The write grant is explicit and for that one file.
//
// An app needs no permission for this -- unless its manifest declares CAMERA, for a CameraPreview or a web view:
// then Android throws a SecurityException until the user has granted it, and it is asked for here.
//
// Android 上的拍照：以「要結果」的方式啟動裝置的相機 app,MediaStore.ACTION_IMAGE_CAPTURE。它寫入本 app 的 FileProvider 的 content:// URI,與分享表單所用的是同一個 provider
// (AndroidBackend+ShareSheet.swift),app 的 manifest 必須宣告它。寫入授權是明確的，而且只限那一個檔案。app 不需要任何權限——除非它的 manifest 為了 CameraPreview 或
// 網頁視圖宣告了 CAMERA:此時在使用者授予之前 Android 會丟出 SecurityException,所以在這裡要求它。

extension AndroidBackend: BackendFeatures.MediaCaptures {
    private static func captureReport(_ call: String, _ answer: String) -> DeviceServiceReport {
        DeviceServiceReport(service: "MediaStore.ACTION_IMAGE_CAPTURE", call: call, answer: answer)
    }

    public func captureMedia(
        window: Window?,
        onFinished: @escaping @MainActor (Result<CapturedMedia?, CameraError>) -> Void
    ) -> @MainActor () -> Void {
        let activity = presentingActivity(for: window)
        let feature = "android.hardware.camera.any"
        guard activity.getPackageManager()?.hasSystemFeature(feature) == true else {
            onFinished(
                .failure(
                    .unavailable(
                        DeviceServiceReport(
                            service: "PackageManager", call: "hasSystemFeature(\(feature))",
                            answer: "false"))))
            return {}
        }
        startCamera(from: activity, mayAsk: true, onFinished: onFinished)
        return { Self.closeActivities(above: activity) }
    }

    private func startCamera(
        from activity: AndroidKit.Activity, mayAsk: Bool,
        onFinished: @escaping @MainActor (Result<CapturedMedia?, CameraError>) -> Void
    ) {
        let cache = Foundation.URL(fileURLWithPath: Self.activity.getCacheDir().getPath())
        // The provider serves this folder only. / provider 只提供這個資料夾。
        let folder = cache.appendingPathComponent("scui-share/camera-\(UUID().uuidString)", isDirectory: true)
        let file = folder.appendingPathComponent("photo.jpg")
        let callback = SwiftCallback(environment: Self.env) { event, arguments in
            guard event == .activityResult else { return nil }
            // The result callback runs on the main thread. / 結果 callback 在主執行緒上執行。
            nonisolated(unsafe) let result = arguments.first ?? nil
            MainActor.assumeIsolated {
                let code = result?.as(AndroidxActivityResult.self)?.getResultCode() ?? 0
                log("captureMedia: the camera app returned \(result?.toString() ?? "null")")
                onFinished(Self.photo(at: file, in: cache, resultCode: code))
                try? FileManager.default.removeItem(at: folder)
            }
            return nil
        }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard
                let uri = try JavaClass<AndroidxFileProvider>(environment: Self.env).getUriForFile(
                    activity, "\(activity.getPackageName()).scui.share",
                    SharedJavaFile(file.path, environment: Self.env))
            else {
                return onFinished(.failure(.failed(Self.captureReport("getUriForFile", "null"))))
            }
            let intent = AndroidKit.Intent("android.media.action.IMAGE_CAPTURE", environment: Self.env)
            _ = intent.putExtra("output", uri.as(Parcelable.self))
            intent.setClipData(
                ClipData(
                    JavaString("photo", environment: Self.env).as(CharSequence.self), ["image/jpeg"],
                    AndroidUriClipItem(uri, environment: Self.env).as(ClipData.Item.self),
                    environment: Self.env))
            _ = intent.addFlags(3)  // FLAG_GRANT_READ_URI_PERMISSION | FLAG_GRANT_WRITE_URI_PERMISSION
            guard
                try JavaClass<CheckedActivityResults>(environment: Self.env).launch(
                    activity, SwiftActivityResults.Contract.startActivity.rawValue, intent, callback)
            else {
                return onFinished(
                    .failure(
                        .failed(
                            Self.captureReport(
                                "startActivityForResult", "the activity has no result launcher"))))
            }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            let report = Self.captureReport("startActivityForResult", "\(error)")
            guard "\(error)".contains("SecurityException") else {
                return onFinished(.failure(.failed(report)))
            }
            guard mayAsk else { return onFinished(.failure(.notAuthorized(.denied, report))) }
            requestCameraPermission { [self] status in
                if status == .authorized {
                    startCamera(from: activity, mayAsk: false, onFinished: onFinished)
                } else {
                    onFinished(.failure(.notAuthorized(status, report)))
                }
            }
        }
    }

    /// Out of the folder the provider serves, to a place of its own. 從 provider 提供的資料夾移到它自己的位置。
    private static func photo(
        at file: Foundation.URL, in cache: Foundation.URL, resultCode: Int32
    ) -> Result<CapturedMedia?, CameraError> {
        // Nothing is written before the user keeps the photo, so a file is a photo whatever the code says; the
        // emulator's camera app saved one and answered RESULT_CANCELED (API 36, 2026-12-25).
        // 使用者保留照片之前不會寫入任何東西，所以不論結果碼為何，有檔案就是有照片；模擬器的相機 app 存了照片卻回答 RESULT_CANCELED(API 36,2026-12-25)。
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
        guard resultCode == -1 || size > 0 else { return .success(nil) }  // RESULT_OK
        do {
            guard size > 0 else {
                return .failure(.failed(captureReport("RESULT_OK", "the camera app left an empty file")))
            }
            let photo = try CapturedMedia.newFile(extension: "jpg", in: cache)
            try FileManager.default.moveItem(at: file, to: photo)
            return .success(CapturedMedia(url: photo, mimeType: "image/jpeg"))
        } catch {
            return .failure(.failed(captureReport("RESULT_OK", "\(error)")))
        }
    }
}
