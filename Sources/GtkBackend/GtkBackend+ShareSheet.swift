import CGtk
import Foundation
import Gtk
import GtkCHelpers
@_spi(Backends) import SwiftCrossUI

#if os(macOS)
    import AppKit
#endif

// The share sheet of the OS (plan-android-jni.md section 6): NSSharingServicePicker on macOS (shared
// with AppKitBackend), DataTransferManager on Windows (shared with WinUIBackend). Linux and WSL have
// no share service, so the sheet is this backend's own; see gtk_share.c for what was looked for.
// 作業系統的分享表單(plan-android-jni.md 第 6 節):macOS 上是 NSSharingServicePicker(與 AppKitBackend 共用),Windows 上
// 是 DataTransferManager(與 WinUIBackend 共用)。Linux 與 WSL 沒有分享服務，因此表單是這個 backend 自己的；找過什麼見
// gtk_share.c。
extension GtkBackend: BackendFeatures.ShareSheets {
    public func presentShareSheet(
        _ request: ShareRequest,
        relativeTo anchor: Widget?,
        window: Window?,
        onPresented: @escaping @MainActor (SharePresentation) -> Void,
        onFinished: @escaping @MainActor (Result<ShareResult, ShareError>) -> Void
    ) {
        #if os(macOS)
            guard
                let window,
                let native = scui_window_native_macos(window.widgetPointer),
                let view = Unmanaged<NSWindow>.fromOpaque(native).takeUnretainedValue().contentView
            else {
                onFinished(
                    .failure(
                        .failed(service: "NSSharingServicePicker", answer: "the window has no NSWindow")))
                return
            }
            // GTK draws every widget into one NSView, so the link is a rectangle of it.
            // GTK 把每個 widget 都畫進同一個 NSView,所以連結是它的一個矩形。
            var rect = NSRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            if let anchor, let origin = originInWindow(ofWidget: anchor) {
                let (width, height) = (
                    Double(gtk_widget_get_width(anchor.widgetPointer)),
                    Double(gtk_widget_get_height(anchor.widgetPointer))
                )
                rect = NSRect(
                    x: Double(origin.x),
                    y: view.isFlipped
                        ? Double(origin.y) : view.bounds.height - Double(origin.y) - height,
                    width: width, height: height
                )
            }
            MacShareSheet.present(
                request, relativeTo: rect, of: view, onPresented: onPresented, onFinished: onFinished)
        #elseif os(Windows)
            guard let window, let handle = scui_window_hwnd(window.widgetPointer) else {
                onFinished(
                    .failure(.failed(service: "DataTransferManager", answer: "the window has no HWND")))
                return
            }
            WindowsShareSheet.present(
                request, window: handle, onPresented: onPresented, onFinished: onFinished)
        #else
            LinuxShareSheet.present(
                request,
                parent: window.map { UnsafeMutableRawPointer($0.widgetPointer) },
                onPresented: onPresented,
                onFinished: onFinished
            )
        #endif
    }
}

#if !os(Windows) && !os(macOS)
    @MainActor
    private final class LinuxShareSheet {
        private static let service = "GtkBackend share sheet"

        private let items: [String]
        private let onPresented: @MainActor (SharePresentation) -> Void
        private let onFinished: @MainActor (Result<ShareResult, ShareError>) -> Void
        private var handle: OpaquePointer?

        private init(
            items: [String],
            onPresented: @escaping @MainActor (SharePresentation) -> Void,
            onFinished: @escaping @MainActor (Result<ShareResult, ShareError>) -> Void
        ) {
            self.items = items
            self.onPresented = onPresented
            self.onFinished = onFinished
        }

        static func present(
            _ request: ShareRequest,
            parent: UnsafeMutableRawPointer?,
            onPresented: @escaping @MainActor (SharePresentation) -> Void,
            onFinished: @escaping @MainActor (Result<ShareResult, ShareError>) -> Void
        ) {
            let sheet = LinuxShareSheet(
                items: request.items.map { item in
                    switch item {
                        case .url(let url): url.absoluteString
                        case .text(let text): text
                    }
                },
                onPresented: onPresented,
                onFinished: onFinished
            )
            // Released by the finished callback, which comes once. / 由只來一次的 finished callback 釋放。
            let context = Unmanaged.passRetained(sheet).toOpaque()
            let links = request.links.map { strdup($0.absoluteString) }
            let files = request.files.map { strdup($0.path) }
            defer { for string in links + files { free(string) } }
            let linkPointers = links.map { UnsafePointer($0) } + [nil]
            let filePointers = files.map { UnsafePointer($0) } + [nil]

            sheet.handle = scui_share_sheet_present(
                parent?.assumingMemoryBound(to: GtkWindow.self),
                request.title,
                request.subject,
                request.text,
                linkPointers,
                filePointers,
                { context, evidence, targets in
                    let evidence = evidence.map { String(cString: $0) } ?? ""
                    let targets = targets.map { String(cString: $0) } ?? ""
                    let address = UInt(bitPattern: context)
                    MainActor.assumeIsolated {
                        LinuxShareSheet.at(address)?.presented(evidence, targets)
                    }
                },
                { context, status, text in
                    let text = text.map { String(cString: $0) } ?? ""
                    let address = UInt(bitPattern: context)
                    MainActor.assumeIsolated {
                        guard let sheet = LinuxShareSheet.at(address) else { return }
                        sheet.finished(status, text)
                        Unmanaged.passUnretained(sheet).release()
                    }
                },
                context
            )
        }

        private static func at(_ address: UInt) -> LinuxShareSheet? {
            UnsafeRawPointer(bitPattern: address).map {
                Unmanaged<LinuxShareSheet>.fromOpaque($0).takeUnretainedValue()
            }
        }

        private func presented(_ evidence: String, _ targets: String) {
            onPresented(
                SharePresentation(
                    service: Self.service,
                    evidence: evidence,
                    items: items,
                    targets: targets.split(separator: "\n").map(String.init),
                    dismiss: { if let handle = self.handle { scui_share_sheet_dismiss(handle) } }
                ))
        }

        private func finished(_ status: Int32, _ text: String) {
            handle = nil
            switch status {
                case 1: onFinished(.success(.completed(target: text)))
                case 0: onFinished(.success(.cancelled))
                default: onFinished(.failure(.failed(service: Self.service, answer: text)))
            }
        }
    }
#endif
