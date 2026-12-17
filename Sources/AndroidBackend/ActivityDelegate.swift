import AndroidContent
import AndroidKit
import SwiftJava

/// A delegate that is notified of the activity's lifecycle changes.
///
/// Since it's (currently) not possible to use a custom subclass of `FragmentActivity` in
/// SwiftCrossUI apps, this allows you to act on lifecycle events instead. All methods have default
/// implementations that do nothing.
///
/// - Important: Due to the different mechanisms Jetpack provides for installing listeners, some of
/// these methods are called within the corresponding activity methods, while others are called
/// shortly after the corresponding activity methods.
///
/// Methods called during the corresponding activity method are:
/// - ``onCreate(of:env:)``
/// - ``onConfigurationChanged(for:to:env:)``
/// - ``onNewIntent(for:intent:env:)``
///
/// Methods called after the corresponding activity method are:
/// - ``onStart(of:env:)``
/// - ``onResume(of:env:)``
/// - ``onPause(of:env:)``
/// - ``onStop(of:env:)``
/// - ``onDestroy(of:env:)``
public protocol ActivityDelegate { // swiftlint:disable:this class_delegate_protocol
    func onCreate(of activity: FragmentActivity, env: JNIEnvironment?)
    func onStart(of activity: FragmentActivity, env: JNIEnvironment?)
    func onResume(of activity: FragmentActivity, env: JNIEnvironment?)
    func onPause(of activity: FragmentActivity, env: JNIEnvironment?)
    func onStop(of activity: FragmentActivity, env: JNIEnvironment?)
    func onDestroy(of activity: FragmentActivity, env: JNIEnvironment?)

    func onConfigurationChanged(
        for activity: FragmentActivity,
        to configuration: AndroidKit.Configuration,
        env: JNIEnvironment?
    )
    func onNewIntent(
        for activity: FragmentActivity,
        intent: AndroidKit.Intent,
        env: JNIEnvironment?
    )
}

extension ActivityDelegate {
    public func onCreate(of _: FragmentActivity, env _: JNIEnvironment?) {}
    public func onStart(of _: FragmentActivity, env _: JNIEnvironment?) {}
    public func onResume(of _: FragmentActivity, env _: JNIEnvironment?) {}
    public func onPause(of _: FragmentActivity, env _: JNIEnvironment?) {}
    public func onStop(of _: FragmentActivity, env _: JNIEnvironment?) {}
    public func onDestroy(of _: FragmentActivity, env _: JNIEnvironment?) {}

    public func onConfigurationChanged(
        for _: FragmentActivity,
        to _: AndroidKit.Configuration,
        env _: JNIEnvironment?
    ) {}
    public func onNewIntent(
        for _: FragmentActivity,
        intent _: AndroidKit.Intent,
        env _: JNIEnvironment?
    ) {}
}

/// Retroactive `Sendable` for the two AndroidKit types the JNI entry points
/// receive.
///
/// **Retroactive is the accurate word and the reason to be careful**: these
/// belong to AndroidKit, and if it ever declares its own conformance these
/// lines become a duplicate-conformance error. That is a build failure, which
/// is the failure mode to want -- it is loud, and it means the annotation is no
/// longer needed.
///
/// They were added for the former `ActivityListener` class, whose `@JavaMethod`
/// expansion sent every parameter across an isolation boundary. That class is
/// now `SwiftCallback.installActivityListener`, which receives both as
/// `JavaObject` and casts them on the main thread; whether anything else still
/// needs these two conformances has not been measured, so they stay.
///
/// 為兩個「JNI 進入點會收到」的 AndroidKit 型別做追溯性的 `Sendable` 宣告。
///
/// **「追溯性」這個詞是精準的,也正是要小心的理由**:這兩個型別屬於 AndroidKit,而若它日後自行宣告
/// 了同樣的 conformance,這幾行就會變成「重複 conformance」的錯誤。那是一次建置失敗——而那正是應有的
/// 失敗方式:它很大聲,而且它代表這個標註已經不再需要了。
///
/// 它們原本是為了先前的 `ActivityListener` 類別而加：它的 `@JavaMethod` 展開會把每一個參數送過隔離邊界。那個類別
/// 現在是 `SwiftCallback.installActivityListener`,以 `JavaObject` 收到兩者並在主執行緒上轉型；是否還有別的東西
/// 需要這兩個 conformance 尚未量測，所以保留。
extension AndroidContent.Intent: @unchecked Sendable {}
extension AndroidContent.Configuration: @unchecked Sendable {}
