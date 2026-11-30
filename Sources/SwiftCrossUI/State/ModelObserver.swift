import Foundation

#if canImport(Observation)
    import Observation
#endif

/// Something whose computation reads `@Observable` models and must run again
/// when one of them changes: a view graph node, a window, the app.
///
/// **Every computation is tracked, and each observer keeps at most one live
/// tracking of its own.** A tracking installed by Swift's Observation stays
/// registered with every model it read until one of the properties it read
/// changes, and there is no portable way to cancel it: installing one per
/// computation grew without bound wherever a body ran again while its models
/// stayed still (upstream issue #818, about 30 MB a minute in LoraExp). Measured
/// here on macOS 27.3: 20,000 installs took the footprint from 1.7 to 14.9 MB, and
/// neither `withObservationTracking(options:)` (15.0 MB) nor cancelling a
/// `withContinuousObservation` token (16.0 MB) did better.
///
/// So each tracking also reads a small observable of its own, a ``TrackingEpoch``.
/// Advancing the epoch is a change to something the tracking read, which ends it
/// and removes its registrations from every model, exactly as a model change
/// would. A new computation ends the observer's previous tracking that way and
/// installs a fresh one, so the tracked properties are always the ones the latest
/// computation read -- an `@State` flag that sends a body down another branch is
/// followed at once -- and memory stays flat: 200,000 superseded installs took the
/// footprint from 1.7 to 2.0 MB (same machine, 2026-11-24).
///
/// **Nested trackings.** Observation merges what a nested tracking read into the
/// enclosing one, so an ancestor's tracking also holds the epoch of every
/// tracking installed while it was computing. Advancing such an epoch would end
/// the ancestor's tracking too. A superseded tracking whose epoch an ancestor
/// still holds is therefore only marked; its epoch advances when the last holder
/// ends (fires, is superseded or released). Until then it may still fire, which
/// at most causes one extra update, never a missed one.
///
/// 讀取 `@Observable` 模型、且在其中之一改變時必須重新執行的東西:view graph 節點、視窗、app。
///
/// **每次計算都受追蹤，每個觀察者自己最多只有一個存活的追蹤。**Swift Observation 安裝的追蹤會一直登記在
/// 它讀過的每個模型上，直到它讀過的某個屬性改變為止，而且沒有可攜的方法取消它：每次計算都安裝一個，在 body
/// 重算、模型卻不動的地方會無限成長(上游 issue #818,在 LoraExp 中約每分鐘 30 MB)。在此以 macOS 27.3 實測：
/// 安裝 20,000 次使 footprint 由 1.7 MB 增至 14.9 MB,`withObservationTracking(options:)`(15.0 MB)與
/// 取消 `withContinuousObservation` 的 token(16.0 MB)都沒有更好。
///
/// 因此每個追蹤也讀一個自己的小型 observable,即 ``TrackingEpoch``。推進 epoch 就是改變了追蹤讀過的東西，
/// 會結束該追蹤並把它的登記從每個模型上移除，與模型改變時完全相同。新的計算以這種方式結束觀察者先前的
/// 追蹤，再安裝新的，所以被追蹤的屬性永遠是最新一次計算讀過的那些——讓 body 走另一個分支的 `@State` 旗標
/// 會立即被跟上——而記憶體維持平穩:被取代的安裝 200,000 次使 footprint 由 1.7 MB 增至 2.0 MB(同一台機器，
/// 2026-11-24)。
///
/// **巢狀追蹤。**Observation 會把巢狀追蹤讀過的東西併入外層的追蹤，因此祖先的追蹤也持有在它計算期間安裝的
/// 每個追蹤的 epoch。推進這樣的 epoch 也會結束祖先的追蹤。所以一個被取代、但 epoch 仍被祖先持有的追蹤只會被
/// 標記;等最後一個持有者結束(觸發、被取代或釋放)時才推進它的 epoch。在那之前它仍可能觸發，至多造成一次多餘
/// 的更新，絕不會漏掉更新。
@MainActor
protocol ModelObserver: AnyObject {
    /// This observer's tracking state. / 此觀察者的追蹤狀態。
    var modelObservation: ModelObservation { get }

