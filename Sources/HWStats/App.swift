import AppKit

@main @MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = StatsStore()
    private var controller: NotchController?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        store.start()
        controller = NotchController(store: store)
        store.alerts.start()

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(screensDidSleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(screensDidWake), name: NSWorkspace.screensDidWakeNotification, object: nil)
    }

    @objc private func screensDidSleep() {
        controller?.close()
        store.stop()
    }

    @objc private func screensDidWake() {
        store.start()
    }
}
