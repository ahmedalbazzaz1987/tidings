import Foundation
import AppKit
import CryptoKit

/// Checks GitHub Releases for a newer version and installs it in place — no manual
/// download or reinstall: Tidings downloads the release zip, verifies it, swaps itself
/// and relaunches.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    /// github.com/<owner>/<repo> that hosts the releases.
    static let repository = "ahmedalbazzaz1987/tidings"
    /// How often a running Tidings looks for updates on its own.
    static let autoCheckInterval: TimeInterval = 6 * 3600

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(version: String, url: URL, notes: String)
        case downloading
        case installing
        case failed(String)

        var isBusy: Bool { self == .checking || self == .downloading || self == .installing }

        var message: String {
            switch self {
            case .idle: return ""
            case .checking: return "Checking…"
            case .upToDate: return "Tidings is up to date."
            case .available(let v, _, _): return "Version \(v) available."
            case .downloading: return "Downloading update…"
            case .installing: return "Installing — Tidings will restart…"
            case .failed(let s): return s
            }
        }
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var lastChecked: Date?
    /// SHA-256 GitHub publishes for the release asset, when available.
    private var expectedDigest: String?
    private var timer: Timer?

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    /// Checks shortly after launch and then every few hours while Tidings stays open.
    func startAutomaticChecks() {
        timer?.invalidate()
        guard Preferences.shared.autoCheckUpdates else { return }
        Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            check(userInitiated: false)
        }
        timer = Timer.scheduledTimer(withTimeInterval: Updater.autoCheckInterval, repeats: true) { _ in
            Task { @MainActor in
                guard Preferences.shared.autoCheckUpdates else { return }
                Updater.shared.check(userInitiated: false)
            }
        }
    }

    /// Shows "Updated to x.y.z" once after an update.
    func announceIfUpdated() {
        let key = "lastRunVersion"
        let previous = UserDefaults.standard.string(forKey: key)
        UserDefaults.standard.set(Updater.currentVersion, forKey: key)
        if let previous, previous != Updater.currentVersion, Updater.isNewer(Updater.currentVersion, than: previous) {
            MailStore.shared.toast = "Updated to Tidings \(Updater.currentVersion)"
        }
    }

    func check(userInitiated: Bool) {
        guard !state.isBusy else { return }
        state = .checking
        Task {
            do {
                var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Updater.repository)/releases/latest")!)
                req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                req.setValue("Tidings/\(Updater.currentVersion)", forHTTPHeaderField: "User-Agent")
                req.cachePolicy = .reloadIgnoringLocalCacheData
                req.timeoutInterval = 30
                let (data, response) = try await URLSession.shared.data(for: req)
                lastChecked = Date()
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 404 {
                    state = userInitiated ? .failed("No releases published yet.") : .idle
                    return
                }
                if status == 403 || status == 429 {
                    state = userInitiated ? .failed("GitHub is busy right now. Try again in a few minutes.") : .idle
                    return
                }
                guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = json["tag_name"] as? String else {
                    state = .failed("Couldn’t read the release information.")
                    return
                }
                let version = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
                let assets = json["assets"] as? [[String: Any]] ?? []
                let zip = assets.first { ($0["name"] as? String)?.lowercased().hasSuffix(".zip") == true }
                let urlString = zip?["browser_download_url"] as? String
                expectedDigest = (zip?["digest"] as? String).flatMap { d in
                    d.lowercased().hasPrefix("sha256:") ? String(d.dropFirst(7)).lowercased() : nil
                }
                if Updater.isNewer(version, than: Updater.currentVersion), let urlString, let url = URL(string: urlString) {
                    let notes = (json["body"] as? String) ?? ""
                    state = .available(version: version, url: url, notes: notes)
                    if userInitiated || !snoozed(version) { promptInstall(version: version, notes: notes) }
                } else {
                    state = .upToDate
                    if userInitiated {
                        let a = NSAlert()
                        a.messageText = "You’re up to date"
                        a.informativeText = "Tidings \(Updater.currentVersion) is the latest version."
                        a.runModal()
                    }
                }
            } catch {
                state = userInitiated ? .failed("Couldn’t check for updates: \(error.localizedDescription)") : .idle
            }
        }
    }

    // "Later" quiets automatic prompts for that version for a day.
    private func snoozed(_ version: String) -> Bool {
        let d = UserDefaults.standard
        guard d.string(forKey: "updateLaterVersion") == version,
              let until = d.object(forKey: "updateLaterUntil") as? Date else { return false }
        return until > Date()
    }

    private func promptInstall(version: String, notes: String) {
        let a = NSAlert()
        a.messageText = "Tidings \(version) is available"
        a.informativeText = "You have \(Updater.currentVersion). Install the update now? Tidings will restart — your accounts and mail stay as they are.\n\n" + String(notes.prefix(700))
        a.addButton(withTitle: "Install and Restart")
        a.addButton(withTitle: "Later")
        NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertFirstButtonReturn {
            installAvailable()
        } else {
            UserDefaults.standard.set(version, forKey: "updateLaterVersion")
            UserDefaults.standard.set(Date().addingTimeInterval(86_400), forKey: "updateLaterUntil")
        }
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0.filter(\.isNumber)) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0.filter(\.isNumber)) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    func installAvailable() {
        guard case .available(_, let url, _) = state else { return }
        guard let host = url.host?.lowercased(), url.scheme == "https",
              host == "github.com" || host.hasSuffix(".githubusercontent.com") else {
            state = .failed("Refusing to download from an unexpected address.")
            return
        }
        guard FileManager.default.isWritableFile(atPath: Bundle.main.bundleURL.deletingLastPathComponent().path) else {
            state = .failed("Tidings can’t replace itself in \(Bundle.main.bundleURL.deletingLastPathComponent().path). Move Tidings to your Applications folder and try again.")
            return
        }
        state = .downloading
        let expected = expectedDigest
        Task {
            do {
                let (tmp, response) = try await URLSession.shared.download(from: url)
                if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                    throw MailError.server("Download failed (HTTP \(http.statusCode)).")
                }
                let work = AppPaths.caches.appendingPathComponent("Update-\(UUID().uuidString)", isDirectory: true)
                try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
                let zipURL = work.appendingPathComponent("Tidings.zip")
                try FileManager.default.moveItem(at: tmp, to: zipURL)

                // The file must match the checksum GitHub recorded for the release.
                if let expected {
                    let actual = try Updater.sha256(of: zipURL)
                    guard actual == expected else { throw MailError.server("The download is damaged (checksum mismatch).") }
                }
                state = .installing
                try Updater.run("/usr/bin/ditto", ["-x", "-k", zipURL.path, work.path])
                guard let newApp = try FileManager.default.contentsOfDirectory(at: work, includingPropertiesForKeys: nil)
                        .first(where: { $0.pathExtension == "app" }) else {
                    throw MailError.server("The download did not contain an app.")
                }
                // Make sure this really is Tidings before replacing anything.
                let info = NSDictionary(contentsOf: newApp.appendingPathComponent("Contents/Info.plist"))
                guard info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier else {
                    throw MailError.server("The downloaded app is not Tidings.")
                }
                _ = try? Updater.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", newApp.path])
                try Updater.run("/usr/bin/codesign", ["--verify", "--deep", newApp.path])
                try replaceAndRelaunch(with: newApp, cleanup: work)
            } catch {
                state = .failed("Update failed: \(error.localizedDescription)")
            }
        }
    }

    static func sha256(of url: URL) throws -> String {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// A tiny script waits for Tidings to quit, swaps the bundle and relaunches it.
    /// If anything goes wrong the old version is put back, so Tidings never disappears.
    private func replaceAndRelaunch(with newApp: URL, cleanup: URL) throws {
        let current = Bundle.main.bundleURL.path
        let pid = ProcessInfo.processInfo.processIdentifier
        let script = """
        while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
        rm -rf "\(current).old"
        if mv "\(current)" "\(current).old"; then
          if mv "\(newApp.path)" "\(current)"; then
            rm -rf "\(current).old"
          else
            mv "\(current).old" "\(current)"
          fi
        fi
        rm -rf "\(cleanup.path)"
        open "\(current)"
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script]
        // Hand the saved passwords to the new version so it doesn't ask for the login password.
        Keychain.prepareHandoff()
        try p.run()
        NSApp.terminate(nil)
    }

    @discardableResult
    static func run(_ tool: String, _ args: [String]) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        try p.run()
        p.waitUntilExit()
        let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        if p.terminationStatus != 0 { throw MailError.server("\((tool as NSString).lastPathComponent) failed: \(out)") }
        return out
    }
}

/// Removes Tidings and everything it created.
@MainActor
enum Uninstaller {
    static func confirmAndRun() {
        let a = NSAlert()
        a.alertStyle = .critical
        a.messageText = "Uninstall Tidings?"
        a.informativeText = "This removes the app, all accounts, saved passwords, settings, caches and downloaded messages from this Mac. Your email on the servers is not touched. This cannot be undone."
        a.addButton(withTitle: "Uninstall")
        a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        run()
    }

    static func run() {
        MailStore.shared.shutdown()
        MailDatabase.shared.close()
        Keychain.deleteAll()
        NSApp.dockTile.badgeLabel = nil

        let pid = ProcessInfo.processInfo.processIdentifier
        let app = Bundle.main.bundleURL.path
        let leftovers = AppPaths.allLeftovers.map { "rm -rf \"\($0.path)\"" }.joined(separator: "\n")
        let script = """
        while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
        defaults delete \(AppPaths.bundleID) >/dev/null 2>&1
        \(leftovers)
        rm -rf "$(getconf DARWIN_USER_CACHE_DIR)\(AppPaths.bundleID)" "$(getconf DARWIN_USER_TEMP_DIR)\(AppPaths.bundleID)" 2>/dev/null
        rm -rf "\(app)"
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script]
        try? p.run()
        NSApp.terminate(nil)
    }
}
