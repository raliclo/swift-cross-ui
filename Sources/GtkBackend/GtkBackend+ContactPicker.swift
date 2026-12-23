#if !os(macOS)
    import CGtk
    import Foundation
    import Gtk
    import GtkCHelpers
    @_spi(Backends) import SwiftCrossUI

    // The contact picker follows the OS, not GTK (plan-android-jni.md section 6). On macOS the module
    // SwiftCrossUIContacts presents Apple's itself, so this file is empty there; on Windows it is shared
    // with WinUIBackend. Linux and WSL have no picker to call: this lists what Evolution Data Server has,
    // and without that service lets the user choose a vCard file. See gtk_contacts.c.
    // 聯絡人選擇器跟著作業系統，而不是 GTK(plan-android-jni.md 第 6 節)。macOS 上由 SwiftCrossUIContacts 模組自己呈現 Apple 的選擇器，所以本檔在
    // 那裡是空的；Windows 上與 WinUIBackend 共用。Linux 與 WSL 沒有可呼叫的選擇器：這裡列出 Evolution Data Server 所有的聯絡人，沒有這個服務時讓
    // 使用者選擇 vCard 檔案。見 gtk_contacts.c。
    extension GtkBackend: BackendFeatures.ContactPickers {
        public func presentContactPicker(
            _ request: ContactPickerRequest,
            window: Window?,
            onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
            onFinished: @escaping @MainActor (Result<[Contact], SystemPickerError>) -> Void
        ) {
            #if os(Windows)
                WindowsContactPicker.present(
                    request, window: window.flatMap { scui_window_hwnd($0.widgetPointer) },
                    onPresented: onPresented, onFinished: onFinished)
            #else
                let loading = LinuxPicker(onPresented: { _ in }) { [self] answer in
                    switch answer {
                        case .chosen(let cards):
                            choose(
                                from: VCard.contacts(in: cards), request, service: "Evolution Data Server",
                                window: window, onPresented: onPresented, onFinished: onFinished)
                        case .absent(let report):
                            logger.info("no address book service, so a vCard file is asked for: \(report)")
                            chooseFile(
                                request, window: window, because: report,
                                onPresented: onPresented, onFinished: onFinished)
                        case .failed(let report): onFinished(.failure(.failed(report)))
                        case .cancelled: onFinished(.success([]))
                    }
                }
                scui_contacts_load(LinuxPicker.finished, loading.context)
            #endif
        }

        #if !os(Windows)
            private func choose(
                from all: [Contact],
                _ request: ContactPickerRequest,
                service: String,
                window: Window?,
                onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
                onFinished: @escaping @MainActor (Result<[Contact], SystemPickerError>) -> Void
            ) {
                let contacts = all.sorted {
                    $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                }
                let picker = LinuxPicker(onPresented: onPresented) { answer in
                    switch answer {
                        case .chosen(let rows):
                            let chosen = rows.split(whereSeparator: \.isNewline).compactMap { Int($0) }
                            onFinished(.success(chosen.map { contacts[$0] }))
                        case .cancelled: onFinished(.success([]))
                        case .absent(let report), .failed(let report):
                            onFinished(.failure(.failed(report)))
                    }
                }
                let details = contacts.map { contact in
                    let contact = contact.keeping(request.fields)
                    return (contact.phoneNumbers + contact.emailAddresses).map(\.value)
                        .joined(separator: ", ")
                }
                let handle = LinuxPicker.withStrings(contacts.map(\.name)) { names in
                    LinuxPicker.withStrings(details) { details in
                        scui_contact_sheet_present(
                            window.map {
                                UnsafeMutableRawPointer($0.widgetPointer)
                                    .assumingMemoryBound(to: GtkWindow.self)
                            },
                            names, details, request.allowsMultipleSelection ? 1 : 0, service,
                            LinuxPicker.presented, LinuxPicker.finished, picker.context)
                    }
                }
                if let handle {
                    picker.dismiss = { scui_contact_sheet_dismiss(handle) }
                }
            }

            private func chooseFile(
                _ request: ContactPickerRequest,
                window: Window?,
                because report: DeviceServiceReport,
                onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
                onFinished: @escaping @MainActor (Result<[Contact], SystemPickerError>) -> Void
            ) {
                // The list that may follow the dialog is part of the same picker.
                // 對話框之後可能出現的清單屬於同一個選擇器。
                var close: (@MainActor () -> Void)?
                LinuxPicker.presentFiles(
                    folder: SCUI_FILES_CONTACTS,
                    title: "Choose a contact file (vCard)",
                    kind: "Contacts",
                    mimeTypes: ["text/vcard", "text/x-vcard", "text/directory"],
                    maximum: request.allowsMultipleSelection ? nil : 1,
                    window: window,
                    onPresented: { presentation in
                        close = presentation.dismiss
                        onPresented(
                            SystemPickerPresentation(
                                service: presentation.service,
                                evidence: "\(presentation.evidence); \(report)"
                            ) { close?() })
                    }
                ) { [self] result in
                    switch result {
                        case .failure(let error): onFinished(.failure(error))
                        case .success(let files):
                            ContactFile.read(files) { read in
                                switch read {
                                    case .failure(let error): onFinished(.failure(error))
                                    case .success(let contacts)
                                    where contacts.count <= 1 || contacts.count == files.count:
                                        onFinished(.success(contacts))
                                    case .success(let contacts):
                                        choose(
                                            from: contacts, request, service: "the vCard file",
                                            window: window, onPresented: { close = $0.dismiss },
                                            onFinished: onFinished)
                                }
                            }
                    }
                }
            }
        #endif
    }
#endif
