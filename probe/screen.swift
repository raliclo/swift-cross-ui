import AppKit
import Vision
// screen.swift text WORD [n] | color RRGGBB [n] | dump
let args = Array(CommandLine.arguments.dropFirst())
let shot = "/tmp/probe/screen-now.png"
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = ["-x", shot]; try p.run(); p.waitUntilExit()
guard let image = NSImage(contentsOfFile: shot), let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { print("no screen"); exit(1) }
let scale = Double(cg.width) / Double(NSScreen.main!.frame.width)
func click(_ x: Double, _ y: Double) {
    let q = CGPoint(x: x / scale, y: y / scale)
    for t in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
        CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: q, mouseButton: .left)?.post(tap: .cghidEventTap); usleep(150_000)
    }
    print("clicked \(q)")
}
func texts() throws -> [(String, CGRect)] {
    let r = VNRecognizeTextRequest(); r.recognitionLevel = .accurate; r.usesLanguageCorrection = false
    try VNImageRequestHandler(cgImage: cg).perform([r])
    return (r.results ?? []).compactMap { o in o.topCandidates(1).first.map { ($0.string, CGRect(x: o.boundingBox.minX * Double(cg.width), y: (1 - o.boundingBox.maxY) * Double(cg.height), width: o.boundingBox.width * Double(cg.width), height: o.boundingBox.height * Double(cg.height))) } }
}
switch args.first {
    case "dump": for (t, r) in try texts() { print("\(Int(r.midX)),\(Int(r.midY)) \(t)") }
    case "text":
        let n = args.count > 2 ? Int(args[2])! : 0
        let found = try texts().filter { $0.0.localizedCaseInsensitiveContains(args[1]) }
        guard found.count > n else { print("no text \(args[1])"); exit(2) }
        click(found[n].1.midX, found[n].1.midY)
    case "color":
        let want = UInt32(args[1], radix: 16)!
        let rep = NSBitmapImageRep(cgImage: cg)
        var sx = 0, sy = 0, c = 0
        for y in stride(from: 0, to: cg.height, by: 4) { for x in stride(from: 0, to: cg.width, by: 4) {
            guard let k = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
            let d = abs(Int(k.redComponent * 255) - Int(want >> 16 & 255)) + abs(Int(k.greenComponent * 255) - Int(want >> 8 & 255)) + abs(Int(k.blueComponent * 255) - Int(want & 255))
            if d < 60 { sx += x; sy += y; c += 1 }
        } }
        print("colour \(args[1]): \(c) samples")
        guard c > 30 else { exit(2) }
        click(Double(sx / c), Double(sy / c))
    default: exit(64)
}
