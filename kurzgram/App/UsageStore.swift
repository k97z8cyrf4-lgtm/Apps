import Foundation
import Security

/// Speichert den Stand doppelt: UserDefaults jede Sekunde (billig), Schlüsselbund seltener.
/// Der Schlüsselbund übersteht das Löschen und Neuinstallieren der App.
struct UsageStore {
    private let key = "usage-ledger"
    private let service = "kurzgram"

    func load() -> UsageLedger? {
        let decoder = JSONDecoder()
        let quick = UserDefaults.standard.data(forKey: key)
            .flatMap { try? decoder.decode(UsageLedger.self, from: $0) }
        let durable = readKeychain()
            .flatMap { try? decoder.decode(UsageLedger.self, from: $0) }
        return UsageLedger.stricter(quick, durable)
    }

    func save(_ ledger: UsageLedger, durable: Bool) {
        guard let data = try? JSONEncoder().encode(ledger) else { return }
        UserDefaults.standard.set(data, forKey: key)
        if durable { writeKeychain(data) }
    }

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
    }

    private func readKeychain() -> Data? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    private func writeKeychain(_ data: Data) {
        let update = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        guard status == errSecItemNotFound else { return }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }
}
