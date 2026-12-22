/// A permission the user gives an app for a part of the device, asked for the
/// same way on every operating system.
///
/// ```swift
/// let permission = DevicePermission.location(.whenInUse)
/// if await permission.request() == .authorized { ... }
/// ```
///
/// What an app has to declare: iOS `NSLocationWhenInUseUsageDescription` (and
/// `NSLocationAlwaysAndWhenInUseUsageDescription` for `.always`); macOS
/// `NSLocationUsageDescription`, and in a sandbox or a hardened runtime the
/// entitlement `com.apple.security.personal-information.location`; Android
/// `ACCESS_COARSE_LOCATION` and `ACCESS_FINE_LOCATION` (and
/// `ACCESS_BACKGROUND_LOCATION` for `.always`).
///
/// 使用者給 app 的裝置權限，在每個作業系統上以同一種方式要求。app 需要宣告的內容:iOS 的
/// `NSLocationWhenInUseUsageDescription`(`.always` 另需 `NSLocationAlwaysAndWhenInUseUsageDescription`);macOS 的
/// `NSLocationUsageDescription`,在 sandbox 或 hardened runtime 下另需 entitlement
/// `com.apple.security.personal-information.location`;Android 的 `ACCESS_COARSE_LOCATION` 與 `ACCESS_FINE_LOCATION`
/// (`.always` 另需 `ACCESS_BACKGROUND_LOCATION`)。
public enum DevicePermission: Equatable, Sendable {
    case location(LocationAccess)

    /// The permission now, without asking the user. 目前的權限，不詢問使用者。
    @MainActor
    public func status() async -> DevicePermissionStatus {
        switch self {
            case .location(let access):
                await LocationServices.permission { backend, completion in
                    backend.locationPermissionStatus(access, completion: completion)
                }
        }
    }

    /// Asks the user, where the system has not been told yet, and returns the
    /// answer. A permission refused before is not asked again: the user changes
    /// it in the system's settings.
    /// 在系統尚未得知答案時詢問使用者，並回傳答案。先前拒絕過的權限不會再問：由使用者在系統設定中更改。
    @MainActor
    public func request() async -> DevicePermissionStatus {
        switch self {
            case .location(let access):
                await LocationServices.permission { backend, completion in
                    backend.requestLocationPermission(access, completion: completion)
                }
        }
    }
}

/// What the user, or the system, said about a ``DevicePermission``.
/// 使用者或系統對 ``DevicePermission`` 的回答。
public enum DevicePermissionStatus: Equatable, Sendable, CustomStringConvertible {
    /// The user has not been asked. On Linux and Windows, which do not tell
    /// "not asked" from "refused" before the service is used, also "not known yet".
    /// 尚未詢問使用者。Linux 與 Windows 在使用服務之前無法區分「沒問過」與「拒絕」,此時也表示「尚不知道」。
    case notDetermined
    case authorized
    /// Refused by the user, or forbidden by a policy the user cannot change.
    /// 被使用者拒絕，或被使用者無法更改的政策禁止。
    case denied
    /// There is no such service on the device; the report says what was asked.
    /// 裝置上沒有這個服務；report 說明問了什麼。
    case unavailable(DeviceServiceReport)

    public var description: String {
        switch self {
            case .notDetermined: "not determined"
            case .authorized: "authorized"
            case .denied: "denied"
            case .unavailable(let report): "unavailable (\(report))"
        }
    }
}
