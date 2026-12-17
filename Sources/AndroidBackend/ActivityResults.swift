import AndroidKit
import Foundation
import SwiftJava

// The three file dialogs -- open documents, open a folder, create a document -- run through
// `SwiftActivityResults` (START_ACTIVITY, OPEN_DOCUMENT_TREE and CREATE_DOCUMENT). What
// `activityresults/FilesActivityContract.kt` did for the open dialog, building the intent and
// reading the result, is `OpenDocumentsRequest` below.
//
// A second request on the same contract before the first answers replaces the first one's
// callback (`SwiftActivityResults.launch` keeps one pending callback per contract), and each
// completion hands its result to the dialog's static handler, which a second request has also
// replaced. That is what the three Kotlin callbacks did: one shared object per dialog, reporting to
// whichever handler was set last.
//
// 三個檔案對話框——開啟文件、開啟資料夾、建立文件——經由 `SwiftActivityResults`(START_ACTIVITY、OPEN_DOCUMENT_TREE
// 與 CREATE_DOCUMENT)執行。`activityresults/FilesActivityContract.kt` 為開啟對話框做的事(建立 intent、讀取結果)就是
// 下方的 `OpenDocumentsRequest`。同一個 contract 在第一個要求回覆前收到第二個要求時，會取代第一個的 callback
// (`SwiftActivityResults.launch` 每個 contract 只保留一個等待中的 callback),而每個 completion 都把結果交給對話框的
// static handler——那也已被第二個要求取代。這正是三個 Kotlin callback 的行為：每個對話框一個共用物件，回報給最後設定的 handler。

/// `android.net.Uri`. AndroidKit binds it in AndroidNet, which its `AndroidKit` product does not
/// re-export. AndroidKit 把它綁在 AndroidNet,而 `AndroidKit` product 沒有重新匯出那個模組。
@JavaClass("android.net.Uri")
class AndroidUri: JavaObject {}

extension JavaClass<AndroidUri> {
    @JavaStaticMethod
    func parse(_ uriString: String) -> AndroidUri?
}

/// StartActivityForResult's result. StartActivityForResult 的結果。
@JavaClass("androidx.activity.result.ActivityResult")
class AndroidxActivityResult: JavaObject {
    @JavaMethod
    func getResultCode() -> Int32

    @JavaMethod
    func getData() -> AndroidKit.Intent?
}

extension AndroidKit.Intent {
    /// Not bound by AndroidKit (Uri). AndroidKit 沒有綁定(Uri)。
    @JavaMethod
    func getData() -> AndroidUri?
}

/// `MimeTypeMap` with a nullable answer: AndroidKit declares `getMimeTypeFromExtension` as
/// returning a non-optional `String`, and an extension Android does not know returns null.
/// 回答可為 null 的 `MimeTypeMap`:AndroidKit 把 `getMimeTypeFromExtension` 宣告成回傳非 optional 的 `String`,
/// 而 Android 不認得的副檔名回傳的是 null。
@JavaClass("android.webkit.MimeTypeMap")
class NullableMimeTypeMap: JavaObject {
    @JavaMethod
    func getMimeTypeFromExtension(_ fileExtension: String) -> JavaString?
}

extension JavaClass<NullableMimeTypeMap> {
    @JavaStaticMethod
    func getSingleton() -> NullableMimeTypeMap?
}

@JavaInterface("android.database.Cursor")
struct AndroidCursor {
    @JavaMethod
    func moveToFirst() -> Bool

    @JavaMethod
    func getString(_ column: Int32) -> JavaString?

    @JavaMethod
    func close()
}

extension AndroidKit.ContentResolver {
    @JavaMethod
    func query(
        _ uri: AndroidUri?,
        _ projection: [String],
        _ selection: JavaString?,
        _ selectionArgs: [String],
        _ sortOrder: JavaString?
    ) -> AndroidCursor?
}

