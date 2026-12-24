import AppKit

@main
enum HoldPadApp {
    @MainActor
    static func main() {
        let controller = AppController()
        let app = NSApplication.shared
        app.delegate = controller
        app.setActivationPolicy(.accessory)
        // The app only holds its delegate weakly, so keep it alive here.
        withExtendedLifetime(controller) { app.run() }
    }
}
