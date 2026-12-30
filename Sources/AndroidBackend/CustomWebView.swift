import SwiftJava
import AndroidKit

@JavaClass(
    "dev.swiftcrossui.androidbackend.CustomWebView",
    extends: AndroidKit.WebView.self
)
class CustomWebView: AndroidKit.WebView {
    @JavaMethod
    @_nonoverride convenience init(
        _ activity: Activity?,
        environment: JNIEnvironment? = nil
    )

    @JavaMethod
    func setOnNavigate(_ action: SwiftAction?)

    @JavaMethod
    func setOnPermissionRequest(_ callback: SwiftCallback?)

    @JavaMethod
    func getLoadingUrl() -> JavaString?

    // For a WebPage; see AndroidBackend+WebPages.swift. 給 WebPage 用；見 AndroidBackend+WebPages.swift。

    @JavaMethod
    func getPageId() -> Int32

    @JavaMethod
    func startPage(_ id: Int32, _ callback: SwiftCallback?, _ decidesNavigations: Bool)

    /// URL, title, the current entry's index, then title, URL and original URL of each entry.
    /// URL、標題、目前項目的索引，然後是每個項目的標題、URL 與原始 URL。
    @JavaMethod
    func pageState() -> [String]

    @JavaMethod
    func reloadPage(_ fromOrigin: Bool)

    @JavaMethod
    func evaluatePage(_ script: String, _ token: String)
}
