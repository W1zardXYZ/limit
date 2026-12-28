import Foundation
import Security

enum Keychain {
    enum Item: String { case modelKey = "server-api-key", deviceKey = "device-key" }

    /// `server` keeps the keys of several servers apart.
    static func read(_ item: Item, for server: String = "") -> String? {
        var found: CFTypeRef?
        guard SecItemCopyMatching(query(item, server).merging([kSecReturnData: true]) { $1 } as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// Returns whether the key was stored. An empty key removes it.
    @discardableResult
    static func store(_ key: String, as item: Item, for server: String = "") -> Bool {
        SecItemDelete(query(item, server) as CFDictionary)
        guard !key.isEmpty else { return true }
        // Shortcuts automations sync while the phone may be locked, so the key has to be readable then.
        let access = item == .deviceKey ? kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly : kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(query(item, server).merging([kSecValueData: Data(key.utf8), kSecAttrAccessible: access]) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    private static func query(_ item: Item, _ server: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "dev.w1zard.limit", kSecAttrAccount: item.rawValue + server]
    }
}
