import Foundation
import Security
import CryptoKit

/// Stores secrets (passwords, OAuth tokens, the cache encryption key) in the macOS Keychain.
///
/// Why one "vault" item instead of one item per secret:
/// macOS ties each Keychain item to the exact build of the app that created it. Tidings is
/// signed locally (no Apple Team ID), so every update looks like a different app and macOS
/// asked for the login password once per item. Now all secrets live in a single item, and
/// during an update the running version hands them over to the new one (see `prepareHandoff`),
/// which stores them again as its own — so updates no longer cause password prompts.
enum Keychain {
    static let service = "com.ahmedalbazzaz.tidings"

    private static let lock = NSLock()
    private static var cache: [String: Data]?
    private static let nameKey = "keychainVaultName"

    /// Name of the current vault item (changes each time it is re-created after an update).
    private static var vaultName: String {
        get { UserDefaults.standard.string(forKey: nameKey) ?? "vault" }
        set { UserDefaults.standard.set(newValue, forKey: nameKey) }
    }

    private static var handoffURL: URL { AppPaths.support.appendingPathComponent(".handoff") }

    // MARK: Public API (unchanged for callers)

    @discardableResult
    static func set(_ data: Data, for key: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        var v = loadVault()
        v[key] = data
        guard save(v) else { return false }
        cache = v
        return true
    }

    static func data(for key: String) -> Data? {
        lock.lock(); defer { lock.unlock() }
        return loadVault()[key]
    }

    static func setString(_ s: String, for key: String) { set(Data(s.utf8), for: key) }
    static func string(for key: String) -> String? { data(for: key).map { String(decoding: $0, as: UTF8.self) } }

    static func delete(_ key: String) {
        lock.lock(); defer { lock.unlock() }
        var v = loadVault()
        guard v[key] != nil else { return }
        v[key] = nil
        if save(v) { cache = v }
    }

    /// Removes every item Tidings ever created (used by the uninstaller).
    static func deleteAll() {
        lock.lock(); defer { lock.unlock() }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service]
        for _ in 0..<200 {
            if SecItemDelete(query as CFDictionary) != errSecSuccess { break }
        }
        try? FileManager.default.removeItem(at: handoffURL)
        cache = [:]
    }

    /// Passwords still saved for accounts that are no longer in Tidings (for example removed
    /// and added again). Used to sign an account back in without a new app password.
    static func orphanedPasswords(keeping ids: Set<UUID>) -> [String] {
        lock.lock(); defer { lock.unlock() }
        var seen = Set<String>()
        return loadVault().compactMap { key, data -> String? in
            guard key.hasPrefix("password."),
                  let id = UUID(uuidString: String(key.dropFirst("password.".count))),
                  !ids.contains(id) else { return nil }
            let pw = String(decoding: data, as: UTF8.self)
            guard !pw.isEmpty, seen.insert(pw).inserted else { return nil }
            return pw
        }
    }

    // Convenience keys
    static func passwordKey(_ id: UUID) -> String { "password.\(id.uuidString)" }
    static func oauthKey(_ id: UUID) -> String { "oauth.\(id.uuidString)" }
    static let cacheKeyName = "cache-key"

    // MARK: Update hand-off

    /// Called by the updater right before Tidings quits to install a new version.
    /// Writes the secrets to a short-lived private file the new version imports on launch,
    /// then removes this version's Keychain item.
    static func prepareHandoff() {
        lock.lock(); defer { lock.unlock() }
        let v = loadVault()
        guard !v.isEmpty, let json = try? JSONEncoder().encode(v) else { return }
        let key = SymmetricKey(size: .bits256)
        guard let sealed = try? AES.GCM.seal(json, using: key).combined else { return }
        var blob = key.withUnsafeBytes { Data($0) }
        blob.append(sealed)
        do {
            try blob.write(to: handoffURL, options: [.atomic])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: handoffURL.path)
        } catch {
            return
        }
        // Only remove our item once the hand-off file is safely on disk.
        rawDelete(vaultName)
        cache = nil
    }

    /// Imports secrets handed over by the previous version. Returns nil if there is no hand-off.
    private static func takeHandoff() -> [String: Data]? {
        guard let blob = try? Data(contentsOf: handoffURL), blob.count > 32 else { return nil }
        let key = SymmetricKey(data: blob.prefix(32))
        guard let box = try? AES.GCM.SealedBox(combined: blob.dropFirst(32)),
              let json = try? AES.GCM.open(box, using: key),
              let v = try? JSONDecoder().decode([String: Data].self, from: json) else {
            try? FileManager.default.removeItem(at: handoffURL)
            return nil
        }
        // A fresh item name, so this version never has to touch an item created by another build.
        let newName = "vault.\(UUID().uuidString)"
        if rawSet(newName, json) {
            vaultName = newName
            try? FileManager.default.removeItem(at: handoffURL)
        }
        return v
    }

    // MARK: Vault

    /// Must be called with `lock` held.
    private static func loadVault() -> [String: Data] {
        if let cache { return cache }
        if let v = takeHandoff() { cache = v; return v }

        let (raw, status) = rawGet(vaultName)
        var v: [String: Data] = [:]
        if let raw, let decoded = try? JSONDecoder().decode([String: Data].self, from: raw) {
            v = decoded
        } else if status != errSecItemNotFound {
            // Access was refused or the Keychain is locked: change nothing, try again later.
            return [:]
        }
        // Fold in any old one-item-per-secret entries (left by versions before 1.4).
        var moved: [String] = []
        for name in legacyAccounts() {
            if v[name] != nil { moved.append(name); continue }
            if let d = rawGet(name).0 { v[name] = d; moved.append(name) }
        }
        if !moved.isEmpty {
            if status == errSecItemNotFound { vaultName = "vault.\(UUID().uuidString)" }
            if save(v) { for name in moved { rawDelete(name) } }
        }
        cache = v
        return v
    }

    private static func save(_ v: [String: Data]) -> Bool {
        guard let json = try? JSONEncoder().encode(v) else { return false }
        return rawSet(vaultName, json)
    }

    /// Accounts of the old per-secret items (reading attributes never prompts).
    private static func legacyAccounts() -> [String] {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecReturnAttributes as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitAll]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let items = out as? [[String: Any]] else { return [] }
        return items.compactMap { $0[kSecAttrAccount as String] as? String }
            .filter { $0 != "vault" && !$0.hasPrefix("vault.") }
    }

    // MARK: Raw Keychain access

    private static func baseQuery(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    private static func rawGet(_ account: String) -> (Data?, OSStatus) {
        var query = baseQuery(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &out)
        return (status == errSecSuccess ? out as? Data : nil, status)
    }

    @discardableResult
    private static func rawSet(_ account: String, _ data: Data) -> Bool {
        let query = baseQuery(account)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        add[kSecAttrLabel as String] = "Tidings"
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    private static func rawDelete(_ account: String) {
        SecItemDelete(baseQuery(account) as CFDictionary)
    }
}
