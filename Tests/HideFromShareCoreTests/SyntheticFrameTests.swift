import CoreGraphics
import CoreVideo
import XCTest
@testable import HideFromShareCore

/// Virtual display in global points. The allow-list is applied before pixels
/// reach Compositor, like the contract expected from the platform filter.
final class SyntheticFrameTests: XCTestCase {
    private let display = CGRect(x: -96, y: 100, width: 96, height: 48)
    private let red: UInt32 = 0xffff0000, green: UInt32 = 0xff00ff00, blue: UInt32 = 0xff0000ff
    private let secret = "ORG.DEMO.Secret"

    private func withPixels<T>(_ frame: CVPixelBuffer, _ operation: (UnsafeMutablePointer<UInt32>, Int) -> T) throws -> T {
        XCTAssertEqual(CVPixelBufferLockBaseAddress(frame, []), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(frame, []) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(frame))
        return operation(base.assumingMemoryBound(to: UInt32.self), CVPixelBufferGetBytesPerRow(frame) / 4)
    }

    private func render(_ style: Redaction, protected: Set<String>) throws -> [UInt32] {
        let layers: [(pid_t, String, CGRect, UInt32)] = [
            (61, "org.background", display, blue),
            (62, secret, CGRect(x: -72, y: 112, width: 48, height: 24), red),
            (63, "org.demo.secretary", CGRect(x: -54, y: 100, width: 12, height: 48), green)
        ]
        let rules = CapturePolicy(processes: layers.map { AppIdentity($0.0, $0.1) },
                                  protected: protected, ownPID: 999, ownBundle: "app.garim.mac")
        let info: [CFString: Any] = [kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]]
        var buffer: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(nil, 96, 48, kCVPixelFormatType_32BGRA, info as CFDictionary, &buffer),
                       kCVReturnSuccess)
        let source = try XCTUnwrap(buffer)
        try withPixels(source) { base, stride in
            for (pid, bundle, rect, color) in layers where rules.admits(pid, bundle: bundle) {
                for y in Int(rect.minY - display.minY)..<Int(rect.maxY - display.minY) {
                    for x in Int(rect.minX - display.minX)..<Int(rect.maxX - display.minX) {
                        base[y * stride + x] = color
                    }
                }
            }
        }
        let stack = layers.reversed().map { WindowRegion($0.0, $0.2) }
        let masks = Geometry.regions(frontToBack: stack, policy: rules, display: display, pixels: display.size)
        let rendered = try XCTUnwrap(Compositor().render(filtered: source, regions: masks, style: style))
        return try withPixels(rendered) { base, stride in
            (0..<48).flatMap { y in Array(UnsafeBufferPointer(start: base.advanced(by: y * stride), count: 96)) }
        }
    }

    func testTheSameAppIsRedactedOnlyOnTheChosenOutput() throws {
        let unmasked = try render(.omit, protected: [])
        let targets: [Destination] = [.window, .external(2)]
        for scope in SharingScope.allCases {
            var rules = SharingRules(selected: [secret, "org.other.app"])
            rules.set(scope, for: secret)
            let feeds = rules.feeds(for: .both(2))
            for target in targets {
                let feed = try XCTUnwrap(feeds.first { $0.destinations.contains(target) })
                let hidden = target == .window ? scope != .hdmi : scope != .screenSharing
                for style in Redaction.allCases {
                    let pixels = try render(style, protected: feed.protected)
                    if hidden {
                        XCTAssertFalse(pixels.contains(red))
                        XCTAssertNotEqual(pixels, unmasked)
                    } else {
                        XCTAssertEqual(pixels, unmasked)
                    }
                    XCTAssertEqual(pixels.filter { $0 == green }.count, 576)
                }
            }
        }
    }

    func testProtectedPixelsAbsentInAllModesAndPublicForegroundUnchanged() throws {
        let control = try render(.omit, protected: [])
        XCTAssertEqual(control.filter { $0 == red }.count, 864)
        for style in Redaction.allCases {
            let frame = try render(style, protected: ["org.demo.secret"])
            let redCount = frame.filter { (($0 >> 16) & 0xff) > 180 }.count
            XCTAssertEqual(redCount, 0, style.rawValue)
            XCTAssertEqual(frame.filter { $0 == green }.count, 576, style.rawValue)
            XCTAssertEqual(frame[24 * 96 + 45], green)
            XCTAssertEqual(frame[0], blue)
            let sample = frame[24 * 96 + 30]
            switch style {
            case .black: XCTAssertEqual(sample, 0xff000000)
            case .omit: XCTAssertEqual(sample, blue)
            case .frost: XCTAssertTrue((10...145).contains(sample & 0xff))
            }
            print("synthetic", style.rawValue, "red", redCount, "center BGRA word", String(sample, radix: 16))
        }
    }
}
