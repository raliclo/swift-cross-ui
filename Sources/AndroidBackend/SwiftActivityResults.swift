import AndroidKit
import SwiftJava

/// The Swift side of `Kotlin/SwiftActivityResults.kt`, which carries the notes.
/// `Kotlin/SwiftActivityResults.kt` 的 Swift 側；說明在那個檔案裡。
@JavaClass("dev.swiftcrossui.androidbackend.SwiftActivityResults")
class SwiftActivityResults: JavaObject {}

extension SwiftActivityResults {
    /// The contracts, numbered as in `SwiftActivityResults.kt`, which must change with them.
    /// contract 編號同 `SwiftActivityResults.kt`,必須一起改。
    struct Contract: RawRepresentable, Equatable {
        let rawValue: Int32

        /// Intent -> ActivityResult.
        static let startActivity = Contract(rawValue: 0)
        /// String[] of MIME types -> List<Uri>.
        static let openDocuments = Contract(rawValue: 1)
        /// Uri? (initial location) -> Uri?.
        static let openDocumentTree = Contract(rawValue: 2)
        /// String (suggested name) -> Uri?.
        static let createDocument = Contract(rawValue: 3)
        /// String[] of permissions -> Map<String, Boolean>.
        static let requestPermissions = Contract(rawValue: 4)
        /// Uri (where to write) -> Boolean.
        static let takePicture = Contract(rawValue: 5)
        /// String (MIME type) -> List<Uri>.
        static let getMultipleContents = Contract(rawValue: 6)
        /// IntentSenderRequest -> ActivityResult.
        static let startIntentSender = Contract(rawValue: 7)
    }
}

extension JavaClass<SwiftActivityResults> {
    /// Once, before `activity` starts. 只呼叫一次，在 `activity` 啟動之前。
    @JavaStaticMethod
    func register(_ activity: FragmentActivity?)

    @JavaStaticMethod
    func launch(
        _ activity: AndroidKit.Activity?,
        _ contract: Int32,
        _ input: JavaObject?,
        _ callback: SwiftCallback?
    ) -> Bool
}

extension SwiftActivityResults {
    /// Starts `contract` with `input` from `activity`; `completion` gets the contract's result
    /// unconverted. False when nothing was launched, and then `completion` is not called.
    /// 從 `activity` 以 `input` 啟動 `contract`;`completion` 收到未轉換的 contract 結果。沒有啟動任何東西時回傳 false,此時
    /// `completion` 不會被呼叫。
    static func launch(
        from activity: AndroidKit.Activity?,
        _ contract: Contract,
        input: JavaObject?,
        environment: JNIEnvironment? = nil,
        completion: @escaping (JavaObject?) -> Void
    ) -> Bool {
        let callback = SwiftCallback(environment: environment) { event, args in
            if event == .activityResult {
                completion(args.first ?? nil)
            }
            return nil
        }
        // swiftlint:disable:next force_try
        return try! JavaClass<SwiftActivityResults>(environment: environment)
            .launch(activity, contract.rawValue, input, callback)
    }
}
