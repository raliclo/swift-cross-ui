import CoreGraphics
import Foundation
import ImageIO
import Vision

// Reject an empty app surface; exclude the title/status and navigation bars.
// 排除標題列、狀態列與導覽列，拒絕沒有 app 內容的影像。
guard (2...3).contains(CommandLine.arguments.count),
    let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL, nil),
    let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
else { exit(2) }
// A title-bar-only window is not a rendered test surface.
// 只有標題列的視窗不算已完成繪製的測試畫面。
guard image.height > 80 else { exit(1) }
let width = 256
// A populated Home Screen is not evidence that the requested app is foreground.
// 有內容的主畫面不能證明目標 app 已在前景。
if CommandLine.arguments.count == 3 {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["en-US"]
    request.usesLanguageCorrection = false
    do { try VNImageRequestHandler(cgImage: image).perform([request]) }
    catch { exit(2) }
    let pattern = "\\b" + NSRegularExpression.escapedPattern(for: CommandLine.arguments[2]) + "\\b"
    let found = (request.results ?? []).contains { observation in
        observation.topCandidates(3).contains {
            $0.string.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }
    guard found else { exit(1) }
}
let height = max(1, image.height * width / image.width)
var pixels = [UInt8](repeating: 0, count: width * height * 4)
let hasContent = pixels.withUnsafeMutableBytes { bytes -> Bool in
    guard let context = CGContext(
        data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return false }
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    let data = bytes.bindMemory(to: UInt8.self)
    var histogram = [Int](repeating: 0, count: 4096)
    var total = 0
    for y in (height * 14 / 100)..<(height * 88 / 100) {
        for x in 5..<(width - 5) {
            let index = (y * width + x) * 4
            let bin = Int(data[index] >> 4) * 256
                + Int(data[index + 1] >> 4) * 16 + Int(data[index + 2] >> 4)
            histogram[bin] += 1
            total += 1
        }
    }
    return total - (histogram.max() ?? total) > max(20, total / 500)
}
exit(hasContent ? 0 : 1)
