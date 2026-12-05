import Foundation
import Network
import BackgroundTasks

public enum BackupServiceError: LocalizedError {
    case missingBackupPassword
    case wifiRequiredButUnavailable
    case offlineQueued

    public var errorDescription: String? {
        switch self {
        case .missingBackupPassword:
            return "Vui lòng đặt mật khẩu mã hóa sao lưu trước khi tải lên Google Drive."
        case .wifiRequiredButUnavailable:
            return "Đang bật chế độ chỉ sao lưu qua Wi-Fi. Bản sao lưu sẽ tự động tải lên khi có Wi-Fi."
        case .offlineQueued:
            return "Đang ngoại tuyến. Thay đổi đã được đưa vào hàng đợi và sẽ tự động sao lưu khi có mạng."
        }
    }
}

/// Quản lý sao lưu tự động và thủ công:
/// - Debounce khi người dùng thao tác liên tiếp.
/// - Tạo snapshot SQLite an toàn (Online Backup API, hỗ trợ WAL), mã hóa AES-256-GCM ngoài Main Thread.
/// - Theo dõi mạng (`NWPathMonitor`), tôn trọng "Chỉ sao lưu qua Wi-Fi".
/// - Retry với exponential backoff khi lỗi tạm thời; cắt tỉa bản cũ theo cấu hình (7/15/30/90) chỉ sau khi bản mới thành công.
@MainActor
public final class BackupService: ObservableObject {
    public static let backgroundTaskIdentifier = "com.personal.sohui.backup"

    @Published public private(set) var isBackingUp: Bool = false
    @Published public private(set) var isOnline: Bool = true
    @Published public private(set) var isOnWiFi: Bool = true
    @Published public private(set) var lastErrorMessage: String?
    @Published public var autoBackupEnabled: Bool
    @Published public var wifiOnlyBackup: Bool
    @Published public var retentionPolicy: BackupRetentionPolicy

    private let database: DatabaseService
    private let encryptionService: EncryptionService
    private let keychain: KeychainStoring
    private let driveClient: any GoogleDriveClientProtocol
    private let settingsRepo: SettingsRepository
    private let backupHistoryRepo: BackupHistoryRepository
    private let groupRepo: HuiGroupRepository
    private let memberRepo: MemberRepository
    private let preferences: AppPreferences

    private var pathMonitor: NWPathMonitor?
    private var debounceTask: Task<Void, Never>?
    private var retryAttempt: Int = 0
    private let retryDelaysSeconds: [UInt64] = [5, 15, 45, 120, 300]

    public init(
        database: DatabaseService,
        encryptionService: EncryptionService,
        keychain: KeychainStoring,
        driveClient: any GoogleDriveClientProtocol,
        settingsRepo: SettingsRepository,
        backupHistoryRepo: BackupHistoryRepository,
        groupRepo: HuiGroupRepository,
        memberRepo: MemberRepository,
        preferences: AppPreferences,
        enableNetworkMonitor: Bool = true
    ) {
        self.database = database
        self.encryptionService = encryptionService
        self.keychain = keychain
        self.driveClient = driveClient
        self.settingsRepo = settingsRepo
        self.backupHistoryRepo = backupHistoryRepo
        self.groupRepo = groupRepo
        self.memberRepo = memberRepo
        self.preferences = preferences

        self.autoBackupEnabled = settingsRepo.getBool(forKey: AppSettingKey.autoBackupEnabled, defaultValue: false)
        self.wifiOnlyBackup = settingsRepo.getBool(forKey: AppSettingKey.wifiOnlyBackup, defaultValue: false)
        let savedRetention = settingsRepo.getInt(forKey: AppSettingKey.backupRetentionCount, defaultValue: BackupRetentionPolicy.thirty.rawValue)
        self.retentionPolicy = BackupRetentionPolicy(rawValue: savedRetention) ?? .thirty

        database.addMutationObserver { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduleDebouncedAutoBackup()
            }
        }

