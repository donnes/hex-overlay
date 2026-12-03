import AppKit
import HexpertCore

ConfigFile.moveHexOverlayData()

if CommandLine.arguments.dropFirst().first == "mcp" {
    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    let server = SettingsMCP(store: ConfigFile.store, version: version)
    Task {
        await server.run()
        exit(0)
    }
    dispatchMain()
}

// A menu bar app: no Dock icon and no SwiftUI app lifecycle. SwiftUI only draws the panel's content.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
