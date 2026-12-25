import ImageFormats

/// Which way up a photo is, as its EXIF tag 0x0112 has it. A phone's camera
/// stores the sensor's picture and says here how it was held; Exif 2.32,
/// 4.6.4.A, "Orientation", numbers the eight ways.
/// 照片哪一邊朝上，依其 EXIF 標籤 0x0112。手機的相機儲存感光元件的原始畫面，並在這裡說明當時如何拿著；八種方式的編號見 Exif 2.32 4.6.4.A「Orientation」。
enum ImageOrientation: Int, CaseIterable {
    case up = 1
    case upMirrored, down, downMirrored, leftMirrored, right, rightMirrored, left

    /// Of a JPEG; `up` when it does not say, or is something else.
    /// JPEG 的方向；沒有說明、或不是 JPEG 時為 `up`。
    init(ofJPEG bytes: [UInt8]) {
        self = Self.tag(in: bytes).flatMap(Self.init(rawValue:)) ?? .up
    }

    /// The number in the first Exif segment. Nothing here trusts a length of the file.
    /// 第一個 Exif segment 中的數值。這裡不信任檔案所說的任何長度。
    private static func tag(in bytes: [UInt8]) -> Int? {
        func number(_ at: Int, _ count: Int, littleEndian: Bool = false) -> Int? {
            guard at >= 0, at + count <= bytes.count else { return nil }
            let part = bytes[at..<at + count]
            return littleEndian ? part.reversed().reduce(0) { $0 << 8 | Int($1) } : part.reduce(0) { $0 << 8 | Int($1) }
        }
        guard bytes.starts(with: [0xFF, 0xD8]) else { return nil }
        var at = 2
        while let marker = number(at, 2), marker >> 8 == 0xFF {
            // A marker may be preceded by any number of 0xFF; the picture starts at 0xFFDA.
            // marker 之前可以有任意數量的 0xFF;圖片從 0xFFDA 開始。
            if marker == 0xFFFF {
                at += 1
                continue
            }
            guard marker != 0xFFDA, let length = number(at + 2, 2), length >= 2 else { return nil }
            let start = at + 4
            if marker == 0xFFE1, start + 6 <= bytes.count, Array(bytes[start..<start + 6]) == Array("Exif\0\0".utf8) {
                let tiff = start + 6
                guard let order = number(tiff, 2), order == 0x4949 || order == 0x4D4D else { return nil }
                let isLittle = order == 0x4949
                guard number(tiff + 2, 2, littleEndian: isLittle) == 42,
                    let offset = number(tiff + 4, 4, littleEndian: isLittle),
                    let count = number(tiff + offset, 2, littleEndian: isLittle)
                else { return nil }
                for entry in 0..<count {
                    let field = tiff + offset + 2 + entry * 12
                    guard let name = number(field, 2, littleEndian: isLittle) else { return nil }
                    if name == 0x0112 { return number(field + 8, 2, littleEndian: isLittle) }  // a SHORT / 一個 SHORT
                }
                return nil
            }
            at += 2 + length
        }
        return nil
    }
}

extension ImageFormats.Image<RGBA> {
    /// Loads an image the right way up. Every ``Image`` and ``AsyncImage`` comes
    /// through here: the decoder gives the pixels as they are stored, and the
    /// backends only ever get pixels, so nothing turns them a second time.
    /// 以正確方向載入影像。每個 ``Image`` 與 ``AsyncImage`` 都經過這裡：解碼器給的是儲存時的像素，而 backend 只會拿到像素，所以不會有任何東西再轉一次。
    ///
    /// - Parameter fileExtension: Decides the format when given, else the first bytes do.
    static func loadUpright(from bytes: [UInt8], fileExtension: String? = nil) throws -> Self {
        let stored =
            if let fileExtension {
                try load(from: bytes, usingFileExtension: fileExtension)
            } else {
                try load(from: bytes)
            }
        return stored.turned(from: ImageOrientation(ofJPEG: bytes))
    }

    /// The upright picture, of one that is stored as `orientation` says.
    /// 以 `orientation` 方式儲存的圖片，轉正之後的樣子。
    func turned(from orientation: ImageOrientation) -> Self {
        guard orientation != .up, bytes.count >= width * height * 4 else { return self }
        let isTurned = orientation.rawValue >= ImageOrientation.leftMirrored.rawValue
        let (newWidth, newHeight) = isTurned ? (height, width) : (width, height)
        let (right, bottom) = (width - 1, height - 1)
        let turned = [UInt8](unsafeUninitializedCapacity: newWidth * newHeight * 4) { buffer, count in
            bytes.withUnsafeBytes { source in
                let target = UnsafeMutableRawBufferPointer(buffer)
                for y in 0..<newHeight {
                    for x in 0..<newWidth {
                        let (column, row) =
                            switch orientation {
                                case .up: (x, y)
                                case .upMirrored: (right - x, y)
                                case .down: (right - x, bottom - y)
                                case .downMirrored: (x, bottom - y)
                                case .leftMirrored: (y, x)
                                case .right: (y, bottom - x)
                                case .rightMirrored: (right - y, bottom - x)
                                case .left: (right - y, x)
                            }
                        target.storeBytes(
                            of: source.loadUnaligned(fromByteOffset: (row * width + column) * 4, as: UInt32.self),
                            toByteOffset: (y * newWidth + x) * 4, as: UInt32.self)
                    }
                }
            }
            count = newWidth * newHeight * 4
        }
        return Self(width: newWidth, height: newHeight, bytes: turned)
    }
}