/// The open-documents intent and how to read its answer; what `FilesActivityContract.kt` did,
/// because `ActivityResultContracts.OpenMultipleDocuments` does not set the starting directory.
///
/// **Why some answers are checked by name.** The picker filters by the MIME type the storage
/// provider reports, and an extension Android does not know (`swift`) is reported as
/// application/octet-stream -- measured on the API 36 emulator 2026-10-07: under text/plain,
/// also-text.swift is disabled. So octet-stream is added when an allowed extension has no MIME
/// type, and what comes back is then checked by name, or every unknown binary file would pass.
///
/// 開啟文件的 intent 以及如何讀取它的回覆；即 `FilesActivityContract.kt` 做的事，因為
/// `ActivityResultContracts.OpenMultipleDocuments` 不會設定起始目錄。**為何有些回覆要依檔名檢查。** 選擇器依 storage
/// provider 回報的 MIME 過濾，而 Android 不認得的副檔名(`swift`)會被報成 application/octet-stream——2026-10-07 在 API 36
/// 模擬器上實測:text/plain 之下 also-text.swift 是停用的。因此當某個允許的副檔名沒有 MIME 時就加上 octet-stream,回來的
/// 結果再依檔名檢查，否則每一個未知的二進位檔都會通過。
struct OpenDocumentsRequest {
    let intent: AndroidKit.Intent
    /// Lowercased; empty when every allowed extension has a MIME type. 小寫；每個副檔名都有 MIME 時為空。
    let checkedExtensions: Set<String>

    /// `extensions` is every extension the allowed types accept, their own and the narrower ones
    /// that also count (`ContentType.conformingFileExtensions`).
    /// `extensions` 是允許的型別接受的每一個副檔名：它們自己的，以及也算數的較窄型別的(`ContentType.conformingFileExtensions`)。
    init(
        allowMultiple: Bool,
        mimeTypes: [String],
        rootDirectory: String?,
        extensions: [String],
        environment: JNIEnvironment?
    ) {
        var types: [String] = []
        func add(_ type: String) {
            if !types.contains(type) { types.append(type) }
        }
        mimeTypes.forEach(add)

        var unknownExtension = false
        if !types.isEmpty {
            let map = try? JavaClass<NullableMimeTypeMap>(environment: environment).getSingleton()
            for fileExtension in extensions {
                if let mime = map?.getMimeTypeFromExtension(fileExtension.lowercased())?.toString() {
                    add(mime)
                } else {
                    unknownExtension = true
                }
            }
        }
        if unknownExtension { add("application/octet-stream") }
        checkedExtensions = unknownExtension ? Set(extensions.map { $0.lowercased() }) : []

        // Intent.ACTION_OPEN_DOCUMENT, CATEGORY_OPENABLE, EXTRA_ALLOW_MULTIPLE, EXTRA_MIME_TYPES and
        // DocumentsContract.EXTRA_INITIAL_URI, by value.
        // 以值寫出 Intent.ACTION_OPEN_DOCUMENT、CATEGORY_OPENABLE、EXTRA_ALLOW_MULTIPLE、EXTRA_MIME_TYPES 與
        // DocumentsContract.EXTRA_INITIAL_URI。
        let intent = AndroidKit.Intent("android.intent.action.OPEN_DOCUMENT", environment: environment)
        _ = intent.addCategory("android.intent.category.OPENABLE")
        _ = intent.putExtra("android.intent.extra.ALLOW_MULTIPLE", allowMultiple)
        switch types.count {
            case 0:
                _ = intent.setType("*/*")
            case 1:
                _ = intent.setType(types[0])
            default:
                _ = intent.setType("*/*")
                _ = intent.putExtra("android.intent.extra.MIME_TYPES", types)
        }
        if let rootDirectory,
            let uri = try? JavaClass<AndroidUri>(environment: environment).parse(rootDirectory)
        {
            _ = intent.putExtra("android.provider.extra.INITIAL_URI", uri.as(Parcelable.self))
        }
        self.intent = intent
    }

