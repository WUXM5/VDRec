// 画 App 图标：swift scripts/make-icon.swift <输出的 .iconset 目录>
import AppKit

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

func png(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let k = CGFloat(px) / 1024
    // 圆角方底（macOS 图标网格：824 内容区）
    let body = NSBezierPath(roundedRect: NSRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k),
                            xRadius: 185 * k, yRadius: 185 * k)
    NSGradient(starting: NSColor(srgbRed: 0.36, green: 0.63, blue: 1.0, alpha: 1),
               ending: NSColor(srgbRed: 0.12, green: 0.33, blue: 0.86, alpha: 1))!.draw(in: body, angle: -90)
    // 窗口轮廓和标题栏
    NSColor.white.setStroke()
    let win = NSBezierPath(roundedRect: NSRect(x: 240 * k, y: 330 * k, width: 544 * k, height: 380 * k),
                           xRadius: 48 * k, yRadius: 48 * k)
    win.lineWidth = 40 * k
    win.stroke()
    let bar = NSBezierPath()
    bar.move(to: NSPoint(x: 240 * k, y: 600 * k))
    bar.line(to: NSPoint(x: 784 * k, y: 600 * k))
    bar.lineWidth = 32 * k
    bar.stroke()
    // 右下角的录制点
    let dot = NSRect(x: 612 * k, y: 212 * k, width: 230 * k, height: 230 * k)
    NSColor.white.setFill()
    NSBezierPath(ovalIn: dot.insetBy(dx: -24 * k, dy: -24 * k)).fill()
    NSColor(srgbRed: 1.0, green: 0.23, blue: 0.19, alpha: 1).setFill()
    NSBezierPath(ovalIn: dot).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                   ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try png(px).write(to: dir.appendingPathComponent("icon_\(name).png"))
}
