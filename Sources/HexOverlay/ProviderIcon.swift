import AppKit
import SwiftUI

/// A provider's logo on its brand-colored tile. Providers without a bundled logo get a terminal glyph.
struct ProviderIcon: View {
    let id: String
    var size: CGFloat = 22

    var body: some View {
        let style = Self.style(for: id)
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(style.tile)
            .frame(width: size, height: size)
            .overlay {
                if let logo = Self.logo(id) {
                    Image(nsImage: logo).renderingMode(.template).resizable().scaledToFit()
                        .frame(width: size * 0.58, height: size * 0.58)
                } else {
                    Image(systemName: "terminal").font(.system(size: size * 0.5, weight: .semibold))
                }
            }
            .foregroundStyle(.white)
    }

    private static func style(for id: String) -> (logo: String?, tile: Color) {
        switch id {
        case "claude": ("claude", Color(red: 0.85, green: 0.47, blue: 0.34))
        case "codex": ("codex", Color(red: 0.17, green: 0.18, blue: 0.19))
        case "antigravity": ("agy", Color(red: 0.23, green: 0.44, blue: 0.85))
        case "grok": ("grok", .black)
        case "gemini": ("gemini", Color(red: 0.10, green: 0.45, blue: 0.91))
        case "copilot": ("copilot", Color(red: 0.14, green: 0.16, blue: 0.18))
        case "cursor": ("cursor", .black)
        default: (nil, Color(white: 0.28))
        }
    }

    private static var logos: [String: NSImage] = [:]

    /// The logo as a template image, for menus and tiles. The SVGs ship in the app's Resources.
    static func logo(_ id: String) -> NSImage? {
        guard let name = style(for: id).logo else { return nil }
        if let cached = logos[name] { return cached }
        guard let url = Bundle.main.url(forResource: name, withExtension: "svg"), let image = NSImage(contentsOf: url) else {
            return nil
        }
        image.isTemplate = true
        logos[name] = image
        return image
    }

    /// The logo sized for a menu item.
    static func menuImage(_ id: String) -> NSImage {
        let source = logo(id) ?? NSImage(systemSymbolName: "terminal", accessibilityDescription: nil) ?? NSImage()
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            source.draw(in: rect)
            return true
        }
        image.isTemplate = true
        return image
    }
}
