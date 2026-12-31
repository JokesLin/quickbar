import AppKit
import CoreGraphics
import Foundation

func drawAppIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus()
        return image
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    let s = size / 1024.0
    ctx.scaleBy(x: s, y: s)

    // 1. macOS 标准图标主体尺寸与外投影 (824x824 居中)
    let iconRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let cornerRadius: CGFloat = 186
    let iconPath = NSBezierPath(roundedRect: iconRect, xRadius: cornerRadius, yRadius: cornerRadius)

    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -22),
        blur: 44,
        color: NSColor(calibratedWhite: 0, alpha: 0.32).cgColor
    )
    NSColor(calibratedRed: 0.14, green: 0.24, blue: 0.56, alpha: 1.0).setFill()
    iconPath.fill()
    ctx.restoreGState()

    // 2. 裁剪到图标圆角区域，绘制深海蓝靛到紫罗兰渐变
    ctx.saveGState()
    iconPath.addClip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        NSColor(calibratedRed: 0.09, green: 0.22, blue: 0.52, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.20, green: 0.35, blue: 0.82, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.43, green: 0.27, blue: 0.86, alpha: 1.0).cgColor,
    ] as CFArray
    if let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.52, 1.0]) {
        ctx.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: 120, y: 920),
            end: CGPoint(x: 910, y: 100),
            options: []
        )
    }

    // 顶部微光氛围斑（让图标有通透的玻璃光泽）
    let glowColors = [
        NSColor(calibratedRed: 0.45, green: 0.82, blue: 1.0, alpha: 0.36).cgColor,
        NSColor(calibratedRed: 0.45, green: 0.82, blue: 1.0, alpha: 0.0).cgColor,
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            glow,
            startCenter: CGPoint(x: 320, y: 840),
            startRadius: 0,
            endCenter: CGPoint(x: 320, y: 840),
            endRadius: 520,
            options: [.drawsAfterEndLocation]
        )
    }

    // 右下暖紫氛围光
    let glow2Colors = [
        NSColor(calibratedRed: 0.82, green: 0.42, blue: 1.0, alpha: 0.28).cgColor,
        NSColor(calibratedRed: 0.82, green: 0.42, blue: 1.0, alpha: 0.0).cgColor,
    ] as CFArray
    if let glow2 = CGGradient(colorsSpace: colorSpace, colors: glow2Colors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            glow2,
            startCenter: CGPoint(x: 780, y: 210),
            startRadius: 0,
            endCenter: CGPoint(x: 780, y: 210),
            endRadius: 420,
            options: [.drawsAfterEndLocation]
        )
    }

    // 3. 下半部分：模拟“划选文字”区域（3 条优雅文本线 + 高亮选区 + 光标）
    // 第一行文本条
    NSColor(calibratedWhite: 1.0, alpha: 0.22).setFill()
    NSBezierPath(roundedRect: CGRect(x: 218, y: 376, width: 420, height: 32), xRadius: 16, yRadius: 16).fill()

    // 第二行：被高亮划选的文字块
    let selBg = CGRect(x: 204, y: 286, width: 576, height: 64)
    NSColor(calibratedRed: 0.46, green: 0.82, blue: 1.0, alpha: 0.30).setFill()
    NSBezierPath(roundedRect: selBg, xRadius: 18, yRadius: 18).fill()
    NSColor(calibratedRed: 0.65, green: 0.90, blue: 1.0, alpha: 0.50).setStroke()
    let selBorder = NSBezierPath(roundedRect: selBg, xRadius: 18, yRadius: 18)
    selBorder.lineWidth = 3.5
    selBorder.stroke()

    // 高亮选区内的文本条
    NSColor(calibratedWhite: 1.0, alpha: 0.90).setFill()
    NSBezierPath(roundedRect: CGRect(x: 224, y: 302, width: 520, height: 32), xRadius: 16, yRadius: 16).fill()

    // 选区右侧的光标竖线
    NSColor(calibratedRed: 0.58, green: 0.92, blue: 1.0, alpha: 1.0).setFill()
    NSBezierPath(roundedRect: CGRect(x: 766, y: 274, width: 12, height: 88), xRadius: 6, yRadius: 6).fill()

    // 第三行较短文本条
    NSColor(calibratedWhite: 1.0, alpha: 0.18).setFill()
    NSBezierPath(roundedRect: CGRect(x: 218, y: 218, width: 310, height: 30), xRadius: 15, yRadius: 15).fill()

    // 4. 上半部分：悬浮毛玻璃胶囊工具条（核心辨识元素）
    let pillRect = CGRect(x: 186, y: 492, width: 652, height: 226)
    let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 72, yRadius: 72)

    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -20),
        blur: 42,
        color: NSColor(calibratedRed: 0.04, green: 0.08, blue: 0.28, alpha: 0.45).cgColor
    )
    NSColor(calibratedWhite: 1.0, alpha: 0.96).setFill()
    pillPath.fill()
    ctx.restoreGState()

    // 胶囊内部柔和渐变光泽
    ctx.saveGState()
    pillPath.addClip()
    let pillColors = [
        NSColor(calibratedWhite: 1.0, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.93, green: 0.95, blue: 1.0, alpha: 0.98).cgColor,
    ] as CFArray
    if let pillGrad = CGGradient(colorsSpace: colorSpace, colors: pillColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            pillGrad,
            start: CGPoint(x: 512, y: 718),
            end: CGPoint(x: 512, y: 492),
            options: []
        )
    }
    ctx.restoreGState()

    // 胶囊内 3 个精致功能徽章：翻译(蓝) · 总结星芒(紫) · 解释灯泡(琥珀橙)
    func drawBadge(centerX: CGFloat, centerY: CGFloat, bg: NSColor, symbol: String, symbolColor: NSColor, pointSize: CGFloat) {
        let r: CGFloat = 68
        let rect = CGRect(x: centerX - r, y: centerY - r, width: r * 2, height: r * 2)
        bg.setFill()
        NSBezierPath(roundedRect: rect, xRadius: 42, yRadius: 42).fill()

        let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
            .applying(.init(paletteColors: [symbolColor]))
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
            let iw = img.size.width
            let ih = img.size.height
            let targetMax: CGFloat = 76
            let scale = min(targetMax / max(iw, 1), targetMax / max(ih, 1))
            let dw = iw * scale
            let dh = ih * scale
            img.draw(
                in: CGRect(x: centerX - dw / 2, y: centerY - dh / 2, width: dw, height: dh),
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0
            )
        }
    }

    drawBadge(
        centerX: 320,
        centerY: 605,
        bg: NSColor(calibratedRed: 0.16, green: 0.45, blue: 0.98, alpha: 0.14),
        symbol: "translate",
        symbolColor: NSColor(calibratedRed: 0.12, green: 0.39, blue: 0.92, alpha: 1.0),
        pointSize: 64
    )
    drawBadge(
        centerX: 512,
        centerY: 605,
        bg: NSColor(calibratedRed: 0.48, green: 0.28, blue: 0.92, alpha: 0.15),
        symbol: "sparkles",
        symbolColor: NSColor(calibratedRed: 0.46, green: 0.24, blue: 0.90, alpha: 1.0),
        pointSize: 64
    )
    drawBadge(
        centerX: 704,
        centerY: 605,
        bg: NSColor(calibratedRed: 0.95, green: 0.56, blue: 0.12, alpha: 0.16),
        symbol: "lightbulb.fill",
        symbolColor: NSColor(calibratedRed: 0.90, green: 0.48, blue: 0.06, alpha: 1.0),
        pointSize: 62
    )

    // 图标边缘极细高光内描边（苹果 Big Sur/Sequoia 质感点睛）
    let innerEdge = NSBezierPath(roundedRect: iconRect.insetBy(dx: 2, dy: 2), xRadius: cornerRadius - 2, yRadius: cornerRadius - 2)
    NSColor(calibratedWhite: 1.0, alpha: 0.22).setStroke()
    innerEdge.lineWidth = 4
    innerEdge.stroke()

    ctx.restoreGState()

    image.unlockFocus()
    return image
}

func savePNG(_ image: NSImage, to url: URL, pixelSize: Int) throws {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw NSError(domain: "IconGen", code: 1)
    }
    rep.size = NSSize(width: pixelSize, height: pixelSize)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    image.draw(in: NSRect(x: 0, y: 0, width: pixelSize, height: pixelSize), from: .zero, operation: .copy, fraction: 1.0)
    NSGraphicsContext.restoreGraphicsState()
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 2)
    }
    try data.write(to: url)
}

let args = Array(CommandLine.arguments.dropFirst())
let outDir = args.first ?? "."
let iconsetURL = URL(fileURLWithPath: outDir).appendingPathComponent("AppIcon.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let master = drawAppIcon(size: 1024)
let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (name, px) in specs {
    try savePNG(master, to: iconsetURL.appendingPathComponent(name), pixelSize: px)
}
try savePNG(master, to: URL(fileURLWithPath: outDir).appendingPathComponent("AppIcon.png"), pixelSize: 1024)
print("Generated iconset and AppIcon.png in \(outDir)")
