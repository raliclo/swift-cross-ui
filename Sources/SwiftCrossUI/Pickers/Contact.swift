/// A person the user chose from the contacts, with what the app asked for.
/// 使用者從聯絡人中選出的人，帶著 app 所要求的內容。
public struct Contact: Hashable, Sendable {
    /// A number or an address, and what it is for: "home", "work", "mobile".
    /// 電話號碼或地址，以及它的用途：「home」、「work」、「mobile」。
    public struct Value: Hashable, Sendable, CustomStringConvertible {
        /// Lowercase, where the system has one of the usual kinds; else the
        /// user's own word. 系統有常見的種類時為小寫；否則為使用者自己寫的字。
        public var label: String?
        public var value: String

        public init(label: String? = nil, value: String) {
            self.label = label
            self.value = value
        }

        public var description: String { label.map { "\(value) (\($0))" } ?? value }
    }

    /// The system's own name for the contact, to recognise it again where the
    /// system promises that. 系統對此聯絡人的識別名稱；系統有保證時可用來再次認出它。
    public var identifier: String?
    /// The name as the system shows it. 系統所顯示的名稱。
    public var name: String
    public var givenName: String?
    public var familyName: String?
    public var organization: String?
    /// Empty unless ``ContactFields/phoneNumbers`` was asked for.
    /// 沒有要求 ``ContactFields/phoneNumbers`` 時為空。
    public var phoneNumbers: [Value]
    /// Empty unless ``ContactFields/emailAddresses`` was asked for.
    /// 沒有要求 ``ContactFields/emailAddresses`` 時為空。
    public var emailAddresses: [Value]

    public init(
        identifier: String? = nil,
        name: String,
        givenName: String? = nil,
        familyName: String? = nil,
        organization: String? = nil,
        phoneNumbers: [Value] = [],
        emailAddresses: [Value] = []
    ) {
        self.identifier = identifier
        self.name = name
        self.givenName = givenName
        self.familyName = familyName
        self.organization = organization
        self.phoneNumbers = phoneNumbers
        self.emailAddresses = emailAddresses
    }

    /// Without the values that were not asked for. 去掉沒有要求的內容。
    @_spi(Backends)
    public func keeping(_ fields: ContactFields) -> Contact {
        var contact = self
        if !fields.contains(.phoneNumbers) { contact.phoneNumbers = [] }
        if !fields.contains(.emailAddresses) { contact.emailAddresses = [] }
        return contact
    }
}

/// What an app asks of a chosen contact besides the name. Ask only for what is
/// used: Android then lists only the contacts that have it.
/// app 對所選聯絡人除了名稱以外還要求什麼。只要求會用到的:Android 會因此只列出具有它的聯絡人。
public struct ContactFields: OptionSet, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let phoneNumbers = ContactFields(rawValue: 1)
    public static let emailAddresses = ContactFields(rawValue: 2)
}

/// What a backend's contact picker is opened with. 開啟 backend 聯絡人選擇器時帶的內容。
public struct ContactPickerRequest: Equatable, Sendable {
    public var allowsMultipleSelection: Bool
    public var fields: ContactFields

    @_spi(Backends)
    public init(allowsMultipleSelection: Bool, fields: ContactFields) {
        self.allowsMultipleSelection = allowsMultipleSelection
        self.fields = fields
    }
}
