/// The on-screen keyboard a text input asks for, with the names of
/// `UIKeyboardType`, which SwiftUI's `keyboardType(_:)` takes.
///
/// It chooses keys and never checks what is typed: a paste or a hardware
/// keyboard can still enter anything, as on iOS.
///
/// 文字輸入所要求的螢幕鍵盤，名稱與 SwiftUI 的 `keyboardType(_:)` 所接受的 `UIKeyboardType` 相同。它只決定按鍵，不檢查輸入內容：
/// 與 iOS 相同，貼上或實體鍵盤仍可輸入任何內容。
public enum KeyboardType: String, CaseIterable, Hashable, Sendable {
    /// The input's usual keyboard. 該輸入平常的鍵盤。
    case `default`
    /// A keyboard of ASCII characters. ASCII 字元鍵盤。
    case asciiCapable
    /// Numbers and punctuation. 數字與標點。
    case numbersAndPunctuation
    /// A keyboard for typing URLs. 輸入 URL 的鍵盤。
    case URL
    /// Digits only, for a PIN. 只有數字，用於 PIN。
    case numberPad
    /// A telephone keypad. 電話鍵盤。
    case phonePad
    /// A keyboard for a name or a telephone number. 輸入姓名或電話號碼的鍵盤。
    case namePhonePad
    /// A keyboard for typing email addresses. 輸入電子郵件地址的鍵盤。
    case emailAddress
    /// Digits and a decimal point. 數字與小數點。
    case decimalPad
    /// Text with easy access to @ and #. 容易輸入 @ 與 # 的文字鍵盤。
    case twitter
    /// Text for a web search, with easy access to space and period.
    /// 用於網頁搜尋的文字鍵盤，容易輸入空白與句點。
    case webSearch
    /// Digits only, always ASCII digits. 只有數字，且一律為 ASCII 數字。
    case asciiCapableNumberPad

    /// Deprecated in UIKit; the same as ``asciiCapable``.
    /// 在 UIKit 中已棄用；與 ``asciiCapable`` 相同。
    public static let alphabet = KeyboardType.asciiCapable
}

extension TextContentType {
    /// The keyboard a content type asks for when ``View/keyboardType(_:)`` does not say.
    /// 沒有 ``View/keyboardType(_:)`` 時，內容型別所要求的鍵盤。
    @_spi(Backends) public var keyboardType: KeyboardType {
        switch self {
            case .text: .default
            case .digits(ascii: false): .numberPad
            case .digits(ascii: true): .asciiCapableNumberPad
            case .url: .URL
            case .phoneNumber: .phonePad
            case .name: .namePhonePad
            case .decimal(signed: false): .decimalPad
            case .decimal(signed: true): .numbersAndPunctuation
            case .emailAddress: .emailAddress
        }
    }
}
