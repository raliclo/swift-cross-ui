@_spi(Backends) import SwiftCrossUI

#if canImport(CoreMotion) && !os(macOS) && !os(tvOS)
    import CoreMotion
    import Foundation
#endif

extension DevicePermission {
    /// The permission to read the motion sensors.
    ///
    /// No system asks the user about them, so ``request()`` shows nothing and says
    /// the same as ``status()``. From iOS 27.2 the user can shut an app out in
    /// Settings (Privacy & Security, Motion & Fitness), and the answer is then
    /// ``DevicePermissionStatus/denied``. Elsewhere it is always
    /// ``DevicePermissionStatus/authorized``; a sensor that the system refuses to
    /// open makes `MotionUpdates` throw ``MotionError/notAuthorized(_:_:)``.
    ///
    /// Nothing has to be declared: Apple's list of the APIs that need
    /// `NSMotionUsageDescription` names the pedometer, the activity manager and
    /// the recorder, not `CMMotionManager`.
    ///
    /// 讀取動作感測器的權限。沒有任何系統會為此詢問使用者，所以 ``request()`` 不顯示任何東西，回答與 ``status()`` 相同。自 iOS 27.2 起，使用者可以在
    /// 設定(隱私權與安全性、動作與健身)中把某個 app 擋在外面，此時回答是 ``DevicePermissionStatus/denied``。其他系統上一律是
    /// ``DevicePermissionStatus/authorized``;系統拒絕開啟的感測器會讓 `MotionUpdates` 丟出 ``MotionError/notAuthorized(_:_:)``。不需要宣告任何
    /// 東西:Apple 列出需要 `NSMotionUsageDescription` 的 API 是計步器、活動管理員與記錄器，不包括 `CMMotionManager`。
    public static var motion: DevicePermission {
        DevicePermission(
            "motion", status: { motionStatus().0 }, request: { motionStatus().0 })
    }

    static func motionStatus() -> (DevicePermissionStatus, DeviceServiceReport?) {
        #if canImport(CoreMotion) && !os(macOS) && !os(tvOS)
            // By name: the SDK of Xcode 27.0 and 27.1 has no such property, and an app must build with those.
            // 以名稱取得:Xcode 27.0 與 27.1 的 SDK 沒有這個屬性，而 app 必須能用它們建置。
            let key = "authorizationStatus"
            if #available(iOS 27.2, macCatalyst 27.2, visionOS 27.2, *),
                CMMotionManager.responds(to: NSSelectorFromString(key)),
                let number = (CMMotionManager.self as AnyObject).value(forKey: key) as? Int,
                let status = CMAuthorizationStatus(rawValue: number)
            {
                let report = DeviceServiceReport(
                    service: "CMMotionManager", call: "authorizationStatus",
                    answer: "\(name(status))")
                switch status {
                    case .denied, .restricted: return (.denied, report)
                    // "Not determined" stops nothing: no call asks for this one.
                    // 「未決定」不會擋住任何事：沒有任何呼叫會詢問這項權限。
                    default: return (.authorized, report)
                }
            }
        #endif
        return (.authorized, nil)
    }

    #if canImport(CoreMotion) && !os(macOS) && !os(tvOS)
        private static func name(_ status: CMAuthorizationStatus) -> String {
            switch status {
                case .notDetermined: "notDetermined"
                case .restricted: "restricted"
                case .denied: "denied"
                case .authorized: "authorized"
                @unknown default: "\(status.rawValue)"
            }
        }
    #endif
}
