import Foundation

// An activity as a URL. Where a system has no service that carries an activity, it still carries a URL, and a URL with
// the app's own scheme opens the app: protocol activation on Windows, a VIEW intent on Android, an x-scheme-handler on
// Linux, a custom scheme on Apple's systems. The whole activity is in it, so nothing has to be looked up elsewhere:
//
//     my-app://continue-user-activity/com.example.reading?a=<the activity as base64url JSON>
//
// 以 URL 表示的活動。沒有服務能傳遞活動的系統，仍然能傳遞 URL,而使用 app 自己 scheme 的 URL 會開啟該 app:Windows 上是 protocol
// activation、Android 上是 VIEW intent、Linux 上是 x-scheme-handler、Apple 系統上是自訂 scheme。整個活動都在裡面，不需要到別處查詢。
extension UserActivity {
    /// This activity as a link that opens it in the app, or `nil` when the app has
    /// no scheme (``UserActivities/linkScheme``) or the activity may not leave this device
    /// (``isEligibleForHandoff``). Share it, or send it to another device.
    ///
    /// ```swift
    /// ShareLink("Continue on another device", item: link)
    /// ```
    ///
    /// Some systems shorten long links: keep ``userInfo`` to identifiers.
    ///
    /// 以連結表示、能在 app 中開啟這個活動的 URL;app 沒有 scheme(``UserActivities/linkScheme``)或活動不可離開這台裝置
    /// (``isEligibleForHandoff``)時為 `nil`。可以分享它，或送到另一台裝置。有些系統會截斷過長的連結，所以 ``userInfo`` 只放識別字。
    public var link: URL? {
        guard content.isEligibleForHandoff, let scheme = UserActivities.linkScheme else { return nil }
        return content.link(scheme: scheme)
    }

    /// The activity a link holds, or `nil` when the URL is not such a link. The
    /// scheme is not checked: the system chose the app by it.
    /// 連結中的活動；URL 不是這種連結時為 `nil`。不檢查 scheme:系統正是依它選擇了這個 app。
    public convenience init?(link: URL) {
        guard let content = UserActivityContent(link: link) else { return nil }
        self.init(content)
    }
}

extension UserActivityContent {
    static let linkHost = "continue-user-activity"

    public func link(scheme: String) -> URL? {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._")
        guard let type = type.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        let payload = Data(json.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return URL(string: "\(scheme)://\(Self.linkHost)/\(type)?a=\(payload)")
    }

    static func isLink(_ url: URL) -> Bool {
        url.host?.lowercased() == linkHost
    }

    public init?(link: URL) {
        guard Self.isLink(link),
            let query = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems,
            var payload = query.first(where: { $0.name == "a" })?.value
        else { return nil }
        payload = payload.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload), let content = Self(json: data) else { return nil }
        self = content
    }
}
