@_spi(Backends) import DummyBackend
import Foundation
import Testing

@testable @_spi(Backends) import SwiftCrossUI

#if canImport(AppKitBackend)
    import AppKit
    @testable import AppKitBackend
#endif

// What an activity carries, when it is advertised, and where one from outside goes.
// Serialized: UserActivities is one per app.
// 活動帶著什麼、何時被公布，以及來自外部的活動會到哪裡。依序執行:UserActivities 每個 app 只有一份。
@MainActor
@Suite("User activities", .serialized)
struct UserActivityTests {
    let reading = "com.example.reading"

    init() {
        UserActivities.linkScheme = "my-app"
    }

    func page(_ page: Int) -> UserActivity {
        let activity = UserActivity(activityType: reading)
        activity.title = "第 \(page) 頁"
        activity.userInfo = ["page": page]
        return activity
    }

    @Test("A link holds every type of value, and each comes out as it went in")
    func link() throws {
        let activity = page(7)
        let date = Date(timeIntervalSince1970: 1_800_000_000.5)
        let id = UUID()
        activity.addUserInfoEntries(from: [
            "one": 1, "true": true, "half": 0.5, "whole": 2.0, "text": "a/b?c&d=e +%", "date": date, "id": id,
            "data": Data([0, 255, 62, 63]), "url": URL(string: "https://example.com/a?b=c")!,
            "list": [1, 2, 3], "map": ["key": ["deep"]],
        ])
        activity.webpageURL = URL(string: "https://example.com/7")
        activity.targetContentIdentifier = "book-1"
        let link = try #require(activity.link)
        #expect(link.scheme == "my-app")
        #expect(link.absoluteString.hasPrefix("my-app://continue-user-activity/com.example.reading?a="))
        // KDE Connect hands the URL over decoded: nothing in it may depend on percent-encoding.
        // KDE Connect 交出的是已解碼的 URL:其中不能有任何依賴百分號編碼的內容。
        #expect(!link.absoluteString.contains("%"))

        let other = try #require(UserActivity(link: link))
        #expect(other.activityType == reading)
        #expect(other.title == "第 7 頁")
        #expect(other.webpageURL == activity.webpageURL)
        #expect(other.targetContentIdentifier == "book-1")
        #expect(other.content.userInfo == activity.content.userInfo)
        let info = try #require(other.userInfo)
        #expect(info["page"] as? Int == 7)
        #expect(other.content.userInfo?["one"] == .int(1))
        #expect(other.content.userInfo?["true"] == .bool(true))
        #expect(other.content.userInfo?["whole"] == .double(2))
        #expect(info["date"] as? Date == date)
        #expect(info["id"] as? UUID == id)
        #expect(info["data"] as? Data == Data([0, 255, 62, 63]))
        #expect(info["list"] as? [Int] == [1, 2, 3])
    }

    @Test("Only the required keys leave the app, and a value of another type is left out")
    func requiredKeys() throws {
        let activity = page(1)
        activity.addUserInfoEntries(from: ["draft": "secret", "object": NSObject()])
        #expect(activity.userInfo?["object"] == nil)
        activity.requiredUserInfoKeys = ["page"]
        let other = try #require(activity.link.flatMap(UserActivity.init(link:)))
        #expect(other.content.userInfo == ["page": .int(1)])
        #expect(activity.userInfo?["draft"] as? String == "secret")
    }

    @Test("No link without a scheme, or for an activity that stays here")
    func noLink() {
        let activity = page(1)
        activity.isEligibleForHandoff = false
        #expect(activity.link == nil)
        activity.isEligibleForHandoff = true
        UserActivities.linkScheme = nil
        #expect(activity.link == nil)
    }

    @Test("Other URLs are not activities, and a broken one is nobody's")
    func otherURLs() {
        for text in ["my-app://open?a=1", "https://example.com/continue-user-activity/x?a=e30"] {
            #expect(UserActivity(link: URL(string: text)!) == nil)
            #expect(!UserActivities.receive(url: URL(string: text)!))
        }
        for text in ["", "?a=", "?a=!!!", "?a=e30", "?b=e30"] {
            let url = URL(string: "my-app://continue-user-activity/com.example.reading\(text)")!
            #expect(UserActivity(link: url) == nil, "\(text)")
            // Taken, so that `onOpenURL` does not get half an activity. / 收下，讓 `onOpenURL` 不會拿到半個活動。
            #expect(UserActivities.receive(url: url))
        }
    }

    @Test("A view advertises while it is active, sends changes once, and withdraws")
    func advertise() async throws {
        let backend = DummyBackend()
        let environment = EnvironmentValues(backend: backend)
            .with(\.window, backend.createWindow(withDefaultSize: nil, id: "window"))
        struct Reader: View {
            var page: Int?
            var isActive = true
            var body: some View {
                Text("page").userActivity("com.example.reading", isActive: isActive) { activity in
                    activity.title = page.map { "Page \($0)" }
                }
                .userActivity("com.example.element", element: page) { page, activity in
                    activity.userInfo = ["page": page]
                }
            }
        }
        var node: ViewGraphNode<Reader, DummyBackend>? = ViewGraphNode(
            for: Reader(page: 1), backend: backend, environment: environment)
        func update(_ view: Reader) {
            _ = node!.computeLayout(with: view, proposedSize: .unspecified, environment: environment)
            _ = node!.commit()
        }
        update(Reader(page: 1))
        #expect(backend.userActivities["com.example.reading"]?.title == "Page 1")
        #expect(backend.userActivities["com.example.element"]?.userInfo == ["page": .int(1)])
        #expect(UserActivities.status(of: "com.example.reading").description.contains("offered on the user's other devices"))
        update(Reader(page: 1))
        #expect(backend.userActivityLog.filter { $0 == "advertise Page 1" }.count == 1)
        update(Reader(page: 2))
        #expect(backend.userActivities["com.example.reading"]?.title == "Page 2")
        #expect(UserActivities.advertised("com.example.reading")?.title == "Page 2")
        update(Reader(page: nil, isActive: false))
        #expect(backend.userActivities.isEmpty)
        #expect(UserActivities.status(of: "com.example.reading") == .inactive)
        update(Reader(page: 3))
        #expect(backend.userActivities.count == 2)
        node = nil
        for _ in 0..<100 where !backend.userActivities.isEmpty { await Task.yield() }
        #expect(backend.userActivities.isEmpty, "an activity outlived its view")
    }