    /// Called on the main thread after a model property read by the observer's
    /// latest tracked computation changed.
    /// 觀察者最近一次受追蹤之計算讀過的模型屬性改變後，在主執行緒上呼叫。
    func viewModelDidChange<Backend: BaseAppBackend>(backend: Backend)
}

/// An observer's current tracking. / 觀察者目前的追蹤。
@MainActor
final class ModelObservation {
    /// The tracking of the observer's latest tracked computation, or nil before
    /// the first. Not main-actor isolated so `deinit` can release it.
    /// 觀察者最近一次受追蹤之計算的追蹤；第一次之前為 nil。不受 main actor 隔離，好讓 `deinit` 能釋放它。
    nonisolated(unsafe) fileprivate var current: ModelTracking?

    /// Trackings installed and not yet ended, across every observer, including
    /// superseded ones an ancestor still holds; for tests and for P121, which
    /// check it stays bounded.
    /// 所有觀察者中已安裝且尚未結束的追蹤數，包含被取代但仍被祖先持有的；供測試與 P121 檢查其維持有界。
    nonisolated static var liveCount: Int { ModelTracking.lock.withLock { ModelTracking.live } }

    init() {}

    deinit {
        if let current {
            ModelTracking.supersede(current)
        }
    }
}

#if canImport(Observation)
    /// The observable a tracking reads so that advancing it ends the tracking.
    /// 追蹤所讀的 observable;推進它即結束該追蹤。
    final class TrackingEpoch: Observable, @unchecked Sendable {
        private let registrar = ObservationRegistrar()
        private let lock = NSLock()
        private var _value = 0

        var value: Int {
            registrar.access(self, keyPath: \.value)
            return lock.withLock { _value }
        }

        func advance() {
            registrar.withMutation(of: self, keyPath: \.value) {
                lock.withLock { _value &+= 1 }
            }
        }
    }
#endif

/// One installed tracking and its bookkeeping, guarded by ``lock`` because a
/// tracking can end on whichever thread mutated a model.
/// 一個已安裝的追蹤及其簿記，由 ``lock`` 保護，因為追蹤可能在修改模型的任何執行緒上結束。
final class ModelTracking: @unchecked Sendable {
    static let lock = NSLock()
    /// Trackings installed and not yet ended. / 已安裝且尚未結束的追蹤數。
    nonisolated(unsafe) static var live = 0
    /// The trackings whose computations are running, innermost last; main thread only.
    /// 計算正在執行中的追蹤，最內層在最後；僅限主執行緒。
    @MainActor static var running: [ModelTracking] = []

    #if canImport(Observation)
        let epoch = TrackingEpoch()
    #endif
    /// Installed and not yet ended. / 已安裝且尚未結束。
    var isLive = true
    /// Still its observer's latest tracking. / 仍是其觀察者最新的追蹤。
    var isCurrent = true
    /// Live ancestor trackings that absorbed this one's epoch.
    /// 吸收了本追蹤之 epoch 的存活祖先追蹤數。
    var holders = 0
    /// Superseded while held: advance the epoch when `holders` reaches 0.
    /// 被持有時遭取代：`holders` 歸零時推進 epoch。
    var releaseWhenFree = false
    /// Trackings installed while this one was computing, whose epochs it holds.
    /// 在本追蹤計算期間安裝的追蹤，本追蹤持有它們的 epoch。
    var absorbed: [ModelTracking] = []

    /// Installs bookkeeping for a tracking about to compute: every running
    /// ancestor absorbs it. / 為即將計算的追蹤建立簿記：每個執行中的祖先都會吸收它。
    @MainActor static func begin() -> ModelTracking {
        let tracking = ModelTracking()
        lock.withLock {
            live += 1
            for ancestor in running where ancestor.isLive {
                ancestor.absorbed.append(tracking)
                tracking.holders += 1
            }
        }
        return tracking
    }

