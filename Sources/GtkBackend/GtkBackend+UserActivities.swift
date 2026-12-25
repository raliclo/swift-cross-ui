import CGtk
import Foundation
import Gtk
import GtkCHelpers
@_spi(Backends) import SwiftCrossUI

#if os(macOS)
    import AppKit
#endif

// What the user is doing, for the OS under GTK (plan-android-jni.md section 6): NSUserActivity on macOS (shared with
// AppKitBackend), UserActivityChannel on Windows (shared with WinUIBackend), KDE Connect on Linux and WSL.
// GTK 底下的作業系統對「使用者正在做什麼」的服務(plan-android-jni.md 第 6 節):macOS 上是 NSUserActivity(與 AppKitBackend 共用),Windows 上是
// UserActivityChannel(與 WinUIBackend 共用),Linux 與 WSL 上是 KDE Connect。
extension GtkBackend: BackendFeatures.UserActivities {
    public func advertiseUserActivity(_ activity: UserActivity, window: Window?) {
        #if os(macOS)
            _ = AppleUserActivityProvider.shared.advertise(activity)
            attach(activity, to: window)
        #elseif os(Windows)
            WindowsUserActivityProvider.shared.advertise(activity, window: nil)
            attach(activity, to: window)
        #else
            LinuxUserActivityProvider.shared.advertise(activity)
        #endif
    }

    #if os(macOS) || os(Windows)
        /// Gives the activity its native window, which GTK makes when it shows the window: later than the first view.
        /// 把原生視窗交給活動;GTK 在顯示視窗時才建立它，比第一個 view 晚。
        private func attach(_ activity: UserActivity, to window: Window?, attempts: Int = 50) {
            guard let window, attempts > 0 else { return }
            #if os(macOS)
                if let native = macWindow(of: window) as? NSWindow {
                    AppleUserActivityProvider.shared.attach(activity) { native.userActivity = $0 }
                    return
                }
            #else
                if let native = scui_window_hwnd(window.widgetPointer) {
                    WindowsUserActivityProvider.shared.setWindow(native, for: activity)
                    return
                }
            #endif
            Self.runInMainThread(afterMilliseconds: 100) { [weak self, weak window] in
                self?.attach(activity, to: window, attempts: attempts - 1)
            }
        }
    #endif

    /// Takes it back, from the window as well. / 收回它，也從視窗收回。
    public func withdrawUserActivity(_ activity: UserActivity, window: Window?) {
        #if os(macOS)
            guard let native = AppleUserActivityProvider.shared.withdraw(activity) else { return }
            if let window = window.flatMap({ macWindow(of: $0) }) as? NSWindow, window.userActivity === native {
                window.userActivity = nil
            }
        #elseif os(Windows)
            WindowsUserActivityProvider.shared.withdraw(activity)
        #else
            LinuxUserActivityProvider.shared.withdraw(activity)
        #endif
    }

    public func installUserActivityContinuation() {
        #if os(macOS)
            Self.addUserActivityMethodToDelegate()
        #elseif !os(Windows)
            LinuxUserActivityProvider.shared.listen()
        #endif
    }

    #if os(macOS)
        /// GTK's NSApplication delegate has no `application(_:continue:restorationHandler:)`, which is where macOS
        /// brings an activity, so the method is added to its class. Set again as the delegate, because
        /// NSApplication notes at that moment which methods the delegate has.
        /// GTK 的 NSApplication delegate 沒有 `application(_:continue:restorationHandler:)`,而 macOS 正是由此送來活動，所以把這個方法加到它的
        /// 類別上。再設定一次 delegate,因為 NSApplication 在設定的當下記住 delegate 有哪些方法。
        private static func addUserActivityMethodToDelegate() {
            guard let delegate = NSApplication.shared.delegate, let type = object_getClass(delegate) else {
                logger.warning("NSApplication has no delegate, so no user activity can be continued")
                return
            }
            typealias Handler = @convention(block) (AnyObject, NSApplication, NSUserActivity, AnyObject) -> Bool
            let block: Handler = { _, _, native, _ in
                nonisolated(unsafe) let native = native
                MainActor.assumeIsolated {
                    UserActivities.receive(AppleUserActivityProvider.activity(from: native)) { url in
                        AppleEventURLReceiver.current?.action(url)
                    }
                }
                return true
            }
            let selector = #selector(NSApplicationDelegate.application(_:continue:restorationHandler:))
            if class_addMethod(type, selector, imp_implementationWithBlock(block), "B@:@@@?") {
                NSApplication.shared.delegate = nil
                NSApplication.shared.delegate = delegate
            }
        }
    #endif
}
