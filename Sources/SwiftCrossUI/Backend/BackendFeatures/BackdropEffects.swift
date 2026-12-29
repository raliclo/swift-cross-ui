extension BackendFeatures {
    /// Backend methods for materials and Liquid Glass: a container that draws, behind its
    /// child, a blurred sample of what the window shows behind the container.
    ///
    /// Used by ``View/background(_:in:)`` with a ``Material``, ``Shape/fill(_:)`` with one,
    /// ``View/glassEffect(_:in:)`` and ``GlassEffectContainer``.
    ///
    /// The sample is live. A backend that took a picture of the backdrop once would look right
    /// in a screenshot and wrong as soon as something behind the view moved; P156 changes the
    /// backdrop and looks again.
    ///
    /// 材質與 Liquid Glass 的 backend 方法：一個容器，在其子元件後方畫出「視窗在該容器後方所顯示內容」的模糊取樣。取樣是即時的：
    /// 只拍一次背景的 backend 在截圖中看起來正確，後方一有動靜就錯了;P156 會改變背景再看一次。
    @MainActor
    public protocol BackdropEffects: Core {
        /// Creates a container that can draw a backdrop effect behind `child`. The child fills
        /// the container; `nil` makes a container with nothing on the effect.
        /// 建立能在 `child` 後方畫出背景效果的容器。子元件填滿容器；`nil` 則建立效果上沒有內容的容器。
        func createBackdropContainer(wrapping child: Widget?) -> Widget

        /// Sets the effect of a container made by ``createBackdropContainer(wrapping:)``,
        /// replacing the one before. Called at every commit, after the container's size is set.
        /// 設定容器的效果，取代先前的。每次 commit 都會呼叫，且在設定容器尺寸之後。
        func setBackdropEffect(
            _ effect: BackdropEffect,
            shape: BackdropShape,
            ofContainer container: Widget,
            environment: EnvironmentValues
        )

        /// Creates the container of a ``GlassEffectContainer``: the glass inside it shows what
        /// is behind the group, not the other glass in it.
        /// 建立 ``GlassEffectContainer`` 的容器：其中的玻璃顯示群組後方的內容，而不是群組裡的其他玻璃。
        func createGlassGroup(wrapping child: Widget) -> Widget

        /// Sets how close two pieces of glass in the group come before they merge, on a
        /// platform whose glass merges. / 設定群組中兩片玻璃多近時會融合(適用於玻璃會融合的平台)。
        func setGlassGroupSpacing(_ spacing: Double, ofGroup group: Widget)
    }
}