    /// The tracking ended (it fired, or its epoch advanced). Returns whether it
    /// was its observer's current tracking. Releases what it held.
    /// 追蹤結束了(觸發了，或其 epoch 被推進)。回傳它是否為觀察者目前的追蹤。並釋放它所持有的。
    static func end(_ tracking: ModelTracking) -> Bool {
        var free: [ModelTracking] = []
        let wasCurrent: Bool = lock.withLock {
            guard tracking.isLive else { return false }
            tracking.isLive = false
            live -= 1
            for child in tracking.absorbed {
                child.holders -= 1
                if child.holders == 0, child.releaseWhenFree, child.isLive {
                    free.append(child)
                }
            }
            tracking.absorbed = []
            return tracking.isCurrent
        }
        // Outside the lock: advancing ends each of them synchronously, through end(_:).
        // 在鎖外：推進會經由 end(_:) 同步結束它們。
        for child in free {
            advance(child)
        }
        return wasCurrent
    }

    /// No longer its observer's latest: ends it now if nothing holds its epoch,
    /// otherwise when the last holder ends.
    /// 不再是觀察者最新的：若沒有東西持有其 epoch 就立即結束，否則等最後一個持有者結束時。
    static func supersede(_ tracking: ModelTracking) {
        let freeNow: Bool = lock.withLock {
            tracking.isCurrent = false
            guard tracking.isLive else { return false }
            if tracking.holders == 0 {
                return true
            }
            tracking.releaseWhenFree = true
            return false
        }
        if freeNow {
            advance(tracking)
        }
    }

    private static func advance(_ tracking: ModelTracking) {
        #if canImport(Observation)
            tracking.epoch.advance()
        #endif
        // Ends it even where the epoch could not (no Observation, or a computation
        // that never ran); a second end is a no-op.
        // 即使 epoch 做不到(沒有 Observation,或計算從未執行)也要結束它；第二次結束不做任何事。
        _ = end(tracking)
    }
}

extension ModelObserver {
    /// Runs `computation`, tracking the `@Observable` properties it reads; when
    /// one of them changes, ``viewModelDidChange(backend:)`` is called on the main
    /// thread. The observer's previous tracking is superseded.
    ///
    /// Pass `retrack: false` for a computation that does not read the models
    /// afresh -- a layout pass reusing the body it laid out last time. It keeps
    /// the current tracking, which holds what that body read, unless there is none.
    ///
    /// 執行 `computation`,追蹤它讀到的 `@Observable` 屬性；其中之一改變時，在主執行緒上呼叫
    /// ``viewModelDidChange(backend:)``。觀察者先前的追蹤會被取代。
    ///
    /// 對不會重新讀取模型的計算(重用上次排版過之 body 的排版趟次)傳入 `retrack: false`。它保留目前的追蹤——
    /// 其中記著那個 body 讀過的東西——除非目前沒有追蹤。
    func observe<Backend: BaseAppBackend, Result>(
        with backend: Backend,
        retrack: Bool = true,
        _ computation: () -> Result
    ) -> Result {
        #if canImport(Observation)
            let observation = modelObservation
            if let current = observation.current {
                let keep: Bool = ModelTracking.lock.withLock { !retrack && current.isLive }
                // Also kept while it is still computing: a re-entrant computation
                // of the same observer is part of it.
                // 它仍在計算中時也保留：同一觀察者的重入計算屬於它的一部分。
                if keep || ModelTracking.running.contains(where: { $0 === current }) {
                    return computation()
                }
                ModelTracking.supersede(current)
            }
            let tracking = ModelTracking.begin()
            observation.current = tracking
            let epoch = tracking.epoch
            // The change arrives on whichever thread mutated the model; the hop to
            // the main thread is the backend's. The observer is only touched there.
            // 改變在修改模型的那條執行緒上抵達；跳回主執行緒由 backend 負責。觀察者只在那裡使用。
            nonisolated(unsafe) weak let observer = self
            ModelTracking.running.append(tracking)
            defer { ModelTracking.running.removeLast() }
            return withObservationTracking {
                _ = epoch.value
                return computation()
            } onChange: {
                guard ModelTracking.end(tracking) else { return }
                backend.runInMainThread {
                    // A newer computation may have started since; it read the new value.
                    // 之後可能已有較新的計算開始，它讀到的是新值。
                    guard let observer, observer.modelObservation.current === tracking else {
                        return
                    }
                    observer.viewModelDidChange(backend: backend)
                }
            }
        #else
            return computation()
        #endif
    }
}
