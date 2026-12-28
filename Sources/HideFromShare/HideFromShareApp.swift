import AppKit

@main
struct HideFromShareApp {
    @MainActor static func main() {
        let application = NSApplication.shared
        #if DEBUG
        if CommandLine.arguments.contains("--snapshots") {
            application.setActivationPolicy(.accessory)
            application.finishLaunching()
            PanelSnapshots.run()
            return
        }
        #endif
        application.setActivationPolicy(.regular)
        let controller = AppController(model: Model())
        application.delegate = controller
        withExtendedLifetime(controller) { application.run() }
    }
}
