import AndroidKit
import AndroidOS
import Foundation
import JavaLang
import SwiftJava
@_spi(Backends) import SwiftCrossUI

// The system photo picker, MediaStore.ACTION_PICK_IMAGES (API 33), without a permission: the app may
// read the chosen items and nothing else. androidx's PickVisualMedia starts the same intent, and like it
// an older Android gets ACTION_OPEN_DOCUMENT.
//
// An item is a content:// URI that Foundation cannot read, and can be in the cloud: loading it copies it
// to the cache on a thread of its own, through a file descriptor, never whole in memory.
//
// 系統照片選擇器 MediaStore.ACTION_PICK_IMAGES(API 33),不需要權限:app 只能讀取被選中的項目。androidx 的 PickVisualMedia 啟動的是同一個
// intent,較舊的 Android 也同樣改用 ACTION_OPEN_DOCUMENT。項目是 Foundation 讀不了的 content:// URI,而且可能在雲端：載入時經由 file descriptor,
// 在自己的執行緒上複製到 cache,不會整個放進記憶體。

extension JavaClass<AndroidMediaStore> {
    @JavaStaticMethod
    func getPickImagesMaxLimit() -> Int32
}

@JavaClass("android.provider.MediaStore")
class AndroidMediaStore: JavaObject {}

@JavaClass("android.os.Build$VERSION")
class AndroidBuildVersion: JavaObject {}

extension JavaClass<AndroidBuildVersion> {
    @JavaStaticField(isFinal: true)
    var SDK_INT: Int32
}

extension AndroidKit.ContentResolver {
    @JavaMethod
    func getType(_ uri: AndroidUri?) -> JavaString?

    /// Throws when the item is gone or the grant is. 項目或授權已不存在時丟出例外。
    @JavaMethod
    func openFileDescriptor(_ uri: AndroidUri?, _ mode: String) throws -> ParcelFileDescriptor?
}

@JavaClass("java.lang.Thread")
class PickerThread: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(_ target: JavaLang.Runnable?, environment: JNIEnvironment? = nil)

    @JavaMethod
    func start()
}

/// `SwiftActivityResults` once more, for an intent that may have no activity: `launch` there throws
/// ActivityNotFoundException, and the binding used for the app's own intents ends the process.
/// 再次綁定 `SwiftActivityResults`,供可能沒有 activity 處理的 intent 使用：那時 `launch` 會丟出 ActivityNotFoundException,而給 app 自己
/// 的 intent 使用的那個綁定會讓行程結束。
@JavaClass("dev.swiftcrossui.androidbackend.SwiftActivityResults")
class CheckedActivityResults: JavaObject {}

extension JavaClass<CheckedActivityResults> {
    @JavaStaticMethod
    func launch(
        _ activity: AndroidKit.Activity?, _ contract: Int32, _ input: JavaObject?,
        _ callback: SwiftCallback?
    ) throws -> Bool
}

@JavaClass("android.app.TaskInfo")
class PickerTaskInfo: JavaObject {
    @JavaField(isFinal: false)
    var topActivity: PickerComponentName?
}

@JavaClass("android.content.ComponentName")
class PickerComponentName: JavaObject {
    @JavaMethod
    func flattenToShortString() -> String
}

extension AndroidBackend {
    static var apiLevel: Int32 {
        (try? JavaClass<AndroidBuildVersion>(environment: env).SDK_INT) ?? 0
    }

    /// The URIs an activity result carries, in order; none when it was cancelled.
    /// activity result 所帶的 URI,依序；被取消時為空。
    static func chosenURIs(in result: JavaObject?) -> [AndroidUri] {
        guard let result = result?.as(AndroidxActivityResult.self), result.getResultCode() == -1,
            let data = result.getData()
        else { return [] }
        // The first of several may be in both places. / 多個項目中的第一個可能同時出現在兩處。
        if let clip = data.getClipData() {
            return (0..<clip.getItemCount()).compactMap { clip.getItemAt($0)?.getUri() }
        }
        return data.getData().map { [$0] } ?? []
    }

    /// The activity on top of this app's task, e.g.
    /// "com.android.contactspicker/.ContactsPickerActivity"; another app's too, since
    /// a picker started for a result joins the task.
    /// 此 app 的 task 最上層的 activity;也可能屬於其他 app,因為為取得結果而啟動的選擇器會加入這個 task。
    private static func topActivity(of activity: AndroidKit.Activity) -> String? {
        let manager = activity.getSystemService("activity")?.as(ActivityManager.self)
        guard let tasks = manager?.getAppTasks(), tasks.size() > 0 else { return nil }
        return tasks.get(0)?.getTaskInfo()?.as(PickerTaskInfo.self)?.topActivity?.flattenToShortString()
    }

