import CGtk

/// The GTK settings for the default display.
///
/// Settings are per-display, not per-window: GTK has no per-window theme
/// variant, so an app that asks two windows for opposite colour schemes cannot
/// have both.
///
/// GTK 的預設 display 設定。
///
/// 設定為 per-display 而非 per-window：GTK 沒有 per-window 的主題變體，因此若 app 要求兩個視窗
/// 使用相反的配色，無法同時滿足。
public class Settings: GObject {
    /// The wrapper handed out by ``default``, kept so that repeated accesses
    /// return the same object rather than a fresh one each time.
    ///
    /// A subscription registered through ``registerNotification(named:handler:)``
    /// lives on the wrapper, and ``GObject/deinit`` disconnects every handler
    /// the wrapper registered. A wrapper that nobody stores is released at the
    /// end of the statement that made it, so without the cache
    /// `Settings.default?.registerNotification(...)` would connect and
    /// disconnect in the same expression and could never fire. Caching removes
    /// that trap for every caller instead of asking each one to remember it.
    ///
    /// `nonisolated(unsafe)` because GTK is single-threaded by contract: every
    /// GTK call, including the one that fills this cache, must happen on the
    /// thread that ran `gtk_init`. That is a rule the compiler cannot see, and
    /// it is the same reason `WinUIBackend`'s `windowsByHWND` carries the same
    /// annotation.
    ///
    /// 標記 `nonisolated(unsafe)`，因為 GTK 依其約定是單執行緒的：所有 GTK 呼叫——包含填入此快取
    /// 的那一次——都必須發生在執行 `gtk_init` 的那條執行緒上。這是編譯器看不到的規則，也正是
    /// `WinUIBackend` 的 `windowsByHWND` 帶有相同標註的理由。
    private nonisolated(unsafe) static var cachedDefault: Settings?

    /// The settings object for the default display, or `nil` if there is no
    /// display yet.
    public static var `default`: Settings? {
        guard let pointer = gtk_settings_get_default() else {
            return nil
        }

        // Re-wrap if GTK handed back a different settings object, which happens
        // when the default display changes.
        if let cached = cachedDefault, cached.opaquePointer == pointer {
            return cached
        }

        let settings = Settings(pointer)
        cachedDefault = settings
        return settings
    }

    /// Whether to use the dark variant of the current theme.
    ///
    /// Note that this is a request, not a reading: it does not report whether
    /// the theme in effect is dark. A theme selected with `GTK_THEME=Adwaita:dark`
    /// leaves this `false` while drawing everything dark, so code that needs to
    /// know the ambient scheme has to look at a colour instead.
    ///
    /// 注意這是「要求」而非「讀數」：它並不回報目前生效的主題是否為深色。以
    /// `GTK_THEME=Adwaita:dark` 選定的主題會讓此值維持 `false`，卻把一切繪製成深色，因此需要知道
    /// 環境配色的程式必須改看顏色。
    @GObjectProperty(named: "gtk-application-prefer-dark-theme")
    public var preferDarkTheme: Bool

    /// Whether scrollbars float over the content instead of taking layout width.
    ///
    /// On by default in GTK 4, which is why a backend can report a scrollbar
    /// width of 0 and be right almost always. Desktops expose a matching
    /// accessibility setting, and turning it off is what makes the 0 wrong:
    /// the bars then occupy real width that the layout has not allowed for.
    ///
    /// 捲軸是否浮動於內容之上，而不佔用版面寬度。
    ///
    /// 在 GTK 4 中預設為開啟，這正是 backend 回報捲軸寬度為 0 卻幾乎總是正確的原因。桌面環境提供
    /// 對應的無障礙設定，而把它關閉便會使那個 0 變成錯的：捲軸此時會佔用實際寬度，而版面並未為它
    /// 預留空間。
    @GObjectProperty(named: "gtk-overlay-scrolling")
    public var overlayScrolling: Bool

    /// The font everything uses unless it names one, as "Family Size", e.g.
    /// "Segoe UI 11". GtkBackend's system font sets only size and weight, so the
    /// family comes from here.
    ///
    /// 未自行指定字型的一切所使用的字型，格式為「家族 字級」,例如 "Segoe UI 11"。GtkBackend 的系統字型只設定字級
    /// 與字重，因此家族來自這裡。
    @GObjectProperty(named: "gtk-font-name")
    public var fontName: String

    /// The font resolution, 1024 times the dots per inch, which GTK's `pt` sizes follow. GNOME's text scaling factor
    /// arrives here, as 96 * 1024 times the factor. -1 when nothing set it.
    /// 字型解析度，為 dpi 的 1024 倍,GTK 以 `pt` 表示的尺寸依此縮放。GNOME 的文字縮放倍率由此到達，值為 96 * 1024 乘以倍率。沒有任何設定時為 -1。
    @GObjectProperty(named: "gtk-xft-dpi")
    public var xftDPI: Int

    /// Which window buttons a header bar shows and on which side, e.g.
    /// "icon:minimize,maximize,close". `Window.minimizable` starts from this.
    ///
    /// header bar 顯示哪些視窗按鈕、放在哪一側，例如 "icon:minimize,maximize,close"。
    /// `Window.minimizable` 以此為起點。
    @GObjectProperty(named: "gtk-decoration-layout")
    public var decorationLayout: String?

    /// Calls `handler` whenever the named property changes, e.g.
    /// `notify::gtk-theme-name`.
    ///
    /// The subscription lives on this object and is disconnected when it is
    /// released. ``default`` caches its wrapper, so a subscription made through
    /// it lasts for the life of the process.
    ///
    /// 每當具名屬性變更時呼叫 `handler`，例如 `notify::gtk-theme-name`。
    ///
    /// 該訂閱寄生於此物件，並於其被釋放時中斷連線。``default`` 會快取其 wrapper，因此透過它建立
    /// 的訂閱可存續至行程結束。
    public func registerNotification(named name: String, handler: @escaping () -> Void) {
        // Not addSignal: `notify` passes a GParamSpec ahead of the user data,
        // so the parameterless form would take the GParamSpec for its box.
        addNotificationSignal(name: name, callback: handler)
    }
}
