@_spi(Backends) import SwiftCrossUI

// Answers what a test told it to. / 回答測試所指定的內容。
extension DummyBackend: BackendFeatures.DeviceLocations {
    public var locationServiceName: String { "DummyBackend" }

    public func locationPermissionStatus(
        _ access: LocationAccess,
        completion: @escaping @MainActor (DevicePermissionStatus) -> Void
    ) {
        completion(locationPermission)
    }

    public func requestLocationPermission(
        _ access: LocationAccess,
        completion: @escaping @MainActor (DevicePermissionStatus) -> Void
    ) {
        if locationPermission == .notDetermined { locationPermission = locationPermissionAnswer }
        completion(locationPermission)
    }

    public func startLocationUpdates(
        _ request: LocationRequest,
        handler: @escaping @MainActor (LocationEvent) -> Void
    ) -> @MainActor () -> Void {
        guard locationPermission == .authorized else {
            handler(
                .failed(
                    .notAuthorized(
                        locationPermission,
                        DeviceServiceReport(
                            service: "DummyBackend", call: "startLocationUpdates",
                            answer: "\(locationPermission)"))))
            return {}
        }
        let id = startedLocationUpdates
        startedLocationUpdates += 1
        runningLocationUpdates[id] = (request, handler)
        return { [self] in runningLocationUpdates[id] = nil }
    }
}

extension DummyBackend: BackendFeatures.DeviceMotionSensors {
    public func startMotionUpdates(
        _ request: MotionRequest,
        handler: @escaping @MainActor (MotionSensorEvent) -> Void
    ) -> @MainActor () -> Void {
        if let motionError {
            handler(.failed(motionError))
            return {}
        }
        let id = startedMotionUpdates
        startedMotionUpdates += 1
        runningMotionUpdates[id] = (request, handler)
        return { [self] in runningMotionUpdates[id] = nil }
    }
}

extension DummyBackend: BackendFeatures.DeviceAuthentication {
    public func authenticationAvailability(
        of policy: AuthenticationPolicy,
        completion: @escaping @MainActor (AuthenticationAvailability) -> Void
    ) {
        completion(
            AuthenticationAvailability(
                biometryType: .none, error: nil,
                report: DeviceServiceReport(
                    service: "DummyBackend", call: "\(policy)", answer: "available")))
    }

    /// Without ``authenticationAnswer`` the dialog stays open until cancelled.
    /// 沒有 ``authenticationAnswer`` 時，對話框會一直開著直到被取消。
    public func authenticate(
        reason: String,
        policy: AuthenticationPolicy,
        window: Window?,
        completion: @escaping @MainActor (Result<Authentication, AuthenticationError>) -> Void
    ) -> @MainActor () -> Void {
        if let authenticationAnswer {
            completion(authenticationAnswer)
            return {}
        }
        return { [self] in
            cancelledAuthentications += 1
            completion(
                .failure(
                    .cancelled(
                        DeviceServiceReport(
                            service: "DummyBackend", call: reason, answer: "cancelled"))))
        }
    }
}
