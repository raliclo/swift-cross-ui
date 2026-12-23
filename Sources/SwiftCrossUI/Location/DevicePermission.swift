/// A permission the user gives an app for a part of the device, asked for the
/// same way on every operating system.
///
/// The type is here and each permission is where its service is, so that an app
/// links, and declares, only what it uses: `DevicePermission.location(_:)` is in
/// the module SwiftCrossUILocation.
///
/// ```swift
/// import SwiftCrossUILocation
///
/// if await DevicePermission.location(.whenInUse).request() == .authorized { ... }
/// ```
///
/// 使用者給 app 的裝置權限，在每個作業系統上以同一種方式要求。型別在這裡，各個權限則與它的服務放在一起，所以 app 只會連結、也只需宣告它用到
/// 的部分:`DevicePermission.location(_:)` 在 SwiftCrossUILocation 模組。
public struct DevicePermission: Equatable, Sendable, CustomStringConvertible {
    public typealias Ask = @MainActor @Sendable () async -> DevicePermissionStatus

    /// Which permission, e.g. "location(whenInUse)"; two with one name are equal.
    /// 是哪個權限，例如「location(whenInUse)」;名稱相同即相等。
    public let description: String
    private let currentStatus: Ask
    private let ask: Ask

    /// For the module of a service. 供服務的模組使用。
    @_spi(Backends)
    public init(_ description: String, status: @escaping Ask, request: @escaping Ask) {
        self.description = description
        currentStatus = status
        ask = request
    }

    /// The permission now, without asking the user. 目前的權限，不詢問使用者。
    @MainActor
    public func status() async -> DevicePermissionStatus {
        await currentStatus()
    }

    /// Asks the user, where the system has not been told yet, and returns the
    /// answer. A permission refused before is not asked again: the user changes
    /// it in the system's settings.
    /// 在系統尚未得知答案時詢問使用者，並回傳答案。先前拒絕過的權限不會再問：由使用者在系統設定中更改。
    @MainActor
    public func request() async -> DevicePermissionStatus {
        await ask()
    }

    public static func == (left: DevicePermission, right: DevicePermission) -> Bool {
        left.description == right.description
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
