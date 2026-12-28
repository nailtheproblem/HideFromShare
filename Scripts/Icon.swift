import AppKit

@main
struct Icon {
    static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for base in [16, 32, 128, 256, 512] {
            for scale in 1...2 {
                let size = base * scale
                let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
                Brand.artwork(size: CGFloat(size), inset: true).draw(at: .zero, from: .zero, operation: .copy, fraction: 1)
                NSGraphicsContext.restoreGraphicsState()
                let file = "icon_\(base)x\(base)" + (scale > 1 ? "@2x" : "") + ".png"
                try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(file))
            }
        }
    }
}
