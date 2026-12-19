import AndroidKit
import SwiftJava
@_spi(Backends) import SwiftCrossUI

/// Camera and microphone requests from a web view's page, on Android.
///
/// Android's WebView asks `WebChromeClient.onPermissionRequest`; CustomWebView.kt
/// forwards it to the SwiftCallback set here, and everything after that is Swift:
///
/// 1. The request's resources become ``WebViewMediaCaptureRequest/kinds``
///    (`RESOURCE_VIDEO_CAPTURE` is `.camera`, `RESOURCE_AUDIO_CAPTURE` is
///    `.microphone`); a request for neither (protected media, MIDI) is denied, as
///    the WebView did before.
/// 2. The handler decides. `.prompt` shows this backend's alert (AndroidAlert,
///    through BackendFeatures.Alerts): the WebView has no prompt of its own and
///    denies whatever is not granted.
/// 3. `.grant` (or Allow in that alert) asks for the runtime permissions the app
///    does not hold yet -- `CAMERA`, `RECORD_AUDIO` -- through SwiftActivityResults'
///    `RequestMultiplePermissions` launcher, then grants the page exactly the
///    resources whose permission the app now holds, and denies if none.
///
/// The manifest declares `CAMERA`, `RECORD_AUDIO` and `MODIFY_AUDIO_SETTINGS`
/// (testapp/androidContainer/Bundler.android.toml); a runtime request for a
/// permission the manifest lacks is refused by the system without asking.
///
/// Android 上網頁視圖中頁面的相機與麥克風請求。Android 的 WebView 詢問 `WebChromeClient.onPermissionRequest`;
/// CustomWebView.kt 把它轉給此處設定的 SwiftCallback,之後全在 Swift:(1)請求的 resources 轉為 kinds
/// (`RESOURCE_VIDEO_CAPTURE` 為 `.camera`,`RESOURCE_AUDIO_CAPTURE` 為 `.microphone`);兩者皆非的請求(protected media、
/// MIDI)照舊拒絕。(2)handler 決定。`.prompt` 顯示本 backend 的 alert(AndroidAlert,經 BackendFeatures.Alerts):WebView
/// 沒有自己的提示，未授予的一律拒絕。(3)`.grant`(或 alert 中的 Allow)先經 SwiftActivityResults 的
/// `RequestMultiplePermissions` launcher 索取 app 尚未持有的執行期權限(`CAMERA`、`RECORD_AUDIO`),再只授予 app
/// 現在持有權限的那些 resources,一個都沒有就拒絕。manifest 宣告 `CAMERA`、`RECORD_AUDIO` 與 `MODIFY_AUDIO_SETTINGS`
/// (testapp/androidContainer/Bundler.android.toml);manifest 沒有的權限，執行期索取時系統會不詢問就拒絕。
///
/// Every request ends in one ``WebViewMediaCaptureOutcome``: `.denied` when the
/// handler denied, the user chose Don't Allow, or refused every runtime
/// permission; `.granted(kinds)` with the kinds actually given otherwise (a user
/// who allows the camera and refuses the microphone gives `.granted(.camera)`).
/// 每個請求都以一個 ``WebViewMediaCaptureOutcome`` 結束:handler 拒絕、使用者選 Don't Allow、或拒絕所有執行期權限時為
/// `.denied`;否則為 `.granted(kinds)`,即實際給出的種類(允許相機、拒絕麥克風的使用者得到 `.granted(.camera)`)。
extension AndroidBackend: BackendFeatures.WebViewMediaCapture {
    public func updateWebViewMediaCapture(
        _ webView: Widget,
        environment: EnvironmentValues,
        policy: WebViewMediaCapturePolicy
    ) {
        let webView = webView.as(CustomWebView.self)!
        webView.setOnPermissionRequest(SwiftCallback(environment: Self.env) { [self] event, args in
            guard event == .accept, let request = args.first??.as(PermissionRequest.self) else {
                return nil
            }
            MainActor.assumeIsolated {
                answerMediaCapture(request, policy: policy, environment: environment)
            }
            return nil
        })
    }

