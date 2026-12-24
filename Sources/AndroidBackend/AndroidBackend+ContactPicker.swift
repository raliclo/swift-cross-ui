import AndroidKit
import AndroidOS
import Foundation
import SwiftJava
@_spi(Backends) import SwiftCrossUI

// Choosing contacts without READ_CONTACTS.
//
// Android 17 (API 37) has a picker for it: ACTION_PICK_CONTACTS takes the wanted kinds of data and
// several contacts, and answers with one URI whose rows are what was chosen.
//
// Before that ACTION_PICK is the only picker, and it gives one row: the grant on a picked contact covers
// its name, not its numbers, so what is picked is a phone number or an e-mail address, whose row names
// its contact too. For more -- an address as well as a number, or another contact -- a dialog after each
// choice offers it and the picker opens again.
//
// 不需要 READ_CONTACTS 就能選擇聯絡人。Android 17(API 37)有專用的選擇器:ACTION_PICK_CONTACTS 接受想要的資料種類、可選多個聯絡人，並以一個 URI
// 回答，其中各列就是被選中的內容。在那之前只有 ACTION_PICK,而它只給一列：對所選聯絡人的授權只涵蓋名稱，不涵蓋號碼，所以選的是電話號碼或電子郵件
// 地址，而該列也帶有聯絡人的名稱。需要更多時(除了號碼還要地址，或要另一個聯絡人),每次選擇之後會有對話框提供，並再次開啟選擇器。

extension AndroidCursor {
    @JavaMethod
    func moveToNext() -> Bool
}

extension AndroidKit.ContentResolver {
    /// The query without a selection: the session URI of API 37 refuses even an empty one.
    /// Throws SecurityException without a grant.
    /// 不帶 selection 的查詢:API 37 的 session URI 連空的 selection 也拒絕。沒有授權時丟出 SecurityException。
    @JavaMethod
    func query(
        _ uri: AndroidUri?, _ projection: [String], _ arguments: AndroidOS.Bundle?,
        _ cancellation: CancellationSignal?
    ) throws -> AndroidCursor?
}

extension AndroidKit.Intent {
    @JavaMethod
    func putStringArrayListExtra(_ name: String, _ value: SharedJavaList?) -> AndroidKit.Intent?
}

private enum ContactRow {
    static let phone = "vnd.android.cursor.item/phone_v2"
    static let email = "vnd.android.cursor.item/email_v2"
    static let name = "vnd.android.cursor.item/name"
}

extension AndroidBackend: BackendFeatures.ContactPickers {
    public func presentContactPicker(
        _ request: ContactPickerRequest,
        window: Window?,
        onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
        onFinished: @escaping @MainActor (Result<[Contact], SystemPickerError>) -> Void
    ) {
        if Self.apiLevel >= 37 {
            pickContacts(request, window: window, onPresented: onPresented, onFinished: onFinished)
        } else {
            let picking = ContactPicking(
                backend: self, request: request, window: window, onPresented: onPresented,
                onFinished: onFinished)
            picking.pick(request.fields.contains(.emailAddresses) && !request.fields.contains(.phoneNumbers)
                ? ContactRow.email : ContactRow.phone)
        }
    }