        if enableNetworkMonitor {
            startNetworkMonitoring()
        }
    }

    public var hasBackupPassword: Bool {
        guard let pass = keychain.string(forKey: KeychainKey.backupPassword) else { return false }
        return !pass.isEmpty
    }

    public func setBackupPassword(_ password: String) throws {
        let trimmed = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw EncryptionServiceError.emptyPassword }
        try keychain.setString(trimmed, forKey: KeychainKey.backupPassword)
    }

    public func setAutoBackupEnabled(_ enabled: Bool) {
        autoBackupEnabled = enabled
        try? settingsRepo.setBool(enabled, forKey: AppSettingKey.autoBackupEnabled)
        preferences.autoBackupEnabled = enabled
        if enabled {
            scheduleDebouncedAutoBackup(delaySeconds: 1)
        }
    }

    public func setWifiOnlyBackup(_ wifiOnly: Bool) {
        wifiOnlyBackup = wifiOnly
        try? settingsRepo.setBool(wifiOnly, forKey: AppSettingKey.wifiOnlyBackup)
    }

    public func setRetentionPolicy(_ policy: BackupRetentionPolicy) {
        retentionPolicy = policy
        try? settingsRepo.setInt(policy.rawValue, forKey: AppSettingKey.backupRetentionCount)
    }

    /// Kích hoạt kiểm tra đồng bộ khi mở lại app nếu vẫn còn thay đổi chưa sao lưu.
    public func triggerPendingBackupIfNeeded() {
        guard autoBackupEnabled else { return }
        let hasPending = settingsRepo.getBool(forKey: AppSettingKey.hasPendingBackup, defaultValue: false)
        if hasPending {
            scheduleDebouncedAutoBackup(delaySeconds: 2)
        }
    }

    public func scheduleDebouncedAutoBackup(delaySeconds: UInt64 = 8) {
        guard autoBackupEnabled else { return }
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delaySeconds * 1_000_000_000)
            guard !Task.isCancelled else { return }
            _ = try? await self?.performBackup(isAutomatic: true)
        }
    }

    /// Tạo tệp sao lưu mã hóa thủ công lưu ra thiết bị (chia sẻ qua ứng dụng Tệp).
    public func exportManualBackupFile(password: String) async throws -> URL {
        let (encryptedData, _) = try await createEncryptedSnapshotPayload(password: password)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("SoHuiManualBackups", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = Self.makeTimestampForFileName()
        let fileURL = SafeFileNamer.uniqueFileURL(in: dir, fileName: "sohui_\(stamp).backup")
        try encryptedData.write(to: fileURL, options: .atomic)
        return fileURL
    }

    /// Thực hiện sao lưu lên Google Drive (dùng chung cho Sao lưu ngay & Tự động).
    @discardableResult
    public func performBackup(isAutomatic: Bool) async throws -> BackupHistoryRecord {
        if isBackingUp {
            throw BackupServiceError.offlineQueued
        }
        guard let password = keychain.string(forKey: KeychainKey.backupPassword), !password.isEmpty else {
            let err = BackupServiceError.missingBackupPassword
            lastErrorMessage = err.localizedDescription
            throw err
        }

        if !isOnline {
            let err = BackupServiceError.offlineQueued
            lastErrorMessage = err.localizedDescription
            if isAutomatic { scheduleRetryIfApplicable() }
            throw err
        }
        if isAutomatic && wifiOnlyBackup && !isOnWiFi {
            let err = BackupServiceError.wifiRequiredButUnavailable
            lastErrorMessage = err.localizedDescription
            throw err
        }

        isBackingUp = true
        lastErrorMessage = nil
        defer { isBackingUp = false }

        let fileName = "sohui_\(Self.makeTimestampForFileName()).backup"
        var historyRecord = BackupHistoryRecord(
            backupFilename: fileName,
            checksum: "",
            schemaVersion: DatabaseMigrations.currentSchemaVersion,
            status: .pending
        )

        do {
            let (encryptedData, metadata) = try await createEncryptedSnapshotPayload(password: password)
            let encryptedChecksum = encryptionService.sha256Hex(of: encryptedData)
            historyRecord = BackupHistoryRecord(
                id: historyRecord.id,
                backupFilename: fileName,
                fileSize: Int64(encryptedData.count),
                checksum: encryptedChecksum,
                schemaVersion: metadata.schemaVersion,
                status: .uploading
            )
            try? backupHistoryRepo.save(historyRecord)

            let structure = try await driveClient.ensureFolderStructure()
            let existingFiles = try await driveClient.listBackupFiles(inFolder: structure.backupFolderId)
            let latestExisting = existingFiles.first(where: { $0.name == "sohui_latest.backup" })

            // 1. Tải bản lịch sử có timestamp
            let uploadedVersion = try await driveClient.uploadBackupFile(
                fileName: fileName,
                data: encryptedData,
                folderId: structure.backupFolderId,
                existingFileId: nil
            )

            // 2. Cập nhật file sohui_latest.backup
            _ = try await driveClient.uploadBackupFile(
                fileName: "sohui_latest.backup",
                data: encryptedData,
                folderId: structure.backupFolderId,
                existingFileId: latestExisting?.id
            )

            let uploadedAt = VietnamCalendar.nowISOTimestamp()
            historyRecord.googleDriveFileId = uploadedVersion.id
            historyRecord.uploadedAt = uploadedAt
            historyRecord.status = .success
            historyRecord.errorMessage = nil
            try? backupHistoryRepo.save(historyRecord)

            try? settingsRepo.setBool(false, forKey: AppSettingKey.hasPendingBackup)
            try? settingsRepo.setValue(uploadedAt, forKey: AppSettingKey.lastBackupTimestamp)
            preferences.refreshBackupFlags()
            retryAttempt = 0

            // 3. Chỉ xóa các bản sao lưu lịch sử cũ SAU KHI bản mới đã được xác nhận thành công
            await pruneOldBackups(inFolder: structure.backupFolderId)

            AppLogger.shared.info("Google Drive backup succeeded")
            return historyRecord
        } catch {
            historyRecord.status = .failed
            historyRecord.errorMessage = error.localizedDescription
            try? backupHistoryRepo.save(historyRecord)
            lastErrorMessage = error.localizedDescription

            if isAutomatic, let driveErr = error as? GoogleDriveError, driveErr.isTransientRetryable {
                scheduleRetryIfApplicable()
            }
            throw error
        }
    }

    // MARK: - Background Task Support

    public func registerBackgroundTask() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.backgroundTaskIdentifier, using: nil) { [weak self] task in
            guard let bgTask = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor [weak self] in
                guard let self else {
                    bgTask.setTaskCompleted(success: false)
                    return
                }
                bgTask.expirationHandler = {
                    bgTask.setTaskCompleted(success: false)
                }
                do {
                    _ = try await self.performBackup(isAutomatic: true)
                    bgTask.setTaskCompleted(success: true)
                } catch {
                    bgTask.setTaskCompleted(success: false)
                }
            }
        }
    }

    public func scheduleBackgroundSyncIfPending() {
        guard autoBackupEnabled,
              settingsRepo.getBool(forKey: AppSettingKey.hasPendingBackup, defaultValue: false) else {
            return
        }
        let request = BGProcessingTaskRequest(identifier: Self.backgroundTaskIdentifier)
        request.requiresNetworkConnectivity = true
        request.requiresExternalPower = false
        try? BGTaskScheduler.shared.submit(request)
    }

    // MARK: - Private Helpers

    private func createEncryptedSnapshotPayload(password: String) async throws -> (Data, BackupEnvelopeMetadata) {
        let dbService = self.database
        let encService = self.encryptionService
        let schemaVer = (try? dbService.currentSchemaVersion()) ?? DatabaseMigrations.currentSchemaVersion
        let activeGroups = (try? groupRepo.fetchAll(includeDeleted: true).count) ?? 0
        let activeMembers = (try? memberRepo.fetchAll(includeDeleted: true).count) ?? 0

        return try await Task.detached(priority: .userInitiated) {
            let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("SoHuiSnap_\(UUID().uuidString)", isDirectory: true)
            let snapURL = tempDir.appendingPathComponent("snapshot.sqlite")
            defer { try? FileManager.default.removeItem(at: tempDir) }

            try dbService.createConsistentSnapshot(to: snapURL)
            let rawData = try Data(contentsOf: snapURL)
            return try encService.encrypt(
                databaseData: rawData,
                password: password,
                schemaVersion: schemaVer,
                groupCount: activeGroups,
                memberCount: activeMembers
            )
        }.value
    }

    private func pruneOldBackups(inFolder folderId: String) async {
        do {
            let allFiles = try await driveClient.listBackupFiles(inFolder: folderId)
            let versionedFiles = allFiles
                .filter { $0.name != "sohui_latest.backup" && $0.name.hasPrefix("sohui_") && $0.name.hasSuffix(".backup") }
                .sorted { ($0.modifiedTime ?? $0.name) > ($1.modifiedTime ?? $1.name) }

            let keepCount = retentionPolicy.rawValue
            guard versionedFiles.count > keepCount else { return }

            for obsolete in versionedFiles.dropFirst(keepCount) {
                try? await driveClient.deleteFile(fileId: obsolete.id)
            }
        } catch {
            AppLogger.shared.warning("Prune old Drive backups failed")
        }
    }

    private func scheduleRetryIfApplicable() {
        guard retryAttempt < retryDelaysSeconds.count else { return }
        let delay = retryDelaysSeconds[retryAttempt]
        retryAttempt += 1
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
            guard !Task.isCancelled else { return }
            _ = try? await self?.performBackup(isAutomatic: true)
        }
    }

    private func startNetworkMonitoring() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let online = (path.status == .satisfied)
            let wifi = path.usesInterfaceType(.wifi)
            Task { @MainActor [weak self] in
                guard let self else { return }
                let becameOnline = !self.isOnline && online
                self.isOnline = online
                self.isOnWiFi = wifi
                if becameOnline {
                    self.triggerPendingBackupIfNeeded()
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.personal.sohui.network"))
        self.pathMonitor = monitor
    }

    private static func makeTimestampForFileName() -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = VietnamCalendar.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd_HHmmss"
        return f.string(from: Date())
    }
}
