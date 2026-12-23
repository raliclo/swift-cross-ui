/// A picker of the operating system that is on screen: photos or contacts.
/// 已在畫面上的作業系統選擇器：照片或聯絡人。
@MainActor
public struct SystemPickerPresentation {
    /// The system's service, e.g. "PHPickerViewController". 系統的服務。
    public let service: String
    /// How it is known that the picker appeared. 如何得知選擇器出現了。
    public let evidence: String
    /// Closes the picker, which then ends as cancelled. 關閉選擇器，它會以取消結束。
    public let dismiss: @MainActor () -> Void

    @_spi(Backends)
    public init(service: String, evidence: String, dismiss: @escaping @MainActor () -> Void) {
        self.service = service
        self.evidence = evidence
        self.dismiss = dismiss
    }
}

/// Why a picker could not be used. Closing it without choosing is not an error:
/// the result is then empty.
/// 選擇器無法使用的原因。沒有選擇就關閉不是錯誤：那時的結果是空的。
public enum SystemPickerError: Error, Equatable, CustomStringConvertible {
    /// The operating system has no such service; the report says what was asked
    /// and what it answered. 作業系統沒有這個服務；report 說明問了什麼、它回答了什麼。
    case unavailable(DeviceServiceReport)
    /// The service is there and failed. 服務存在，但失敗了。
    case failed(DeviceServiceReport)
    /// The backend in use has no such picker: only backends outside the shipped
    /// five (Curses, LVGL, Qt) say this.
    /// 使用中的 backend 沒有這種選擇器：只有已發布的五個以外的 backend 會如此回報。
    case unsupported(backend: String)

    public var description: String {
        switch self {
            case .unavailable(let report): "no such service -- \(report)"
            case .failed(let report): "the picker failed -- \(report)"
            case .unsupported(let backend): "\(backend) has no such picker"
        }
    }
}

/// Runs a callback-based picker as an `async` call. For the picker modules.
/// 把以 callback 運作的選擇器當成 `async` 呼叫執行。供選擇器模組使用。
@MainActor
@_spi(Backends) public enum SystemPicker {
    public typealias Presented = @MainActor (SystemPickerPresentation) -> Void

    /// `start` opens the picker and calls its second argument once, last.
    /// Cancelling the task closes the picker.
    /// `start` 開啟選擇器，並在最後呼叫它的第二個引數一次。取消 task 會關閉選擇器。
    public static func run<Value: Sendable>(
        onPresented: Presented?,
        _ start: (
            _ onPresented: @escaping Presented,
            _ onFinished: @escaping @MainActor (Result<Value, SystemPickerError>) -> Void
        ) -> Void
    ) async throws -> Value {
        let picker = OpenPicker()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                start(
                    { presentation in
                        guard !picker.isFinished else { return }
                        picker.dismiss = presentation.dismiss
                        onPresented?(presentation)
                        if picker.isCancelled { presentation.dismiss() }
                    },
                    { result in
                        // Once, whatever the system does. / 不論系統怎麼做，只完成一次。
                        guard !picker.isFinished else { return }
                        picker.isFinished = true
                        picker.dismiss = nil
                        continuation.resume(with: result)
                    }
                )
            }
        } onCancel: {
            Task { @MainActor in
                picker.isCancelled = true
                picker.dismiss?()
            }
        }
    }

    @MainActor
    private final class OpenPicker {
        var dismiss: (@MainActor () -> Void)?
        var isCancelled = false
        var isFinished = false
        nonisolated init() {}
    }
}
