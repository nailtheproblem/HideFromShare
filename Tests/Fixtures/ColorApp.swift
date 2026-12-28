import AppKit

@main
enum Fixture {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let secret = Bundle.main.bundleIdentifier == "app.garim.probe.secret"
        let top = NSScreen.screens[0].frame.maxY
        let frame = secret ? CGRect(x: 180, y: top - 265, width: 120, height: 100)
                           : CGRect(x: 100, y: top - 330, width: 460, height: 210)
        let view = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        view.level = secret ? .floating : .normal
        view.isOpaque = true
        view.hasShadow = false
        view.ignoresMouseEvents = true
        view.title = secret ? "Private test" : "Public test"
        view.backgroundColor = secret ? NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
                                      : NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
        view.orderFrontRegardless()
        FileHandle.standardInput.readabilityHandler = { handle in
            let bytes = handle.availableData
            DispatchQueue.main.async {
                if bytes.isEmpty { app.terminate(nil) }
                if let command = bytes.first {
                    if command == 113 { app.terminate(nil) }
                    if command == 109 { view.setFrameOrigin(NSPoint(x: 360, y: top - 265)) }
                    if command == 114 { view.setFrameOrigin(NSPoint(x: 180, y: top - 265)) }
                }
            }
        }
        Timer.scheduledTimer(withTimeInterval: 30, repeats: false) { _ in exit(2) }
        withExtendedLifetime(view) { app.run() }
    }
}
