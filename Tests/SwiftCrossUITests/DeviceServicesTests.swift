@_spi(Backends) import DummyBackend
import Foundation
@testable @_spi(Backends) import SwiftCrossUI
@testable import SwiftCrossUIAuthentication
@testable import SwiftCrossUILocation
import Testing

#if canImport(CoreLocation)
    import CoreLocation
#endif
#if canImport(LocalAuthentication)
    import LocalAuthentication
#endif

// Location and authentication above the backend: what a sequence starts, stops and throws.
// Serialized: LocationServices is one per app.
// backend 之上的位置與驗證：序列啟動、停止與丟出什麼。依序執行:LocationServices 每個 app 只有一份。
@MainActor
@Suite("Location and authentication", .serialized)
struct DeviceServicesTests {
    // Trafalgar Square, a fixed test coordinate. / 特拉法加廣場，固定的測試座標。
    static let square = Location(latitude: 51.508, longitude: -0.128, horizontalAccuracy: 5)

    func backend(_ status: DevicePermissionStatus = .authorized) -> DummyBackend {
        let backend = DummyBackend()
        backend.locationPermission = status
        LocationServices.install(backend)
        LocationServices.activity = LocationServices.Activity()
        return backend
    }

    /// Waits for `condition`, at most two seconds. 等待 `condition`,最多兩秒。
    func wait(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    @Test("A sequence passes its request on and its locations through")
    func deliversLocations() async throws {
        let backend = backend()
        let task = Task { @MainActor in
            var received: [Location] = []
            for try await location in LocationUpdates(accuracy: .hundredMeters, distanceFilter: 25) {
                received.append(location)
                if received.count == 2 { break }
            }
            return received
        }
        await wait { !backend.runningLocationUpdates.isEmpty }
        let running = try #require(backend.runningLocationUpdates[0])
        #expect(running.request == LocationRequest(accuracy: .hundredMeters, distanceFilter: 25))
        var second = Self.square
        second.latitude += 0.01
        running.send(.location(Self.square))
        // Five metres: less than the filter, whatever the system sends. / 五公尺：不論系統送出什麼，都小於篩選距離。
        var near = Self.square
        near.latitude += 0.00005
        running.send(.location(near))
        running.send(.waiting("no signal"))
        running.send(.location(second))
        #expect(try await task.value == [Self.square, second])
        // Leaving the loop stops the service. / 離開迴圈就會停止服務。
        await wait { backend.runningLocationUpdates.isEmpty }
        #expect(backend.runningLocationUpdates.isEmpty)
    }

    @Test("Cancelling the task stops the service, and a service that goes on is counted")
    func cancellationStops() async throws {
        let backend = backend()
        let task = Task { @MainActor in
            for try await _ in LocationUpdates() {}
        }
        await wait { !backend.runningLocationUpdates.isEmpty }
        let send = try #require(backend.runningLocationUpdates[0]).send
        send(.location(Self.square))
        task.cancel()
        await wait { backend.runningLocationUpdates.isEmpty }
        #expect(backend.runningLocationUpdates.isEmpty)
        #expect(LocationServices.activity == .init(started: 1, stopped: 1, eventsAfterStop: 0))
        send(.location(Self.square))
        #expect(LocationServices.activity.eventsAfterStop == 1)
    }

    @Test("Denied is thrown, and is not the same as not asked")
    func deniedIsThrown() async {
        for status in [DevicePermissionStatus.denied, .notDetermined] {
            _ = backend(status)
            await #expect {
                for try await _ in LocationUpdates() {}
            } throws: { error in
                guard case LocationError.notAuthorized(let thrown, _) = error else { return false }
                return thrown == status
            }
        }
    }

    @Test("Permission is asked once, and the answer kept")
    func permission() async {
        let backend = backend(.notDetermined)
        backend.locationPermissionAnswer = .denied
        #expect(await DevicePermission.location(.whenInUse).status() == .notDetermined)
        #expect(await DevicePermission.location(.whenInUse).request() == .denied)
        #expect(await DevicePermission.location(.whenInUse).status() == .denied)
    }

