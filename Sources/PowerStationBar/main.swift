import AppKit

let app = NSApplication.shared
// `--demo` shows a made-up station and uses neither Bluetooth, nor the Keychain, nor saved settings.
let delegate = AppDelegate(services: CommandLine.arguments.contains("--demo") ? .demo() : .real())
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
