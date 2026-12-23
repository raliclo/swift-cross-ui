import Foundation

/// Contacts in a file: a vCard (.vcf), or the `.contact` that Windows keeps in
/// its Contacts folder.
/// 檔案中的聯絡人:vCard(.vcf),或 Windows 存放在「連絡人」資料夾中的 `.contact`。
@_spi(Backends) public enum ContactFile {
    public static let fileExtensions = ["vcf", "vcard", "contact"]

    /// Empty when the file holds none. 檔案中沒有聯絡人時為空。
    public static func contacts(at file: URL) throws -> [Contact] {
        let data = try Data(contentsOf: file)
        guard file.pathExtension.lowercased() == "contact" else { return VCard.contacts(in: data) }
        return contact(windowsXML: String(decoding: data, as: UTF8.self)).map { [$0] } ?? []
    }

    /// The contacts of the files a user chose; a file without any is an error,
    /// not an empty choice.
    /// 使用者所選檔案中的聯絡人；檔案中沒有聯絡人是錯誤，而不是空的選擇。
    @MainActor
    public static func read(
        _ files: [URL],
        then done: @MainActor (Result<[Contact], SystemPickerError>) -> Void
    ) {
        var all: [Contact] = []
        for file in files {
            var answer = "no contact in it"
            do {
                let contacts = try contacts(at: file)
                all += contacts
                if !contacts.isEmpty { continue }
            } catch {
                answer = "\(error)"
            }
            done(
                .failure(
                    .failed(
                        DeviceServiceReport(
                            service: "contact file", call: "read \(file.lastPathComponent)", answer: answer))))
            return
        }
        done(.success(all))
    }

    /// The parts ``Contact`` has. Read tag by tag: Foundation's XML parser is a
    /// library of its own on Windows, and every app would have to ship it.
    /// 讀取 ``Contact`` 有的部分。逐個標籤讀取:Foundation 的 XML 剖析器在 Windows 上是另一個函式庫，每個 app 都得附上它。
    static func contact(windowsXML xml: String) -> Contact? {
        var contact = Contact(name: "")
        var (labels, value) = ([String](), "")
        var isContact = false
        var rest = xml[...]
        while let open = rest.firstIndex(of: "<"), let close = rest[open...].firstIndex(of: ">") {
            let tag = rest[rest.index(after: open)..<close]
            rest = rest[rest.index(after: close)...]
            // <c:Number c:Version="1"> is "Number", </c:Number> "/Number".
            let isEnd = tag.first == "/"
            let name = (tag.drop { $0 == "/" }.prefix { !$0.isWhitespace && $0 != "/" })
                .split(separator: ":").last ?? ""
            let text = unescaped(rest.prefix { $0 != "<" })
            switch (name, isEnd) {
                case ("contact", _): isContact = true
                case ("FormattedName", false) where contact.name.isEmpty: contact.name = text
                case ("GivenName", false) where contact.givenName == nil && !text.isEmpty:
                    contact.givenName = text
                case ("FamilyName", false) where contact.familyName == nil && !text.isEmpty:
                    contact.familyName = text
                case ("Company", false) where contact.organization == nil && !text.isEmpty:
                    contact.organization = text
                case ("PhoneNumber", false), ("EmailAddress", false): (labels, value) = ([], "")
                case ("Number", false), ("Address", false): value = text
                case ("Label", false): labels.append(text)
                case ("PhoneNumber", true) where !value.isEmpty:
                    contact.phoneNumbers.append(Contact.Value(label: label(labels), value: value))
                    value = ""
                case ("EmailAddress", true) where !value.isEmpty:
                    contact.emailAddresses.append(Contact.Value(label: label(labels), value: value))
                    value = ""
                default: break
            }
        }
        if contact.name.isEmpty {
            contact.name =
                [contact.givenName, contact.familyName].compactMap { $0 }.joined(separator: " ")
        }
        if contact.name.isEmpty { contact.name = contact.organization ?? "" }
        return isContact ? contact : nil
    }

    /// "Personal" and "Business" are what Windows calls home and work.
    /// 「Personal」與「Business」是 Windows 對住家與工作的稱呼。
    private static func label(_ labels: [String]) -> String? {
        for label in labels.map({ $0.lowercased() }) {
            switch label {
                case "cellular": return "mobile"
                case "personal": return "home"
                case "business": return "work"
                case "voice", "preferred", "": continue
                default: return label
            }
        }
        return nil
    }

    private static func unescaped(_ text: Substring) -> String {
        [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&amp;", "&")]
            .reduce(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                $0.replacingOccurrences(of: $1.0, with: $1.1)
            }
    }
}
