import Foundation

/// What the user is doing in the app, so that they can go on with it elsewhere:
/// on another of their devices, or on this one later.
///
/// The counterpart of `NSUserActivity`, with its names, on every system. An app
/// makes one with ``View/userActivity(_:isActive:_:)`` and receives one in
/// ``View/onContinueUserActivity(_:perform:)``.
///
/// **What it holds leaves the app.** Other devices, and on Windows and Android
/// the system's own history and assistant, can read it: put the identifier of
/// a document in it, never a password. And what arrives may come from anywhere,
/// so check it as you would a URL.
///
/// 使用者正在 app 中做的事，讓他們能在別處繼續：在自己的另一台裝置上，或稍後在這一台上。與 `NSUserActivity` 對應、名稱相同，每個系統都有。
/// app 以 ``View/userActivity(_:isActive:_:)`` 建立它，在 ``View/onContinueUserActivity(_:perform:)`` 收到它。
/// **它的內容會離開 app。** 其他裝置讀得到,Windows 與 Android 上系統自己的歷史紀錄與助理也讀得到：放文件的識別字，不要放密碼。
/// 而收到的內容可能來自任何地方，要像檢查 URL 一樣檢查它。
@MainActor
public final class UserActivity {
    /// The type of a web page's activity: a universal link, or a page handed over
    /// by a browser. 網頁活動的類型:universal link,或由瀏覽器交接的網頁。
    public nonisolated static let browsingWebType = "NSUserActivityTypeBrowsingWeb"

    /// What kind of activity this is, in reverse-DNS notation. 活動的種類，以反向 DNS 表示。
    public var activityType: String { content.type }

    /// What the user sees it called, such as a document's name. 使用者看到的名稱，例如文件名稱。
    public var title: String? {
        get { content.title }
        set { content.title = newValue }
    }

    /// The app's own values: what it needs to go on. `String` keys, and as values
    /// strings, numbers, `Bool`, `Date`, `Data`, `URL`, `UUID`, and arrays and
    /// dictionaries of them. Another type is left out, with a warning.
    /// app 自己的值，也就是繼續所需的一切。鍵為 `String`;值可為字串、數字、`Bool`、`Date`、`Data`、`URL`、`UUID`,以及由它們組成的
    /// 陣列與字典。其他型別會被略過並記錄警告。
    public var userInfo: [AnyHashable: Any]? {
        get { content.userInfo?.reduce(into: [:]) { $0[$1.key] = $1.value.any } }
        set {
            content.userInfo = newValue?.reduce(into: [:]) { result, entry in
                guard let key = entry.key as? String else {
                    logger.warning("UserActivity.userInfo: the key \(entry.key) is not a String; left out")
                    return
                }
                guard let value = UserActivityValue(entry.value) else {
                    logger.warning(
                        "UserActivity.userInfo[\(key)]: a \(type(of: entry.value)) cannot be handed over; left out")
                    return
                }
                result[key] = value
            }
        }
    }

    /// Adds entries to ``userInfo``. 把項目加進 ``userInfo``。
    public func addUserInfoEntries(from other: [AnyHashable: Any]) {
        userInfo = (userInfo ?? [:]).merging(other) { $1 }
    }

    /// The keys of ``userInfo`` the app cannot go on without; `nil` means all of
    /// them. The others are not handed over. ``userInfo`` 中缺了就無法繼續的鍵;`nil` 表示全部。其餘的不會交接。
    public var requiredUserInfoKeys: Set<String>? {
        get { content.requiredKeys }
        set { content.requiredKeys = newValue }
    }

    /// The same content on the web, for a device without the app. `http` or `https`.
    /// 同一份內容的網頁，供沒有安裝此 app 的裝置使用。`http` 或 `https`。
    public var webpageURL: URL? {
        get { content.webpageURL }
        set { content.webpageURL = newValue }
    }

    /// After this moment the activity is not continued. 在此時刻之後，活動不會被繼續。
    public var expirationDate: Date? {
        get { content.expirationDate }
        set { content.expirationDate = newValue }
    }

    /// Words that help the user find it. Apple's systems only.
    /// 幫助使用者找到它的字詞。僅 Apple 系統。
    public var keywords: Set<String> {
        get { content.keywords }
        set { content.keywords = newValue }
    }

