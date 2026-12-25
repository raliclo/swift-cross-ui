import Foundation

/// Running cameras of the C code of Windows and Linux, whose events come on a
/// thread of the camera's own. The number of a camera, not an object, goes
/// through C: an event may be on its way to the main queue when its camera stops.
/// Windows 與 Linux 的 C 程式碼中執行中的相機，其事件來自相機自己的執行緒。經過 C 的是相機的編號而不是物件：相機停止時，可能已有事件正在前往 main queue 的途中。
@MainActor
@_spi(Backends) public enum NativeCameras {
    public typealias Event = @MainActor (Int32, CameraFrame?, DeviceServiceReport) -> Void

    private static var running: [UInt: (event: Event, next: @MainActor () -> Void)] = [:]
    private static var number: UInt = 0

    /// `start` starts the camera with the context to give to ``send(_:_:_:_:)``;
    /// it returns what asks for the next picture, and what stops the camera.
    /// `start` 以要交給 ``send(_:_:_:_:)`` 的 context 啟動相機，並回傳「要求下一張畫面」與「停止相機」的 closure。
    public static func run(
        _ start: (UnsafeMutableRawPointer?) -> (next: @MainActor () -> Void, stop: @MainActor () -> Void),
        event: @escaping Event
    ) -> @MainActor () -> Void {
        number += 1
        let id = number
        let camera = start(UnsafeMutableRawPointer(bitPattern: id))
        running[id] = (event, camera.next)
        return {
            guard running.removeValue(forKey: id) != nil else { return }
            camera.stop()
        }
    }

    /// From the camera's thread. 來自相機的執行緒。
    public nonisolated static func send(
        _ context: UnsafeMutableRawPointer?, _ status: Int32, _ frame: CameraFrame?,
        _ report: DeviceServiceReport
    ) {
        let id = UInt(bitPattern: context)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard let camera = running[id] else {
                    CameraServices.activity.eventsAfterStop += 1
                    return
                }
                camera.event(status, frame, report)
                if frame != nil { running[id]?.next() }
            }
        }
    }
}

extension CameraFrame {
    /// Copies a picture that C lends during a call. 複製 C 在呼叫期間借出的畫面。
    @_spi(Backends)
    public init(
        name: UnsafePointer<CChar>?, position: CameraPosition, isMirrored: Bool, width: Int32, height: Int32,
        pixels: UnsafePointer<UInt8>
    ) {
        self.init(
            info: CameraInfo(
                name: name.map { String(cString: $0) } ?? "", position: position, width: Int(width),
                height: Int(height), isMirrored: isMirrored),
            pixels: Array(UnsafeBufferPointer(start: pixels, count: Int(width) * Int(height) * 4)))
    }
}