    private func answerMediaCapture(
        _ request: PermissionRequest,
        policy: WebViewMediaCapturePolicy,
        environment: EnvironmentValues
    ) {
        let resources = Set(request.getResources())
        let kinds = MediaCaptureResource.all.filter { resources.contains($0.resource) }
        guard !kinds.isEmpty else {
            request.deny()
            return
        }
        let mediaRequest = WebViewMediaCaptureRequest(
            origin: WebViewMediaCaptureRequest.origin(of: request.getOrigin()?.toString() ?? ""),
            kinds: WebViewMediaCaptureRequest.Kinds(kinds.map(\.kind))
        )
        switch policy.decide(mediaRequest) {
            case .grant:
                grantMediaCapture(request, kinds, mediaRequest, policy)
            case .deny:
                request.deny()
                policy.report(mediaRequest, .denied)
            case .prompt:
                let alert = createAlert()
                updateAlert(
                    alert,
                    title: mediaRequest.promptTitle,
                    actionLabels: WebViewMediaCaptureRequest.promptActions,
                    environment: environment
                )
                showAlert(alert, window: nil) { [self] index in
                    MainActor.assumeIsolated {
                        if index == 0 {
                            grantMediaCapture(request, kinds, mediaRequest, policy)
                        } else {
                            request.deny()
                            policy.report(mediaRequest, .denied)
                        }
                    }
                }
        }
    }

    /// Asks for the runtime permissions not yet held, then grants what is held.
    /// 先索取尚未持有的執行期權限，再授予已持有的部分。
    private func grantMediaCapture(
        _ request: PermissionRequest,
        _ kinds: [MediaCaptureResource],
        _ mediaRequest: WebViewMediaCaptureRequest,
        _ policy: WebViewMediaCapturePolicy
    ) {
        let activity = Self.activity!
        let finish = {
            let held = kinds.filter { activity.checkSelfPermission($0.permission) == 0 }
            log("webViewMediaCapture: granting \(held.map(\.resource)) of \(kinds.map(\.resource))")
            if held.isEmpty {
                request.deny()
                policy.report(mediaRequest, .denied)
            } else {
                request.grant(held.map(\.resource))
                policy.report(mediaRequest, .granted(WebViewMediaCaptureRequest.Kinds(held.map(\.kind))))
            }
        }
        let missing = kinds.map(\.permission).filter { activity.checkSelfPermission($0) != 0 }
        guard !missing.isEmpty else {
            finish()
            return
        }
        // RequestMultiplePermissions takes a String[]; the result map is not read,
        // because checkSelfPermission afterwards is the same answer and also covers
        // a launcher that delivered nothing.
        // RequestMultiplePermissions 接受 String[];不讀結果 map,因為之後的 checkSelfPermission 是同一個答案，
        // 也涵蓋 launcher 什麼都沒交回的情況。
        guard let array = missing.getJNIValue(in: Self.env) else {
            finish()
            return
        }
        let input = JavaObject(javaThis: array, environment: Self.env)
        let launched = SwiftActivityResults.launch(
            from: activity,
            .requestPermissions,
            input: input,
            environment: Self.env
        ) { _ in
            MainActor.assumeIsolated { finish() }
        }
        if !launched {
            log("webViewMediaCapture: no RequestMultiplePermissions launcher; answering with what is held")
            finish()
        }
    }
}

/// A WebView resource, the kind it is, and the runtime permission it needs.
/// WebView 的 resource、它對應的種類，以及它需要的執行期權限。
private struct MediaCaptureResource {
    let resource: String
    let kind: WebViewMediaCaptureRequest.Kinds
    let permission: String

    // The values of PermissionRequest.RESOURCE_VIDEO_CAPTURE and RESOURCE_AUDIO_CAPTURE,
    // constant since API 21, so no JNI lookup that could fail is needed here.
    // PermissionRequest.RESOURCE_VIDEO_CAPTURE 與 RESOURCE_AUDIO_CAPTURE 的值，自 API 21 起不變，因此這裡不需要可能失敗的 JNI 查詢。
    static let all: [MediaCaptureResource] = [
        MediaCaptureResource(
            resource: "android.webkit.resource.VIDEO_CAPTURE",
            kind: .camera,
            permission: "android.permission.CAMERA"
        ),
        MediaCaptureResource(
            resource: "android.webkit.resource.AUDIO_CAPTURE",
            kind: .microphone,
            permission: "android.permission.RECORD_AUDIO"
        ),
    ]
}

extension PermissionRequest {
    /// Not bound by AndroidKit. AndroidKit 沒有綁定。
    @JavaMethod
    func getOrigin() -> AndroidUri?
}
