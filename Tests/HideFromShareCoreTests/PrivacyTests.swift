import XCTest
import CoreGraphics
import CoreVideo
@testable import HideFromShareCore

final class PrivacyTests: XCTestCase {
    private let policy = CapturePolicy(processes: [
        AppIdentity(1, "org.public"), AppIdentity(2, "org.private"), AppIdentity(3, "org.private.helper"),
        AppIdentity(4, "org.accessory", regular: false), AppIdentity(5, "app.garim.mac"),
        AppIdentity(6, ""), AppIdentity(7, "com.apple.notificationcenterui"),
        AppIdentity(8, "org.privately"), AppIdentity(9, "app.garim.mac"),
        AppIdentity(10, "org.private", regular: false)
    ], protected: ["org.private"], ownPID: 5, ownBundle: "app.garim.mac")

    func testStreamAcceptsOnlyKnownPublicIdentities() {
        XCTAssertEqual(policy.visible, [1: "org.public", 8: "org.privately"])
        XCTAssertEqual(policy.hidden, [2, 3, 10])
        XCTAssertTrue(policy.admits(1, bundle: "org.public"))
        XCTAssertFalse(policy.admits(1, bundle: "org.private"))
        XCTAssertFalse(policy.admits(2, bundle: "org.public"))
        XCTAssertFalse(policy.admits(99, bundle: "org.public"))
        XCTAssertFalse(policy.admits(4, bundle: "org.accessory"))
        XCTAssertFalse(policy.admits(6, bundle: ""))
        XCTAssertFalse(policy.admits(7, bundle: "com.apple.notificationcenterui"))
    }

    func testCannotReuseQueuedFramesAfterStopOrRevision() {
        var gate = FrameGate()
        let first = gate.open()
        XCTAssertTrue(gate.accepts(first))
        let replacement = gate.open()
        XCTAssertFalse(gate.accepts(first))
        XCTAssertTrue(gate.accepts(replacement))
        gate.close()
        XCTAssertFalse(gate.accepts(replacement))
        let resumed = gate.open()
        XCTAssertFalse(gate.accepts(replacement))
        XCTAssertTrue(gate.accepts(resumed))
    }

    func testDestinationsRequireIndependentConnectedScreens() {
        let displays: Set<CGDirectDisplayID> = [1, 2]
        XCTAssertTrue(Destination.window.canPresent(from: 1, connected: [1], mirrored: false))
        XCTAssertTrue(Destination.external(2).canPresent(from: 1, connected: displays, mirrored: false))
        XCTAssertFalse(Destination.external(1).canPresent(from: 1, connected: displays, mirrored: false))
        XCTAssertFalse(Destination.external(2).canPresent(from: 1, connected: displays, mirrored: true))
        XCTAssertFalse(Destination.external(2).canPresent(from: 1, connected: [1], mirrored: false))
        XCTAssertFalse(Destination.external(2).canPresent(from: 1, connected: [2], mirrored: false))
        XCTAssertFalse(Destination.window.canPresent(from: 1, connected: displays, mirrored: true))
    }

    func testWindowCoordinatesOnDisplayLeftAndAboveMain() {
        let display = CGRect(x: -1440, y: -180, width: 1440, height: 900)
        let windows = [WindowRegion(2, CGRect(x: -1500, y: -90, width: 300, height: 100)),
                       WindowRegion(3, CGRect(x: 3, y: 5, width: 100, height: 100))]
        let r = Geometry.regions(frontToBack: windows, policy: policy, display: display,
                                 pixels: CGSize(width: 2880, height: 1800))
        XCTAssertEqual(r, [CGRect(x: 0, y: 1420, width: 480, height: 200)])
    }

    func testPrivateWindowBehindPublicWindowPreservesForeground() {
        let screen = CGRect(x: 0, y: 0, width: 100, height: 100)
        let front = WindowRegion(1, CGRect(x: 20, y: 25, width: 25, height: 50))
        let privateWindow = WindowRegion(2, screen)
        let masks = Geometry.regions(frontToBack: [front, privateWindow], policy: policy,
                                     display: screen, pixels: screen.size)
        XCTAssertEqual(masks.reduce(CGFloat.zero) { $0 + $1.width * $1.height }, 8750)
        XCTAssertFalse(masks.contains { $0.contains(CGPoint(x: 30, y: 50)) })
        XCTAssertEqual(Geometry.regions(frontToBack: [privateWindow, front], policy: policy, display: screen,
                                        pixels: screen.size), [screen])
    }

    func testUnknownAndTransparentWindowsDoNotCutHoles() {
        let screen = CGRect(x: 0, y: 0, width: 100, height: 100)
        let stack = [WindowRegion(1, screen, opaque: false), WindowRegion(77, screen), WindowRegion(2, screen)]
        XCTAssertEqual(Geometry.regions(frontToBack: stack, policy: policy, display: screen,
                                        pixels: screen.size), [screen])
    }

    func testContainedAndOffScreenWindowsHaveNoMasks() {
        let screen = CGRect(x: 0, y: 0, width: 100, height: 100)
        let windows = [WindowRegion(1, screen), WindowRegion(2, screen.insetBy(dx: 5, dy: 5)),
                       WindowRegion(2, screen.offsetBy(dx: -300, dy: 0)), WindowRegion(2, .null)]
        XCTAssertEqual(Geometry.regions(frontToBack: windows, policy: policy, display: screen, pixels: screen.size), [])
    }

