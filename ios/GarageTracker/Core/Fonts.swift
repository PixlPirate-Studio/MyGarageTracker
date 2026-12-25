import CoreText
import SwiftUI
import UIKit

/// Sentient (Indian Type Foundry, from Fontshare) for titles, big numbers and
/// the setup questions. The font files aren't kept in git: the build Mac
/// downloads them into Resources/Fonts. If they're missing the app falls back
/// to Apple's built-in serif, so it always looks right.
enum AppFonts {
    /// PostScript names of the Sentient faces that loaded, by weight.
    nonisolated(unsafe) private static var faces: [String: String] = [:]
    nonisolated(unsafe) private static var registered = false

    /// Load the bundled font files. Safe to call more than once.
    static func register() {
        guard !registered else { return }
        registered = true
        let urls = ["otf", "ttf"].flatMap { Bundle.main.urls(forResourcesWithExtension: $0, subdirectory: nil) ?? [] }
            + ["otf", "ttf"].flatMap { Bundle.main.urls(forResourcesWithExtension: $0, subdirectory: "Fonts") ?? [] }
        for url in urls where url.lastPathComponent.lowercased().hasPrefix("sentient") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            guard let provider = CGDataProvider(url: url as CFURL), let font = CGFont(provider),
                  let name = font.postScriptName as String? else { continue }
            let lower = name.lowercased()
            if lower.contains("italic") { continue }
            if lower.hasSuffix("-bold") { faces["bold"] = name }
            else if lower.hasSuffix("-medium") { faces["medium"] = name }
            else if lower.hasSuffix("-regular") { faces["regular"] = name }
        }
    }

    static func name(for weight: Font.Weight) -> String? {
        register()
        switch weight {
        case .bold, .heavy, .black, .semibold: return faces["bold"] ?? faces["medium"]
        case .medium: return faces["medium"] ?? faces["regular"]
        default: return faces["regular"] ?? faces["medium"]
        }
    }

    static var available: Bool { name(for: .regular) != nil }
}

extension Font {
    /// Sentient at a size: regular, medium or bold.
    /// Titles and big numbers. Now San Francisco (bold) to match the app's look;
    /// the name stays so every title changes in one place.
    static func sentient(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .system(size: size, weight: weight == .regular ? .semibold : .bold)
    }
}
