// Puts the invented contacts of a vCard file into this Mac's contacts. For CI only.
//   p150_mac_contacts FILE.vcf     run from a bundle with NSContactsUsageDescription; macOS asks for access
// 把 vCard 檔中虛構的聯絡人放進這台 Mac 的聯絡人。僅供 CI 使用；需從含有 NSContactsUsageDescription 的 bundle 執行,macOS 會詢問存取權。
import AppKit
import Contacts

let store = CNContactStore()
let cards = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
NSApplication.shared.setActivationPolicy(.regular)
store.requestAccess(for: .contacts) { allowed, error in
    guard allowed else {
        print("no access: \(String(describing: error))")
        exit(1)
    }
    do {
        let request = CNSaveRequest()
        for contact in try CNContactVCardSerialization.contacts(with: cards) {
            guard let copy = contact.mutableCopy() as? CNMutableContact else { continue }
            request.add(copy, toContainerWithIdentifier: nil)
            print("adding \(contact.givenName) \(contact.familyName)")
        }
        try CNContactStore().execute(request)
        print("saved")
        exit(0)
    } catch {
        print("failed: \(error)")
        exit(1)
    }
}
NSApplication.shared.run()
