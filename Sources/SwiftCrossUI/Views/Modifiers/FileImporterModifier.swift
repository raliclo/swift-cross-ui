import Foundation

extension View {
    /// Asks for one file with the system's own dialog while `isPresented` is `true`.
    ///
    /// The file handed over is the user's own, not a copy. Cancelling sets `isPresented` to `false` and calls nothing.
    /// 在 `isPresented` 為 `true` 時，以系統自己的對話框詢問一個檔案。得到的是使用者自己的檔案，不是副本。取消時 `isPresented` 變為 `false`,不呼叫任何東西。
    public func fileImporter(
        isPresented: Binding<Bool>,
        allowedContentTypes: [ContentType],
        onCompletion: @escaping (_ result: Result<URL, any Error>) -> Void
    ) -> some View {
        FileDialogHost(content: self, isPresented: isPresented) { environment in
            let url = await environment.chooseFile(
                initialDirectory: environment.fileDialogDefaultDirectory,
                allowedContentTypes: allowedContentTypes,
                opensInPlace: true
            )
            if let url { onCompletion(.success(url)) }
        }
    }

    /// Asks for files with the system's own dialog while `isPresented` is `true`.
    /// 在 `isPresented` 為 `true` 時，以系統自己的對話框詢問檔案。
    ///
    /// - Parameter onCancellation: Runs when the user chooses nothing. 使用者沒有選擇時執行。
    public func fileImporter(
        isPresented: Binding<Bool>,
        allowedContentTypes: [ContentType],
        allowsMultipleSelection: Bool,
        onCompletion: @escaping (_ result: Result<[URL], any Error>) -> Void,
        onCancellation: @escaping () -> Void = {}
    ) -> some View {
        FileDialogHost(content: self, isPresented: isPresented) { environment in
            let urls: [URL]?
            if allowsMultipleSelection {
                urls = await environment.chooseFiles(
                    initialDirectory: environment.fileDialogDefaultDirectory,
                    allowedContentTypes: allowedContentTypes,
                    opensInPlace: true
                )
            } else {
                urls = await environment.chooseFile(
                    initialDirectory: environment.fileDialogDefaultDirectory,
                    allowedContentTypes: allowedContentTypes,
                    opensInPlace: true
                ).map { [$0] }
            }
            if let urls { onCompletion(.success(urls)) } else { onCancellation() }
        }
    }

    /// The folder in which the file dialogs of this view start. 這個 view 的檔案對話框從哪個資料夾開始。
    public func fileDialogDefaultDirectory(_ defaultDirectory: URL?) -> some View {
        environment(\.fileDialogDefaultDirectory, defaultDirectory)
    }
}

/// Shows a system dialog when its flag turns on, once, and turns the flag off when the dialog has answered.
///
/// A system's file dialog has no call that takes it back on every platform, so a flag that is turned off while the
/// dialog is up does not close it.
///
/// 旗標開啟時顯示一次系統對話框，對話框回答後關閉旗標。並非每個平台的檔案對話框都能由程式收回，所以在對話框開著時關閉旗標不會關閉它。
struct FileDialogHost<Content: View>: View {
    @Environment(\.self) private var environment
    @State private var isShowing = false

    var content: Content
    var isPresented: Binding<Bool>
    var present: @MainActor (EnvironmentValues) async -> Void

    init(
        content: Content,
        isPresented: Binding<Bool>,
        present: @escaping @MainActor (EnvironmentValues) async -> Void
    ) {
        self.content = content
        self.isPresented = isPresented
        self.present = present
    }

    var body: some View {
        content.onChange(of: isPresented.wrappedValue, initial: true) {
            guard isPresented.wrappedValue, !isShowing else { return }
            isShowing = true
            let environment = environment
            Task { @MainActor in
                await present(environment)
                isShowing = false
                isPresented.wrappedValue = false
            }
        }
    }
}
