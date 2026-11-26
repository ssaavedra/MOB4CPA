import Foundation
import Security

/// Where the proxy's management API lives and the key it takes. Both are kept in the login Keychain;
/// the launcher's environment variables remain a fallback for anything not set there.
public struct ProxyConfiguration: Equatable, Sendable {
    public static let defaultURL = "http://127.0.0.1:8317"

    public var url: String
    public var key: String

    public init(url: String, key: String) {
        self.url = url
        self.key = key
    }

    /// The management key travels in every request, so plain HTTP is only accepted on loopback;
    /// anything else, such as a tailnet name, must use HTTPS. The URL is a bare origin.
    public static func validate(_ string: String) -> URL? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              let host = url.host(percentEncoded: false)?.lowercased(), !host.isEmpty,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              ["", "/"].contains(url.path) else { return nil }
        switch scheme {
        case "https": return url
        case "http": return ["127.0.0.1", "localhost", "::1"].contains(host) ? url : nil
        default: return nil
        }
    }

    /// Keychain values first, then the launcher's environment, then the local default.
    public static func resolve(
        store: ProxyKeychain = ProxyKeychain(),
        environment: [String: String] = ProcessInfo.processInfo.environment) -> Self
    {
        Self(
            url: store.read(.url) ?? environment["MOB4CPA_PROXY_URL"]
                ?? environment["CODEXBAR_PERSONAL_PROXY_URL"] ?? Self.defaultURL,
            key: store.read(.managementKey) ?? environment["CLIPROXY_MANAGEMENT_KEY"] ?? "")
    }
}

/// Generic password items readable only by this app on this Mac, after the first unlock.
public struct ProxyKeychain: Sendable {
    public enum Item: String, Sendable {
        case url = "proxyURL", managementKey
    }

    /// The service used before the rename to MOB4CPA, read once by `migrateLegacy()`.
    public static let legacyService = "dev.yuri.CodexBarPersonal.proxy"

    private let service: String

    public init(service: String = "eu.ssaavedra.utils.oss.mob4cpa.proxy") {
        self.service = service
    }

    /// Copies the proxy URL and key saved under the pre-rename service, when this service holds neither.
    /// The legacy items are left in place so the original app keeps working.
    public func migrateLegacy(from legacy: ProxyKeychain = ProxyKeychain(service: Self.legacyService)) {
        guard self.read(.url) == nil, self.read(.managementKey) == nil else { return }
        for item in [Item.url, .managementKey] {
            if let value = legacy.read(item) { try? self.write(item, value) }
        }
    }

    public func read(_ item: Item) -> String? {
        var query = self.query(item)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, let value = String(data: data, encoding: .utf8),
              !value.isEmpty else { return nil }
        return value
    }

    public func save(_ configuration: ProxyConfiguration) throws {
        try self.write(.url, configuration.url)
        try self.write(.managementKey, configuration.key)
    }

    private func write(_ item: Item, _ value: String) throws {
        let data = Data(value.utf8)
        let status = SecItemUpdate(self.query(item) as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            var attributes = self.query(item)
            attributes[kSecValueData] = data
            attributes[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            attributes[kSecAttrLabel] = "MOB4CPA proxy"
            guard SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess else {
                throw PersonalError.keychainUnavailable
            }
        } else if status != errSecSuccess {
            throw PersonalError.keychainUnavailable
        }
    }

    private func query(_ item: Item) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: self.service, kSecAttrAccount: item.rawValue]
    }
}
