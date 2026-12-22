import Foundation

/// Where the on-screen keyboard is, as far as a window's layout is concerned.
/// 就視窗排版而言，螢幕鍵盤的位置。
public struct KeyboardSafeArea: Equatable, Sendable {
    /// Whether an on-screen keyboard covers part of the window.
    /// 是否有螢幕鍵盤遮住視窗的一部分。
    public var isVisible: Bool
    /// How much of the window's content, from its bottom edge, the keyboard
    /// covers, in points. The content is laid out in what remains.
    /// 鍵盤從下緣起遮住視窗內容的高度(點)。內容以剩下的部分排版。
    public var overlap: Int

    public init(isVisible: Bool, overlap: Int) {
        self.isVisible = isVisible
        self.overlap = overlap
    }

    /// No keyboard. 沒有鍵盤。
    public static let none = KeyboardSafeArea(isVisible: false, overlap: 0)

    /// **A test aid.** The height `SCUI_SIMULATED_KEYBOARD_HEIGHT` gives, on a
    /// desktop backend only: while a text input there has the focus, the window
    /// behaves as if a keyboard that high covered its bottom edge. The desktop
    /// machines CI runs on have no touch screen, so no keyboard opens there.
    ///
    /// **測試輔助。** `SCUI_SIMULATED_KEYBOARD_HEIGHT` 所給的高度，只用於桌面 backend:文字輸入取得焦點期間，視窗的行為如同有一個
    /// 那麼高的鍵盤蓋住其下緣。CI 的桌面機器沒有觸控螢幕，所以那裡不會有鍵盤開啟。
    @_spi(Backends) public static let simulatedHeight: Int? =
        ProcessInfo.processInfo.environment["SCUI_SIMULATED_KEYBOARD_HEIGHT"].flatMap { Int($0) }
}

/// The text input that has the focus, read back from the native control. For
/// tests; see ``KeyboardInspection``.
/// 擁有焦點的文字輸入，由原生控制項讀回。供測試使用；見 ``KeyboardInspection``。
public struct NativeTextInputState: Equatable, Sendable {
    /// The input's top edge, from the top of the window's visible content.
    /// 輸入框上緣，自視窗可見內容的頂端起算。
    public var top: Int
    /// The input's bottom edge, from the same place. 輸入框下緣，起算處相同。
    public var bottom: Int
    /// Where the visible content ends: the keyboard's top edge, or the window's
    /// bottom edge without one. From the same place.
    /// 可見內容的終點：鍵盤的上緣，沒有鍵盤時為視窗下緣。起算處相同。
    public var visibleHeight: Int
    /// What the native control holds for ``View/keyboardType(_:)``, in the
    /// platform's own terms. 原生控制項為 ``View/keyboardType(_:)`` 所持有的值，以平台自己的用語表示。
    public var keyboardType: String
    /// The same, for ``View/submitLabel(_:)``. 同上，對應 ``View/submitLabel(_:)``。
    public var submitLabel: String

    public init(
        top: Int, bottom: Int, visibleHeight: Int, keyboardType: String, submitLabel: String
    ) {
        self.top = top
        self.bottom = bottom
        self.visibleHeight = visibleHeight
        self.keyboardType = keyboardType
        self.submitLabel = submitLabel
    }
}

extension BackendFeatures {
    /// Backend methods that keep a focused text input clear of the on-screen keyboard.
    ///
    /// The framework lays a window's content out in the space
    /// ``keyboardSafeArea(ofWindow:)`` leaves, then asks the backend to scroll the
    /// focused input into view, and moves the content up by whatever is still
    /// hidden. An input inside ``View/ignoresSafeArea(_:edges:)`` is left alone:
    /// its environment has `ignoresKeyboardSafeArea` set.
    ///
    /// What each platform reports:
    ///
    /// | Backend | Source |
    /// | --- | --- |
    /// | UIKitBackend | `UIResponder.keyboardWillChangeFrameNotification` |
    /// | AndroidBackend | the window insets of `WindowInsets.Type.ime()` |
    /// | WinUIBackend, GtkBackend on Windows | `InputPane`, through `IInputPaneInterop.GetForWindow` |
    /// | GtkBackend on Linux | nothing: the compositor shrinks or moves the window (Phosh, Plasma Mobile, GNOME Shell), so the input is scrolled into view when the window shrinks |
    /// | AppKitBackend, GtkBackend on macOS | nothing: the Accessibility Keyboard is a panel the user places, and AppKit has no keyboard frame |
    ///
    /// 讓取得焦點的文字輸入不被螢幕鍵盤遮住的 backend 方法。框架以 ``keyboardSafeArea(ofWindow:)`` 留下的空間排版視窗內容，再請 backend
    /// 把取得焦點的輸入捲入可見範圍，並將內容上移仍被遮住的部分。位於 ``View/ignoresSafeArea(_:edges:)`` 之內的輸入不處理：其環境設有
    /// `ignoresKeyboardSafeArea`。各平台回報的來源見上表:Linux 不回報，而是由 compositor 縮小或移動視窗，所以視窗縮小時會把輸入
    /// 捲入可見範圍;macOS 不回報,「輔助使用鍵盤」是使用者自行擺放的面板,AppKit 沒有鍵盤框架的資訊。
    @MainActor
    public protocol KeyboardAvoidance: Core {
        /// The part of a window's content the keyboard covers now.
        /// 目前鍵盤遮住視窗內容的部分。
        func keyboardSafeArea(ofWindow window: Window) -> KeyboardSafeArea

        /// Sets what to call when the keyboard opens, closes or changes size, and
        /// when another text input takes the focus while it is open.
        /// 設定在鍵盤開啟、關閉或改變大小時，以及在鍵盤開啟期間焦點移到另一個文字輸入時所呼叫的動作。
        func setKeyboardChangeHandler(
            ofWindow window: Window,
            to action: @escaping @MainActor () -> Void
        )

        /// Scrolls the focused text input into the visible part of the window, by
        /// moving the scroll views it is in.
        ///
        /// - Returns: How much higher the window's content has to go for the input
        ///   to be visible, in points; negative by the room to spare when it is
        ///   visible, so that content moved up earlier can come down again. `nil`
        ///   when no text input has the focus, when it ignores the keyboard, or
        ///   when the backend moves the whole content itself, as the root scroll
        ///   views of UIKitBackend and AndroidBackend do.
        ///
        /// 藉由移動其所在的 scroll view,把取得焦點的文字輸入捲入視窗的可見部分。回傳視窗內容還需要上移多少(點)才能看見該輸入；
        /// 已可見時為負值，即多餘的空間，讓先前上移的內容可以再下移。沒有文字輸入取得焦點、該輸入忽略鍵盤，或由 backend 自行移動整個內容時
        /// (如 UIKitBackend 與 AndroidBackend 的根 scroll view)為 `nil`。
        func revealFocusedTextInput(inWindow window: Window) -> Int?

        /// The focused text input's native state, or `nil` without one. For tests.
        /// 取得焦點之文字輸入的原生狀態；沒有時為 `nil`。供測試使用。
        func focusedTextInputState(inWindow window: Window) -> NativeTextInputState?
    }
}
