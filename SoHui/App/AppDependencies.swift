import Foundation
import SwiftUI

/// Cấu hình giao diện và trạng thái đồng bộ quan sát toàn ứng dụng.
@MainActor
public final class AppPreferences: ObservableObject {
    @Published public var themeMode: AppThemeMode
    @Published public var amountDisplayStyle: AmountDisplayStyle
    @Published public var demoDataEnabled: Bool
    @Published public var hasPendingBackup: Bool
    @Published public var lastBackupTimestamp: String?
    @Published public var autoBackupEnabled: Bool
    @Published public var toastMessage: String?
    @Published public var toastStyle: ToastBannerView.Style = .success

    private let settingsRepo: SettingsRepository

    public init(settingsRepo: SettingsRepository) {
        self.settingsRepo = settingsRepo
        let themeRaw = (try? settingsRepo.getValue(forKey: AppSettingKey.themeMode)) ?? AppThemeMode.system.rawValue
        let styleRaw = (try? settingsRepo.getValue(forKey: AppSettingKey.amountDisplayStyle)) ?? AmountDisplayStyle.compact.rawValue

        self.themeMode = AppThemeMode(rawValue: themeRaw) ?? .system
        self.amountDisplayStyle = AmountDisplayStyle(rawValue: styleRaw) ?? .compact
        self.demoDataEnabled = settingsRepo.getBool(forKey: AppSettingKey.demoDataEnabled, defaultValue: false)
        self.hasPendingBackup = settingsRepo.getBool(forKey: AppSettingKey.hasPendingBackup, defaultValue: false)
        self.lastBackupTimestamp = try? settingsRepo.getValue(forKey: AppSettingKey.lastBackupTimestamp)
        self.autoBackupEnabled = settingsRepo.getBool(forKey: AppSettingKey.autoBackupEnabled, defaultValue: false)
    }

    public func setThemeMode(_ mode: AppThemeMode) {
        themeMode = mode
        try? settingsRepo.setValue(mode.rawValue, forKey: AppSettingKey.themeMode)
    }

    public func setAmountDisplayStyle(_ style: AmountDisplayStyle) {
        amountDisplayStyle = style
        try? settingsRepo.setValue(style.rawValue, forKey: AppSettingKey.amountDisplayStyle)
    }

    public func refreshBackupFlags() {
        hasPendingBackup = settingsRepo.getBool(forKey: AppSettingKey.hasPendingBackup, defaultValue: false)
        lastBackupTimestamp = try? settingsRepo.getValue(forKey: AppSettingKey.lastBackupTimestamp)
        autoBackupEnabled = settingsRepo.getBool(forKey: AppSettingKey.autoBackupEnabled, defaultValue: false)
        demoDataEnabled = settingsRepo.getBool(forKey: AppSettingKey.demoDataEnabled, defaultValue: false)
    }

    public func showToast(_ message: String, style: ToastBannerView.Style = .success) {
        toastMessage = message
        toastStyle = style
        if style == .success {
            SoHuiTheme.triggerSuccessHaptic()
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if self?.toastMessage == message {
                self?.toastMessage = nil
            }
        }
    }
}

/// Container dependency trung tâm của ứng dụng Sổ Hụi.
@MainActor
public final class AppDependencies: ObservableObject {
    public let database: DatabaseService

    public let memberRepository: MemberRepository
    public let huiGroupRepository: HuiGroupRepository
    public let huiShareRepository: HuiShareRepository
    public let huiPeriodRepository: HuiPeriodRepository
    public let huiDrawRepository: HuiDrawRepository
    public let auditLogRepository: AuditLogRepository
    public let settingsRepository: SettingsRepository
    public let backupHistoryRepository: BackupHistoryRepository

    public let scheduleService: HuiScheduleService
    public let huiGroupService: HuiGroupService
    public let memberService: MemberService
    public let huiDrawService: HuiDrawService
    public let excelExportService: ExcelExportService
    public let pngExportService: PNGExportService
    public let pdfExportService: PDFExportService
    public let demoDataSeeder: DemoDataSeeder

    public let keychain: KeychainStoring
    public let encryptionService: EncryptionService
    public let appLockService: AppLockService
    public let googleAuthService: GoogleAuthService
    public let driveClient: any GoogleDriveClientProtocol
    public let backupService: BackupService
    public let restoreService: RestoreService
    public let notificationService: NotificationService

    public let preferences: AppPreferences

