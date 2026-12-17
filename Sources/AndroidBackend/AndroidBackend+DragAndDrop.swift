import AndroidKit
import Foundation
import SwiftJava

@_spi(Backends) import SwiftCrossUI

/// Receiving a drop on Android.
///
/// `createDropTarget(wrapping:)` is not overridden: the protocol's default
/// returns the child unwrapped, and here that is right rather than lazy --
/// Android's drag listener goes on any view, so there is nothing to wrap and no
/// extra level for the layout system to have to size.
///
/// What is emphatically not taken from the defaults is `updateDropTarget`,
/// whose default ignores the request. A backend that took both would conform,
/// stop crashing, and never receive anything. See `SwiftCallback.dropListener`.
///
/// 在 Android 上接收 drop。
///
/// 此處未覆寫 `createDropTarget(wrapping:)`：該 protocol 的預設實作會原封不動地回傳子元件，而在
/// 此處那是正確的做法而非偷懶——Android 的 drag listener 可以掛在任何 view 上，因此沒有東西需要
/// 包裹，也不會多出一層要讓版面系統去決定尺寸。
///
/// 明確地**不**採用預設實作的是 `updateDropTarget`，其預設行為是忽略請求。一個兩者都採用預設的
/// backend 會宣稱符合 conformance、不再崩潰，然後什麼都收不到。見 `SwiftCallback.dropListener`。
extension AndroidBackend: BackendFeatures.DragAndDrop {
    public func updateDropTarget(
        _ dropTarget: Widget,
        acceptedTypes: [DropType],
        environment: EnvironmentValues,
        onHover: @escaping (Bool) -> Void,
        onDrop: @escaping ([DropItem]) -> Bool
    ) {
        // The accepted types go in with the listener, because ACTION_DRAG_STARTED is answered
        // from them and a target that answers false is not offered the rest of the gesture.
        // accepted types 與 listener 一起給定，因為 ACTION_DRAG_STARTED 依它們回答，而回答 false 的目標不會再被提供
        // 這次手勢的其餘部分。
        let listener = SwiftCallback.dropListener(
            activity: Self.activity,
            acceptedTypes: acceptedTypes.map(\.identifier),
            environment: Self.env,
            onHover: onHover
        ) { dropped in
            onDrop(dropped.map { DropItem(type: DropType($0.type), data: Data($0.value.utf8)) })
        }

        dropTarget.setOnDragListener(
            listener
        )
    }
}
