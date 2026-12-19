import Foundation

// TODO: Document State properly, this is an important type.
// - It supports value types
// - It supports ObservableObject
// - It supports Optional<ObservableObject>

/// A property wrapper that acts as a source of truth for view state.
@propertyWrapper
public struct State<Value>: ObservableProperty {
    private final class Storage: StateStorageProtocol {
        /// The initial value's expression, not yet evaluated. See `init(wrappedValue:)`.
        /// 尚未求值的初始值運算式。見 `init(wrappedValue:)`。
        private var initialValue: (() -> Value)?
        private var materialized: Value?
        var didChange = Publisher()
        var downstreamObservation: Cancellable?

        var value: Value {
            get {
                if let materialized { return materialized }
                let value = initialValue!()
                initialValue = nil
                materialized = value
                linkToInitialValue()
                return value
            }
            set {
                initialValue = nil
                materialized = newValue
            }
        }

        var isMaterialized: Bool { initialValue == nil }

        init(deferred initialValue: @escaping () -> Value) {
            self.initialValue = initialValue
        }
    }

    private let implementation: StateImpl<Storage>
    private var storage: Storage { implementation.storage }

    public var didChange: Publisher { storage.didChange }

    /// Accesses the underlying value of this `State`.
    public var wrappedValue: Value {
        get { implementation.wrappedValue }
        nonmutating set { implementation.wrappedValue = newValue }
    }

    /// Returns a ``Binding`` to this state.
    public var projectedValue: Binding<Value> { implementation.projectedValue }

    /// Creates a `State` given an initial value.
    ///
    /// - Parameter initialValue: The state's initial value.
    ///
    /// **The initial value is evaluated once, when this state is first read**, as
    /// `@State` does from iOS 27. A view struct is rebuilt every time its parent's
    /// body runs, and each rebuild calls this initialiser again; the new `State`
    /// then takes over the storage the view already had (`update(with:previousValue:)`)
    /// and its own initial value is dropped unevaluated. Taken eagerly, as before
    /// 2026-12-19, `@State var model = AppModel()` ran `AppModel.init` on every
    /// rebuild -- three times at launch in the healthcare case -- and a side
    /// effect in it ran each time.
    ///
    /// **初始值只在這個 state 第一次被讀取時求值一次**,與 iOS 27 起的 `@State` 相同。父 view 的 body
    /// 每跑一次，view struct 就重建一次、這個初始化器就再被呼叫一次；新的 `State` 隨即接手 view 原有的
    /// storage(`update(with:previousValue:)`),它自己的初始值不經求值就被丟棄。2026-12-19 以前是立即求值，
    /// `@State var model = AppModel()` 每次重建都會執行 `AppModel.init`——看診案在啟動時執行了三次——
    /// 其中的副作用也跟著每次執行。
    public init(wrappedValue initialValue: @autoclosure @escaping () -> Value) {
        implementation = StateImpl(initialStorage: Storage(deferred: initialValue))
    }

    public func update(with environment: EnvironmentValues, previousValue: State<Value>?) {
        implementation.update(with: environment, previousValue: previousValue?.implementation)
    }
}

extension State {
    // NB: `ExpressibleByNilLiteral` is what SwiftUI checks for too.
    public init() where Value: ExpressibleByNilLiteral {
        self.init(wrappedValue: nil)
    }

    @available(
        *,
        deprecated,
        message: """
            'State' does not work correctly with non-observable classes; conform \
            your class to 'ObservableObject' or use a struct instead
            """
    )
    public init(wrappedValue initialValue: @autoclosure @escaping () -> Value) where Value: AnyObject {
        implementation = StateImpl(initialStorage: Storage(deferred: initialValue))
    }

    #if canImport(Observation)
        /// An `@Observable` class, which is supported: the views that read it are
        /// tracked (see ``ModelObserver``), so this overload keeps it clear of the
        /// deprecation above. / `@Observable` class 是受支援的：讀取它的 view 會被追蹤
        /// (見 ``ModelObserver``),因此這個多載讓它不觸發上面的棄用警告。
        public init(wrappedValue initialValue: @autoclosure @escaping () -> Value) where Value: Observation.Observable & AnyObject {
            implementation = StateImpl(initialStorage: Storage(deferred: initialValue))
        }
    #endif

    // NB: Needed to prevent deprecation warnings for `ObservableObject` types, which
    // *are* fully supported by `State`
    public init(wrappedValue initialValue: @autoclosure @escaping () -> Value) where Value: ObservableObject {
        implementation = StateImpl(initialStorage: Storage(deferred: initialValue))
    }
}

extension State: SnapshottableProperty {
    public func tryRestoreFromSnapshot(_ snapshot: Data) {
        guard
            let decodable = Value.self as? Codable.Type,
            let state = try? JSONDecoder().decode(decodable, from: snapshot)
        else {
            return
        }

        storage.value = state as! Value
    }

    public func snapshot() throws -> Data? {
        if let value = storage.value as? Codable {
            try JSONEncoder().encode(value)
        } else {
            nil
        }
    }
}
