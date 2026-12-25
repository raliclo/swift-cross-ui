// Writes the eight photos of P154 and ImageOrientationTests as base64, one a line: the same upright picture --
// red | green over blue | yellow, 48x32 -- stored in each of the eight ways of EXIF's orientation tag.
//   swift testapp/test_support/make_p154_photos.swift
// Core Image turns the pixels and ImageIO writes the tag; ImageIO then reads each file back upright, and the
// corners are checked, so the photos do not depend on SwiftCrossUI's own idea of the eight. macOS only.
//
// 以 base64 寫出 P154 與 ImageOrientationTests 的八張照片，一行一張：同一張正立的圖(紅、綠在上，藍、黃在下，48x32),以 EXIF 方向標籤的八種方式存放。像素由 Core Image 轉動、標籤由
// ImageIO 寫入；之後由 ImageIO 以正立方式讀回每個檔案並檢查角落，所以這些照片不依賴 SwiftCrossUI 自己對這八種方向的理解。僅限 macOS。
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

let (width, height) = (48, 32)
let colours: [[UInt8]] = [[230, 20, 20], [20, 200, 20], [20, 20, 230], [230, 220, 20]]
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func context(_ width: Int, _ height: Int) -> CGContext {
    CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
}

/// The colour's number at a corner of a drawn context, whose first row is the top. 畫好的 context 角落的顏色編號；第一列在最上。
func corners(_ image: CGImage) -> [Int] {
    let drawn = context(image.width, image.height)
    drawn.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let bytes = drawn.data!.assumingMemoryBound(to: UInt8.self)
    return [(1, 1), (3, 1), (1, 3), (3, 3)].map { x, y in
        let at = (y * image.height / 4 * image.width + x * image.width / 4) * 4
        return colours.indices.min { a, b in
            func off(_ colour: [UInt8]) -> Int { (0..<3).map { abs(Int(colour[$0]) - Int(bytes[at + $0])) }.max()! }
            return off(colours[a]) < off(colours[b])
        }!
    }
}

let upright = context(width, height)
for (index, colour) in colours.enumerated() {
    upright.setFillColor(red: CGFloat(colour[0]) / 255, green: CGFloat(colour[1]) / 255, blue: CGFloat(colour[2]) / 255, alpha: 1)
    upright.fill(CGRect(x: index % 2 * width / 2, y: (1 - index / 2) * height / 2, width: width / 2, height: height / 2))
}
let renderer = CIContext(options: [.workingColorSpace: NSNull()])
for orientation in 1...8 {
    // 6 and 8 undo each other, and every other one itself. / 6 與 8 互為反向，其餘各自為自己的反向。
    let back = [6: 8, 8: 6][orientation] ?? orientation
    let turned = CIImage(cgImage: upright.makeImage()!).oriented(CGImagePropertyOrientation(rawValue: UInt32(back))!)
    let stored = renderer.createCGImage(turned, from: turned.extent, format: .RGBA8, colorSpace: space)!
    let data = NSMutableData()
    let file = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(
        file, stored,
        [kCGImagePropertyOrientation: orientation, kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
    precondition(CGImageDestinationFinalize(file))
    let source = CGImageSourceCreateWithData(data, nil)!
    let read = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: width,
        ] as CFDictionary)!
    precondition(corners(read) == [0, 1, 2, 3] && read.width == width && read.height == height, "\(orientation): \(corners(read)) \(read.width)x\(read.height)")
    FileHandle.standardError.write(Data("\(orientation): stored \(stored.width)x\(stored.height), corners \(corners(stored)), \(data.length) bytes\n".utf8))
    print((data as Data).base64EncodedString())
}