    @Test("The one that launched the app waits for its view; only its own type arrives")
    func waits() async throws {
        let backend = DummyBackend()
        let environment = EnvironmentValues(backend: backend)
            .with(\.window, backend.createWindow(withDefaultSize: nil, id: "window"))
        final class Seen { var pages: [Int?] = [] }
        let seen = Seen()
        struct Reader: View {
            var seen: Seen
            var body: some View {
                Text("page").onContinueUserActivity("com.example.reading") { activity in
                    seen.pages.append(activity.userInfo?["page"] as? Int)
                }
            }
        }
        UserActivities.install(backend)
        #expect(backend.userActivityLog.isEmpty, "the system was asked before any view continues an activity")
        #expect(UserActivities.receive(url: try #require(page(4).link)))
        #expect(seen.pages.isEmpty)
        var node: ViewGraphNode<Reader, DummyBackend>? = ViewGraphNode(
            for: Reader(seen: seen), backend: backend, environment: environment)
        _ = node!.computeLayout(proposedSize: .unspecified, environment: environment)
        _ = node!.commit()
        #expect(seen.pages == [4])
        #expect(backend.userActivityLog == ["install"])
        UserActivities.continueActivity(page(5))
        let other = UserActivity(activityType: "com.example.other")
        other.userInfo = ["page": 6]
        UserActivities.continueActivity(other)
        let old = page(8)
        old.expirationDate = Date(timeIntervalSinceNow: -1)
        UserActivities.continueActivity(old)
        #expect(seen.pages == [4, 5])
        node = nil
        for _ in 0..<100 { await Task.yield() }
        UserActivities.continueActivity(page(9))
        #expect(seen.pages == [4, 5])
    }

    @Test("A web page goes to its view, and to onOpenURL when there is none")
    func webPage() {
        let url = URL(string: "https://example.com/7")!
        #expect(!UserActivities.receive(url: url))
        var opened: [URL] = []
        let activity = UserActivity(activityType: UserActivity.browsingWebType)
        activity.webpageURL = url
        UserActivities.receive(activity) { opened.append($0) }
        #expect(opened == [url])
        var pages: [URL?] = []
        let token = UserActivities.addListener(for: UserActivity.browsingWebType) { pages.append($0.webpageURL) }
        defer { UserActivities.removeListener(token) }
        #expect(UserActivities.receive(url: url))
        UserActivities.receive(activity) { opened.append($0) }
        #expect(pages == [url, url])
        #expect(opened == [url])
    }

    #if canImport(ObjectiveC)
        @Test("An NSUserActivity comes out as it went in")
        func native() throws {
            let activity = page(7)
            activity.addUserInfoEntries(from: ["flag": true, "half": 0.5, "names": ["a", "b"]])
            activity.webpageURL = URL(string: "https://example.com/7")
            activity.isEligibleForSearch = true
            activity.keywords = ["book"]
            let native = NSUserActivity(activityType: reading)
            AppleUserActivityProvider.fill(native, from: activity)
            #expect(native.userInfo?["page"] as? Int == 7)
            let other = AppleUserActivityProvider.activity(from: native)
            #expect(other.content.userInfo == activity.content.userInfo)
            #expect(other.title == activity.title)
            #expect(other.webpageURL == activity.webpageURL)
            #expect(other.keywords == ["book"])
            #expect(other.isEligibleForSearch)
            // A URL that is not a web page would raise an exception. / 不是網頁的 URL 會引發例外。
            activity.webpageURL = URL(string: "my-app://x")
            AppleUserActivityProvider.fill(native, from: activity)
            #expect(native.webpageURL == nil)
        }
    #endif

    #if canImport(AppKitBackend)
        @Test("What macOS asks the app delegate to continue reaches the view")
        func delegate() throws {
            var pages: [Int?] = []
            let token = UserActivities.addListener(for: "com.example.mac") { pages.append($0.userInfo?["page"] as? Int) }
            defer { UserActivities.removeListener(token) }
            let native = NSUserActivity(activityType: "com.example.mac")
            native.userInfo = ["page": 7]
            let delegate = NSCustomApplicationDelegate()
            var urls: [URL] = []
            delegate.onOpenURLs = { urls += $0 }
            let selector = #selector(NSApplicationDelegate.application(_:continue:restorationHandler:))
            #expect(delegate.responds(to: selector))
            #expect(delegate.application(NSApplication.shared, continue: native) { _ in })
            #expect(pages == [7])
            let page = NSUserActivity(activityType: NSUserActivityTypeBrowsingWeb)
            page.webpageURL = URL(string: "https://example.com/7")
            #expect(delegate.application(NSApplication.shared, continue: page) { _ in })
            #expect(urls == [URL(string: "https://example.com/7")])
        }
    #endif
}
