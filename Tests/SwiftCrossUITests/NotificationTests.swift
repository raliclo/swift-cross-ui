import DummyBackend
import Foundation
import Testing

@testable @_spi(Backends) import SwiftCrossUI

/// Local notifications through DummyBackend: the permission gate, schedule /
/// pending / cancel / delivered, and the cold-start order -- a tap that launched
/// the app reaches a listener that starts only after the app's own start-up work.
///
/// 經由 DummyBackend 的本機通知：權限關卡、排程／待發／取消／已送達，以及冷啟動的順序——啟動 app 的那次點擊，
/// 送到 app 自己的啟動工作做完後才開始的聆聽者。
@MainActor
@Suite(.serialized)
struct NotificationTests {
    @Test("A tap held since launch is the first element of a stream started after .task work")
    func coldStartOrder() async {
        let backend = DummyBackend()
        Notifications.install(backend)
        // The tap that launched the app, before any view listens.
        // 啟動 app 的點擊，在任何 view 聆聽之前。
        backend.simulateResponse(
            NotificationResponse(
                notificationID: "appt-7", userInfo: ["appointment": "7"], launchedApp: true
            )
        )
        var restored = false
        // The app's .task: restore the login first, then listen.
        // app 的 .task:先恢復登入，再聆聽。
        try? await Task.sleep(nanoseconds: 10_000_000)
        restored = true
        var received: NotificationResponse?
        for await response in Notifications.responses {
            received = response
            break
        }
        #expect(restored)
        #expect(received?.notificationID == "appt-7")
        #expect(received?.userInfo == ["appointment": "7"])
        #expect(received?.launchedApp == true)
    }

    @Test("Scheduling without permission throws notAuthorized and schedules nothing")
    func deniedRefuses() async {
        let backend = DummyBackend()
        backend.notificationState.authorizationStatus = .denied
        Notifications.install(backend)
        await #expect(throws: NotificationError.self) {
            try await Notifications.schedule(
                LocalNotification(id: "x", title: "T", body: "B", trigger: .timeInterval(60))
            )
        }
        #expect(backend.notificationState.scheduled.isEmpty)
    }

    @Test("Schedule, pending, cancel and delivered")
    func scheduleCycle() async throws {
        let backend = DummyBackend()
        Notifications.install(backend)
        #expect(await Notifications.requestAuthorization())
        #expect(backend.notificationState.authorizationRequests == 1)

        try await Notifications.schedule(
            LocalNotification(id: "later", title: "T", body: "B", trigger: .timeInterval(600))
        )
        try await Notifications.schedule(
            LocalNotification(id: "soon", title: "T", body: "B", userInfo: ["k": "v"], trigger: .timeInterval(0.05))
        )
        #expect(Set(await Notifications.pending().map(\.id)) == ["later", "soon"])

        Notifications.cancel(id: "later")
        #expect(await Notifications.pending().map(\.id) == ["soon"])

        try? await Task.sleep(nanoseconds: 100_000_000)
        backend.fireDueNotifications()
        #expect(await Notifications.pending().isEmpty)
        #expect(await Notifications.delivered() == ["soon"])
    }

    @Test("A fire date in the past is refused")
    func pastRefused() async {
        let backend = DummyBackend()
        backend.notificationState.authorizationStatus = .authorized
        Notifications.install(backend)
        await #expect(throws: NotificationError.self) {
            try await Notifications.schedule(
                LocalNotification(id: "past", title: "T", body: "B", at: Date(timeIntervalSinceNow: -5))
            )
        }
    }

    @available(macOS 13.0, iOS 16.0, *)
    @Test("after: .seconds(n) is a time-interval trigger of n seconds")
    func durationTrigger() {
        let notification = LocalNotification(id: "d", title: "T", body: "B", after: .seconds(90))
        #expect(notification.trigger == .timeInterval(90))
        let start = Date(timeIntervalSince1970: 1000)
        #expect(notification.fireDate(from: start) == Date(timeIntervalSince1970: 1090))
    }
}
