import AppKit
import SwiftUI

extension Color {
    // Input and output stay distinct for color-blind readers in every appearance.
    static let powerIn = Color(light: 0x257DE0, dark: 0x338CED, lightContrast: 0x0A5BB8, darkContrast: 0x6BB0FF)
    static let powerOut = Color(light: 0xF47230, dark: 0xE76624, lightContrast: 0xB84300, darkContrast: 0xFF9A66)
    /// System red is too light for small text on white, this one gives 5.4:1.
    static let warningText = Color(light: 0xD70015, dark: 0xFF6961, lightContrast: 0xB00012, darkContrast: 0xFF8F89)

    private init(light: Int, dark: Int, lightContrast: Int, darkContrast: Int) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let names: [NSAppearance.Name] = [
                .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
            ]
            return switch appearance.bestMatch(from: names) {
            case .darkAqua: NSColor(rgb: dark)
            case .accessibilityHighContrastAqua: NSColor(rgb: lightContrast)
            case .accessibilityHighContrastDarkAqua: NSColor(rgb: darkContrast)
            default: NSColor(rgb: light)
            }
        })
    }
}

extension NSColor {
    fileprivate convenience init(rgb: Int) {
        let channel = { (shift: Int) in CGFloat(rgb >> shift & 0xFF) / 255 }
        self.init(srgbRed: channel(16), green: channel(8), blue: channel(0), alpha: 1)
    }
}
