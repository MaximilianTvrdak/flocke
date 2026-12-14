import SwiftUI

@main
struct FlockeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage("showMenuBarIcon") private var showIcon = false

    var body: some Scene {
        MenuBarExtra("Flocke", systemImage: "snowflake", isInserted: $showIcon) {
            MenuView()
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var overlays: OverlayManager?
    private var hotKey: HotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        overlays = OverlayManager()
        AXScanner.shared.start()
        hotKey = HotKey { SettingsPanelController.shared.toggle() }

        // Erster Start: Einstellungen zeigen, weil es standardmäßig kein Menüleisten-Symbol gibt
        if !UserDefaults.standard.bool(forKey: "welcomeShown") {
            UserDefaults.standard.set(true, forKey: "welcomeShown")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { SettingsPanelController.shared.show() }
        }
    }

    /// Ohne Menüleisten-Symbol: Flocke erneut öffnen (Finder/Spotlight) zeigt die Einstellungen.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsPanelController.shared.toggle()
        return false
    }
}