    private func pickContacts(
        _ request: ContactPickerRequest,
        window: Window?,
        onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
        onFinished: @escaping @MainActor (Result<[Contact], SystemPickerError>) -> Void
    ) {
        let service = "ContactsPickerSessionContract.ACTION_PICK_CONTACTS"
        let intent = AndroidKit.Intent("android.provider.action.PICK_CONTACTS", environment: Self.env)
        let kinds =
            (request.fields.contains(.phoneNumbers) ? [ContactRow.phone] : [])
            + (request.fields.contains(.emailAddresses) ? [ContactRow.email] : [])
        // At least one kind is required; a name is what every contact has.
        // 至少要有一種；每個聯絡人都有名稱。
        let list = SharedJavaList(environment: Self.env)
        for kind in kinds.isEmpty ? [ContactRow.name] : kinds {
            _ = list.add(JavaString(kind, environment: Self.env))
        }
        _ = intent.putStringArrayListExtra(
            "android.provider.extra.PICK_CONTACTS_REQUESTED_DATA_FIELDS", list)
        // Without this an app that targets API 36 is sent to a chooser of contact apps, which can be empty
        // (ContactsPicker's "No PreferredActivity Found", emulator, 2026-12-24).
        // 沒有這個時，以 API 36 為目標的 app 會被轉到聯絡人 app 的選單，而它可能是空的(ContactsPicker 記錄「No PreferredActivity Found」)。
        _ = intent.putExtra("android.intent.extra.USE_SYSTEM_CONTACTS_PICKER", false)
        if request.allowsMultipleSelection {
            _ = intent.putExtra("android.intent.extra.ALLOW_MULTIPLE", true)
            // The largest it takes; without the extra it is 50. / 可接受的最大值；不帶這個 extra 時為 50。
            _ = intent.putExtra("android.provider.extra.PICK_CONTACTS_SELECTION_LIMIT", Int32(100))
        }
        launchPicker(
            intent, service: service, window: window, onPresented: onPresented,
            onFailed: { onFinished(.failure($0)) }
        ) { result in
            guard let uri = Self.chosenURIs(in: result).first else {
                onFinished(.success([]))
                return
            }
            onFinished(Self.contacts(at: uri))
        }
    }

    /// The contacts whose rows are at `uri`; rows of one contact are put together.
    /// 位於 `uri` 之各列的聯絡人；同一個聯絡人的各列會合併。
    static func contacts(at uri: AndroidUri) -> Result<[Contact], SystemPickerError> {
        func failure(_ answer: String) -> Result<[Contact], SystemPickerError> {
            .failure(
                .failed(
                    DeviceServiceReport(
                        service: "ContentResolver", call: "query(\(uri.toString()))", answer: answer)))
        }
        let cursor: AndroidCursor?
        do {
            cursor = try activity.getContentResolver()?.query(
                uri, ["lookup", "display_name", "mimetype", "data1", "data2", "data3"], nil, nil)
        } catch {
            return failure("\(error)")
        }
        guard let cursor else { return failure("null") }
        defer { cursor.close() }
        var contacts: [Contact] = []
        while cursor.moveToNext() {
            func column(_ index: Int32) -> String? { cursor.getString(index)?.toString() }
            var contact = Contact(identifier: column(0), name: column(1) ?? "")
            let kind = column(2)
            if let value = column(3), !value.isEmpty {
                let entry = Contact.Value(label: label(kind, column(4), column(5)), value: value)
                if kind == ContactRow.phone { contact.phoneNumbers = [entry] }
                if kind == ContactRow.email { contact.emailAddresses = [entry] }
            }
            contacts.merge(contact)
        }
        return contacts.isEmpty ? failure("no rows") : .success(contacts)
    }

    /// CommonDataKinds.Phone.TYPE_ and Email.TYPE_; 0 is the user's own word.
    /// CommonDataKinds.Phone.TYPE_ 與 Email.TYPE_;0 是使用者自訂的字。
    private static func label(_ kind: String?, _ type: String?, _ custom: String?) -> String? {
        let names =
            kind == ContactRow.phone
            ? ["1": "home", "2": "mobile", "3": "work", "4": "work fax", "5": "home fax", "6": "pager",
               "7": "other", "10": "company", "12": "main", "17": "work mobile"]
            : ["1": "home", "2": "work", "3": "other", "4": "mobile"]
        return type.flatMap { names[$0] } ?? custom.flatMap { $0.isEmpty ? nil : $0 }
    }
}

extension [Contact] {
    /// Adds `other`, or what it has to the same contact. 加入 `other`,或把它的內容併入同一個聯絡人。
    fileprivate mutating func merge(_ other: Contact) {
        guard let index = firstIndex(where: { $0.identifier == other.identifier && other.identifier != nil })
        else {
            append(other)
            return
        }
        self[index].phoneNumbers += other.phoneNumbers.filter { !self[index].phoneNumbers.contains($0) }
        self[index].emailAddresses += other.emailAddresses.filter {
            !self[index].emailAddresses.contains($0)
        }
    }
}

