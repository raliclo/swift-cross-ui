// Swift's Observation, re-exported so that `import SwiftCrossUI` brings
// `@Observable`, `@ObservationIgnored` and `Observable` with it, as SwiftUI does.
// 重新匯出 Swift 的 Observation,讓 `import SwiftCrossUI` 與 SwiftUI 一樣一併帶來
// `@Observable`、`@ObservationIgnored` 與 `Observable`。
#if canImport(Observation)
    @_exported import Observation
#endif
