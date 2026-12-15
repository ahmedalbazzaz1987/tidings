import Foundation
import SwiftUI
import AppKit

/// User preferences (non-secret) plus the account list, templates and folder cache.
final class Preferences: ObservableObject {
    static let shared = Preferences()

    @AppStorage("loadRemoteImages") var loadRemoteImages = false
    @AppStorage("blockTrackers") var blockTrackers = true
    @AppStorage("notificationsEnabled") var notificationsEnabled = true
    @AppStorage("markReadOnOpen") var markReadOnOpen = true
    @AppStorage("showPreviewLines") var previewLines = 2
    @AppStorage("autoCheckUpdates") var autoCheckUpdates = true
    @AppStorage("appearance") var appearance = "system"   // system | light | dark
    @AppStorage("density") var density = "comfortable"    // comfortable | compact
    @AppStorage("theme") var themeRaw = "aurora"
    @AppStorage("artStyle") var artStyleRaw = "classic"
    /// Window background behind the floating panels (see BackdropView).
    @AppStorage("backdrop") var backdrop = "alpine"
    /// Frosted, see-through panels (true) or solid ones (false).
    @AppStorage("glassPanels") var glassPanels = true
    @AppStorage("photoBlur") var photoBlur = 0.0
    @AppStorage("designVersion") var designVersion = 0
    /// Home ▸ Focus: new-mail banners are held until this time (seconds since 1970).
    @AppStorage("focusUntil") var focusUntil = 0.0
    @AppStorage("quickNote") var quickNote = ""
    /// Set when choosing a style switched the app to dark mode, so it can be undone.
    @AppStorage("darkSetByStyle") var darkSetByStyle = false
    @AppStorage("showHoverActions") var showHoverActions = true
    @AppStorage("trustedSenders") var trustedSendersRaw = ""  // newline-separated, remote images allowed

    var trustedSenders: Set<String> {
        get { Set(trustedSendersRaw.split(separator: "\n").map { $0.lowercased() }) }
        set { trustedSendersRaw = newValue.sorted().joined(separator: "\n") }
    }

    var theme: AppTheme { AppTheme(rawValue: themeRaw) ?? .aurora }
    var artStyle: ArtStyle { ArtStyle(rawValue: artStyleRaw) ?? .classic }

    /// One-time switch to the 1.4 look (Alpine Glass, Crimson accent).
    func migrateDesign() {
        guard designVersion < 3 else { return }
        backdrop = "alpine"
        themeRaw = AppTheme.crimson.rawValue
        designVersion = 3
    }

    /// Picks a style together with its matching colours.
    @MainActor func applyStyle(_ style: ArtStyle) {
        artStyleRaw = style.rawValue
        themeRaw = style.suggestedTheme.rawValue
        if style.prefersDark {
            if appearance != "dark" { appearance = "dark"; darkSetByStyle = true }
        } else if darkSetByStyle {
            appearance = "system"
            darkSetByStyle = false
        }
        applyAppearance()
    }

    /// Applies Light / Dark / System to the whole app. Done through NSApp.appearance
    /// because SwiftUI's preferredColorScheme(nil) doesn't switch back from dark reliably.
    @MainActor func applyAppearance() {
        switch appearance {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }

    var colorScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    // MARK: JSON files in Application Support

    private static func url(_ name: String) -> URL { AppPaths.support.appendingPathComponent(name) }

    static func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let d = try? Data(contentsOf: url(name)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }

    static func save<T: Encodable>(_ value: T, to name: String) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let d = try? enc.encode(value) else { return }
        let u = url(name)
        try? d.write(to: u, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: u.path)
    }
}
