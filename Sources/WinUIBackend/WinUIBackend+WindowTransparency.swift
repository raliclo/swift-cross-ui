@_spi(Backends) import SwiftCrossUI
import UWP
import WinAppSDK
import WinUI
import WinUIInterop

// swiftlint:disable force_try

// A window that can be see-through: destinationOut with no group around it erases the
// window itself, as on AppKit, so what is behind the window shows in the hole.
//
// WinUI's window is opaque, and Composition cannot erase what is under a sprite. So the
// first such view in a window moves the window's content, with a copy of the window
// background beneath it, into a container that is drawn as one group (WinUIBlendGroups,
// VisualEffects): the group's erase mask then takes the background away too. The window
// under it gets no background and a clear system backdrop. Every other window keeps the
// plain tree. AndroidBackend does the same.
//
// 可以看穿的視窗：沒有群組的 destinationOut 擦除視窗本身(與 AppKit 相同),洞裡露出視窗後方。
//
// WinUI 的視窗不透明,Composition 也無法擦除 sprite 下方的東西。因此視窗中第一個這樣的 view 出現時，把視窗內容連同其下
// 一份視窗背景移進一個以群組繪製的容器(WinUIBlendGroups,見 VisualEffects):群組的擦除遮罩便連背景一起擦掉。其下的
// 視窗沒有背景，並使用透明的 system backdrop。其他視窗維持原本的樹。AndroidBackend 的做法相同。

/// A window backdrop that is nothing, so what the content leaves transparent shows
/// what is behind the window.
/// 什麼都沒有的視窗背景，讓內容留空之處露出視窗後方。
final class WinUIClearBackdrop: WinUI.SystemBackdrop {
    override func onTargetConnected(
        _ connectedTarget: WinAppSDK.AnyICompositionSupportsSystemBackdrop!,
        _ xamlRoot: WinUI.XamlRoot!
    ) throws {
        // The compositor below needs the system queue on this thread.
        // 下方的 compositor 需要此執行緒上的系統佇列。
        let queue = scui_ensure_system_dispatcher_queue()
        guard queue >= 0 else {
            logger.warning("no system dispatcher queue for a see-through window: \(queue)")
            return
        }
        connectedTarget.systemBackdrop = try UWP.Compositor().createColorBrush(
            UWP.Color(a: 0, r: 255, g: 255, b: 255)
        )
    }

    override func onTargetDisconnected(
        _ disconnectedTarget: WinAppSDK.AnyICompositionSupportsSystemBackdrop!
    ) throws {
        disconnectedTarget.systemBackdrop = nil
    }
}

extension CustomWindow {
    /// Moves the content into a container of its own, over a copy of the window
    /// background, and makes the window see-through beneath it. Returns the container
    /// and what it holds, the same ones each time.
    /// 把內容移進自己的容器(墊在視窗背景的複本之上),並讓其下的視窗可看穿。回傳該容器與其內容，每次相同。
    func seeThroughContent() -> (container: WinUI.Grid, content: WinUI.Grid)? {
        if let seeThrough { return seeThrough }
        guard let child, !isClosed, let children = grid.children else { return nil }
        var index: UInt32 = 0
        guard children.indexOf(child, &index) else { return nil }
        let container = WinUI.Grid()
        let content = WinUI.Grid()
        children.removeAt(index)
        content.children.append(child)
        container.children.append(content)
        children.append(container)
        try! WinUI.Grid.setRow(child, 0)
        try! WinUI.Grid.setRow(container, 2)
        seeThrough = (container, content)
        applyBackground(grid.background)
        systemBackdrop = WinUIClearBackdrop()
        let result = scui_window_enable_alpha(UnsafeMutableRawPointer(getHWND()))
        if result < 0 { logger.warning("a see-through window was refused by DWM: \(result)") }
        return seeThrough
    }

    /// The window background: the grid's own, or, once see-through, that of the rows
    /// drawn over it, so only the content can be erased.
    /// 視窗背景：平常在 grid 上；可看穿之後改放在其上的各列，因此只有內容可被擦除。
    func applyBackground(_ brush: WinUI.Brush?) {
        guard let seeThrough else {
            grid.background = brush
            return
        }
        grid.background = nil
        seeThrough.content.background = brush
        menuBar.background = brush
        toolbar.background = brush
        bottomBar.background = brush
    }
}
