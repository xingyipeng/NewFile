// 生成 App 图标：蓝底圆角 + 文档加号图形
// 用法：swift tools/make-icon.swift <输出 iconset 目录>
import AppKit

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "./AppIcon.iconset"
let canvas: CGFloat = 1024

let image = NSImage(size: NSSize(width: canvas, height: canvas))
image.lockFocus()

let full = NSRect(x: 0, y: 0, width: canvas, height: canvas)
let plate = NSBezierPath(roundedRect: full.insetBy(dx: 26, dy: 26), xRadius: 226, yRadius: 226)
let gradient = NSGradient(colors: [
    NSColor(srgbRed: 0.36, green: 0.60, blue: 1.00, alpha: 1),
    NSColor(srgbRed: 0.11, green: 0.33, blue: 0.84, alpha: 1)
])!
gradient.draw(in: plate, angle: -90)

if let symbol = NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: nil) {
    let config = NSImage.SymbolConfiguration(pointSize: 640, weight: .semibold)
        .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
    if let glyph = symbol.withSymbolConfiguration(config) {
        let s = glyph.size
        let scale = min(560 / max(s.width, 1), 560 / max(s.height, 1))
        let w = s.width * scale
        let h = s.height * scale
        glyph.draw(in: NSRect(x: (canvas - w) / 2, y: (canvas - h) / 2, width: w, height: h))
    }
}

image.unlockFocus()

func png(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

let variants: [(name: String, pixels: Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024)
]

for v in variants {
    try! png(pixels: v.pixels).write(to: URL(fileURLWithPath: outDir).appendingPathComponent(v.name))
}
print("iconset written: \(outDir)")
