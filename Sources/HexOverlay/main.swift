import AppKit

// A menu bar app: no Dock icon and no SwiftUI app lifecycle. SwiftUI only draws the panel's content.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
