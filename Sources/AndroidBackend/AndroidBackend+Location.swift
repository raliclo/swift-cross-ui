import AndroidKit
import Foundation
import SwiftJava
@_spi(Backends) import SwiftCrossUI

// Location on Android: the platform's LocationManager, through swift-java. FUSED_PROVIDER is part
// of the platform since API 31 and picks GPS, Wi-Fi or cells by the request's quality; no Play
// Services library is linked. The listener is SwiftCallback.
//
// An app's manifest needs ACCESS_COARSE_LOCATION and ACCESS_FINE_LOCATION, and for .always
// ACCESS_BACKGROUND_LOCATION; without them Android refuses the request without asking.
//
// Android 上的位置：平台的 LocationManager,經由 swift-java。FUSED_PROVIDER 自 API 31 起是平台的一部分，依要求的品質選用 GPS、Wi-Fi 或
// 基地台；沒有連結任何 Play Services 函式庫。listener 是 SwiftCallback。app 的 manifest 需要 ACCESS_COARSE_LOCATION 與
// ACCESS_FINE_LOCATION,`.always` 另需 ACCESS_BACKGROUND_LOCATION;沒有宣告時 Android 會不詢問就拒絕要求。

@JavaInterface("android.location.LocationListener")
struct AndroidLocationListener {}

@JavaInterface("java.util.concurrent.Executor")
struct AndroidExecutor {}

/// `Context.getMainExecutor()`, which AndroidKit does not bind. AndroidKit 沒有綁定的 `Context.getMainExecutor()`。
@JavaClass("android.content.Context")
class AndroidExecutorContext: JavaObject {
    @JavaMethod
    func getMainExecutor() -> AndroidExecutor?
}

@JavaClass("android.location.Location")
class AndroidPosition: JavaObject {
    @JavaMethod func getLatitude() -> Double
    @JavaMethod func getLongitude() -> Double
    @JavaMethod func getTime() -> Int64
    @JavaMethod func hasAccuracy() -> Bool
    @JavaMethod func getAccuracy() -> Float
    @JavaMethod func hasAltitude() -> Bool
    @JavaMethod func getAltitude() -> Double
    @JavaMethod func hasVerticalAccuracy() -> Bool
    @JavaMethod func getVerticalAccuracyMeters() -> Float
    @JavaMethod func hasSpeed() -> Bool
    @JavaMethod func getSpeed() -> Float
    @JavaMethod func hasBearing() -> Bool
    @JavaMethod func getBearing() -> Float
}

@JavaClass("android.location.LocationRequest")
class AndroidLocationRequest: JavaObject {}

@JavaClass("android.location.LocationRequest$Builder")
class AndroidLocationRequestBuilder: JavaObject {
    @JavaMethod
    @_nonoverride convenience init(_ intervalMillis: Int64, environment: JNIEnvironment? = nil)

    @JavaMethod func setQuality(_ quality: Int32) -> AndroidLocationRequestBuilder?
    @JavaMethod func setMinUpdateDistanceMeters(_ meters: Float) -> AndroidLocationRequestBuilder?
    @JavaMethod func build() -> AndroidLocationRequest?
}

@JavaClass("android.location.LocationManager")
class AndroidLocationManager: JavaObject {
    @JavaMethod func isLocationEnabled() -> Bool
    @JavaMethod func hasProvider(_ provider: String) -> Bool

    /// Throws SecurityException without the permission. 沒有權限時丟出 SecurityException。
    @JavaMethod
    func requestLocationUpdates(
        _ provider: String,
        _ request: AndroidLocationRequest?,
        _ executor: AndroidExecutor?,
        _ listener: AndroidLocationListener?
    ) throws

    @JavaMethod func removeUpdates(_ listener: AndroidLocationListener?)
}

extension AndroidBackend: BackendFeatures.DeviceLocations {
    private static let coarse = "android.permission.ACCESS_COARSE_LOCATION"
    private static let fine = "android.permission.ACCESS_FINE_LOCATION"
    private static let background = "android.permission.ACCESS_BACKGROUND_LOCATION"

    public var locationServiceName: String { "android.location.LocationManager" }

    private static func holds(_ permission: String) -> Bool {
        activity.checkSelfPermission(permission) == 0  // PackageManager.PERMISSION_GRANTED
    }

    /// Android says "granted" or "not granted". Whether it was ever asked is remembered here, so
    /// "not asked yet" is told from "refused".
    /// Android 只說「已授予」或「未授予」。是否問過由這裡記住，才能區分「還沒問」與「被拒絕」。
    private static let permissionPreferences = "scui-permissions"

    static func locationStatus(_ access: LocationAccess) -> DevicePermissionStatus {
        let inUse = holds(fine) || holds(coarse)
        if inUse && (access == .whenInUse || holds(background)) { return .authorized }
        let key = access == .always && inUse ? "asked-background-location" : "asked-location"
        let asked =
            activity.getSharedPreferences(permissionPreferences, 0)?.getBoolean(key, false) ?? false
        return asked ? .denied : .notDetermined
    }

    public func locationPermissionStatus(
        _ access: LocationAccess,
        completion: @escaping @MainActor (DevicePermissionStatus) -> Void
    ) {
        completion(Self.locationStatus(access))
    }

