import Logging
import SwiftCrossUI

/// A button that opens the operating system's photo picker, as SwiftUI's
/// `PhotosPicker`.
///
/// ```swift
/// import SwiftCrossUIPhotos
///
/// @State var photo: PhotosPickerItem?
/// ...
/// PhotosPicker("Choose a photo", selection: $photo, matching: .images)
/// ```
///
/// What opens on each system is in the table at ``EnvironmentValues/choosePhotos``.
/// The selection changes when the user confirms a choice, and stays as it was when
/// they cancel. ``View/onPhotosPickerEvent(perform:)`` hears the picker open and
/// end, and why it could not open.
///
/// Different from SwiftUI: the picker always opens empty, without the items
/// chosen before, because only Apple's can be told of them; and there is no
/// `photoLibrary` and no inline style.
///
/// 開啟作業系統照片選擇器的按鈕，與 SwiftUI 的 `PhotosPicker` 相同。各系統開啟的是什麼，見 ``EnvironmentValues/choosePhotos`` 的表。
/// 使用者確認選擇時 selection 才會改變，取消時保持原樣。``View/onPhotosPickerEvent(perform:)`` 會得知選擇器開啟、結束，以及無法開啟的原因。
/// 與 SwiftUI 不同：選擇器開啟時一律沒有預先選取的項目，因為只有 Apple 的選擇器能得知先前的選擇；也沒有 `photoLibrary` 與內嵌樣式。
public struct PhotosPicker<Label: View>: View {
    @Environment(\.choosePhotos) private var choosePhotos
    @Environment(\.photosPickerObserver) private var observer

    private let maxSelectionCount: Int?
    private let filter: PhotosPickerFilter
    private let select: @MainActor @Sendable ([PhotosPickerItem]) -> Void
    private let label: Label

    /// Chooses one item. 選擇一個項目。
    public init(
        selection: Binding<PhotosPickerItem?>,
        matching filter: PhotosPickerFilter = [.images, .videos],
        @ViewBuilder label: () -> Label
    ) {
        self.init(selection, filter, label: label())
    }

    /// Chooses up to `maxSelectionCount` items; `nil` for as many as the system
    /// allows. 選擇至多 `maxSelectionCount` 個項目;`nil` 表示系統允許的最多數量。
    public init(
        selection: Binding<[PhotosPickerItem]>,
        maxSelectionCount: Int? = nil,
        matching filter: PhotosPickerFilter = [.images, .videos],
        @ViewBuilder label: () -> Label
    ) {
        self.init(selection, maxSelectionCount, filter, label: label())
    }

    fileprivate init(
        _ selection: Binding<PhotosPickerItem?>, _ filter: PhotosPickerFilter, label: Label
    ) {
        let selection = UncheckedBox(selection)
        maxSelectionCount = 1
        self.filter = filter
        select = { selection.value.wrappedValue = $0.first }
        self.label = label
    }

    fileprivate init(
        _ selection: Binding<[PhotosPickerItem]>, _ maxSelectionCount: Int?,
        _ filter: PhotosPickerFilter, label: Label
    ) {
        let selection = UncheckedBox(selection)
        self.maxSelectionCount = maxSelectionCount
        self.filter = filter
        select = { selection.value.wrappedValue = $0 }
        self.label = label
    }

    public var body: some View {
        // Locals, because Button's action is @Sendable and `self` is not.
        // 用區域變數，因為 Button 的動作是 @Sendable,而 `self` 不是。
        let choosePhotos = UncheckedBox(self.choosePhotos)
        let observer = UncheckedBox(self.observer)
        let (maxSelectionCount, filter, select) = (self.maxSelectionCount, self.filter, self.select)
        return Button {
            Task { @MainActor in
                do {
                    let items = try await choosePhotos.value(
                        maxSelectionCount: maxSelectionCount, matching: filter,
                        onPresented: { observer.value?(.presented($0)) })
                    if !items.isEmpty { select(items) }
                    observer.value?(.finished(.success(items)))
                } catch {
                    Logger(label: "SwiftCrossUIPhotos").error("PhotosPicker: \(error)")
                    // Nothing else is thrown. / 不會丟出其他錯誤。
                    if let error = error as? SystemPickerError {
                        observer.value?(.finished(.failure(error)))
                    }
                }
            }
        } label: {
            label
        }
    }
}

private struct UncheckedBox<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}

extension PhotosPicker where Label == Text {
    public init(
        _ title: String,
        selection: Binding<PhotosPickerItem?>,
        matching filter: PhotosPickerFilter = [.images, .videos]
    ) {
        self.init(selection, filter, label: Text(title))
    }

    public init(
        _ title: String,
        selection: Binding<[PhotosPickerItem]>,
        maxSelectionCount: Int? = nil,
        matching filter: PhotosPickerFilter = [.images, .videos]
    ) {
        self.init(selection, maxSelectionCount, filter, label: Text(title))
    }
}

/// What happens to a ``PhotosPicker``'s picker, for
/// ``View/onPhotosPickerEvent(perform:)``.
/// ``PhotosPicker`` 的選擇器發生的事，供 ``View/onPhotosPickerEvent(perform:)`` 使用。
public enum PhotosPickerEvent {
    case presented(SystemPickerPresentation)
    /// No items: closed without choosing. 沒有項目：未選擇就關閉。
    case finished(Result<[PhotosPickerItem], SystemPickerError>)
}

private struct PhotosPickerObserverKey: EnvironmentKey {
    static var defaultValue: (@MainActor (PhotosPickerEvent) -> Void)? { nil }
}

extension EnvironmentValues {
    var photosPickerObserver: (@MainActor (PhotosPickerEvent) -> Void)? {
        get { self[PhotosPickerObserverKey.self] }
        set { self[PhotosPickerObserverKey.self] = newValue }
    }
}

extension View {
    /// Calls `action` when a ``PhotosPicker`` inside this view opens its picker
    /// and when the picker ends. Not in SwiftUI, which says neither.
    /// 此 view 內的 ``PhotosPicker`` 開啟選擇器與選擇器結束時呼叫 `action`。SwiftUI 沒有這個，它兩者都不說。
    public func onPhotosPickerEvent(
        perform action: @escaping @MainActor (PhotosPickerEvent) -> Void
    ) -> some View {
        environment(\.photosPickerObserver, action)
    }
}
