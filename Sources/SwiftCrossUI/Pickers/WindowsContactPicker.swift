#if os(Windows)
    import Foundation
    import WindowsDeviceServices

    /// The contact picker of Windows, shared by WinUIBackend and GtkBackend: the
    /// file dialog on the user's Contacts folder, whose `.contact` files are
    /// Windows' own address book, and vCards anywhere else. A file that holds
    /// several contacts is followed by a list of them.
    /// Windows 的聯絡人選擇器，由 WinUIBackend 與 GtkBackend 共用：開在使用者「連絡人」資料夾的檔案對話框，其中的 `.contact` 檔就是 Windows 自己的
    /// 通訊錄，其他位置則可選擇 vCard。含有多個聯絡人的檔案，之後會再顯示它們的清單。
    ///
    /// Not `Windows.ApplicationModel.Contacts.ContactPicker`, which only hands the
    /// request to another app, once Windows' People. Microsoft removed that app from
    /// Windows 11 24H2. Asked from a desktop process on Windows Server 2025 (build
    /// 26100, 2026-12-23): `IsSupportedAsync()` is false, the object has no
    /// `IInitializeWithWindow`, `PickContactsAsync()` throws 0x8000000E, and no
    /// package offers the contact picker contract.
    /// 沒有使用 `Windows.ApplicationModel.Contacts.ContactPicker`:它只是把要求交給另一個 app,過去是 Windows 的「連絡人」(People),而 Microsoft 已從
    /// Windows 11 24H2 移除該 app。2026-12-23 於 Windows Server 2025(build 26100)的桌面行程中詢問:`IsSupportedAsync()` 為 false,物件沒有
    /// `IInitializeWithWindow`,`PickContactsAsync()` 丟出 0x8000000E,也沒有任何套件提供聯絡人選擇器的 contract。
    @MainActor
    @_spi(Backends) public enum WindowsContactPicker {
        public static func present(
            _ request: ContactPickerRequest,
            window: UnsafeMutableRawPointer?,
            onPresented: @escaping @MainActor (SystemPickerPresentation) -> Void,
            onFinished: @escaping @MainActor (Result<[Contact], SystemPickerError>) -> Void
        ) {
            var close: (@MainActor () -> Void)?
            WindowsFilePicker.present(
                folder: SCUI_WIN_FILES_CONTACTS,
                title: request.allowsMultipleSelection ? "Choose contacts" : "Choose a contact",
                kind: "Contacts",
                extensions: ContactFile.fileExtensions,
                maximum: request.allowsMultipleSelection ? nil : 1,
                window: window,
                onPresented: { presentation in
                    close = presentation.dismiss
                    onPresented(
                        SystemPickerPresentation(
                            service: presentation.service, evidence: presentation.evidence
                        ) { close?() })
                }
            ) { result in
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
                                    WindowsFilePicker.presentList(
                                        contacts.map(\.name),
                                        title: request.allowsMultipleSelection
                                            ? "Choose contacts" : "Choose a contact",
                                        multiple: request.allowsMultipleSelection,
                                        window: window,
                                        onPresented: { close = $0.dismiss }
                                    ) { chosen in
                                        onFinished(chosen.map { $0.map { contacts[$0] } })
                                    }
                            }
                        }
                }
            }
        }
    }
#endif
