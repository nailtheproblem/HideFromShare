#if DEBUG
import AppKit
import HideFromShareCore
import SwiftUI

/// Render only our own view hierarchy using a fixed catalog and display.
@MainActor
enum PanelSnapshots {
    private final class PreviewWindow: NSWindow {
        override var backingScaleFactor: CGFloat { 2 }
    }

    static func run() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".build/shots")
        let suite = "app.hidefromshare.snapshots." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let stages = ["start", "selected", "running", "blackout", "permission", "dark", "search", "external",
                      "all", "all-dark", "wide", "minimum", "wide-all", "sharing", "sharing-dark", "sharing-all",
                      "sharing-multiple"]
        let comprehensive = CommandLine.arguments.contains("--all-stages")
        for language in AppLanguage.supported {
            let folder = root.appendingPathComponent(language.rawValue)
            try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defaults.set(language.rawValue, forKey: "interfaceLanguage")
            for stage in comprehensive ? stages : ["selected", "all", "dark", "all-dark", "running", "permission", "sharing", "sharing-dark"] {
                autoreleasepool {
                    let model = Model(defaults: defaults, runningApplications: { [] }, scanApps: { [] })
                    model.configureSnapshot(stage)
                    let window = PreviewWindow(contentRect: CGRect(origin: .zero, size: Panel.initialSize),
                                               styleMask: .standardAppWindow, backing: .buffered, defer: false)
                    AppController.configureControlsWindow(window, content: Panel(model: model).environment(\.displayScale, 2))
                    window.appearance = NSAppearance(named: stage.hasSuffix("dark") ? .darkAqua : .aqua)
                    if stage.hasPrefix("wide") { window.setContentSize(CGSize(width: 880, height: 530)) }
                    if stage == "minimum" { window.setContentSize(Panel.minimumSize) }
                    window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
                    window.orderBack(nil)
                    let view = window.contentView!.superview!
                    let file = folder.appendingPathComponent(stage + ".png")
                    try! render(view).write(to: file)
                    window.orderOut(nil)
                }
            }
            print("Rendered", language.rawValue)
        }
    }

    private static func render(_ view: NSView) -> Data {
        func useRetinaScale(_ layer: CALayer) {
            layer.contentsScale = 2
            if layer.delegate != nil && layer.contents == nil { layer.setNeedsDisplay() }
            layer.sublayers?.forEach(useRetinaScale)
        }
        if let layer = view.layer { useRetinaScale(layer) }
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        view.layoutSubtreeIfNeeded()
        if let layer = view.layer { useRetinaScale(layer) }
        view.displayIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2),
                                       pixelsHigh: Int(view.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                                       hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                       bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap.representation(using: .png, properties: [:])!
    }
}
#endif