    @Test("currentLocation gives one location, stops, and times out by name")
    func currentLocation() async throws {
        let backend = backend()
        let task = Task { try await LocationUpdates(distanceFilter: 500).currentLocation(timeout: 5) }
        await wait { !backend.runningLocationUpdates.isEmpty }
        // One location must not wait for a distance. / 單一位置不可以等待距離。
        #expect(backend.runningLocationUpdates[0]?.request.distanceFilter == 0)
        backend.runningLocationUpdates[0]?.send(.location(Self.square))
        #expect(try await task.value == Self.square)
        await wait { backend.runningLocationUpdates.isEmpty }
        #expect(backend.runningLocationUpdates.isEmpty)
        await #expect {
            _ = try await LocationUpdates().currentLocation(timeout: 0.05)
        } throws: { error in
            if case LocationError.timedOut = error { true } else { false }
        }
    }

    @Test("Distance along the Earth's surface")
    func distance() {
        var north = Self.square
        north.latitude += 0.001
        #expect(abs(Self.square.distance(to: north) - 111.2) < 0.5)
        #expect(Self.square.distance(to: Self.square) == 0)
    }

    @Test("Authentication: the answer comes through, and cancelling the task closes the dialog")
    func authentication() async throws {
        let backend = DummyBackend()
        let authenticate = AuthenticateAction(backend: backend, window: nil)
        let report = DeviceServiceReport(service: "test", call: "call", answer: "answer")
        backend.authenticationAnswer = .success(Authentication(method: .passcode, report: report))
        #expect(try await authenticate("test").method == .passcode)
        backend.authenticationAnswer = .failure(.rejected(report))
        await #expect(throws: AuthenticationError.rejected(report)) { try await authenticate("test") }
        backend.authenticationAnswer = nil
        let task = Task { @MainActor in try await authenticate("test") }
        try await Task.sleep(nanoseconds: 50_000_000)
        task.cancel()
        await #expect {
            _ = try await task.value
        } throws: { error in
            if case AuthenticationError.cancelled = error { true } else { false }
        }
        #expect(backend.cancelledAuthentications == 1)
    }

    #if canImport(CoreLocation)
        // Converting only: nothing here asks Core Location for a position or a permission.
        // 只有轉換：這裡沒有任何東西向 Core Location 要求位置或權限。
        @Test("Core Location's negative numbers are unknown, not values")
        func coreLocationConversion() {
            let known = CLLocation(
                coordinate: CLLocationCoordinate2D(latitude: 51.508, longitude: -0.128),
                altitude: 21, horizontalAccuracy: 5, verticalAccuracy: 3, course: 90, speed: 1.5,
                timestamp: Date(timeIntervalSince1970: 0))
            #expect(
                AppleLocationProvider.location(known)
                    == Location(
                        latitude: 51.508, longitude: -0.128, horizontalAccuracy: 5, altitude: 21,
                        verticalAccuracy: 3, speed: 1.5, course: 90,
                        timestamp: Date(timeIntervalSince1970: 0)))
            let unknown = AppleLocationProvider.location(CLLocation(latitude: 1, longitude: 2))
            #expect(unknown.speed == nil && unknown.course == nil && unknown.altitude == nil)
            #expect(AppleLocationProvider.status(of: .denied, for: .whenInUse) == .denied)
            #expect(AppleLocationProvider.status(of: .notDetermined, for: .always) == .notDetermined)
        }
    #endif

    #if os(macOS)
        // canEvaluatePolicy shows nothing; evaluatePolicy is never called here.
        // canEvaluatePolicy 不顯示任何東西；這裡從不呼叫 evaluatePolicy。
        @Test("LocalAuthentication's errors keep their meaning")
        func localAuthenticationErrors() {
            let report = DeviceServiceReport(service: "test", call: "call", answer: "answer")
            func error(_ code: LAError.Code) -> AuthenticationError {
                AppleAuthenticationProvider.error(
                    NSError(domain: LAError.errorDomain, code: code.rawValue), report: report)
            }
            #expect(error(.authenticationFailed) == .rejected(report))
            #expect(error(.userCancel) == .cancelled(report))
            #expect(error(.biometryLockout) == .lockedOut(report))
            #expect(error(.biometryNotEnrolled) == .notEnrolled(report))
            #expect(error(.passcodeNotSet) == .passcodeNotSet(report))
            #expect(error(.biometryNotPaired) == .unavailable(report))
            #expect(AppleAuthenticationProvider.error(nil, report: report) == .failed(report))
            let availability = AppleAuthenticationProvider.availability(of: .biometrics)
            #expect(!availability.report.answer.isEmpty)
        }
    #endif
}
