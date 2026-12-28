import AppKit
import ScreenCaptureKit
import CoreMedia
import CoreVideo
import HideFromShareCore

struct FilteredFrame: @unchecked Sendable {
    let buffer: CVPixelBuffer
}

enum CaptureUpdate: Sendable {
    case frame(FilteredFrame)
    case blank
    case interrupted
}

enum CaptureProblem: Error {
    case missingDisplay
    case noPublicApps
}

/// No raw display stream is created. A fresh allow-list is installed at
/// creation, before even the first frame can be delivered.
final class Capture: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.garim.video", qos: .userInteractive)
    private let compositor = Compositor()
    private let policy: CapturePolicy
    private let style: Redaction
    private let displayBounds: CGRect
    private let onUpdate: @Sendable (CaptureUpdate) -> Void
    @MainActor private var stream: SCStream?
    private var timer: DispatchSourceTimer?
    private var latest: CVPixelBuffer?
    private var lastWindows = [WindowRegion]()
    private var lastSize = CGSize.zero
    private var lastRegions: [CGRect]?
    private var cancelled = false
    private var deliveryPending = false
    private var needsRefresh = false
    private let showCursor: Bool
    private static let backdrop = CGColor(srgbRed: 0.09, green: 0.105, blue: 0.14, alpha: 1)

    init(policy: CapturePolicy, style: Redaction, bounds: CGRect, showCursor: Bool,
         update: @escaping @Sendable (CaptureUpdate) -> Void) {
        self.policy = policy
        self.style = style
        self.displayBounds = bounds
        self.onUpdate = update
        self.showCursor = showCursor
    }

    @MainActor
    func start(display: CGDirectDisplayID, content: SCShareableContent) async throws {
        guard let source = content.displays.first(where: { $0.displayID == display }) else {
            throw CaptureProblem.missingDisplay
        }
        let allowed = content.applications.filter { policy.admits($0.processID, bundle: $0.bundleIdentifier) }
        // Never fall back to a display-wide filter when the list is empty.
        guard !allowed.isEmpty else { throw CaptureProblem.noPublicApps }
        let filter = SCContentFilter(display: source, including: allowed, exceptingWindows: [])
        filter.includeMenuBar = false
        let size = Geometry.resolution(for: displayBounds.size, scale: CGFloat(filter.pointPixelScale))
        guard size.width > 0 && size.height > 0 else { throw CaptureProblem.missingDisplay }
        let config = SCStreamConfiguration()
        config.streamName = AppBrand.name
        config.width = Int(size.width)
        config.height = Int(size.height)
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.sRGB
        config.backgroundColor = Self.backdrop
        config.shouldBeOpaque = true
        config.scalesToFit = true
        config.preservesAspectRatio = true
        config.showsCursor = showCursor
        config.capturesAudio = false
        config.queueDepth = 4
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        let newStream = SCStream(filter: filter, configuration: config, delegate: self)
        try newStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        stream = newStream
        // Keep start/stop and the non-Sendable SCStream on the main actor.
        // Only completion crosses back from ScreenCaptureKit's callback.
        try await withCheckedThrowingContinuation { (completion: CheckedContinuation<Void, Error>) in
            newStream.startCapture { error in
                if let error { completion.resume(throwing: error) }
                else { completion.resume() }
            }
        }
        if self.stream !== newStream {
            await withCheckedContinuation { completion in
                newStream.stopCapture { _ in completion.resume() }
            }
        }
    }

    // An excluded window can move while the captured apps are completely
    // still. Each fresh frame already samples window positions, so defer the
    // fallback poll until 40 ms after the most recent frame.
    private func scheduleIdlePoll() {
        let interval = DispatchTimeInterval.milliseconds(40)
        if let timer {
            timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(5))
        } else {
            let clock = DispatchSource.makeTimerSource(queue: queue)
            clock.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(5))
            clock.setEventHandler { [weak self] in self?.paint(newContent: false) }
            timer = clock
            clock.resume()
        }
    }

    @MainActor
    func stop() {
        let previous = stream
        stream = nil
        queue.async { [weak self] in
            self?.cancelled = true
            self?.timer?.cancel()
            self?.timer = nil
            self?.latest = nil
        }
        if let previous {
            try? previous.removeStreamOutput(self, type: .screen)
            previous.stopCapture { _ in }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onUpdate(.interrupted)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, !cancelled, sample.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int, let status = SCFrameStatus(rawValue: raw)
        else { return }
        switch status {
        case .complete:
            guard let buffer = sample.imageBuffer else { clearFrame(); return }
            latest = buffer
            paint(newContent: true)
        case .idle, .started: break
        case .stopped: clearFrame(); onUpdate(.interrupted)
        default: clearFrame()
        }
    }

    private func clearFrame() {
        timer?.cancel()
        timer = nil
        latest = nil
        lastWindows.removeAll()
        lastRegions = nil
        needsRefresh = false
        onUpdate(.blank)
    }

    private func paint(newContent: Bool) {
        guard !cancelled, let latest else { return }
        if deliveryPending {
            needsRefresh = needsRefresh || newContent
            return
        }
        autoreleasepool {
            let size = CGSize(width: CVPixelBufferGetWidth(latest), height: CVPixelBufferGetHeight(latest))
            let regions: [CGRect]
            if style == .omit || policy.hidden.isEmpty {
                regions = []
            } else {
                if newContent { scheduleIdlePoll() }
                guard let windows = Self.windowStack(for: policy) else {
                    lastRegions = nil
                    onUpdate(.blank)
                    return
                }
                // Compare the entire ordered stack, including opacity. Never
                // cache image pixels or reuse rectangles across policies.
                if windows == lastWindows, size == lastSize, let lastRegions {
                    regions = lastRegions
                } else {
                    regions = Geometry.regions(frontToBack: windows, policy: policy,
                                               display: displayBounds, pixels: size)
                    lastWindows = windows
                    lastSize = size
                }
            }
            guard newContent || lastRegions != regions else { return }
            guard let rendered = compositor.render(filtered: latest, regions: regions, style: style) else {
                lastRegions = nil
                onUpdate(.blank)
                return
            }
            lastRegions = regions
            deliveryPending = true
            onUpdate(.frame(FilteredFrame(buffer: rendered)))
            // Keep at most one frame queued for AppKit. Never build up an
            // unbounded backlog of old images when the UI thread stalls.
            DispatchQueue.main.async { [weak self] in
                self?.queue.async { [weak self] in
                    guard let self else { return }
                    self.deliveryPending = false
                    if self.needsRefresh {
                        self.needsRefresh = false
                        self.paint(newContent: true)
                    }
                }
            }
        }
    }

    static func windowStack(for policy: CapturePolicy) -> [WindowRegion]? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                     kCGNullWindowID) as? [[String: Any]] else { return nil }
        return list.compactMap { info in
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  policy.hidden.contains(pid) || policy.visible[pid] != nil,
                  let bounds = info[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  frame.width >= 2, frame.height >= 2 else { return nil }
            let alpha = (info[kCGWindowAlpha as String] as? Double) ?? 1
            guard alpha > 0 else { return nil }
            return WindowRegion(pid, frame, opaque: alpha >= 0.999)
        }
    }
}
