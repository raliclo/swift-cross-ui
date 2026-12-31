/// Denotes a fully-featured backend that implements all features of
/// SwiftCrossUI.
///
/// ## Topics
///
/// ### Constituent Protocols
/// - ``BaseAppBackend``
/// - ``BackendFeatures/MenuButtons``
/// - ``BackendFeatures/Paths``
/// - ``BackendFeatures/Alerts``
/// - ``BackendFeatures/Sheets``
/// - ``BackendFeatures/IncomingURLs``
/// - ``BackendFeatures/ExternalURLs``
/// - ``BackendFeatures/RevealFiles``
/// - ``BackendFeatures/ApplicationMenus``
/// - ``BackendFeatures/FileDialogs``
/// - ``BackendFeatures/CornerRadius``
/// - ``BackendFeatures/WebViews``
/// - ``BackendFeatures/WebViewMediaCapture``
/// - ``BackendFeatures/WebPages``
/// - ``BackendFeatures/AttributedTextEditors``
/// - ``BackendFeatures/Tables``
/// - ``BackendFeatures/Gestures``
/// - ``BackendFeatures/Tooltips``
/// - ``BackendFeatures/Colors``
/// - ``BackendFeatures/DatePickers``
/// - ``BackendFeatures/Windowing``
/// - ``BackendFeatures/ButtonPressState``
/// - ``BackendFeatures/TabViews``
/// - ``BackendFeatures/KeyboardAvoidance``
/// **Adding a requirement here does not make the backends conform to it.**
///
/// This is a protocol composition, and only ``AppKitBackend`` declares itself a
/// `FullAppBackend` (in its class declaration). The other four list their
/// features one by one -- GtkBackend, WinUIBackend and UIKitBackend in their
/// class declarations, and for `AndroidBackend` a per-feature
/// `extension AndroidBackend: BackendFeatures.X` in its own file. So a
/// requirement added here is enforced by the compiler on exactly ONE backend.
///
/// For example, `Popovers` was once added to this list and the five
/// `extension X: BackendFeatures.Popovers` declarations deleted at the same
/// time. AppKitBackend was covered. The other four silently stopped
/// conforming: the methods were all still there, so every target compiled
/// clean, and `@CastBackend` does a *runtime* cast -- so `P50` launched,
/// rendered nothing, and died with
/// `Fatal error: 'GtkBackend' does not implement 'BackendFeatures.Popovers'`.
/// The sweep reported `launch ok / capture fail`, which reads like a screenshot
/// problem.
///
/// When adding a requirement here, add the conformance to all five backends in
/// the same change, and build at least one that is NOT AppKit.
///
/// **在此處新增一項 requirement，並不會讓各 backend 因此 conform。**
///
/// 這是一個 protocol 組合，而只有 ``AppKitBackend`` 宣告自己是 `FullAppBackend`(在它的類別宣告中)。
/// 其餘四個是逐項列舉自己的 feature——GtkBackend、WinUIBackend、UIKitBackend 在各自的類別宣告中,
/// 而 `AndroidBackend` 則是在各自的檔案中以
/// `extension AndroidBackend: BackendFeatures.X` 逐項宣告。因此在此處新增的 requirement，編譯器
/// 只會對「恰好一個」backend 強制執行。
///
/// 實例:`Popovers` 曾被加進本清單，同時五個 `extension X: BackendFeatures.Popovers` 宣告被一併刪除。
/// AppKitBackend 確實被涵蓋了；另外四個則靜默地不再 conform——方法全都還在，所以每個 target 都編得
/// 乾乾淨淨，而 `@CastBackend` 做的是**執行期**轉型，於是 `P50` 啟動了、什麼都沒畫，然後以
/// `Fatal error: 'GtkBackend' does not implement 'BackendFeatures.Popovers'` 終止。sweep 回報的是
/// `launch ok / capture fail`，讀起來像是截圖出了問題。
///
/// 在此處新增 requirement 時，請在同一次變更中把 conformance 加到全部五個 backend，並且至少建置一個
/// **不是** AppKit 的 backend。
public typealias FullAppBackend =
    BaseAppBackend
        & BackendFeatures.MenuButtons
        & BackendFeatures.Paths
        & BackendFeatures.Alerts
        & BackendFeatures.Sheets
        & BackendFeatures.Popovers
        & BackendFeatures.IncomingURLs
        & BackendFeatures.ExternalURLs
        & BackendFeatures.RevealFiles
        & BackendFeatures.ApplicationMenus
        & BackendFeatures.FileDialogs
        & BackendFeatures.CornerRadius
        & BackendFeatures.WebViews
        & BackendFeatures.WebViewMediaCapture
        & BackendFeatures.WebPages
        & BackendFeatures.AttributedTextEditors
        & BackendFeatures.Tables
        & BackendFeatures.Gestures
        & BackendFeatures.Tooltips
        & BackendFeatures.Colors
        & BackendFeatures.DatePickers
        & BackendFeatures.Windowing
        & BackendFeatures.Gradients
        // GtkBackend, WinUIBackend and UIKitBackend list this conformance in
        // their own class declarations, and AndroidBackend declares it on its
        // `AndroidBackend+ButtonPressState.swift` extension as it does for every
        // other feature. Only AppKitBackend is covered by this line, which is
        // exactly the trap the note above describes.
        //
        // Consequence for the implementation files, stated because getting it
        // wrong is `error: redundant conformance` and not something the reader
        // can guess: four of the five must be a bare `extension XBackend { ... }`
        // -- AppKit because of this composition, the other three because of
        // their class declarations. Only AndroidBackend writes
        // `extension AndroidBackend: BackendFeatures.ButtonPressState`.
        //
        // GtkBackend、WinUIBackend 與 UIKitBackend 於各自的類別宣告中列出該 conformance,而 AndroidBackend
        // 則如同它對其他所有 feature 的做法，宣告在 `AndroidBackend+ButtonPressState.swift` 的 extension 上。
        // 本行只涵蓋 AppKitBackend——那正是上方註記所描述的陷阱。
        //
        // 對實作檔案的影響（之所以明說，是因為弄錯會得到 `error: redundant conformance`，而讀者無從
        // 猜測）：五者之中有四者必須寫成不帶 conformance 的 `extension XBackend { ... }`——AppKit 是
        // 因為本組合，另外三者是因為它們的類別宣告。只有 AndroidBackend 寫
        // `extension AndroidBackend: BackendFeatures.ButtonPressState`。
        & BackendFeatures.ButtonPressState
        // The same arrangement as ButtonPressState: AppKitBackend is covered by
        // this line and implements it in a bare extension; the other four declare
        // `BackendFeatures.BackNavigation` and `BackendFeatures.SheetBackNavigation` themselves.
        // 與 ButtonPressState 相同的安排:AppKitBackend 由本行涵蓋，並以不帶 conformance 的 extension 實作；其餘四者自行
        // 宣告 `BackendFeatures.BackNavigation` 與 `BackendFeatures.SheetBackNavigation`。
        & BackendFeatures.TabViews
        & BackendFeatures.KeyboardAvoidance
        & BackendFeatures.BackNavigation
        & BackendFeatures.SheetBackNavigation
        & BackendFeatures.SearchFields
        & BackendFeatures.ListSwipeActions
        & BackendFeatures.DocumentWindows

/// A typealias for ``FullAppBackend``.
///
/// Long story short, [SwiftCrossUI PR #513](https://github.com/moreSwift/swift-cross-ui/pull/513)
/// completely refactored the monolithic `AppBackend` protocol, splitting it out
/// into around three dozen smaller protocols. This typealias now refers to
/// another typealias that composes all of these protocols together, meaning
/// it should behave just as it used to.
///
/// After SwiftCrossUI 1.0.0, this typealias will be removed and we may choose
/// to reuse the name `AppBackend`.
@available(
    *,
    deprecated,
    renamed: "FullAppBackend",
    message: """
        This is now a composition of many smaller protocols; see SwiftCrossUI \
        PR #513 for details
        """
)
public typealias AppBackend = FullAppBackend
