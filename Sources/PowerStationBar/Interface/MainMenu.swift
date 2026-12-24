import AppKit
import StationUI

/// A menu bar app never shows this menu, but its keyboard shortcuts work: without it Command-V would do nothing.
@MainActor
func makeMainMenu(_ text: Localization) -> NSMenu {
    let app = NSMenu(title: AppInfo.name)
    app.addItem(withTitle: text(.closeWindow), action: #selector(NSWindow.performClose), keyEquivalent: "w")
    app.addItem(withTitle: text(.quit, AppInfo.name), action: #selector(NSApplication.terminate), keyEquivalent: "q")

    let edit = NSMenu(title: text(.editMenu))
    edit.addItem(withTitle: text(.cut), action: #selector(NSText.cut), keyEquivalent: "x")
    edit.addItem(withTitle: text(.copy), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: text(.paste), action: #selector(NSText.paste), keyEquivalent: "v")
    edit.addItem(withTitle: text(.selectAll), action: #selector(NSText.selectAll), keyEquivalent: "a")

    let main = NSMenu()
    for menu in [app, edit] {
        let item = NSMenuItem()
        item.submenu = menu
        main.addItem(item)
    }
    return main
}
