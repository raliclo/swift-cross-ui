import CWinRT
import Foundation
@_spi(Backends) import SwiftCrossUI
@_spi(WinRTInternal) import WebView2Core
import WinSDK
import WinUI
@_spi(WinRTInternal) import WindowsFoundation

extension WinUIBackend: BackendFeatures.WebViewMediaCapture {
    public func updateWebViewMediaCapture(
        _ webView: Widget,
        environment: EnvironmentValues,
        policy: WebViewMediaCapturePolicy
    ) {
        let webView = webView as! WebViewWidget
        webView.mediaCapturePolicy = policy
    }
}

extension WebViewWidget {
    /// Subscribes to `CoreWebView2.PermissionRequested` once the core exists
    /// (from `beginEnsureCore`'s completion; `coreWebView2` is nil before).
    ///
    /// WebView2 raises the event once per kind, so a page asking for camera and
    /// microphone together reaches the handler twice, `.camera` then
    /// `.microphone`, each answered on its own. Other kinds (geolocation,
    /// notifications, ...) keep WebView2's default. `.prompt` leaves `State` at
    /// `Default`, which is WebView2's own prompt; `.grant` is `Allow`, and Windows'
    /// own privacy setting ("Let desktop apps access your camera") still applies.
    ///
    /// core 存在後(在 `beginEnsureCore` 完成時;在那之前 `coreWebView2` 是 nil)訂閱
    /// `CoreWebView2.PermissionRequested`。WebView2 每種各發一次，所以同時索取相機與麥克風的頁面會讓 handler
    /// 被呼叫兩次(先 `.camera` 後 `.microphone`),各自回答。其他種類(定位、通知……)維持 WebView2 的預設。
    /// `.prompt` 把 `State` 留在 `Default`,即 WebView2 自己的提示;`.grant` 是 `Allow`,而 Windows 本身的隱私設定
    /// (「允許桌面 app 存取相機」)仍然適用。
    func listenForMediaCapture() {
        guard permissionRegistration == nil else { return }
        guard let core = control.coreWebView2 else {
            logger.warning("WebView2: no CoreWebView2 after the core started; camera and microphone requests keep WebView2's default")
            return
        }
        permissionRegistration = core.permissionRequested.addHandler { [weak self] _, args in
            guard let self, let args else { return }
            self.answer(args)
        }
    }

    private func answer(_ args: CoreWebView2PermissionRequestedEventArgs) {
        let kind = args.permissionKind
        let kinds: WebViewMediaCaptureRequest.Kinds =
            kind == .camera ? .camera : kind == .microphone ? .microphone : []
        guard !kinds.isEmpty else { return }
        let request = WebViewMediaCaptureRequest(
            origin: WebViewMediaCaptureRequest.origin(of: args.uri),
            kinds: kinds
        )
        // WebView2 raises its events on the UI thread. `.grant` reports the kind as
        // granted; Windows' privacy setting, if it blocks desktop apps, still makes the
        // page fail, and WebView2 does not tell the app. WebView2 在 UI 執行緒上發出事件。`.grant` 回報該種類已授予;
        // 若 Windows 隱私設定封鎖桌面 app,頁面仍會失敗，而 WebView2 不會告訴 app。
        let policy = mediaCapturePolicy
        // The event args stay outside the main-actor closures: they are not Sendable.
        // 事件參數不進入 main actor 閉包：它們不是 Sendable。
        let decision = MainActor.assumeIsolated { policy.decide(request) }
        let outcome: WebViewMediaCaptureOutcome
        switch decision {
            case .grant:
                args.state = .allow
                outcome = .granted(kinds)
            case .deny:
                args.state = .deny
                outcome = .denied
            case .prompt:
                outcome = .askedByEngine
        }
        MainActor.assumeIsolated { policy.report(request, outcome) }
    }