    func testFractionalRegionsAreRoundedOutward() {
        let screen = CGRect(x: 0, y: 0, width: 200, height: 100)
        let rect = CGRect(x: 10.3, y: 23.1, width: 36.5, height: 51.4)
        let masks = Geometry.regions(frontToBack: [WindowRegion(2, rect)], policy: policy,
                                     display: screen, pixels: screen.size)
        XCTAssertEqual(masks, [CGRect(x: 10, y: 25, width: 37, height: 52)])
    }

    func testFragmentedWindowStackRemainsBounded() {
        let screen = CGRect(x: 0, y: 0, width: 200, height: 200)
        var windows = [WindowRegion]()
        for x in stride(from: 1, to: 170, by: 2) {
            windows.append(WindowRegion(1, CGRect(x: x, y: 0, width: 1, height: 180)))
        }
        windows.append(WindowRegion(2, screen))
        XCTAssertEqual(Geometry.regions(frontToBack: windows, policy: policy,
                                        display: screen, pixels: screen.size), [screen])
    }

    func testInvalidDimensionsCannotReachTheCaptureConfiguration() {
        let valid = CGSize(width: 1920, height: 1080)
        for scalar: CGFloat in [0, -1, .infinity, .nan] {
            XCTAssertEqual(Geometry.resolution(for: valid, scale: scalar), .zero)
            XCTAssertEqual(Geometry.resolution(for: CGSize(width: scalar, height: 1080), scale: 2), .zero)
            let screen = CGRect(origin: .zero, size: valid)
            let masks = Geometry.regions(frontToBack: [WindowRegion(2, screen)], policy: policy,
                                         display: screen, pixels: CGSize(width: 1920, height: scalar))
            XCTAssertTrue(masks.isEmpty)
        }
    }

    func testResolutionKeepsAspectWithEvenPixels() {
        for size in [CGSize(width: 1800, height: 1169), CGSize(width: 3840, height: 2160),
                     CGSize(width: 900, height: 1600), CGSize(width: 1024, height: 768)] {
            let output = Geometry.resolution(for: size, scale: 2)
            XCTAssertGreaterThan(output.height, 0)
            XCTAssertLessThanOrEqual(max(output.width, output.height), 2560)
            XCTAssertEqual(output.width / output.height, size.width / size.height, accuracy: 0.002)
            XCTAssertEqual(Int(output.width) % 2, 0)
            XCTAssertEqual(Int(output.height) % 2, 0)
        }
    }
}

final class CompositorTests: XCTestCase {
    private func makeWhite() throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let info: [CFString: Any] = [kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]]
        XCTAssertEqual(CVPixelBufferCreate(nil, 160, 90, kCVPixelFormatType_32BGRA, info as CFDictionary, &buffer), kCVReturnSuccess)
        let frame = try XCTUnwrap(buffer)
        CVPixelBufferLockBaseAddress(frame, [])
        memset(CVPixelBufferGetBaseAddress(frame), 255, CVPixelBufferGetBytesPerRow(frame) * 90)
        CVPixelBufferUnlockBaseAddress(frame, [])
        return frame
    }

    private func pixel(_ buffer: CVPixelBuffer, x: Int, y: Int) -> [UInt8] {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let bytes = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
        let start = bytes.advanced(by: y * CVPixelBufferGetBytesPerRow(buffer) + x * 4)
        return (0..<4).map { start[$0] }
    }

    func testOpaqueMaskAndVerticalOrientation() throws {
        let renderer = Compositor(), source = try makeWhite()
        let black = try XCTUnwrap(renderer.render(filtered: source,
            regions: [CGRect(x: 15, y: 60, width: 40, height: 20)], style: .black))
        XCTAssertEqual(pixel(black, x: 25, y: 20), [0, 0, 0, 255])
        XCTAssertEqual(pixel(black, x: 25, y: 70), [255, 255, 255, 255])
        XCTAssertEqual(pixel(black, x: 55, y: 20), [255, 255, 255, 255])
        XCTAssertEqual(pixel(source, x: 25, y: 20), [255, 255, 255, 255])
    }

    func testFrostDarkensOnlyProtectedArea() throws {
        let renderer = Compositor(), source = try makeWhite()
        let frost = try XCTUnwrap(renderer.render(filtered: source,
            regions: [CGRect(x: 0, y: 0, width: 80, height: 90)], style: .frost))
        let value = pixel(frost, x: 50, y: 30)
        XCTAssertTrue((10...145).contains(Int(value[0])))
        XCTAssertEqual(value[3], 255)
        XCTAssertEqual(pixel(frost, x: 100, y: 30), [255, 255, 255, 255])
    }

    func testOmitAndEmptyCanPassThroughOnlyFilteredSource() throws {
        let renderer = Compositor(), source = try makeWhite()
        XCTAssertTrue(renderer.render(filtered: source, regions: [], style: .black) === source)
        XCTAssertTrue(renderer.render(filtered: source, regions: [.infinite], style: .omit) === source)
    }
}
