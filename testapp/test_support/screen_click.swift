// Clicks on this Mac's screen, for system windows that no accessibility client is shown (the permission
// questions, and the pickers' pages, come from other processes). For CI only: it moves the pointer.
//   screen_click at X Y                 that point of the screen
//   screen_click window OWNER X Y       that point of OWNER's frontmost window, from its top left corner
//   screen_click color OWNER RRGGBB     the middle of the area of that colour in that window
// Prints what it did; exit 2 when it is not there.
//
// 點擊這台 Mac 的螢幕，用於不對輔助使用 client 顯示的系統視窗(權限詢問與選擇器的頁面來自其他行程)。僅供 CI 使用：它會移動指標。印出做了什麼；找不到時以
// 2 結束。
import AppKit

func click(_ point: CGPoint) {
    for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
            .post(tap: .cghidEventTap)
        usleep(150_000)
    }
    print("clicked \(Int(point.x)),\(Int(point.y))")
}

func frontWindow(of owner: String) -> CGRect {
    let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
    for window in windows where window[kCGWindowOwnerName as String] as? String == owner {
        if let bounds = window[kCGWindowBounds as String] as? NSDictionary,
            let frame = CGRect(dictionaryRepresentation: bounds), frame.width > 100, frame.height > 100
        {
            print("window of \(owner): \(frame)")
            return frame
        }
    }
    print("no window of \(owner)")
    exit(2)
}

func screenshot() -> NSBitmapImageRep {
    let path = NSTemporaryDirectory() + "scui-screen.png"
    let capture = Process()
    capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    capture.arguments = ["-x", path]
    do { try capture.run() } catch { print("screencapture: \(error)"); exit(1) }
    capture.waitUntilExit()
    guard let data = FileManager.default.contents(atPath: path), let image = NSBitmapImageRep(data: data) else {
        print("no screenshot")
        exit(1)
    }
    return image
}

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
    case "at" where arguments.count == 3:
        click(CGPoint(x: Double(arguments[1]) ?? 0, y: Double(arguments[2]) ?? 0))
    case "window" where arguments.count == 4:
        let frame = frontWindow(of: arguments[1])
        click(CGPoint(x: frame.minX + (Double(arguments[2]) ?? 0), y: frame.minY + (Double(arguments[3]) ?? 0)))
    case "color" where arguments.count == 3:
        let frame = frontWindow(of: arguments[1])
        let wanted = Int(arguments[2], radix: 16) ?? 0
        let image = screenshot()
        let scale = Double(image.pixelsWide) / Double(NSScreen.main?.frame.width ?? 1)
        var (x, y, count) = (0.0, 0.0, 0.0)
        for row in stride(from: max(frame.minY, 0), to: frame.maxY, by: 3) {
            for column in stride(from: max(frame.minX, 0), to: frame.maxX, by: 3) {
                guard let color = image.colorAt(x: Int(column * scale), y: Int(row * scale)) else { continue }
                let difference =
                    abs(Int(color.redComponent * 255) - wanted >> 16)
                    + abs(Int(color.greenComponent * 255) - (wanted >> 8 & 255))
                    + abs(Int(color.blueComponent * 255) - (wanted & 255))
                if difference < 70 { (x, y, count) = (x + column, y + row, count + 1) }
            }
        }
        print("\(arguments[2]): \(Int(count)) samples")
        guard count > 20 else { exit(2) }
        click(CGPoint(x: x / count, y: y / count))
    default:
        print("at X Y | window OWNER X Y | color OWNER RRGGBB")
        exit(64)
}