    /// Names the content, to match it against what is already open.
    /// 內容的名稱，用來與已開啟的內容比對。
    public var targetContentIdentifier: String? {
        get { content.targetContentIdentifier }
        set { content.targetContentIdentifier = newValue }
    }

    /// Whether other devices may take it over. `true` unless changed.
    /// 其他裝置是否可以接手。未更改時為 `true`。
    public var isEligibleForHandoff: Bool {
        get { content.isEligibleForHandoff }
        set { content.isEligibleForHandoff = newValue }
    }

    /// Whether this device may keep it, to be found again later: Spotlight on
    /// Apple's systems. Windows keeps every activity it is given.
    /// 這台裝置是否可以保留它、供日後再找到:Apple 系統上為 Spotlight。Windows 會保留交給它的每個活動。
    public var isEligibleForSearch: Bool {
        get { content.isEligibleForSearch }
        set { content.isEligibleForSearch = newValue }
    }

    /// Whether Siri may suggest it (iOS). Siri 是否可以建議它(iOS)。
    public var isEligibleForPrediction: Bool {
        get { content.isEligibleForPrediction }
        set { content.isEligibleForPrediction = newValue }
    }

    @_spi(Backends) public var content: UserActivityContent

    /// Brings the content up to date; set by the modifier, called by a backend when
    /// the system asks for the activity. 更新內容；由 modifier 設定，在系統索取活動時由 backend 呼叫。
    @_spi(Backends) public var refresh: (@MainActor () -> Void)?

    public init(activityType: String) {
        content = UserActivityContent(type: activityType)
    }

    @_spi(Backends) public init(_ content: UserActivityContent) {
        self.content = content
    }
}

#if !canImport(ObjectiveC)
    /// Apple's name for ``UserActivity/browsingWebType``. ``UserActivity/browsingWebType`` 在 Apple 平台上的名稱。
    public let NSUserActivityTypeBrowsingWeb = UserActivity.browsingWebType
#endif

/// Everything an activity holds: what one device writes and the other reads.
/// 活動的全部內容：一台裝置寫出，另一台讀入。
@_spi(Backends) public struct UserActivityContent: Codable, Equatable, Sendable {
    public var type: String
    public var title: String?
    public var userInfo: [String: UserActivityValue]?
    public var requiredKeys: Set<String>?
    public var webpageURL: URL?
    public var expirationDate: Date?
    public var keywords: Set<String> = []
    public var targetContentIdentifier: String?
    public var isEligibleForHandoff = true
    public var isEligibleForSearch = false
    public var isEligibleForPrediction = false

    public init(type: String) {
        self.type = type
    }

    /// What goes to the other side: ``requiredKeys`` picks the values, and what only
    /// tells this system how to treat the activity stays here.
    /// 送往另一端的部分:``requiredKeys`` 選出要送的值；只告訴本機系統如何處理活動的部分則留在這裡。
    enum CodingKeys: String, CodingKey {
        case type = "t"
        case title = "n"
        case userInfo = "i"
        case webpageURL = "w"
        case expirationDate = "e"
        case targetContentIdentifier = "c"
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        type = try values.decode(String.self, forKey: .type)
        title = try values.decodeIfPresent(String.self, forKey: .title)
        userInfo = try values.decodeIfPresent([String: UserActivityValue].self, forKey: .userInfo)
        webpageURL = try values.decodeIfPresent(URL.self, forKey: .webpageURL)
        expirationDate = try values.decodeIfPresent(Date.self, forKey: .expirationDate)
        targetContentIdentifier = try values.decodeIfPresent(String.self, forKey: .targetContentIdentifier)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(type, forKey: .type)
        try values.encodeIfPresent(title, forKey: .title)
        try values.encodeIfPresent(
            userInfo?.filter { requiredKeys?.contains($0.key) ?? true }, forKey: .userInfo)
        try values.encodeIfPresent(webpageURL, forKey: .webpageURL)
        try values.encodeIfPresent(expirationDate, forKey: .expirationDate)
        try values.encodeIfPresent(targetContentIdentifier, forKey: .targetContentIdentifier)
    }

