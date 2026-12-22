import AndroidKit
import Foundation
import SwiftJava
@_spi(Backends) import SwiftCrossUI

// The system share sheet: ACTION_SEND in Intent.createChooser, started for a result through
// SwiftActivityResults, whose result is the only word Android gives that the sheet has closed. It is
// always RESULT_CANCELED, chosen or not, hence ShareResult.closed.
//
// A file goes as a content:// URI of androidx.core.content.FileProvider: another app may not read a
// file:// path of this one. It is copied to cache/scui-share first, the only folder the provider
// serves, and the read grant is explicit -- FLAG_GRANT_READ_URI_PERMISSION on an intent whose ClipData
// names the URI -- so only the app the user picks can read it. The app's manifest must declare the
// provider; testapp/package_android.zsh shows how.
//
// 系統分享表單:Intent.createChooser 包裝的 ACTION_SEND,經由 SwiftActivityResults 以「要結果」的方式啟動；該結果是 Android 唯一
// 告知表單已關閉的訊號，而且不論有沒有選擇都是 RESULT_CANCELED,所以回報 ShareResult.closed。檔案以
// androidx.core.content.FileProvider 的 content:// URI 送出，因為其他 app 不能讀本 app 的 file:// 路徑。它會先複製到
// cache/scui-share(provider 只提供這個資料夾),而且讀取授權是明確的:在 ClipData 指名該 URI 的 intent 上設
// FLAG_GRANT_READ_URI_PERMISSION,所以只有使用者選的 app 能讀。app 的 manifest 必須宣告這個 provider;作法見
// testapp/package_android.zsh。

@JavaClass("androidx.core.content.FileProvider")
class AndroidxFileProvider: JavaObject {}

extension JavaClass<AndroidxFileProvider> {
    /// Throws IllegalArgumentException when no provider has this authority.
    /// 沒有 provider 使用此 authority 時丟出 IllegalArgumentException。
    @JavaStaticMethod
    func getUriForFile(
        _ context: AndroidKit.Context?, _ authority: String, _ file: SharedJavaFile?
    ) throws -> AndroidUri?
}

@JavaClass("java.io.File")
class SharedJavaFile: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(_ path: String, environment: JNIEnvironment? = nil)
}

/// `ClipData.Item(Uri)`, which AndroidKit does not bind. AndroidKit 沒有綁定的 `ClipData.Item(Uri)`。
@JavaClass("android.content.ClipData$Item")
class AndroidUriClipItem: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(_ uri: AndroidUri?, environment: JNIEnvironment? = nil)
}

@JavaClass("java.util.ArrayList")
class SharedJavaList: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(environment: JNIEnvironment? = nil)

    @JavaMethod
    func add(_ element: JavaObject?) -> Bool
}

extension AndroidKit.Intent {
    @JavaMethod
    func putParcelableArrayListExtra(_ name: String, _ value: SharedJavaList?) -> AndroidKit.Intent?
}

extension AndroidKit.Context {
    /// `PackageManager.PERMISSION_GRANTED` (0) or -1.
    @JavaMethod
    func checkUriPermission(_ uri: AndroidUri?, _ pid: Int32, _ uid: Int32, _ modeFlags: Int32) -> Int32
}

extension AndroidBackend: BackendFeatures.ShareSheets {
    private static let shareService = "Intent.createChooser"