/// ACTION_PICK, again and again until the user is done. 反覆使用 ACTION_PICK,直到使用者完成。
@MainActor
private final class ContactPicking {
    private let backend: AndroidBackend
    private let request: ContactPickerRequest
    private let window: AndroidBackend.Window?
    private let onPresented: @MainActor (SystemPickerPresentation) -> Void
    private let onFinished: @MainActor (Result<[Contact], SystemPickerError>) -> Void
    private var chosen: [Contact] = []
    private var isAnnounced = false
    private var isDismissed = false
    /// Closes what is open now. 關閉目前開啟的東西。
    private var close: (@MainActor () -> Void)?

    init(
        backend: AndroidBackend,
        request: ContactPickerRequest,
        window: AndroidBackend.Window?,
        onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
        onFinished: @escaping @MainActor (Result<[Contact], SystemPickerError>) -> Void
    ) {
        (self.backend, self.request, self.window) = (backend, request, window)
        (self.onPresented, self.onFinished) = (onPresented, onFinished)
    }

    func pick(_ kind: String) {
        let intent = AndroidKit.Intent("android.intent.action.PICK", environment: AndroidBackend.env)
        _ = intent.setType(kind.replacingOccurrences(of: ".item/", with: ".dir/"))
        backend.launchPicker(
            intent, service: "Intent.ACTION_PICK", window: window,
            onPresented: { [self] presentation in
                close = presentation.dismiss
                guard !isAnnounced else { return }
                isAnnounced = true
                onPresented(
                    SystemPickerPresentation(
                        service: presentation.service, evidence: presentation.evidence
                    ) { [self] in
                        isDismissed = true
                        close?()
                    })
            },
            onFailed: { [self] in onFinished(.failure($0)) }
        ) { [self] result in
            close = nil
            guard let uri = AndroidBackend.chosenURIs(in: result).first, !isDismissed else {
                // Back out of a further picker keeps what was chosen before it.
                // 從後續的選擇器返回時，保留先前選好的內容。
                if isDismissed || chosen.isEmpty { onFinished(.success([])) } else { offerMore() }
                return
            }
            switch AndroidBackend.contacts(at: uri) {
                case .failure(let error): onFinished(.failure(error))
                case .success(let contacts):
                    // One contact is asked for: a choice of another person replaces the first.
                    // 只要求一個聯絡人：選了另一個人就取代第一個。
                    if !request.allowsMultipleSelection,
                        chosen.first?.identifier != contacts.first?.identifier
                    {
                        chosen = []
                    }
                    contacts.forEach { chosen.merge($0) }
                    offerMore()
            }
        }
    }

    private func offerMore() {
        guard let last = chosen.last else { return }
        let wantsEmail = request.fields.contains(.emailAddresses) && last.emailAddresses.isEmpty
        let hasPhones = request.fields.contains(.phoneNumbers)
        var actions: [(label: String, action: () -> Void)] = []
        if wantsEmail && hasPhones {
            // Short: up to three of these share one row of the dialog. / 要短：最多三個共用對話框的一列。
            actions.append(("Add e-mail", { self.pick(ContactRow.email) }))
        }
        if request.allowsMultipleSelection {
            actions.append(
                ("Add contact", { self.pick(hasPhones || !wantsEmail ? ContactRow.phone : ContactRow.email) }))
        }
        guard !actions.isEmpty else {
            onFinished(.success(chosen))
            return
        }
        actions.append(("Done", { self.onFinished(.success(self.chosen)) }))
        let alert = backend.createAlert()
        alert.hooks.update(
            title: chosen.map(\.name).joined(separator: ", "), buttons: actions.map(\.label))
        close = { [self] in
            backend.dismissAlert(alert, window: window)
            onFinished(.success([]))
        }
        backend.showAlert(alert, window: window) { [self] index in
            close = nil
            actions[index].action()
        }
    }
}
