extension BackendFeatures {
    /// The system's status bar -- clock, signal, battery -- over an app's window. Phones and tablets have one that an app
    /// may hide; a desktop's panel or menu bar belongs to the desktop, and SwiftUI has no `.statusBar` on macOS either.
    ///
    /// app 視窗上方的系統狀態列(時鐘、訊號、電量)。手機與平板有一條 app 可以隱藏的;桌面的面板或選單列屬於桌面，
    /// SwiftUI 在 macOS 上也沒有 `.statusBar`。
    @MainActor
    public protocol StatusBars<Window>: Core {
        /// Hides the status bar while `window` is in front, or shows it again.
        /// 在 `window` 位於前方時隱藏狀態列，或再次顯示。
        func setStatusBarHidden(ofWindow window: Window, to hidden: Bool)
    }
}
