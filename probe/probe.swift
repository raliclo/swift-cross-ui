import AppKit
import Contacts
import ContactsUI
import PhotosUI
import UniformTypeIdentifiers

func say(_ s: String) { FileHandle.standardOutput.write(Data((s + "\n").utf8)); try? (s + "\n").appendLine() }
extension String {
    func appendLine() throws {
        let path = "/tmp/probe/app.log"
        if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
        let h = FileHandle(forWritingAtPath: path)!; h.seekToEndOfFile(); h.write(Data(utf8)); h.closeFile()
    }
}

@MainActor final class Probe: NSObject, NSApplicationDelegate, @preconcurrency PHPickerViewControllerDelegate, @preconcurrency CNContactPickerDelegate, NSWindowDelegate {
    var window: NSWindow!
    var sheet: NSWindow?
    var contactPicker: CNContactPicker?
    let mode = CommandLine.arguments.dropFirst().first ?? "photos"

    func applicationDidFinishLaunching(_ n: Notification) {
        window = NSWindow(contentRect: NSRect(x: 100, y: 200, width: 900, height: 700), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "probe \(mode)"
        window.contentView = NSView()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        say("mode \(mode) bundle \(Bundle.main.bundleIdentifier ?? "none")")
        say("contacts status \(CNContactStore.authorizationStatus(for: .contacts).rawValue)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
            switch mode {
                case "photos": photos()
                case "contacts", "contacts-values": contacts()
                case "add-contacts": add()
                default: break
            }
        }
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
            MainActor.assumeIsolated {
                for w in NSApp.windows where w.isVisible { say("window \(type(of: w)) \(w.frame) sheet \(w.isSheet) key \(w.isKeyWindow)") }
            }
        }
    }
    func photos() {
        var c = PHPickerConfiguration()
        c.selectionLimit = 0
        c.filter = .images
        c.preferredAssetRepresentationMode = .current
        let p = PHPickerViewController(configuration: c)
        p.delegate = self
        let s = NSWindow(contentViewController: p)
        s.setContentSize(NSSize(width: 760, height: 520))
        sheet = s
        window.beginSheet(s) { say("sheet ended \($0.rawValue)") }
        say("photos sheet up")
    }
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        say("didFinishPicking \(results.count)")
        if let sheet { window.endSheet(sheet) }
        for r in results {
            say("item id \(r.assetIdentifier ?? "nil") name \(r.itemProvider.suggestedName ?? "nil") types \(r.itemProvider.registeredTypeIdentifiers)")
            r.itemProvider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { url, e in
                let size = url.flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path)[.size] as? Int }
                say("file \(url?.path ?? "nil") size \(size.map(String.init) ?? "nil") error \(String(describing: e))")
            }
        }
    }
    func contacts() {
        let p = CNContactPicker()
        p.delegate = self
        if mode == "contacts-values" { p.displayedKeys = [CNContactPhoneNumbersKey, CNContactEmailAddressesKey] }
        contactPicker = p
        p.showRelative(to: NSRect(x: 450, y: 350, width: 1, height: 1), of: window.contentView!, preferredEdge: .minY)
        say("contact picker shown")
    }
    func contactPicker(_ picker: CNContactPicker, didSelect contact: CNContact) {
        say("didSelect contact \(contact.givenName) \(contact.familyName) phones \(contact.isKeyAvailable(CNContactPhoneNumbersKey) ? contact.phoneNumbers.map { $0.value.stringValue } : ["unavailable"]) emails \(contact.isKeyAvailable(CNContactEmailAddressesKey) ? contact.emailAddresses.map { $0.value as String } : ["unavailable"]) org \(contact.isKeyAvailable(CNContactOrganizationNameKey) ? contact.organizationName : "unavailable")")
    }
    func contactPickerWillClose(_ picker: CNContactPicker) { say("willClose") }
    func contactPickerDidClose(_ picker: CNContactPicker) { say("didClose") }
    func add() {
        let store = CNContactStore()
        store.requestAccess(for: .contacts) { ok, e in
            say("access \(ok) \(String(describing: e))")
            let request = CNSaveRequest()
            for (given, family, phone, mail) in [("Aurelia", "Testperson", "+1 555 0100", "aurelia@example.com"), ("Bartolo", "Testperson", "+1 555 0101", "bartolo@example.com")] {
                let c = CNMutableContact()
                c.givenName = given; c.familyName = family
                c.phoneNumbers = [CNLabeledValue(label: CNLabelHome, value: CNPhoneNumber(stringValue: phone))]
                c.emailAddresses = [CNLabeledValue(label: CNLabelWork, value: mail as NSString)]
                request.add(c, toContainerWithIdentifier: nil)
            }
            do { try store.execute(request); say("saved") } catch { say("save failed \(error)") }
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let probe = MainActor.assumeIsolated { Probe() }
app.delegate = probe
app.run()