    /// Starts a picker activity for a result, and says when it is in front.
    /// 為取得結果啟動選擇器 activity,並在它出現於前方時告知。
    func launchPicker(
        _ intent: AndroidKit.Intent,
        service: String,
        window: Window?,
        onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
        onFailed: @escaping @MainActor (SystemPickerError) -> Void,
        onResult: @escaping @MainActor (JavaObject?) -> Void
    ) {
        let activity = presentingActivity(for: window)
        func failed(_ answer: String) -> SystemPickerError {
            .failed(DeviceServiceReport(service: service, call: "startActivityForResult", answer: answer))
        }
        var isFinished = false
        let callback = SwiftCallback(environment: Self.env) { event, arguments in
            guard event == .activityResult else { return nil }
            // The result callback runs on the main thread. / 結果 callback 在主執行緒上執行。
            nonisolated(unsafe) let result = arguments.first ?? nil
            MainActor.assumeIsolated {
                guard !isFinished else { return }
                isFinished = true
                onResult(result)
            }
            return nil
        }
        do {
            // Not asked first whether an activity handles it: Android hides other apps' activities
            // from an app that does not list them in <queries>, and starts them all the same.
            // 不先詢問是否有 activity 能處理:Android 對沒有在 <queries> 列出的 app 隱藏其他 app 的 activity,但照樣能啟動它們。
            let contract = SwiftActivityResults.Contract.startActivity.rawValue
            guard
                try JavaClass<CheckedActivityResults>(environment: Self.env)
                    .launch(activity, contract, intent, callback)
            else {
                onFailed(failed("the activity has no result launcher"))
                return
            }
        } catch {
            let report = DeviceServiceReport(
                service: service, call: "startActivityForResult", answer: "\(error)")
            onFailed("\(error)".contains("ActivityNotFound") ? .unavailable(report) : .failed(report))
            return
        }
        // The picker is another activity, so it is up when this one no longer has the focus.
        // 選擇器是另一個 activity,所以這個 activity 失去焦點時它就出現了。
        Task { @MainActor in
            for _ in 0..<100 where !isFinished && activity.hasWindowFocus() {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            guard !isFinished else { return }
            guard !activity.hasWindowFocus() else {
                isFinished = true
                onFailed(failed("the activity still has the focus after 10 s: no picker appeared"))
                return
            }
            // Which activity it is, once that no longer changes: one can start another, and a chooser that
            // says no app can do this covers the window just as a picker does (API 37, 2026-12-24).
            // 是哪個 activity,等它不再改變之後才讀：它可能再啟動另一個，而表示沒有 app 能做這件事的選單，與選擇器一樣會蓋住視窗(API 37,2026-12-24)。
            var top = Self.topActivity(of: activity)
            for _ in 0..<10 where !isFinished {
                try? await Task.sleep(nanoseconds: 400_000_000)
                let now = Self.topActivity(of: activity)
                if now == top { break }
                top = now
            }
            guard !isFinished else { return }
            onPresented(
                SystemPickerPresentation(
                    service: service, evidence: "\(top ?? "an unknown activity") took the window's focus"
                ) { Self.closeActivities(above: activity) })
        }
    }

    /// Runs `work` on a Java thread of its own, with that thread's environment.
    /// 在自己的 Java 執行緒上執行 `work`,並給它該執行緒的 environment。
    static func onJavaThread(_ work: @escaping @Sendable (JNIEnvironment) -> Void) {
        let environment = env!
        var pointer: JavaVMPointer?
        _ = environment.interface.GetJavaVM(environment, &pointer)
        guard let pointer else { return }
        let machine = JavaVirtualMachine(adoptingJVM: pointer)
        let callback = SwiftCallback(environment: environment) { event, _ in
            // Attached already, being Java's: only looked up. / 這是 Java 的執行緒，已經 attach:只是查詢。
            if event == .run, let environment = try? machine.environment() { work(environment) }
            return nil
        }
        PickerThread(callback.as(JavaLang.Runnable.self), environment: environment).start()
    }
}

/// A Java object to be used on another thread, with that thread's environment.
/// 要在另一個執行緒上、以該執行緒的 environment 使用的 Java 物件。
private struct JavaGlobal: @unchecked Sendable {
    let object: JavaObject
}

extension AndroidBackend: BackendFeatures.PhotoPickers {
    public func presentPhotoPicker(
        _ request: PhotoPickerRequest,
        window: Window?,
        onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
        onFinished: @escaping @MainActor (Result<[PhotosPickerItem], SystemPickerError>) -> Void
    ) {
        let types = request.filter.mimeTypes
        let intent: AndroidKit.Intent
        let service: String
        if Self.apiLevel >= 33 {
            service = "MediaStore.ACTION_PICK_IMAGES"
            intent = AndroidKit.Intent("android.provider.action.PICK_IMAGES", environment: Self.env)
            // No type is images and videos. / 不指定型別就是圖片與影片。
            if types.count == 1 { _ = intent.setType(types[0]) }
            let limit =
                (try? JavaClass<AndroidMediaStore>(environment: Self.env).getPickImagesMaxLimit()) ?? 100
            let maximum = min(request.maxSelectionCount.map { Int32(clamping: $0) } ?? limit, limit)
            // 1 is refused: a single choice is the picker without the extra. / 不接受 1:單選就是不帶這個 extra 的選擇器。
            if maximum > 1 { _ = intent.putExtra("android.provider.extra.PICK_IMAGES_MAX", maximum) }
        } else {
            service = "Intent.ACTION_OPEN_DOCUMENT"
            intent = OpenDocumentsRequest(
                allowMultiple: request.maxSelectionCount != 1, mimeTypes: types, rootDirectory: nil,
                extensions: [], environment: Self.env
            ).intent
        }
        launchPicker(
            intent, service: service, window: window, onPresented: onPresented,
            onFailed: { onFinished(.failure($0)) }
        ) { result in
            var uris = Self.chosenURIs(in: result)
            if let maximum = request.maxSelectionCount, uris.count > maximum {
                log("photo picker: \(uris.count) chosen, the first \(maximum) kept")  // ACTION_OPEN_DOCUMENT only
                uris = Array(uris.prefix(maximum))
            }
            onFinished(.success(uris.map(Self.photo)))
        }
    }

