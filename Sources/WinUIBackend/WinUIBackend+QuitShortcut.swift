import Foundation
import WinSDK
import WinUI

/// Ctrl+Q quits, as it does on GtkBackend (#478) and as Cmd+Q does on AppKit.
///
/// Read from the thread's messages, by the same `WH_GETMESSAGE` hook as Back
/// (WinUIBackend+BackNavigation.swift), and not from a `KeyboardAccelerator` on
/// the root grid: an accelerator there was measured not to fire when nothing in
/// the grid has focus. A `WebView2` that has focus reads its keys in another
/// process, so Ctrl+Q pressed inside a web page does not arrive here.
///
/// An app that gives Ctrl+Q to an item of its own menu bar keeps it: the key is
/// then left alone and WinUI invokes that item. The standard Quit item is one of
/// those, and quits by itself.
///
/// The app ends without asking the windows to close, as `g_application_quit`
/// does: a quit is not a close request. Documents with unsaved changes are asked about first (`requestQuit`).
///
/// Ctrl+Q 結束程式，與 GtkBackend(#478)以及 AppKit 的 Cmd+Q 相同。
///
/// 從執行緒的訊息讀取，與返回共用同一個 `WH_GETMESSAGE` hook(WinUIBackend+BackNavigation.swift),而不是在根 grid 上掛
/// `KeyboardAccelerator`:實測 grid 中沒有東西取得焦點時，那裡的加速鍵不會觸發。取得焦點的 `WebView2` 在另一個行程讀取按鍵，
/// 因此在網頁裡按的 Ctrl+Q 不會抵達此處。
///
/// app 若把 Ctrl+Q 給了自己選單列中的項目，就由該項目保有：此時不碰這個按鍵，由 WinUI 觸發該項目。標準的 Quit 項目也屬於這種，
/// 它自己會結束程式。
///
/// 結束時不要求各視窗關閉，與 `g_application_quit` 相同：結束程式不是關閉請求。有未儲存變更的文件會先詢問(`requestQuit`)。
@MainActor
enum WinUIQuitShortcut {
    /// Whether a message is Ctrl+Q with no other modifier. AltGr arrives as
    /// Ctrl+Alt, and AltGr+Q types `@` on a German keyboard, so Alt must be up.
    /// 訊息是否為沒有其他修飾鍵的 Ctrl+Q。AltGr 會以 Ctrl+Alt 抵達，而德文鍵盤的 AltGr+Q 是 `@`,所以 Alt 必須沒按著。
    nonisolated static func matches(_ message: MSG) -> Bool {
        guard message.message == UINT(WM_KEYDOWN), UInt64(message.wParam) == 0x51 else { return false }
        // VK_CONTROL down; VK_MENU, VK_SHIFT, VK_LWIN and VK_RWIN up.
        // VK_CONTROL 按著;VK_MENU、VK_SHIFT、VK_LWIN 與 VK_RWIN 沒按著。
        return GetKeyState(0x11) < 0 && [0x12, 0x10, 0x5B, 0x5C].allSatisfy { GetKeyState(Int32($0)) >= 0 }
    }

    /// Quits unless the menu bar of `window` has its own Ctrl+Q. Returns whether
    /// the key was taken.
    /// 結束程式，除非 `window` 的選單列有自己的 Ctrl+Q。回傳是否用掉了這個按鍵。
    static func quit(from window: CustomWindow) -> Bool {
        for index in 0..<window.menuBar.items.size {
            guard let menu = window.menuBar.items.getAt(index) else { continue }
            for itemIndex in 0..<menu.items.size where hasCtrlQ(menu.items.getAt(itemIndex)) {
                return false
            }
        }
        // After the hook has returned, not inside it.
        // 在 hook 返回之後才執行，不在其中執行。
        DispatchQueue.main.async {
            MainActor.assumeIsolated { WinUIBackend.requestQuit() }
        }
        return true
    }

    private static func hasCtrlQ(_ item: MenuFlyoutItemBase?) -> Bool {
        guard let item else { return false }
        if let submenu = item as? MenuFlyoutSubItem {
            for index in 0..<submenu.items.size where hasCtrlQ(submenu.items.getAt(index)) {
                return true
            }
        }
        guard let accelerators = item.keyboardAccelerators else { return false }
        for index in 0..<accelerators.size {
            if let accelerator = accelerators.getAt(index),
                accelerator.key == .q, accelerator.modifiers == .control
            {
                return true
            }
        }
        return false
    }
}