    /// The chosen documents' URIs, in order and without repeats; none when the picker was
    /// cancelled. 選中文件的 URI,依序、不重複；選擇器被取消時為空。
    func uriStrings(from result: JavaObject?, resolver: AndroidKit.ContentResolver?) -> [String] {
        // Activity.RESULT_OK.
        guard let result = result?.as(AndroidxActivityResult.self),
            result.getResultCode() == -1,
            let data = result.getData()
        else { return [] }

        var chosen: [(string: String, uri: AndroidUri)] = []
        func add(_ uri: AndroidUri?) {
            guard let uri else { return }
            let string = uri.toString()
            if !chosen.contains(where: { $0.string == string }) { chosen.append((string, uri)) }
        }
        add(data.getData())
        if let clip = data.getClipData() {
            for index in 0..<clip.getItemCount() {
                add(clip.getItemAt(index)?.getUri())
            }
        }

        guard !checkedExtensions.isEmpty else { return chosen.map(\.string) }
        return chosen.compactMap { entry in
            let name = Self.displayName(of: entry.uri, resolver: resolver)
            let fileExtension = name.map { name -> String in
                guard let dot = name.lastIndex(of: ".") else { return "" }
                return String(name[name.index(after: dot)...]).lowercased()
            }
            if let fileExtension, checkedExtensions.contains(fileExtension) { return entry.string }
            log(
                "open dialog: \(name ?? entry.string) is not one of \(checkedExtensions.sorted()); "
                    + "the picker offered it only as application/octet-stream"
            )
            return nil
        }
    }

    /// OpenableColumns.DISPLAY_NAME of `uri`.
    static func displayName(of uri: AndroidUri, resolver: AndroidKit.ContentResolver?) -> String? {
        guard let cursor = resolver?.query(uri, ["_display_name"], nil, [], nil) else { return nil }
        defer { cursor.close() }
        return cursor.moveToFirst() ? cursor.getString(0)?.toString() : nil
    }
}

extension AndroidBackend {
    /// Starts a file dialog; logs when nothing could be launched (no registration).
    /// 啟動一個檔案對話框；沒有啟動任何東西時(尚未註冊)記錄下來。
    func launchFileDialog(
        from activity: AndroidKit.Activity?,
        _ contract: SwiftActivityResults.Contract,
        input: JavaObject?,
        completion: @escaping (JavaObject?) -> Void
    ) {
        let launched = SwiftActivityResults.launch(
            from: activity,
            contract,
            input: input,
            environment: Self.env,
            completion: completion
        )
        if !launched {
            log("file dialog: contract \(contract.rawValue) has no launcher; nothing was shown")
        }
    }

    static func deliverOpenedDocuments(_ uriStrings: [String]) {
        // A string Foundation cannot parse is logged and left out, not fatal:
        // one odd URI from a document provider must not end the app.
        // Foundation 解析不了的字串會被記錄並略過，而不是中止：文件提供者給的一個怪 URI 不該結束 app。
        fileDialogCallback?(uriStrings.compactMap {
            guard let url = Foundation.URL(string: $0) else {
                log("file dialog: could not convert Uri to Foundation.URL, skipped: \($0)")
                return nil
            }
            return url
        })
        fileDialogCallback = nil
    }

    static func deliverChosenFolder(_ uriString: String?) {
        // As above; the handler gets nil, the same as a cancelled dialog.
        // 同上;handler 收到 nil,與取消對話框相同。
        folderDialogCallback?(uriString.flatMap {
            guard let url = Foundation.URL(string: $0) else {
                log("folder dialog: could not convert Uri to Foundation.URL: \($0)")
                return nil
            }
            return url
        })
        folderDialogCallback = nil
    }

    static func deliverSavedDocument(_ uriString: String?) {
        saveDialogCallback?(uriString)
        saveDialogCallback = nil
    }
}
