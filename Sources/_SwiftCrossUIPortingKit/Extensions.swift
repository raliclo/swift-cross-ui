import Foundation

@available(iOS 15.0, macOS 10.15, tvOS 15.0, visionOS 1.0, watchOS 9.0, *)
extension ControlSize {
    public static var allCases: [ControlSize] {
        var cases: [ControlSize] = [.mini, .small, .regular]

        if #available(macOS 11.0, *) {
            cases.append(.large)
        }
        if #available(iOS 17.0, macOS 14.0, tvOS 17.0, visionOS 1.0, watchOS 10.0, *) {
            cases.append(.extraLarge)
        }

        return cases
    }
}
