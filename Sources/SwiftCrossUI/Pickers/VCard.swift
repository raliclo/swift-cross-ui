import Foundation

/// Reads contacts from vCards, versions 2.1 to 4.0: what Evolution Data Server
/// hands out, and what address books export. Only the parts ``Contact`` has.
/// 從 vCard(2.1 到 4.0 版)讀出聯絡人:Evolution Data Server 給出的、以及各通訊錄匯出的格式。只讀 ``Contact`` 有的部分。
@_spi(Backends) public enum VCard {
    public static func contacts(in text: String) -> [Contact] {
        var contacts: [Contact] = []
        var card: Card?
        for line in unfolded(text) {
            guard let property = Property(line) else { continue }
            switch property.name {
                case "BEGIN" where property.value.uppercased() == "VCARD":
                    card = Card()
                case "END" where property.value.uppercased() == "VCARD":
                    if let contact = card?.contact { contacts.append(contact) }
                    card = nil
                default:
                    card?.add(property)
            }
        }
        return contacts
    }

    /// Bytes of a .vcf file: UTF-8, or Latin-1 from old programs.
    /// .vcf 檔的位元組:UTF-8,或舊程式所寫的 Latin-1。
    public static func contacts(in data: Data) -> [Contact] {
        contacts(in: String(data: data, encoding: .utf8) ?? String(decoding: data.map(UInt16.init), as: UTF16.self))
    }

    private struct Card {
        var contact = Contact(name: "")

        mutating func add(_ property: Property) {
            switch property.name {
                case "UID":
                    contact.identifier = property.text
                case "FN":
                    contact.name = property.text
                case "N":
                    let parts = property.components
                    func part(_ index: Int) -> String? {
                        index < parts.count && !parts[index].isEmpty ? parts[index] : nil
                    }
                    contact.familyName = part(0)
                    contact.givenName = part(1)
                    if contact.name.isEmpty {
                        contact.name = [contact.givenName, contact.familyName].compactMap { $0 }
                            .joined(separator: " ")
                    }
                case "ORG":
                    contact.organization = property.components.first.flatMap { $0.isEmpty ? nil : $0 }
                    if contact.name.isEmpty { contact.name = contact.organization ?? "" }
                case "TEL":
                    var number = property.text
                    // vCard 4.0 may write a number as a tel: URI. / vCard 4.0 可能把號碼寫成 tel: URI。
                    if number.lowercased().hasPrefix("tel:") { number = String(number.dropFirst(4)) }
                    if !number.isEmpty {
                        contact.phoneNumbers.append(Contact.Value(label: property.label, value: number))
                    }
                case "EMAIL":
                    if !property.text.isEmpty {
                        contact.emailAddresses.append(
                            Contact.Value(label: property.label, value: property.text))
                    }
                default:
                    break
            }
        }
    }

    /// `item1.TEL;TYPE=home,voice:+1 555 0100`
    private struct Property {
        let name: String
        var types: [String] = []
        var value: String

        init?(_ line: Substring) {
            guard let colon = Self.colon(in: line) else { return nil }
            let head = line[..<colon].split(separator: ";", omittingEmptySubsequences: false)
            guard let first = head.first, !first.isEmpty else { return nil }
            name = (first.split(separator: ".").last ?? first).uppercased()
            value = String(line[line.index(after: colon)...])
            var isQuotedPrintable = false
            for parameter in head.dropFirst() {
                let pair = parameter.split(separator: "=", maxSplits: 1)
                // vCard 2.1 writes TEL;HOME: for TEL;TYPE=HOME: / vCard 2.1 以 TEL;HOME: 表示 TEL;TYPE=HOME:
                let key = pair.count == 2 ? pair[0].uppercased() : "TYPE"
                let content = (pair.last ?? "").trimmingCharacters(in: ["\""])
                switch key {
                    case "TYPE" where content.uppercased() == "QUOTED-PRINTABLE": isQuotedPrintable = true
                    case "TYPE": types += content.lowercased().split(separator: ",").map(String.init)
                    case "ENCODING": isQuotedPrintable = content.uppercased() == "QUOTED-PRINTABLE"
                    default: break
                }
            }
            if isQuotedPrintable { value = Self.decoded(quotedPrintable: value) }
        }

        /// The colon that ends the parameters; a quoted value may hold one too.
        /// 結束參數的冒號；加引號的值裡也可能有冒號。
        private static func colon(in line: Substring) -> Substring.Index? {
            var isQuoted = false
            return line.firstIndex { character in
                if character == "\"" { isQuoted.toggle() }
                return character == ":" && !isQuoted
            }
        }

        var text: String { components(separator: nil)[0].trimmingCharacters(in: .whitespaces) }

        var components: [String] {
            components(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        }

        /// "home" before "voice", which says nothing. / 「home」優先於沒有意義的「voice」。
        var label: String? {
            let meaningless: Set = ["voice", "pref", "internet", "x-evolution-ui-slot", "text", "msg"]
            let known = types.filter { !meaningless.contains($0) }
            return known.first { $0 == "cell" } != nil ? "mobile" : known.first
        }

        private func components(separator: Character?) -> [String] {
            var parts = [""]
            var isEscaped = false
            for character in value {
                if isEscaped {
                    isEscaped = false
                    parts[parts.count - 1].append(character == "n" || character == "N" ? "\n" : character)
                } else if character == "\\" {
                    isEscaped = true
                } else if character == separator {
                    parts.append("")
                } else {
                    parts[parts.count - 1].append(character)
                }
            }
            return parts
        }

        private static func decoded(quotedPrintable text: String) -> String {
            var bytes: [UInt8] = []
            var rest = Array(text.utf8)[...]
            while let byte = rest.popFirst() {
                if byte == UInt8(ascii: "="), rest.count >= 2,
                    let code = UInt8(String(decoding: rest.prefix(2), as: UTF8.self), radix: 16)
                {
                    bytes.append(code)
                    rest = rest.dropFirst(2)
                } else {
                    bytes.append(byte)
                }
            }
            return String(decoding: bytes, as: UTF8.self)
        }
    }

    /// Lines, each long one joined again: a continuation starts with a space, and
    /// a quoted-printable line goes on after a trailing "=".
    /// 各行，折行的長行重新接起：續行以空白開頭，quoted-printable 的行以結尾的「=」表示未完。
    private static func unfolded(_ text: String) -> [Substring] {
        var lines: [String] = []
        var isSoftBroken = false
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            if isSoftBroken, !lines.isEmpty {
                lines[lines.count - 1] += line
            } else if let first = line.first, first == " " || first == "\t", !lines.isEmpty {
                lines[lines.count - 1] += line.dropFirst()
            } else {
                lines.append(String(line))
            }
            isSoftBroken =
                lines[lines.count - 1].hasSuffix("=")
                && lines[lines.count - 1].uppercased().contains("QUOTED-PRINTABLE")
            if isSoftBroken { lines[lines.count - 1].removeLast() }
        }
        return lines.map { $0[...] }
    }
}