    public init(
        database: DatabaseService,
        keychain: KeychainStoring? = nil,
        driveClient: (any GoogleDriveClientProtocol)? = nil,
        enableNetworkMonitor: Bool = true
    ) {
        self.database = database
        self.memberRepository = MemberRepository(db: database)
        self.huiGroupRepository = HuiGroupRepository(db: database)
        self.huiShareRepository = HuiShareRepository(db: database)
        self.huiPeriodRepository = HuiPeriodRepository(db: database)
        self.huiDrawRepository = HuiDrawRepository(db: database)
        self.auditLogRepository = AuditLogRepository(db: database)
        self.settingsRepository = SettingsRepository(db: database)
        self.backupHistoryRepository = BackupHistoryRepository(db: database)

        self.scheduleService = HuiScheduleService()
        self.huiGroupService = HuiGroupService(
            db: database,
            groupRepo: huiGroupRepository,
            shareRepo: huiShareRepository,
            periodRepo: huiPeriodRepository,
            drawRepo: huiDrawRepository,
            memberRepo: memberRepository,
            auditRepo: auditLogRepository,
            scheduleService: scheduleService
        )
        self.memberService = MemberService(
            db: database,
            memberRepo: memberRepository,
            shareRepo: huiShareRepository,
            auditRepo: auditLogRepository
        )
        self.huiDrawService = HuiDrawService(
            db: database,
            groupRepo: huiGroupRepository,
            shareRepo: huiShareRepository,
            periodRepo: huiPeriodRepository,
            drawRepo: huiDrawRepository,
            memberRepo: memberRepository,
            auditRepo: auditLogRepository
        )
        self.excelExportService = ExcelExportService()
        self.pngExportService = PNGExportService()
        self.pdfExportService = PDFExportService()
        self.demoDataSeeder = DemoDataSeeder(
            db: database,
            scheduleService: scheduleService,
            settingsRepo: settingsRepository
        )

        let resolvedKeychain = keychain ?? KeychainService()
        self.keychain = resolvedKeychain
        self.encryptionService = EncryptionService()
        self.appLockService = AppLockService(
            keychain: resolvedKeychain,
            encryptionService: encryptionService,
            settingsRepo: settingsRepository
        )
        self.googleAuthService = GoogleAuthService(keychain: resolvedKeychain)
        let resolvedDriveClient = driveClient ?? GoogleDriveService(
            tokenProvider: googleAuthService,
            settingsRepo: settingsRepository
        )
        self.driveClient = resolvedDriveClient

        let prefs = AppPreferences(settingsRepo: settingsRepository)
        self.preferences = prefs

        self.backupService = BackupService(
            database: database,
            encryptionService: encryptionService,
            keychain: resolvedKeychain,
            driveClient: resolvedDriveClient,
            settingsRepo: settingsRepository,
            backupHistoryRepo: backupHistoryRepository,
            groupRepo: huiGroupRepository,
            memberRepo: memberRepository,
            preferences: prefs,
            enableNetworkMonitor: enableNetworkMonitor
        )
        self.restoreService = RestoreService(
            database: database,
            encryptionService: encryptionService,
            driveClient: resolvedDriveClient,
            groupRepo: huiGroupRepository,
            memberRepo: memberRepository,
            settingsRepo: settingsRepository
        )
        self.notificationService = NotificationService(
            periodRepo: huiPeriodRepository,
            settingsRepo: settingsRepository
        )

        // Đánh dấu có thay đổi chưa sao lưu mỗi khi database nghiệp vụ được ghi
        database.addMutationObserver { [weak settingsRepository, weak prefs] in
            try? settingsRepository?.setBool(true, forKey: AppSettingKey.hasPendingBackup)
            Task { @MainActor in
                prefs?.hasPendingBackup = true
            }
        }
    }

    public static func makeLive() -> AppDependencies {
        do {
            let db = try DatabaseService.makePersistent()
            let deps = AppDependencies(database: db)
            deps.backupService.registerBackgroundTask()
            return deps
        } catch {
            AppLogger.shared.error("Failed persistent DB init, falling back to in-memory")
            let fallback = try! DatabaseService.makeInMemory()
            return AppDependencies(database: fallback)
        }
    }

    public static func makeInMemoryForTesting(
        driveClient: (any GoogleDriveClientProtocol)? = nil,
        keychain: KeychainStoring? = nil
    ) -> AppDependencies {
        let db = try! DatabaseService.makeInMemory()
        return AppDependencies(
            database: db,
            keychain: keychain ?? InMemoryKeychainStore(),
            driveClient: driveClient,
            enableNetworkMonitor: false
        )
    }
}
