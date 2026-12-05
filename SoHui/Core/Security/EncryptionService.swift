import Foundation
import CryptoKit
import CommonCrypto

public struct BackupEnvelopeMetadata: Codable, Equatable, Sendable {
    public let createdAt: String
    public let schemaVersion: Int
    public let groupCount: Int
    public let memberCount: Int
    public let uncompressedSize: Int64
    public let plaintextSHA256: String
    public let appVersion: String

    public init(
        createdAt: String,
        schemaVersion: Int,
        groupCount: Int,
        memberCount: Int,
        uncompressedSize: Int64,
        plaintextSHA256: String,
        appVersion: String = "1.0.0"
    ) {
        self.createdAt = createdAt
        self.schemaVersion = schemaVersion
        self.groupCount = groupCount
        self.memberCount = memberCount
        self.uncompressedSize = uncompressedSize
        self.plaintextSHA256 = plaintextSHA256
        self.appVersion = appVersion
    }
}

public struct DecryptedBackupPayload: Sendable {
    public let metadata: BackupEnvelopeMetadata
    public let databaseData: Data
}

public enum EncryptionServiceError: LocalizedError {
    case emptyPassword
    case invalidBackupFormat
    case unsupportedVersion(UInt8)
    case wrongPasswordOrCorruptedData
    case integrityChecksumMismatch
    case keyDerivationFailed

    public var errorDescription: String? {
        switch self {
        case .emptyPassword:
            return "Mật khẩu sao lưu không được để trống."
        case .invalidBackupFormat:
            return "Tệp sao lưu không đúng định dạng Sổ Hụi hoặc đã bị hỏng."
        case .unsupportedVersion(let ver):
            return "Phiên bản tệp sao lưu (\(ver)) chưa được hỗ trợ. Vui lòng cập nhật ứng dụng."
        case .wrongPasswordOrCorruptedData:
            return "Mật khẩu giải mã không đúng hoặc tệp sao lưu đã bị hỏng."
        case .integrityChecksumMismatch:
            return "Kiểm tra toàn vẹn dữ liệu (SHA-256) không khớp. Tệp sao lưu có thể bị lỗi."
        case .keyDerivationFailed:
            return "Không thể dẫn xuất khóa mã hóa."
        }
    }
}

/// Mã hóa và giải mã tệp sao lưu bằng AES-256-GCM (CryptoKit) kết hợp KDF PBKDF2-HMAC-SHA256.
/// Mọi thông tin dẫn xuất khóa (salt, số vòng lặp) và metadata xem trước nằm trong header chuẩn,
/// giúp người dùng khôi phục được trên iPhone mới chỉ với mật khẩu khôi phục.
public final class EncryptionService: Sendable {
    private static let magicBytes: [UInt8] = Array("SOHUIBK1".utf8) // 8 bytes
    private static let currentEnvelopeVersion: UInt8 = 1
    private static let defaultIterations: UInt32 = 200_000
    private static let saltLength = 32
    // Header cố định: 8 (magic) + 1 (version) + 4 (iterations) + 32 (salt) + 4 (metadataLength) = 49 bytes
    private static let fixedHeaderSize = 49

    public init() {}

    public func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public func generateRandomBytes(count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        _ = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        return Data(bytes)
    }

    /// Dẫn xuất khóa 256-bit bằng PBKDF2-HMAC-SHA256.
    public func deriveKey(password: String, salt: Data, iterations: UInt32) throws -> SymmetricKey {
        guard !password.isEmpty else { throw EncryptionServiceError.emptyPassword }
        let passwordData = Data(password.utf8)
        var derivedBytes = [UInt8](repeating: 0, count: 32)

        let status = derivedBytes.withUnsafeMutableBytes { derivedPtr in
            passwordData.withUnsafeBytes { passPtr in
                salt.withUnsafeBytes { saltPtr in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passPtr.bindMemory(to: Int8.self).baseAddress,
                        passwordData.count,
                        saltPtr.bindMemory(to: UInt8.self).baseAddress,
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        iterations,
                        derivedPtr.bindMemory(to: UInt8.self).baseAddress,
                        32
                    )
                }
            }
        }

