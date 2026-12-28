import CoreImage
import CoreVideo
import Foundation

/// All inputs already have private applications removed by WindowServer.
/// Even the frost effect samples only the background behind a private app.
public final class Compositor {
    private lazy var context = CIContext(options: [.cacheIntermediates: false,
                                                    .workingColorSpace: NSNull()])
    private var pool: CVPixelBufferPool?
    private var poolSize = CGSize.zero
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    public init() {}

    public func render(filtered source: CVPixelBuffer, regions: [CGRect], style: Redaction) -> CVPixelBuffer? {
        guard !regions.isEmpty && style != .omit else { return source }
        let image = CIImage(cvPixelBuffer: source, options: [.colorSpace: colorSpace])
        let extent = image.extent
        guard let destination = allocate(extent.size) else { return nil }
        let fill: CIImage
        if style == .black {
            fill = CIImage(color: .black)
        } else {
            // Blur the already-sanitized image at reduced resolution.
            let backdrop = image.clampedToExtent()
                .transformed(by: CGAffineTransform(scaleX: 0.25, y: 0.25))
                .applyingGaussianBlur(sigma: 6)
                .transformed(by: CGAffineTransform(scaleX: 4, y: 4))
            fill = CIImage(color: CIColor(red: 0.005, green: 0.01, blue: 0.03, alpha: 0.82))
                .composited(over: backdrop)
        }
        var output = image
        for region in regions {
            let rect = extent.intersection(region.integral)
            if !rect.isEmpty { output = fill.cropped(to: rect).composited(over: output) }
        }
        context.render(output, to: destination, bounds: extent, colorSpace: colorSpace)
        return destination
    }

    private func allocate(_ size: CGSize) -> CVPixelBuffer? {
        if pool == nil || poolSize != size {
            let format: [CFString: Any] = [
                kCVPixelBufferWidthKey: Int(size.width),
                kCVPixelBufferHeightKey: Int(size.height),
                kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
                kCVPixelBufferMetalCompatibilityKey: true,
                kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]
            ]
            pool = nil
            guard CVPixelBufferPoolCreate(nil, nil, format as CFDictionary, &pool) == kCVReturnSuccess
            else { return nil }
            poolSize = size
        }
        guard let pool else { return nil }
        var buffer: CVPixelBuffer?
        let limits = [kCVPixelBufferPoolAllocationThresholdKey: 5] as CFDictionary
        guard CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, limits, &buffer) == kCVReturnSuccess
        else { return nil }
        return buffer
    }
}
