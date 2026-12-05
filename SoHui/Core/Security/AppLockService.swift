import Foundation
import LocalAuthentication
import SwiftUI

public enum AppLockError: LocalizedError {
    case invalidPINFormat
    case pinNotConfigured
    case biometricUnavailable(String)

    public var errorDescription: String? {
        switch self {
        case .invalidPINFormat:
            return "Mã PIN phải gồm 4 hoặc 6 chữ số."
        case .pinNotConfigured:
            return "Chưa thiết lập mã PIN dự phòng."
        case .biometricUnavailable(let reason):
            return reason
        }
    }
}

/// Quản lý khóa ứng dụng bằng Face ID / Touch ID và mã PIN dự phòng.
@MainActor
public final class AppLockService: ObservableObject {
    @Published public private(set) var isLocked: Bool = false
    @Published public var isFaceIDEnabled: Bool
    @Published public var isPINEnabled: Bool
    @Published public var autoLockTimeout: AutoLockTimeout

    private let keychain: KeychainStoring
    private let encryptionService: EncryptionService
    private let settingsRepo: SettingsRepository
    private var backgroundedAt: Date?

    public init(
        keychain: KeychainStoring,
        encryptionService: EncryptionService,
        settingsRepo: SettingsRepository
    ) {
        self.keychain = keychain
        self.encryptionService = encryptionService
        self.settingsRepo = settingsRepo

        let pinExists = keychain.data(forKey: KeychainKey.pinHash) != nil
        self.isPINEnabled = settingsRepo.getBool(forKey: AppSettingKey.pinLockEnabled, defaultValue: false) && pinExists
        self.isFaceIDEnabled = settingsRepo.getBool(forKey: AppSettingKey.faceIDEnabled, defaultValue: false) && pinExists
        let timeoutVal = settingsRepo.getInt(forKey: AppSettingKey.autoLockTimeoutSeconds, defaultValue: AutoLockTimeout.immediate.rawValue)
        self.autoLockTimeout = AutoLockTimeout(rawValue: timeoutVal) ?? .immediate

        if isLockConfigured {
            self.isLocked = true
        }
    }

    public var isLockConfigured: Bool {
        isPINEnabled || isFaceIDEnabled
    }

    public var canUseBiometrics: Bool {
        let context = LAContext()
        var err: NSError?
        return context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err)
    }

    public var biometricLabel: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        default: return "Sinh trắc học"
        }
    }

    public func setPIN(_ pin: String) throws {
        let clean = pin.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (clean.count == 4 || clean.count == 6), clean.allSatisfy({ $0.isNumber }) else {
            throw AppLockError.invalidPINFormat
        }
        let salt = encryptionService.generateRandomBytes(count: 16)
        let hash = try encryptionService.hashPIN(clean, salt: salt)
        try keychain.setData(salt, forKey: KeychainKey.pinSalt)
        try keychain.setData(hash, forKey: KeychainKey.pinHash)
        try settingsRepo.setBool(true, forKey: AppSettingKey.pinLockEnabled)
        isPINEnabled = true
    }

    public func verifyPIN(_ pin: String) -> Bool {
        guard let salt = keychain.data(forKey: KeychainKey.pinSalt),
              let expectedHash = keychain.data(forKey: KeychainKey.pinHash),
              let actualHash = try? encryptionService.hashPIN(pin, salt: salt) else {
            return false
        }
        if actualHash == expectedHash {
            isLocked = false
            return true
        }
        return false
    }

    public func disableAllLocks() throws {
        try keychain.removeValue(forKey: KeychainKey.pinHash)
        try keychain.removeValue(forKey: KeychainKey.pinSalt)
        try settingsRepo.setBool(false, forKey: AppSettingKey.pinLockEnabled)
        try settingsRepo.setBool(false, forKey: AppSettingKey.faceIDEnabled)
        isPINEnabled = false
        isFaceIDEnabled = false
        isLocked = false
    }

    public func setFaceIDEnabled(_ enabled: Bool) throws {
        if enabled && !isPINEnabled {
            throw AppLockError.pinNotConfigured
        }
        try settingsRepo.setBool(enabled, forKey: AppSettingKey.faceIDEnabled)
        isFaceIDEnabled = enabled
    }

    public func setAutoLockTimeout(_ timeout: AutoLockTimeout) {
        autoLockTimeout = timeout
        try? settingsRepo.setInt(timeout.rawValue, forKey: AppSettingKey.autoLockTimeoutSeconds)
    }

    public func lockNow() {
        if isLockConfigured {
            isLocked = true
        }
    }

    public func handleScenePhaseChange(_ phase: ScenePhase) {
        guard isLockConfigured else { return }
        switch phase {
        case .background:
            backgroundedAt = Date()
            if autoLockTimeout == .immediate {
                isLocked = true
            }
        case .active:
            if let bg = backgroundedAt, autoLockTimeout != .immediate {
                let elapsed = Date().timeIntervalSince(bg)
                if elapsed >= TimeInterval(autoLockTimeout.rawValue) {
                    isLocked = true
                }
            }
            backgroundedAt = nil
        case .inactive:
            break
        @unknown default:
            break
        }
    }

    public func unlockWithBiometrics() async -> Bool {
        guard isFaceIDEnabled else { return false }
        let context = LAContext()
        context.localizedCancelTitle = "Dùng mã PIN"
        var authError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &authError) else {
            return false
        }

        do {
            let success = try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: "Mở khóa Sổ Hụi để xem và quản lý dữ liệu của bạn"
            )
            if success {
                isLocked = false
            }
            return success
        } catch {
            return false
        }
    }
}
