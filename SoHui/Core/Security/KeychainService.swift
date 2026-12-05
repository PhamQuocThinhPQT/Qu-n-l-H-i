import Foundation
import Security

public enum KeychainKey {
    public static let backupPassword = "sohui.backup.password"
    public static let pinHash = "sohui.applock.pin_hash"
    public static let pinSalt = "sohui.applock.pin_salt"
    public static let connectedGoogleEmail = "sohui.google.email"
}

public protocol KeychainStoring: Sendable {
    func setData(_ data: Data, forKey key: String) throws
    func data(forKey key: String) -> Data?
    func removeValue(forKey key: String) throws
}

public extension KeychainStoring {
    func setString(_ value: String, forKey key: String) throws {
        try setData(Data(value.utf8), forKey: key)
    }

    func string(forKey key: String) -> String? {
        guard let data = data(forKey: key) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

public enum KeychainError: LocalizedError {
    case unhandledError(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .unhandledError(let status):
            return "Lỗi Keychain (mã \(status))."
        }
    }
}

/// Lưu trữ thông tin xác thực nhạy cảm (mật khẩu sao lưu, hash PIN, email) trong iOS Keychain.
public final class KeychainService: KeychainStoring, @unchecked Sendable {
    private let serviceName: String

    public init(serviceName: String = "com.personal.sohui.keychain") {
        self.serviceName = serviceName
    }

    public func setData(_ data: Data, forKey key: String) throws {
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: key
        ]

        let existingStatus = SecItemCopyMatching(baseQuery as CFDictionary, nil)
        if existingStatus == errSecSuccess {
            let attributesToUpdate: [String: Any] = [
                kSecValueData as String: data,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            ]
            let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributesToUpdate as CFDictionary)
            guard updateStatus == errSecSuccess else {
                throw KeychainError.unhandledError(updateStatus)
            }
        } else {
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw KeychainError.unhandledError(addStatus)
            }
        }
    }

    public func data(forKey key: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: key,
            kSecReturnData as String: kCFBooleanTrue as Any,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else { return nil }
        return item as? Data
    }

    public func removeValue(forKey key: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: key
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unhandledError(status)
        }
    }
}

/// Kho lưu Keychain giả lập trên RAM phục vụ Unit Tests.
public final class InMemoryKeychainStore: KeychainStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: Data] = [:]

    public init() {}

    public func setData(_ data: Data, forKey key: String) throws {
        lock.lock()
        storage[key] = data
        lock.unlock()
    }

    public func data(forKey key: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return storage[key]
    }

    public func removeValue(forKey key: String) throws {
        lock.lock()
        storage.removeValue(forKey: key)
        lock.unlock()
    }
}
