@_spi(Backends) import SwiftCrossUI

extension DevicePermission {
    /// The permission to use the device's location.
    ///
    /// What an app has to declare: iOS `NSLocationWhenInUseUsageDescription` (and
    /// `NSLocationAlwaysAndWhenInUseUsageDescription` for `.always`); macOS
    /// `NSLocationUsageDescription`, and in a sandbox or a hardened runtime the
    /// entitlement `com.apple.security.personal-information.location`; Android
    /// `ACCESS_COARSE_LOCATION` and `ACCESS_FINE_LOCATION` (and
    /// `ACCESS_BACKGROUND_LOCATION` for `.always`).
    ///
    /// 使用裝置位置的權限。app 需要宣告的內容:iOS 的 `NSLocationWhenInUseUsageDescription`(`.always` 另需
    /// `NSLocationAlwaysAndWhenInUseUsageDescription`);macOS 的 `NSLocationUsageDescription`,在 sandbox 或 hardened runtime
    /// 下另需 entitlement `com.apple.security.personal-information.location`;Android 的 `ACCESS_COARSE_LOCATION` 與
    /// `ACCESS_FINE_LOCATION`(`.always` 另需 `ACCESS_BACKGROUND_LOCATION`)。
    public static func location(_ access: LocationAccess) -> DevicePermission {
        DevicePermission(
            "location(\(access))",
            status: {
                await LocationServices.permission { service, completion in
                    service.locationPermissionStatus(access, completion: completion)
                }
            },
            request: {
                await LocationServices.permission { service, completion in
                    service.requestLocationPermission(access, completion: completion)
                }
            }
        )
    }
}
