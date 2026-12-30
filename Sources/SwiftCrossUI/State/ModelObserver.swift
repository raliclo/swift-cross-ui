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
/// So each tracking also reads a small observable, a ``TrackingEpoch``. Advancing
/// the epoch is a change to something the tracking read, which ends it and
/// removes its registrations from every model, exactly as a model change would.
/// A new computation supersedes the observer's previous tracking and installs a
/// fresh one, so the tracked properties are always the ones the latest
/// computation read -- an `@State` flag that sends a body down another branch is
/// followed at once -- and memory stays bounded.
///
/// **One epoch per outermost computation.** Observation merges what a nested
/// tracking read into the enclosing one. With an epoch per tracking, every
/// node's epoch was therefore registered again in each of its ancestors'
/// trackings, and allocating, registering and advancing those epochs was most
/// of a layout pass: on macOS AppKit P132's busy setting ran 31 updates a second
/// with them, 58 without reading them and 66 with no tracking at all, and the
/// 100-row animated setting held 343 MB against 200 MB and 168 MB (2026-12-16).
/// A tracking installed while another is computing now reads that one's epoch:
/// one ``TrackingGroup`` per outermost computation, which Observation's merge
/// keeps as a single entry however deep the nesting.
///
/// Advancing a group's epoch ends every tracking in it, so it advances only once
/// none of them is still its observer's current tracking. A superseded tracking
/// whose group still has a current one stays installed until then; it may still
/// fire, which reports nothing, because the observer's current tracking is a
/// newer one. A group's members are fixed when it is created and it lives only
/// while one of them is current, so what stays installed is bounded by the
/// observers alive, not by how often they recompute.
///
/// 讀取 `@Observable` 模型、且在其中之一改變時必須重新執行的東西:view graph 節點、視窗、app。
///
/// **每次計算都受追蹤，每個觀察者自己最多只有一個存活的追蹤。**Swift Observation 安裝的追蹤會一直登記在
/// 它讀過的每個模型上，直到它讀過的某個屬性改變為止，而且沒有可攜的方法取消它：每次計算都安裝一個，在 body
/// 重算、模型卻不動的地方會無限成長(上游 issue #818,在 LoraExp 中約每分鐘 30 MB)。在此以 macOS 27.3 實測：
/// 安裝 20,000 次使 footprint 由 1.7 MB 增至 14.9 MB,`withObservationTracking(options:)`(15.0 MB)與
/// 取消 `withContinuousObservation` 的 token(16.0 MB)都沒有更好。
///
/// 因此每個追蹤也讀一個小型 observable,即 ``TrackingEpoch``。推進 epoch 就是改變了追蹤讀過的東西，會結束
/// 該追蹤並把它的登記從每個模型上移除，與模型改變時完全相同。新的計算會取代觀察者先前的追蹤並安裝新的，所以
/// 被追蹤的屬性永遠是最新一次計算讀過的那些——讓 body 走另一個分支的 `@State` 旗標會立即被跟上——而記憶體維持
/// 有界。
///
/// **每個最外層計算一個 epoch。**Observation 會把巢狀追蹤讀過的東西併入外層的追蹤。每個追蹤各有一個 epoch 時，
/// 每個節點的 epoch 都會在它每個祖先的追蹤裡再登記一次，而配置、登記與推進這些 epoch 佔了一趟排版的大半:macOS
/// AppKit 上 P132 的 busy 設定有它們時每秒 31 次更新，不讀它們時 58 次，完全不追蹤時 66 次;100 列的動畫設定
/// 分別佔 343 MB、200 MB 與 168 MB(2026-12-16)。現在，在另一個追蹤計算期間安裝的追蹤改讀那一個的 epoch:每個
/// 最外層計算一個 ``TrackingGroup``,不論巢狀多深，Observation 的合併都只留下一筆。
///
/// 推進群組的 epoch 會結束其中每個追蹤，所以要等其中沒有任何一個仍是其觀察者目前的追蹤時才推進。被取代、但所屬
/// 群組仍有目前追蹤的追蹤會一直安裝到那時；它仍可能觸發，但不會回報任何事，因為觀察者目前的追蹤是較新的那個。
/// 群組的成員在建立時就固定，而且只在其中有成員仍是目前追蹤時存活，所以仍安裝著的數量以存活的觀察者為上限，
/// 與它們重算的次數無關。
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
    /// superseded ones whose group still has a current tracking; for tests and
    /// for P121, which check it stays bounded.
    /// 所有觀察者中已安裝且尚未結束的追蹤數，包含被取代、但所屬群組仍有目前追蹤的；供測試與 P121 檢查其維持有界。
    nonisolated static var liveCount: Int { ModelTracking.lock.withLock { ModelTracking.live } }

    init() {}

    deinit {
        if let current {
            ModelTracking.supersede(current)
        }
    }
}

