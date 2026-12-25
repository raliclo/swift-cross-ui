import Foundation

/// Which side of the device a camera is on.
/// 相機在裝置的哪一面。
public enum CameraPosition: String, Hashable, Sendable, CustomStringConvertible {
    /// Away from the user. 背向使用者。
    case back
    /// On the screen's side. 與螢幕同一面。
    case front
    /// A webcam, or a computer that does not say. 網路攝影機，或沒有說明的電腦。
    case unspecified

    public var description: String { rawValue }
}

/// The camera a preview shows, and its picture as shown.
/// 預覽所顯示的相機，以及顯示出來的畫面。
public struct CameraInfo: Equatable, Sendable, CustomStringConvertible {
    public var name: String
    public var position: CameraPosition
    /// Pixels, the picture upright. 像素，以畫面正立時計。
    public var width: Int
    public var height: Int
    public var isMirrored: Bool

    @_spi(Backends)
    public init(name: String, position: CameraPosition, width: Int, height: Int, isMirrored: Bool) {
        self.name = name
        self.position = position
        self.width = width
        self.height = height
        self.isMirrored = isMirrored
    }

    public var description: String {
        "\(name) (\(position)), \(width)x\(height)\(isMirrored ? ", mirrored" : "")"
    }
}

/// Why the camera cannot be used. 相機無法使用的原因。
public enum CameraError: Error, Equatable, CustomStringConvertible {
    /// There is a camera and the app may not use it. 有相機，但 app 不可使用。
    case notAuthorized(DevicePermissionStatus, DeviceServiceReport)
    /// The device has no camera. 裝置沒有相機。
    case unavailable(DeviceServiceReport)
    /// The camera is there and failed, or another app has it.
    /// 有相機，但失敗了，或被其他 app 占用。
    case failed(DeviceServiceReport)
    /// The backend in use has no camera support: only backends outside the
    /// shipped five (Curses, LVGL, Qt) say this.
    /// 使用中的 backend 不支援相機：只有已發布的五個以外的 backend 會如此回報。
    case unsupported(backend: String)

    public var description: String {
        switch self {
            case .notAuthorized(let status, let report): "camera permission is \(status) -- \(report)"
            case .unavailable(let report): "no camera -- \(report)"
            case .failed(let report): "the camera failed -- \(report)"
            case .unsupported(let backend): "\(backend) has no camera support"
        }
    }
}

/// A photo the user took. 使用者拍的照片。
public struct CapturedMedia: Hashable, Sendable, CustomStringConvertible {
    /// In the app's temporary folder, where the app may move or delete it.
    /// 在 app 的暫存資料夾中,app 可以搬移或刪除。
    public let url: URL
    /// The MIME type of the file: "image/jpeg" from a phone and from a Mac,
    /// "image/png" on Windows and Linux.
    /// 檔案的 MIME type:手機與 Mac 上是「image/jpeg」,Windows 與 Linux 上是「image/png」。
    public let mimeType: String

    @_spi(Backends)
    public init(url: URL, mimeType: String) {
        self.url = url
        self.mimeType = mimeType
    }

    public var contentType: ContentType {
        ContentType(
            name: url.pathExtension.uppercased(), mimeTypes: [mimeType],
            fileExtensions: [url.pathExtension])
    }

    public var description: String { "\(url.lastPathComponent) (\(mimeType))" }

    /// A new file name of its own folder. 自成一個資料夾的新檔名。
    @_spi(Backends)
    public static func newFile(extension fileExtension: String, in folder: URL? = nil) throws -> URL {
        let folder = (folder ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("scui-camera/\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("photo.\(fileExtension)")
    }
}

/// What a camera is started with. Only backends need it.
/// 啟動相機時帶的內容。只有 backend 需要它。
public struct CameraRequest: Equatable, Sendable {
    /// The side wanted; another camera is used where there is none on it.
    /// 所要的那一面；那一面沒有相機時使用其他相機。
    public var position: CameraPosition
    /// `nil`: a front camera is, as in a mirror. `nil`:只有前相機會鏡像，如同照鏡子。
    public var isMirrored: Bool?

    public init(position: CameraPosition, isMirrored: Bool?) {
        self.position = position
        self.isMirrored = isMirrored
    }

    public func mirrors(_ position: CameraPosition) -> Bool {
        isMirrored ?? (position == .front)
    }
}

/// One picture of a camera whose pictures pass through this process.
/// Only backends need it.
/// 畫面會經過此行程的相機，其中的一張畫面。只有 backend 需要它。
public struct CameraFrame: Equatable, Sendable {
    public var info: CameraInfo
    /// BGRA, opaque, the top row first, no padding. BGRA、不透明、第一列在最上、沒有填充。
    public var pixels: [UInt8]

    public init(info: CameraInfo, pixels: [UInt8]) {
        self.info = info
        self.pixels = pixels
    }

    /// RGBA with the mirroring taken out, for a photo. 去除鏡像後的 RGBA,供照片使用。
    public func photoPixels() -> [UInt8] {
        let (width, height) = (info.width, info.height)
        var result = [UInt8](repeating: 255, count: pixels.count)
        pixels.withUnsafeBufferPointer { from in
            result.withUnsafeMutableBufferPointer { to in
                for y in 0..<height {
                    for x in 0..<width {
                        let source = (y * width + (info.isMirrored ? width - 1 - x : x)) * 4
                        let target = (y * width + x) * 4
                        to[target] = from[source + 2]
                        to[target + 1] = from[source + 1]
                        to[target + 2] = from[source]
                    }
                }
            }
        }
        return result
    }
}

/// What a running camera sends. Only backends need it.
/// 執行中的相機送出的內容。只有 backend 需要它。
public enum CameraEvent: Equatable, Sendable {
    /// The first picture is there, or the camera changed. 第一張畫面到了，或相機改變了。
    case running(CameraInfo)
    /// Only from a backend with `CameraFrameSources`. 只來自有 `CameraFrameSources` 的 backend。
    case frame(CameraFrame)
    /// The last event. 最後一個事件。
    case failed(CameraError)
}