    private static func photo(_ uri: AndroidUri) -> PhotosPickerItem {
        let resolver = activity.getContentResolver()
        let type = resolver?.getType(uri)?.toString()
        let name = OpenDocumentsRequest.displayName(of: uri, resolver: resolver)
        let fileExtension = name.map { ($0 as NSString).pathExtension } ?? ""
        let (string, folder) = (uri.toString(), activity.getCacheDir().getPath())
        let global = resolver.map { JavaGlobal(object: $0) }
        return PhotosPickerItem(
            suggestedName: name,
            supportedContentTypes: [
                PhotosPickerItem.contentType(
                    fileExtension: fileExtension.isEmpty
                        ? type?.split(separator: "/").last.map(String.init) ?? "" : fileExtension,
                    mimeType: type)
            ],
            isCopy: true
        ) {
            try await withCheckedThrowingContinuation { continuation in
                Task { @MainActor in
                    onJavaThread { environment in
                        continuation.resume(
                            with: Result {
                                try copy(
                                    string, named: name ?? "photo", resolver: global, folder: folder,
                                    environment: environment)
                            })
                    }
                }
            }
        }
    }

    private nonisolated static func copy(
        _ uri: String, named name: String, resolver: JavaGlobal?, folder: String,
        environment: JNIEnvironment
    ) throws -> Foundation.URL {
        func failed(_ call: String, _ answer: String) -> SystemPickerError {
            .failed(DeviceServiceReport(service: "ContentResolver", call: "\(call)(\(uri))", answer: answer))
        }
        let descriptor: Int32
        do {
            let resolver = resolver.map {
                AndroidKit.ContentResolver(javaThis: $0.object.javaThis, environment: environment)
            }
            let uri = try JavaClass<AndroidUri>(environment: environment).parse(uri)
            guard let file = try resolver?.openFileDescriptor(uri, "r") else {
                throw failed("openFileDescriptor", "null")
            }
            descriptor = file.detachFd()
        } catch let error as SystemPickerError {
            throw error
        } catch {
            throw failed("openFileDescriptor", "\(error)")
        }
        let input = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        let directory = Foundation.URL(fileURLWithPath: folder)
            .appendingPathComponent("scui-photos/\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let copy = directory.appendingPathComponent(name.replacingOccurrences(of: "/", with: "_"))
        try Data().write(to: copy)
        let output = try FileHandle(forWritingTo: copy)
        defer { try? output.close() }
        while let chunk = try input.read(upToCount: 1 << 20), !chunk.isEmpty {
            try output.write(contentsOf: chunk)
        }
        return copy
    }
}