    /// One line of JSON, the same on every system. 一行 JSON,在每個系統上都相同。
    public var json: String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    public init?(json: Data) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let content = try? decoder.decode(Self.self, from: json) else { return nil }
        self = content
    }
}

/// A value of ``UserActivity/userInfo``, with its type, so that an `Int` is not a
/// `Double` or a `Bool` when it comes out. Written as `{"int": 7}`.
/// ``UserActivity/userInfo`` 的一個值，連同型別，讓 `Int` 取出時不會變成 `Double` 或 `Bool`。寫成 `{"int": 7}`。
@_spi(Backends) public indirect enum UserActivityValue: Equatable, Sendable, Codable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case date(Date)
    case data(Data)
    case url(URL)
    case uuid(UUID)
    case array([UserActivityValue])
    case dictionary([String: UserActivityValue])

    public init?(_ value: Any) {
        #if canImport(ObjectiveC)
            // An NSNumber answers `is Bool`, `is Int` and `is Double` alike. / NSNumber 對 `is Bool`、`is Int`、`is Double` 都回答是。
            if type(of: value) is NSNumber.Type, let number = value as? NSNumber {
                if CFGetTypeID(number) == CFBooleanGetTypeID() {
                    self = .bool(number.boolValue)
                } else if CFNumberIsFloatType(number) {
                    self = .double(number.doubleValue)
                } else {
                    self = .int(number.intValue)
                }
                return
            }
        #endif
        switch value {
            case let value as Bool: self = .bool(value)
            case let value as any BinaryInteger:
                guard let int = Int(exactly: value) else { return nil }
                self = .int(int)
            case let value as Double: self = .double(value)
            case let value as Float: self = .double(Double(value))
            case let value as String: self = .string(value)
            case let value as Date: self = .date(value)
            case let value as Data: self = .data(value)
            case let value as URL: self = .url(value)
            case let value as UUID: self = .uuid(value)
            case let value as [Any]:
                let values = value.compactMap(UserActivityValue.init)
                guard values.count == value.count else { return nil }
                self = .array(values)
            case let value as [String: Any]:
                let values = value.compactMapValues(UserActivityValue.init)
                guard values.count == value.count else { return nil }
                self = .dictionary(values)
            default: return nil
        }
    }

    public var any: Any {
        switch self {
            case .string(let value): value
            case .int(let value): value
            case .double(let value): value
            case .bool(let value): value
            case .date(let value): value
            case .data(let value): value
            case .url(let value): value
            case .uuid(let value): value
            case .array(let values): values.map(\.any)
            case .dictionary(let values): values.mapValues(\.any)
        }
    }

    enum CodingKeys: String, CodingKey {
        case string, int, double, bool, date, data, url, uuid, array, dictionary
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard let key = values.allKeys.first, values.allKeys.count == 1 else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "not one value of a known type"))
        }
        self =
            switch key {
                case .string: .string(try values.decode(String.self, forKey: key))
                case .int: .int(try values.decode(Int.self, forKey: key))
                case .double: .double(try values.decode(Double.self, forKey: key))
                case .bool: .bool(try values.decode(Bool.self, forKey: key))
                case .date: .date(try values.decode(Date.self, forKey: key))
                case .data: .data(try values.decode(Data.self, forKey: key))
                case .url: .url(try values.decode(URL.self, forKey: key))
                case .uuid: .uuid(try values.decode(UUID.self, forKey: key))
                case .array: .array(try values.decode([UserActivityValue].self, forKey: key))
                case .dictionary:
                    .dictionary(try values.decode([String: UserActivityValue].self, forKey: key))
            }
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        switch self {
            case .string(let value): try values.encode(value, forKey: .string)
            case .int(let value): try values.encode(value, forKey: .int)
            case .double(let value): try values.encode(value, forKey: .double)
            case .bool(let value): try values.encode(value, forKey: .bool)
            case .date(let value): try values.encode(value, forKey: .date)
            case .data(let value): try values.encode(value, forKey: .data)
            case .url(let value): try values.encode(value, forKey: .url)
            case .uuid(let value): try values.encode(value, forKey: .uuid)
            case .array(let value): try values.encode(value, forKey: .array)
            case .dictionary(let value): try values.encode(value, forKey: .dictionary)
        }
    }
}
