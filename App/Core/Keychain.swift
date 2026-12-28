import Foundation
import Security

enum Keychain {
    enum Item: String { case modelKey = "server-api-key", deviceKey = "device-key" }

    static func read(_ item: Item) -> String? {
        var found: CFTypeRef?
        guard SecItemCopyMatching(query(item).merging([kSecReturnData: true]) { $1 } as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// Returns whether the key was stored. An empty key removes it.
    @discardableResult
    static func store(_ key: String, as item: Item) -> Bool {
        SecItemDelete(query(item) as CFDictionary)
        guard !key.isEmpty else { return true }
        // Shortcuts automations sync while the phone may be locked, so the key has to be readable then.
        let access = item == .deviceKey ? kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly : kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(query(item).merging([kSecValueData: Data(key.utf8), kSecAttrAccessible: access]) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    private static func query(_ item: Item) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "dev.w1zard.limit", kSecAttrAccount: item.rawValue]
    }
}