#if canImport(Observation)
    /// The observable a group's trackings read so that advancing it ends them.
    /// 群組中的追蹤所讀的 observable;推進它即結束它們。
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

/// The trackings installed during one outermost tracked computation, which share
/// its epoch. Guarded by ``ModelTracking/lock``.
/// 在同一次最外層受追蹤計算期間安裝、共用其 epoch 的追蹤。由 ``ModelTracking/lock`` 保護。
final class TrackingGroup: @unchecked Sendable {
    #if canImport(Observation)
        let epoch = TrackingEpoch()
    #endif
    /// Members still their observer's current tracking. / 仍是其觀察者目前追蹤的成員數。
    var current = 0
    /// Members installed and not yet ended. / 已安裝且尚未結束的成員。
    var members: [ModelTracking] = []
    /// The epoch has advanced. / epoch 已推進。
    var isEnded = false
}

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

    /// The group whose epoch this tracking reads. / 本追蹤所讀之 epoch 的群組。
    let group: TrackingGroup
    /// Installed and not yet ended. / 已安裝且尚未結束。
    var isLive = true
    /// Still its observer's latest tracking. / 仍是其觀察者最新的追蹤。
    var isCurrent = true

    private init(group: TrackingGroup) {
        self.group = group
    }

    /// Bookkeeping for a tracking about to compute: it joins the group of the
    /// computation it runs inside, or starts one.
    /// 為即將計算的追蹤建立簿記：加入它所在之計算的群組，或另起一個。
    @MainActor static func begin() -> ModelTracking {
        let group = running.last.map(\.group) ?? TrackingGroup()
        let tracking = ModelTracking(group: group)
        lock.withLock {
            live += 1
            group.current += 1
            group.members.append(tracking)
        }
        return tracking
    }

    /// The tracking ended (it fired, or its group's epoch advanced). Returns
    /// whether it was its observer's current tracking.
    /// 追蹤結束了(觸發了，或其群組的 epoch 被推進)。回傳它是否為觀察者目前的追蹤。
    static func end(_ tracking: ModelTracking) -> Bool {
        lock.withLock {
            guard tracking.isLive else { return false }
            tracking.isLive = false
            live -= 1
            return tracking.isCurrent
        }
    }

    /// No longer its observer's latest. Once no member of its group is current,
    /// the group's epoch advances and ends every member still installed.
    /// 不再是觀察者最新的。一旦群組中沒有任何成員是目前的，群組的 epoch 就會推進，結束每個仍安裝著的成員。
    static func supersede(_ tracking: ModelTracking) {
        let group = tracking.group
        let endGroup: Bool = lock.withLock {
            guard tracking.isCurrent else { return false }
            tracking.isCurrent = false
            group.current -= 1
            guard group.current == 0, !group.isEnded else { return false }
            group.isEnded = true
            return true
        }
        guard endGroup else { return }
        #if canImport(Observation)
            group.epoch.advance()
        #endif
        // Ends them even where the epoch could not (no Observation, or a
        // computation that never ran); a second end is a no-op.
        // 即使 epoch 做不到(沒有 Observation,或計算從未執行)也要結束它們；第二次結束不做任何事。
        let members: [ModelTracking] = lock.withLock {
            defer { group.members = [] }
            return group.members
        }
        for member in members {
            _ = end(member)
        }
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
                // Kept too when it has fired and its report still waits for the main thread: a tracking of the
                // reused body would read nothing and take its place, and the change was lost.
                // 已觸發、回報仍在等主執行緒時也保留：對重用的 body 建立的追蹤什麼都讀不到，卻會取代它，那次改變就遺失了。
                let keep = !retrack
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
            let epoch = tracking.group.epoch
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
