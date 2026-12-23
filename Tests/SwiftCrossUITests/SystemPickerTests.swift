@_spi(Backends) import DummyBackend
import Foundation
@_spi(Backends) import SwiftCrossUI
@testable import SwiftCrossUIContacts
@testable import SwiftCrossUIPhotos
import Testing

// The photo and contact pickers above the backend, and the readers of contact files.
// backend 之上的照片與聯絡人選擇器，以及聯絡人檔案的讀取。
@MainActor
@Suite("Photo and contact pickers")
struct SystemPickerTests {
    static let ada = Contact(
        identifier: "1", name: "Ada Example", phoneNumbers: [.init(label: "home", value: "555 0100")],
        emailAddresses: [.init(label: "work", value: "ada@example.com")])

    /// Waits for `condition`, at most two seconds. 等待 `condition`,最多兩秒。
    func wait(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    @Test("A photo picker passes its request on and its items back")
    func photos() async throws {
        let backend = DummyBackend()
        let choose = ChoosePhotosAction(backend: backend, window: nil)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("picked \(UUID()).png")
        try Data("photo".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        var evidence: String?
        let task = Task { @MainActor in
            try await choose(maxSelectionCount: 3, matching: .images) { evidence = $0.evidence }
        }
        await wait { !backend.photoPickers.isEmpty }
        let picker = try #require(backend.photoPickers.first)
        #expect(picker.request == PhotoPickerRequest(maxSelectionCount: 3, filter: .images))
        picker.finish(.success([PhotosPickerItem(file: file)]))
        let items = try await task.value
        #expect(evidence == "recorded")
        #expect(items.map(\.suggestedName) == [file.lastPathComponent])
        #expect(items[0].supportedContentTypes[0].mimeTypes == ["image/png"])
        #expect(try await items[0].loadData() == Data("photo".utf8))
        // The user's own file, not a copy to clean up. / 是使用者自己的檔案，不是要清掉的複本。
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test("Closing a picker is an empty result, a failure is an error")
    func cancelIsNoFailure() async throws {
        let backend = DummyBackend()
        let choose = ChooseContactsAction(backend: backend, window: nil)
        let closed = try await choose { $0.dismiss() }
        #expect(closed.isEmpty)

        let report = DeviceServiceReport(service: "test", call: "open", answer: "no")
        let task = Task { @MainActor in try await choose() }
        await wait { backend.contactPickers.count == 2 }
        backend.contactPickers[1].finish(.failure(.failed(report)))
        await #expect(throws: SystemPickerError.failed(report)) { try await task.value }
    }

    @Test("Cancelling the task closes the picker, and a second answer is ignored")
    func taskCancellation() async throws {
        let backend = DummyBackend()
        let choose = ChoosePhotosAction(backend: backend, window: nil)
        let task = Task { @MainActor in try await choose() }
        await wait { !backend.photoPickers.isEmpty }
        task.cancel()
        #expect(try await task.value.isEmpty)
        backend.photoPickers[0].finish(.success([]))
    }

    @Test("A contact has only what was asked for")
    func onlyRequestedFields() async throws {
        let backend = DummyBackend()
        let choose = ChooseContactsAction(backend: backend, window: nil)
        let task = Task { @MainActor in
            try await choose(allowsMultipleSelection: true, requesting: .emailAddresses)
        }
        await wait { !backend.contactPickers.isEmpty }
        #expect(
            backend.contactPickers[0].request
                == ContactPickerRequest(allowsMultipleSelection: true, fields: .emailAddresses))
        backend.contactPickers[0].finish(.success([Self.ada]))
        let contacts = try await task.value
        #expect(contacts.map(\.name) == ["Ada Example"])
        #expect(contacts[0].phoneNumbers.isEmpty)
        #expect(contacts[0].emailAddresses == Self.ada.emailAddresses)
    }

    @Test("Several vCards, with folding, escapes and the parameters of 2.1, 3.0 and 4.0")
    func vCards() {
        let text = """
            BEGIN:VCARD\r
            VERSION:3.0\r
            UID:pas-id-1\r
            FN:Ada Example\\, Jr.\r
            N:Example;Ada;;;Jr.\r
            ORG:Example Works;Engines\r
            item1.TEL;TYPE=HOME,VOICE:+1 555\r
              0100\r
            TEL;TYPE="cell";PREF=1:555-0101\r
            EMAIL;TYPE=INTERNET;TYPE=WORK:ada@example.com\r
            NOTE:a colon: here\r
            END:VCARD\r
            BEGIN:VCARD
            VERSION:2.1
            N;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:=E7=8E=8B;=E5=B0=
            =8F=E6=98=8E;;;
            TEL;WORK;VOICE:555 0102
            END:VCARD
            BEGIN:VCARD
            VERSION:4.0
            FN:Third
            TEL;VALUE=uri;TYPE=home:tel:+1-555-0103
            END:VCARD
            """
        let contacts = VCard.contacts(in: text)
        #expect(contacts.count == 3)
        guard contacts.count == 3 else { return }
        #expect(
            contacts[0]
                == Contact(
                    identifier: "pas-id-1", name: "Ada Example, Jr.", givenName: "Ada",
                    familyName: "Example", organization: "Example Works",
                    phoneNumbers: [
                        .init(label: "home", value: "+1 555 0100"), .init(label: "mobile", value: "555-0101"),
                    ],
                    emailAddresses: [.init(label: "work", value: "ada@example.com")]))
        #expect(contacts[1].familyName == "王")
        #expect(contacts[1].givenName == "小明")
        #expect(contacts[1].phoneNumbers == [.init(label: "work", value: "555 0102")])
        #expect(contacts[2].phoneNumbers == [.init(label: "home", value: "+1-555-0103")])
    }

    @Test("A file without a contact is a failure, not an empty choice")
    func contactFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let windows = folder.appendingPathComponent("Ada.contact")
        try Data(
            """
            <?xml version="1.0" encoding="UTF-8"?>
            <c:contact c:Version="1" xmlns:c="http://schemas.microsoft.com/Contact">
              <c:NameCollection><c:Name c:ElementID="1"><c:FormattedName>Ada &amp; Co</c:FormattedName>
                <c:FamilyName>Example</c:FamilyName><c:GivenName>Ada</c:GivenName></c:Name></c:NameCollection>
              <c:PhoneNumberCollection><c:PhoneNumber c:ElementID="2"><c:Number>555 0100</c:Number>
                <c:LabelCollection><c:Label>Voice</c:Label><c:Label>Personal</c:Label></c:LabelCollection>
              </c:PhoneNumber></c:PhoneNumberCollection>
              <c:EmailAddressCollection><c:EmailAddress c:ElementID="3"><c:Type>SMTP</c:Type>
                <c:Address>ada@example.com</c:Address><c:LabelCollection><c:Label>Business</c:Label>
                </c:LabelCollection></c:EmailAddress></c:EmailAddressCollection>
            </c:contact>
            """.utf8
        ).write(to: windows)
        let empty = folder.appendingPathComponent("empty.vcf")
        try Data("nothing here".utf8).write(to: empty)

        ContactFile.read([windows]) { result in
            #expect(
                result
                    == .success([
                        Contact(
                            name: "Ada & Co", givenName: "Ada", familyName: "Example",
                            phoneNumbers: [.init(label: "home", value: "555 0100")],
                            emailAddresses: [.init(label: "work", value: "ada@example.com")])
                    ]))
        }
        ContactFile.read([windows, empty]) { result in
            guard case .failure(.failed(let report)) = result else {
                Issue.record("an empty file read as \(result)")
                return
            }
            #expect(report.call == "read empty.vcf")
        }
    }

    #if os(macOS)
        @Test("Apple's own labels are words")
        func appleLabels() {
            #expect(Contact.label("_$!<Mobile>!$_") == "mobile")
            #expect(Contact.label("Boat") == "Boat")
            #expect(Contact.label("") == nil)
        }
    #endif
}
