// Draws the app icon. Run `swift scripts/make-icon.swift`, then commit Resources/AppIcon.icns.
import AppKit

let folder = FileManager.default.temporaryDirectory.appending(path: "Snugbar-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func colour(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> NSColor {
    NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
}

/// Drawn on a 1024 point canvas. macOS icons leave a margin of 100 points on every side.
func draw() {
    colour(0.125, 0.137, 0.153).setFill()
    let base = NSRect(x: 100, y: 100, width: 824, height: 824)
    NSBezierPath(roundedRect: base, xRadius: 185, yRadius: 185).fill()
    let size: CGFloat = 190
    let gap: CGFloat = 32
    let start = (1024 - 3 * size - 2 * gap) / 2
    for row in 0..<3 {
        for column in 0..<3 {
            let isChosen = row == 1 && column == 1
            (isChosen ? colour(0.835, 0.949, 0.290) : colour(0.322, 0.349, 0.380)).setFill()
            let zone = NSRect(
                x: start + CGFloat(column) * (size + gap), y: start + CGFloat(row) * (size + gap),
                width: size, height: size)
            NSBezierPath(roundedRect: zone, xRadius: 48, yRadius: 48).fill()
        }
    }
}

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        guard
            let image = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0),
            let context = NSGraphicsContext(bitmapImageRep: image)
        else { fatalError("Could not create a \(pixels) pixel image") }
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        draw()
        context.flushGraphics()
        guard let png = image.representation(using: .png, properties: [:]) else { fatalError("No PNG data") }
        let suffix = scale == 1 ? "" : "@2x"
        try png.write(to: folder.appending(path: "icon_\(points)x\(points)\(suffix).png"))
    }
}

let tool = Process()
tool.executableURL = URL(filePath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", folder.path, "-o", "Resources/AppIcon.icns"]
try tool.run()
tool.waitUntilExit()
try FileManager.default.removeItem(at: folder)
exit(tool.terminationStatus)
