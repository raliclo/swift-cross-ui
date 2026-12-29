extension BackendFeatures {
    /// Backend methods for Dynamic Type: the text size the user chose in the system's settings.
    ///
    /// A conforming backend puts the value in the root environment with
    /// ``EnvironmentValues/followingTextSize(of:)``, in ``Core/computeRootEnvironment(defaultEnvironment:)``, and calls
    /// the root environment's change handler when the setting changes, so that text is measured and laid out again.
    ///
    /// Text drawn with a resolved font is already at the user's size. A toolkit that scales text by itself must not do
    /// it again there; what it draws on its own, such as a menu, it keeps scaling.
    ///
    /// Dynamic Type 的 backend 方法：使用者在系統設定中選擇的文字大小。實作的 backend 在 ``Core/computeRootEnvironment(defaultEnvironment:)`` 中以
    /// ``EnvironmentValues/followingTextSize(of:)`` 把它放進根 environment,並在設定改變時呼叫根 environment 的變更 handler,讓文字重新量測與排版。以解析後字型繪製的文字已是使用者的大小：
    /// 會自行縮放文字的 toolkit 不可在那裡再縮放一次；它自己畫的部分(例如選單)則照舊由它縮放。
    @MainActor
    public protocol TextSizeSettings: Core {
        /// The setting now, read from the system. / 目前的設定，從系統讀取。
        var textSizeSetting: TextSizeSetting { get }
    }
}

extension EnvironmentValues {
    /// This environment with the user's text size, or the one `SCUI_TEXT_SIZE` names (a ``DynamicTypeSize`` case):
    /// a replay on a machine whose owner likes larger text needs the size its coordinates were measured at.
    /// 帶有使用者文字大小的 environment;若設定了 `SCUI_TEXT_SIZE`(``DynamicTypeSize`` 的 case 名稱)則用它：在使用者偏好大字的機器上重放動作檔時，需要量測座標時的大小。
    @MainActor
    @_spi(Backends) public func followingTextSize(
        of backend: some BackendFeatures.TextSizeSettings
    ) -> EnvironmentValues {
        with(\.textSizeSetting, TextSizeSetting.inEffect(for: backend))
    }
}
