import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
// Menu-bar app: no Dock icon. Info.plist sets LSUIElement too; this covers running the bare binary.
app.setActivationPolicy(.accessory)
app.run()
