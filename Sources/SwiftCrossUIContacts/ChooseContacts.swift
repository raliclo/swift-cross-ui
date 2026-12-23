@_spi(Backends) import SwiftCrossUI

/// Lets the user choose contacts; see ``EnvironmentValues/chooseContacts``.
/// 讓使用者選擇聯絡人；見 ``EnvironmentValues/chooseContacts``。
@MainActor
public struct ChooseContactsAction {
    let backend: any BaseAppBackend
    let window: Any?

    /// Shows the picker and returns the contacts the user chose; empty when it
    /// was closed without choosing. Throws ``SystemPickerError`` when it could not
    /// be used. Cancelling the task closes it.
    ///
    /// - Parameters:
    ///   - allowsMultipleSelection: Whether more than one may be chosen.
    ///   - fields: What the app needs besides the name.
    ///   - onPresented: Called when the picker is on screen.
    ///
    /// 顯示選擇器並回傳使用者選擇的聯絡人；未選擇就關閉時為空。無法使用時丟出 ``SystemPickerError``。取消 task 會關閉它。
    /// `allowsMultipleSelection` 為能否選擇一個以上;`fields` 是 app 除了名稱以外需要的內容;`onPresented` 在選擇器出現於畫面上時呼叫。
    public func callAsFunction(
        allowsMultipleSelection: Bool = false,
        requesting fields: ContactFields = [.phoneNumbers, .emailAddresses],
        onPresented: (@MainActor (SystemPickerPresentation) -> Void)? = nil
    ) async throws -> [Contact] {
        let request = ContactPickerRequest(
            allowsMultipleSelection: allowsMultipleSelection, fields: fields)
        return try await SystemPicker.run(onPresented: onPresented) { onPresented, onFinished in
            present(request, onPresented: onPresented) { result in
                onFinished(result.map { contacts in contacts.map { $0.keeping(fields) } })
            }
        }
    }

    private func present(
        _ request: ContactPickerRequest,
        onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
        onFinished: @escaping @MainActor (Result<[Contact], SystemPickerError>) -> Void
    ) {
        func present<Backend: BackendFeatures.ContactPickers>(_ backend: Backend) {
            backend.presentContactPicker(
                request, window: window as? Backend.Window,
                onPresented: onPresented, onFinished: onFinished)
        }
        if let backend = backend as? any BackendFeatures.ContactPickers {
            present(backend)
        } else {
            #if os(macOS) || os(iOS) || os(visionOS)
                AppleContactPicker.present(
                    request, over: backend, window: window,
                    onPresented: onPresented, onFinished: onFinished)
            #elseif os(tvOS)
                onFinished(
                    .failure(
                        .unavailable(
                            DeviceServiceReport(
                                service: "ContactsUI", call: "CNContactPickerViewController",
                                answer: "not on tvOS"))))
            #else
                onFinished(.failure(.unsupported(backend: "\(type(of: backend))")))
            #endif
        }
    }
}

extension EnvironmentValues {
    /// Lets the user choose contacts. The app sees only what was chosen, and
    /// needs no permission for it.
    ///
    /// ```swift
    /// import SwiftCrossUIContacts
    ///
    /// @Environment(\.chooseContacts) var chooseContacts
    /// ...
    /// for contact in try await chooseContacts(allowsMultipleSelection: true) {
    ///     invite(contact.name, contact.emailAddresses.first?.value)
    /// }
    /// ```
    ///
    /// | OS | Service |
    /// | --- | --- |
    /// | iOS | `CNContactPickerViewController` |
    /// | macOS (AppKit and GTK) | `CNContactPicker` |
    /// | Android 17 and newer | the contact picker, `ACTION_PICK_CONTACTS` |
    /// | Android 16 and older | `ACTION_PICK`, one number or address at a time; a dialog offers the next |
    /// | Windows (WinUI and GTK) | the file dialog on the Contacts folder: `.contact` files and vCards |
    /// | Linux (GTK) | a list of Evolution Data Server's address books; without that service, a vCard file |
    ///
    /// The given and family names, the organization and the labels are there where
    /// the system hands them over; ``Contact/name`` always is.
    ///
    /// 讓使用者選擇聯絡人。app 只看得到被選中的內容，而且不需要權限。各系統的服務見上表。名、姓、公司與標籤在系統有給時才有;``Contact/name`` 一律都有。
    @MainActor
    public var chooseContacts: ChooseContactsAction {
        ChooseContactsAction(backend: backend, window: window)
    }
}