    public func requestLocationPermission(
        _ access: LocationAccess,
        completion: @escaping @MainActor (DevicePermissionStatus) -> Void
    ) {
        guard Self.locationStatus(.whenInUse) != .authorized else {
            if access == .always && Self.locationStatus(.always) != .authorized {
                // Android asks for the background only after, and apart from, the foreground.
                // Android 只在取得前景權限之後，才另外詢問背景權限。
                ask([Self.background], key: "asked-background-location") {
                    completion(Self.locationStatus(.always))
                }
            } else {
                completion(.authorized)
            }
            return
        }
        ask([Self.fine, Self.coarse], key: "asked-location") { [self] in
            if access == .always && Self.locationStatus(.whenInUse) == .authorized {
                requestLocationPermission(.always, completion: completion)
            } else {
                completion(Self.locationStatus(access))
            }
        }
    }

    private func ask(
        _ permissions: [String], key: String, completion: @escaping @MainActor () -> Void
    ) {
        if let editor = Self.activity.getSharedPreferences(Self.permissionPreferences, 0)?.edit() {
            _ = editor.putBoolean(key, true)
            editor.apply()
        }
        guard let array = permissions.getJNIValue(in: Self.env) else {
            completion()
            return
        }
        let launched = SwiftActivityResults.launch(
            from: Self.activity,
            .requestPermissions,
            input: JavaObject(javaThis: array, environment: Self.env),
            environment: Self.env
        ) { _ in
            // checkSelfPermission is the answer; the result map says the same.
            // checkSelfPermission 就是答案；結果 map 說的是同一件事。
            MainActor.assumeIsolated { completion() }
        }
        if !launched {
            log("location: REQUEST_PERMISSIONS has no launcher; nothing was asked")
            completion()
        }
    }

    public func startLocationUpdates(
        _ request: LocationRequest,
        handler: @escaping @MainActor (LocationEvent) -> Void
    ) -> @MainActor () -> Void {
        func report(_ call: String, _ answer: String) -> DeviceServiceReport {
            DeviceServiceReport(service: "android.location.LocationManager", call: call, answer: answer)
        }
        let status = Self.locationStatus(.whenInUse)
        guard status == .authorized else {
            handler(
                .failed(
                    .notAuthorized(
                        status,
                        report("checkSelfPermission(ACCESS_FINE_LOCATION, ACCESS_COARSE_LOCATION)", "-1, -1"))))
            return {}
        }
        guard
            let manager = Self.activity.getSystemService("location")?.as(AndroidLocationManager.self),
            let provider = ["fused", "gps", "network"].first(where: { manager.hasProvider($0) })
        else {
            handler(.failed(.unavailable(report("hasProvider(fused, gps, network)", "none"))))
            return {}
        }
        guard manager.isLocationEnabled() else {
            handler(.failed(.servicesDisabled(report("isLocationEnabled()", "false"))))
            return {}
        }

        // LocationRequest.QUALITY_HIGH_ACCURACY, _BALANCED_POWER_ACCURACY, _LOW_POWER.
        let quality: Int32 =
            request.accuracy.meters <= 100 ? 100 : request.accuracy.meters <= 1000 ? 102 : 104
        let builder = AndroidLocationRequestBuilder(1000, environment: Self.env)
        _ = builder.setQuality(quality)
        _ = builder.setMinUpdateDistanceMeters(Float(request.distanceFilter))
        let call =
            "requestLocationUpdates(\(provider), quality \(quality), \(request.distanceFilter) m)"

        let callback = SwiftCallback(environment: Self.env) { event, args in
            switch event {
                case .locationChanged:
                    guard let position = args.first??.as(AndroidPosition.self) else { break }
                    let location = Location(position)
                    MainActor.assumeIsolated { handler(.location(location)) }
                case .locationProviderDisabled:
                    // On the main executor, like every event of this listener.
                    // 與此 listener 的每個事件相同，在 main executor 上。
                    MainActor.assumeIsolated {
                        let manager = AndroidBackend.activity.getSystemService("location")?
                            .as(AndroidLocationManager.self)
                        let answer = DeviceServiceReport(
                            service: "android.location.LocationManager", call: call,
                            answer: "onProviderDisabled")
                        if manager?.isLocationEnabled() == false {
                            handler(.failed(.servicesDisabled(answer)))
                        } else {
                            handler(.waiting("\(answer)"))
                        }
                    }
                default: break
            }
            return nil
        }
        let listener = callback.as(AndroidLocationListener.self)
        do {
            try manager.requestLocationUpdates(
                provider, builder.build(),
                Self.activity.as(AndroidExecutorContext.self)?.getMainExecutor(), listener)
        } catch {
            handler(.failed(.failed(report(call, "\(error)"))))
            return {}
        }
        handler(.waiting("\(report(call, "registered"))"))
        return { manager.removeUpdates(listener) }
    }
}

extension Location {
    fileprivate init(_ position: AndroidPosition) {
        self.init(
            latitude: position.getLatitude(),
            longitude: position.getLongitude(),
            horizontalAccuracy: position.hasAccuracy() ? Double(position.getAccuracy()) : nil,
            altitude: position.hasAltitude() ? position.getAltitude() : nil,
            verticalAccuracy: position.hasVerticalAccuracy()
                ? Double(position.getVerticalAccuracyMeters()) : nil,
            speed: position.hasSpeed() ? Double(position.getSpeed()) : nil,
            course: position.hasBearing() ? Double(position.getBearing()) : nil,
            timestamp: Date(timeIntervalSince1970: Double(position.getTime()) / 1000)
        )
    }
}