        guard status == kCCSuccess else {
            throw EncryptionServiceError.keyDerivationFailed
        }
        return SymmetricKey(data: Data(derivedBytes))
    }

    public func hashPIN(_ pin: String, salt: Data) throws -> Data {
        let key = try deriveKey(password: pin, salt: salt, iterations: 100_000)
        return key.withUnsafeBytes { Data($0) }
    }

    /// Mã hóa dữ liệu database kèm metadata header được xác thực AAD.
    public func encrypt(
        databaseData: Data,
        password: String,
        schemaVersion: Int,
        groupCount: Int,
        memberCount: Int
    ) throws -> (encryptedData: Data, metadata: BackupEnvelopeMetadata) {
        let trimmedPass = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPass.isEmpty else { throw EncryptionServiceError.emptyPassword }

        let salt = generateRandomBytes(count: Self.saltLength)
        let iterations = Self.defaultIterations
        let key = try deriveKey(password: trimmedPass, salt: salt, iterations: iterations)

        let metadata = BackupEnvelopeMetadata(
            createdAt: VietnamCalendar.nowISOTimestamp(),
            schemaVersion: schemaVersion,
            groupCount: groupCount,
            memberCount: memberCount,
            uncompressedSize: Int64(databaseData.count),
            plaintextSHA256: sha256Hex(of: databaseData)
        )
        let metadataData = try JSONEncoder().encode(metadata)

        var header = Data()
        header.append(contentsOf: Self.magicBytes)
        header.append(Self.currentEnvelopeVersion)
        var iterBE = iterations.bigEndian
        header.append(Data(bytes: &iterBE, count: 4))
        header.append(salt)
        var metaLenBE = UInt32(metadataData.count).bigEndian
        header.append(Data(bytes: &metaLenBE, count: 4))
        header.append(metadataData)

        let nonce = AES.GCM.Nonce()
        let sealedBox = try AES.GCM.seal(databaseData, using: key, nonce: nonce, authenticating: header)
        guard let combinedCipher = sealedBox.combined else {
            throw EncryptionServiceError.invalidBackupFormat
        }

        var finalData = header
        finalData.append(combinedCipher)
        return (finalData, metadata)
    }

    /// Đọc metadata xem trước của bản sao lưu (chưa giải mã database).
    public func inspectMetadata(from encryptedData: Data) throws -> BackupEnvelopeMetadata {
        try parseEnvelope(encryptedData).metadata
    }

    /// Giải mã và kiểm tra toàn vẹn AES-GCM + SHA-256.
    public func decrypt(encryptedData: Data, password: String) throws -> DecryptedBackupPayload {
        let trimmedPass = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPass.isEmpty else { throw EncryptionServiceError.emptyPassword }

        let parsed = try parseEnvelope(encryptedData)
        let key = try deriveKey(password: trimmedPass, salt: parsed.salt, iterations: parsed.iterations)

        do {
            let sealedBox = try AES.GCM.SealedBox(combined: parsed.cipherPayload)
            let plaintext = try AES.GCM.open(sealedBox, using: key, authenticating: parsed.headerData)
            let actualSHA = sha256Hex(of: plaintext)
            guard actualSHA == parsed.metadata.plaintextSHA256 else {
                throw EncryptionServiceError.integrityChecksumMismatch
            }
            return DecryptedBackupPayload(metadata: parsed.metadata, databaseData: plaintext)
        } catch let error as EncryptionServiceError {
            throw error
        } catch {
            throw EncryptionServiceError.wrongPasswordOrCorruptedData
        }
    }

    // MARK: - Envelope Parser

    private struct ParsedEnvelope {
        let iterations: UInt32
        let salt: Data
        let metadata: BackupEnvelopeMetadata
        let headerData: Data
        let cipherPayload: Data
    }

    private func parseEnvelope(_ data: Data) throws -> ParsedEnvelope {
        guard data.count > Self.fixedHeaderSize + 28 else {
            throw EncryptionServiceError.invalidBackupFormat
        }

        let magic = Array(data.subdata(in: 0..<8))
        guard magic == Self.magicBytes else {
            throw EncryptionServiceError.invalidBackupFormat
        }

        let version = data[8]
        guard version == Self.currentEnvelopeVersion else {
            throw EncryptionServiceError.unsupportedVersion(version)
        }

        let iterRaw = data.subdata(in: 9..<13).withUnsafeBytes { $0.load(as: UInt32.self) }
        let iterations = UInt32(bigEndian: iterRaw)
        guard iterations >= 10_000 && iterations <= 2_000_000 else {
            throw EncryptionServiceError.invalidBackupFormat
        }

        let salt = data.subdata(in: 13..<45)
        let metaLenRaw = data.subdata(in: 45..<49).withUnsafeBytes { $0.load(as: UInt32.self) }
        let metaLen = Int(UInt32(bigEndian: metaLenRaw))
        let totalHeaderLen = Self.fixedHeaderSize + metaLen

        guard metaLen > 0, data.count > totalHeaderLen + 28 else {
            throw EncryptionServiceError.invalidBackupFormat
        }

        let metadataData = data.subdata(in: 49..<totalHeaderLen)
        let metadata: BackupEnvelopeMetadata
        do {
            metadata = try JSONDecoder().decode(BackupEnvelopeMetadata.self, from: metadataData)
        } catch {
            throw EncryptionServiceError.invalidBackupFormat
        }

        let headerData = data.subdata(in: 0..<totalHeaderLen)
        let cipherPayload = data.subdata(in: totalHeaderLen..<data.count)
        return ParsedEnvelope(
            iterations: iterations,
            salt: salt,
            metadata: metadata,
            headerData: headerData,
            cipherPayload: cipherPayload
        )
    }
}
