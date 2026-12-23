#if os(macOS) || os(iOS) || os(visionOS)
    import Contacts
    import ContactsUI
    import Foundation
    @_spi(Backends) import SwiftCrossUI

    extension Contact {
        /// Keys the picker did not fetch are left out: reading one raises an
        /// Objective-C exception. 略過選擇器沒有取得的 key:讀取它會引發 Objective-C 例外。
        init(_ contact: CNContact) {
            func value<Value>(_ key: String, _ path: KeyPath<CNContact, Value>) -> Value? {
                contact.isKeyAvailable(key) ? contact[keyPath: path] : nil
            }
            func text(_ key: String, _ path: KeyPath<CNContact, String>) -> String? {
                value(key, path).flatMap { $0.isEmpty ? nil : $0 }
            }
            let given = text(CNContactGivenNameKey, \.givenName)
            let family = text(CNContactFamilyNameKey, \.familyName)
            let organization = text(CNContactOrganizationNameKey, \.organizationName)
            var components = PersonNameComponents()
            components.givenName = given
            components.middleName = text(CNContactMiddleNameKey, \.middleName)
            components.familyName = family
            // Family name first where the name is written that way. / 依該姓名的寫法決定姓氏是否在前。
            let name = PersonNameComponentsFormatter.localizedString(from: components, style: .long)
            self.init(
                identifier: contact.identifier,
                name: name.isEmpty
                    ? organization ?? text(CNContactNicknameKey, \.nickname) ?? "" : name,
                givenName: given,
                familyName: family,
                organization: organization,
                phoneNumbers: (value(CNContactPhoneNumbersKey, \.phoneNumbers) ?? []).map {
                    Value(label: Self.label($0.label), value: $0.value.stringValue)
                },
                emailAddresses: (value(CNContactEmailAddressesKey, \.emailAddresses) ?? []).map {
                    Value(label: Self.label($0.label), value: $0.value as String)
                }
            )
        }

        /// `_$!<Home>!$_`, as the framework writes its own labels, is "home"; a
        /// user's own label is kept as it is.
        /// 框架自己的標籤寫成 `_$!<Home>!$_`,也就是「home」;使用者自訂的標籤保持原樣。
        static func label(_ label: String?) -> String? {
            guard let label, !label.isEmpty else { return nil }
            guard label.hasPrefix("_$!<"), label.hasSuffix(">!$_") else { return label }
            return label.dropFirst(4).dropLast(4).lowercased()
        }
    }

    extension ContactPickerRequest {
        /// The card the picker shows, and on macOS what it fetches.
        /// 選擇器顯示的內容；在 macOS 上也是它取得的內容。
        var displayedKeys: [String] {
            (fields.contains(.phoneNumbers) ? [CNContactPhoneNumbersKey] : [])
                + (fields.contains(.emailAddresses) ? [CNContactEmailAddressesKey] : [])
        }
    }
#endif

#if os(iOS) || os(visionOS)
    import UIKit

    /// `CNContactPickerViewController`: it runs in a process of its own, so the app
    /// needs no permission and gets the chosen contacts only.
    /// `CNContactPickerViewController`:它在自己的行程中執行，所以 app 不需要權限，也只會得到被選中的聯絡人。
    @MainActor
    class AppleContactPicker: NSObject, CNContactPickerDelegate {
        private static let service = "CNContactPickerViewController"
        /// Alive from `present` to the end; the picker holds its delegate weakly.
        /// 從 `present` 活到結束；picker 只弱引用它的 delegate。
        private static var open: Set<AppleContactPicker> = []

        private let onFinished: @MainActor (Result<[Contact], SystemPickerError>) -> Void
        private let presenter = ApplePickerPresenter()

        fileprivate init(
            onFinished: @escaping @MainActor (Result<[Contact], SystemPickerError>) -> Void
        ) {
            self.onFinished = onFinished
        }

        static func present(
            _ request: ContactPickerRequest,
            over backend: any BaseAppBackend,
            window: Any?,
            onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
            onFinished: @escaping @MainActor (Result<[Contact], SystemPickerError>) -> Void
        ) {
            // UIKit reads "one" or "several" from which delegate method exists.
            // UIKit 由存在哪個 delegate 方法判斷是「一個」還是「多個」。
            let delegate =
                request.allowsMultipleSelection
                ? SeveralContacts(onFinished: onFinished) : OneContact(onFinished: onFinished)
            let picker = CNContactPickerViewController()
            picker.delegate = delegate
            picker.displayedPropertyKeys = request.displayedKeys
            open.insert(delegate)
            delegate.presenter.present(
                picker, over: backend, window: window,
                shown: { [weak delegate] evidence in
                    onPresented(
                        SystemPickerPresentation(service: service, evidence: evidence) {
                            delegate?.finish(.success([]))
                        })
                },
                closedByUser: { [weak delegate] in delegate?.finish(.success([])) },
                failed: { [weak delegate] answer in
                    delegate?.finish(
                        .failure(
                            .failed(
                                DeviceServiceReport(service: service, call: "present", answer: answer))))
                }
            )
        }

        fileprivate func finish(_ result: Result<[Contact], SystemPickerError>) {
            guard Self.open.remove(self) != nil else { return }
            presenter.close { self.onFinished(result) }
        }

        nonisolated func contactPickerDidCancel(_ picker: CNContactPickerViewController) {
            MainActor.assumeIsolated { finish(.success([])) }
        }
    }

    private final class OneContact: AppleContactPicker {
        nonisolated func contactPicker(
            _ picker: CNContactPickerViewController, didSelect contact: CNContact
        ) {
            let contact = Contact(contact)
            MainActor.assumeIsolated { finish(.success([contact])) }
        }
    }

    private final class SeveralContacts: AppleContactPicker {
        nonisolated func contactPicker(
            _ picker: CNContactPickerViewController, didSelect contacts: [CNContact]
        ) {
            let contacts = contacts.map(Contact.init)
            MainActor.assumeIsolated { finish(.success(contacts)) }
        }
    }
#endif