    /// The test aid of ``BackendFeatures/WebViewMediaCapture``: with
    /// `SCUI_WEBVIEW_MOCK_MEDIA_DEVICES=1` the core starts in an environment created
    /// with `AdditionalBrowserArguments = --use-fake-device-for-media-stream`
    /// (Chromium's fake camera and microphone) and a user-data folder of this
    /// process's own, then `EnsureCoreWebView2Async(environment)`.
    ///
    /// The arguments go on the options, not in `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS`:
    /// with only the variable set, CI run 50448011241 (job 155660779823) logged it
    /// present and the page still found no device (`nodevices,error=NotFoundError`).
    /// `--use-fake-ui-for-media-stream` is left out: it answers capture requests
    /// itself, and `PermissionRequested` is what P135 tests.
    ///
    /// ``BackendFeatures/WebViewMediaCapture`` 的測試輔助:`SCUI_WEBVIEW_MOCK_MEDIA_DEVICES=1` 時,core 在以
    /// `AdditionalBrowserArguments = --use-fake-device-for-media-stream`(Chromium 的假相機與麥克風)與本行程自己的
    /// user-data 資料夾建立的 environment 中啟動，再呼叫 `EnsureCoreWebView2Async(environment)`。參數放在 options 上而不是
    /// `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS`:只設變數時,CI run 50448011241(job 155660779823)記下變數存在，頁面卻仍
    /// 找不到裝置。不加 `--use-fake-ui-for-media-stream`:它會自己回答擷取請求，而 P135 測的是 `PermissionRequested`。
    func beginEnsureCoreWithFakeDevices() {
        let arguments = "--use-fake-device-for-media-stream"
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("scui-webview2-media-test-\(GetCurrentProcessId())")
            .withUnsafeFileSystemRepresentation { String(cString: $0!) }
        let operation: WindowsFoundation.AnyIAsyncOperation<CoreWebView2Environment?>
        do {
            let optionsFactory: WindowsFoundation.IActivationFactory = try webView2CoreFactory(
                "Microsoft.Web.WebView2.Core.CoreWebView2EnvironmentOptions"
            )
            let options = CoreWebView2EnvironmentOptions(fromAbi: try optionsFactory.ActivateInstance())
            options.additionalBrowserArguments = arguments
            let statics: __ABI_Microsoft_Web_WebView2_Core.ICoreWebView2EnvironmentStatics =
                try webView2CoreFactory("Microsoft.Web.WebView2.Core.CoreWebView2Environment")
            guard let created = try statics.CreateWithOptionsAsync("", folder, options) else {
                logger.warning("WebView2: CreateWithOptionsAsync returned no operation")
                releaseHeldSource()
                return
            }
            operation = created
        } catch {
            logger.warning("WebView2: the media test environment could not be requested: \(error)")
            releaseHeldSource()
            return
        }
        logWebViewDiagnostic("WebView2: media test aid \(arguments), user data \(folder)")
        environmentPromise = operation
        operation.completed = { [weak self] operation, status in
            guard let self else { return }
            guard status == .completed, let environment = try? operation?.getResults() else {
                logger.warning("WebView2: the media test environment was not created (status \(status))")
                self.releaseHeldSource()
                return
            }
            guard let promise = try? self.control.ensureCoreWebView2Async(environment) else {
                logger.warning("WebView2: EnsureCoreWebView2Async(environment) threw immediately")
                self.releaseHeldSource()
                return
            }
            self.watchCore(promise)
        }
    }
}

/// The activation factory of a `Microsoft.Web.WebView2.Core` class, from the
/// `Microsoft.Web.WebView2.Core.dll` compile.zsh puts beside the exe.
///
/// Not `RoGetActivationFactory`, which is what the generated
/// `CoreWebView2EnvironmentOptions()` and `CoreWebView2Environment` statics call:
/// on CI run 50457625102 (windows job 155689683170) that call stopped P135 with
/// `Microsoft.Web.WebView2.Core.swift:2560: Fatal error: 'try!' expression
/// unexpectedly raised an error: 0x8007007e - The specified module could not be
/// found.` 0x8007007e is a found registration whose DLL did not load, not a class
/// that is not registered (that would be REGDB_E_CLASSNOTREG); the Windows App SDK
/// 2.x framework package no longer carries this DLL (see compile.zsh), so the
/// registration resolves to a file that is not there. The DLL itself imports only
/// system libraries (llvm-objdump -p), so loading it from beside the exe and
/// asking its `DllGetActivationFactory` reaches the same classes.
///
/// `Microsoft.Web.WebView2.Core` 類別的 activation factory,取自 compile.zsh 放在 exe 旁的
/// `Microsoft.Web.WebView2.Core.dll`。不用 `RoGetActivationFactory`(生成的 `CoreWebView2EnvironmentOptions()`
/// 與 `CoreWebView2Environment` statics 呼叫的就是它):CI run 50457625102(windows job 155689683170)中，該呼叫以
/// `0x8007007e - The specified module could not be found.` 讓 P135 中止。0x8007007e 表示找到了註冊、但其 DLL 載入
/// 失敗，而不是類別未註冊(那會是 REGDB_E_CLASSNOTREG);Windows App SDK 2.x 的 framework 套件已不附這個 DLL
/// (見 compile.zsh),所以註冊指向一個不存在的檔案。這個 DLL 只匯入系統函式庫(llvm-objdump -p),因此從 exe 旁
/// 載入並向它的 `DllGetActivationFactory` 要，就能取得同樣的類別。
private func webView2CoreFactory<Factory: WindowsFoundation.IInspectable>(
    _ className: String
) throws -> Factory {
    typealias GetFactory = @convention(c) (
        HSTRING?, UnsafeMutablePointer<UnsafeMutableRawPointer?>?
    ) -> HRESULT
    let module = "Microsoft.Web.WebView2.Core.dll".withCString(encodedAs: UTF16.self) { LoadLibraryW($0) }
    guard let module else {
        throw WebView2CoreLoadError(step: "LoadLibraryW", code: GetLastError())
    }
    guard let symbol = GetProcAddress(module, "DllGetActivationFactory") else {
        throw WebView2CoreLoadError(step: "GetProcAddress", code: GetLastError())
    }
    let getFactory = unsafeBitCast(symbol, to: GetFactory.self)
    let name = try HString(className)
    let (factory) = try ComPtrs.initialize(to: C_IInspectable.self) { factoryAbi in
        try CHECKED(getFactory(name.get(), &factoryAbi))
    }
    return try factory!.queryInterface()
}

private struct WebView2CoreLoadError: Swift.Error, CustomStringConvertible {
    var step: String
    var code: DWORD
    var description: String { "Microsoft.Web.WebView2.Core.dll: \(step) failed, error \(code)" }
}