    public func presentShareSheet(
        _ request: ShareRequest,
        relativeTo anchor: Widget?,
        window: Window?,
        onPresented: @escaping @MainActor (SharePresentation) -> Void,
        onFinished: @escaping @MainActor (Result<ShareResult, ShareError>) -> Void
    ) {
        let activity = presentingActivity(for: window)
        let package = activity.getPackageName()
        let uris: [AndroidUri]
        do {
            uris = try Self.contentURIs(for: request.files, package: package, activity: activity)
        } catch {
            onFinished(
                .failure(
                    .failed(
                        service: "androidx.core.content.FileProvider",
                        answer: "\(package).scui.share: \(error)")))
            return
        }

        let text = ([request.text].compactMap { $0 } + request.links.map(\.absoluteString))
            .joined(separator: "\n")
        let send = Self.sendIntent(
            text: text, subject: request.subject, uris: uris,
            type: Self.mimeType(of: request.files))
        let title = JavaString(request.title, environment: Self.env).as(CharSequence.self)
        guard
            let chooser = try? JavaClass<AndroidKit.Intent>(environment: Self.env)
                .createChooser(send, title)
        else {
            onFinished(.failure(.failed(service: Self.shareService, answer: "null")))
            return
        }

        var isFinished = false
        let launched = SwiftActivityResults.launch(
            from: activity, .startActivity, input: chooser, environment: Self.env
        ) { _ in
            // The result callback runs on the main thread. / 結果 callback 在主執行緒上執行。
            MainActor.assumeIsolated {
                guard !isFinished else { return }
                isFinished = true
                onFinished(.success(.closed))
            }
        }
        guard launched else {
            onFinished(
                .failure(
                    .failed(service: Self.shareService, answer: "the activity has no result launcher")))
            return
        }

        // The sheet is another activity, so it is up when this one no longer has the focus.
        // 表單是另一個 activity,所以這個 activity 失去焦點時它就出現了。
        Task { @MainActor in
            for _ in 0..<100 where !isFinished && activity.hasWindowFocus() {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            guard !isFinished else { return }
            guard !activity.hasWindowFocus() else {
                isFinished = true
                onFinished(
                    .failure(
                        .failed(
                            service: Self.shareService,
                            answer: "the activity still has the focus after 10 s: no sheet appeared")))
                return
            }
            var evidence = "the activity lost its window focus to the chooser"
            if let uri = uris.first {
                evidence += "; " + Self.grant(of: uri, chooser: chooser, activity: activity)
            }
            onPresented(
                SharePresentation(
                    service: Self.shareService,
                    evidence: evidence,
                    items: (text.isEmpty ? [] : [text]) + uris.map { $0.toString() },
                    dismiss: { Self.closeActivities(above: activity) }
                ))
        }
    }

    /// Copies each file where the provider can serve it. 把每個檔案複製到 provider 能提供的地方。
    private static func contentURIs(
        for files: [Foundation.URL], package: String, activity: AndroidKit.Activity
    ) throws -> [AndroidUri] {
        guard !files.isEmpty else { return [] }
        let root = Foundation.URL(fileURLWithPath: activity.getCacheDir().getPath())
            .appendingPathComponent("scui-share", isDirectory: true)
        // The last share's copies: its target has read them or never will.
        // 上一次分享的複本：目標已經讀過，或永遠不會讀。
        try? FileManager.default.removeItem(at: root)
        let provider = try JavaClass<AndroidxFileProvider>(environment: env)
        return try files.map { file in
            let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let copy = folder.appendingPathComponent(file.lastPathComponent)
            try FileManager.default.copyItem(at: file, to: copy)
            guard
                let uri = try provider.getUriForFile(
                    activity, "\(package).scui.share", SharedJavaFile(copy.path, environment: env))
            else {
                throw HandoffError(description: "getUriForFile returned null for \(copy.path)")
            }
            return uri
        }
    }

    private static func sendIntent(
        text: String, subject: String?, uris: [AndroidUri], type: String
    ) -> AndroidKit.Intent {
        let action = uris.count > 1 ? "SEND_MULTIPLE" : "SEND"
        let intent = AndroidKit.Intent("android.intent.action.\(action)", environment: env)
        _ = intent.setType(uris.isEmpty ? "text/plain" : type)
        if !text.isEmpty { _ = intent.putExtra("android.intent.extra.TEXT", text) }
        if let subject { _ = intent.putExtra("android.intent.extra.SUBJECT", subject) }
        guard let first = uris.first else { return intent }

        if uris.count == 1 {
            _ = intent.putExtra("android.intent.extra.STREAM", first.as(Parcelable.self))
        } else {
            let list = SharedJavaList(environment: env)
            for uri in uris { _ = list.add(uri) }
            _ = intent.putParcelableArrayListExtra("android.intent.extra.STREAM", list)
        }
        // FLAG_GRANT_READ_URI_PERMISSION covers what ClipData names, not EXTRA_STREAM.
        // FLAG_GRANT_READ_URI_PERMISSION 涵蓋 ClipData 指名的 URI,而不是 EXTRA_STREAM。
        let clip = ClipData(
            JavaString("files", environment: env).as(CharSequence.self), [type],
            AndroidUriClipItem(first, environment: env).as(ClipData.Item.self), environment: env)
        for uri in uris.dropFirst() {
            clip.addItem(AndroidUriClipItem(uri, environment: env).as(ClipData.Item.self))
        }
        intent.setClipData(clip)
        _ = intent.addFlags(1)
        return intent
    }

    /// The MIME type all `files` have, else `*/*`. 所有 `files` 共同的 MIME type,否則為 `*/*`。
    private static func mimeType(of files: [Foundation.URL]) -> String {
        let map = try? JavaClass<NullableMimeTypeMap>(environment: env).getSingleton()
        let types = Set(
            files.map {
                map?.getMimeTypeFromExtension($0.pathExtension.lowercased())?.toString()
                    ?? "application/octet-stream"
            })
        return types.count == 1 ? types.first! : "*/*"
    }

    /// What Android answers about the sheet's right to read `uri`.
    /// Android 對表單能否讀取 `uri` 的回答。
    private static func grant(
        of uri: AndroidUri, chooser: AndroidKit.Intent, activity: AndroidKit.Activity
    ) -> String {
        guard let manager = activity.getPackageManager(),
            let component = chooser.resolveActivity(manager)
        else { return "the chooser's package is not visible to this app" }
        let package = component.getPackageName()
        guard let uid = try? manager.getPackageUid(package, 0) else {
            return "no uid for \(package)"
        }
        let answer = activity.checkUriPermission(uri, -1, uid, 1)
        return "read grant on \(uri.toString()) for \(package) (uid \(uid)): "
            + (answer == 0 ? "granted" : "denied")
    }

    /// Brings `activity` back with everything above it in the task finished, the sheet included.
    /// 讓 `activity` 回到前面，並結束 task 中在它之上的一切，包括表單。
    private static func closeActivities(above activity: AndroidKit.Activity) {
        let intent = AndroidKit.Intent(environment: env)
        _ = intent.setClassName(activity.getPackageName(), activity.getClass().getName())
        // FLAG_ACTIVITY_CLEAR_TOP | FLAG_ACTIVITY_SINGLE_TOP: onNewIntent, not a new activity.
        // onNewIntent,而不是新的 activity。
        _ = intent.addFlags(0x0400_0000 | 0x2000_0000)
        activity.startActivity(intent)
    }
}
