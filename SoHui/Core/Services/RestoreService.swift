import Foundation

public struct RestoreBackupPreview: Identifiable, Equatable, Sendable {
    public let id: String
    public let sourceName: String
    public let remoteFile: DriveRemoteFile?
    public let localFileURL: URL?
    public let encryptedData: Data
    public let metadata: BackupEnvelopeMetadata
    public let encryptedFileSize: Int64

    public init(
        id: String = UUID().uuidString,
        sourceName: String,
        remoteFile: DriveRemoteFile? = nil,
        localFileURL: URL? = nil,
        encryptedData: Data,
        metadata: BackupEnvelopeMetadata
    ) {
        self.id = id
        self.sourceName = sourceName
        self.remoteFile = remoteFile
        self.localFileURL = localFileURL
        self.encryptedData = encryptedData
        self.metadata = metadata
        self.encryptedFileSize = Int64(encryptedData.count)
    }
}

public enum RestoreServiceError: LocalizedError {
    case localDataConflictRequiresConfirmation
    case noBackupsFound

    public var errorDescription: String? {
        switch self {
        case .localDataConflictRequiresConfirmation:
            return "Thiết bị hiện đang có dữ liệu. Vui lòng xác nhận trước khi thay thế bằng bản sao lưu."
        case .noBackupsFound:
            return "Không tìm thấy bản sao lưu nào trong thư mục Sổ Hụi/Backup trên Google Drive."
        }
    }
}

/// Khôi phục cơ sở dữ liệu từ Google Drive hoặc từ tệp `.backup` thủ công trong ứng dụng Tệp:
/// - Kiểm tra tính toàn vẹn AES-GCM + SHA-256 + SQLite integrity_check.
/// - Không tự ghi đè dữ liệu local khi phát hiện xung đột.
/// - Tự động lưu một bản snapshot an toàn của dữ liệu hiện tại trước khi thay thế.
@MainActor
public final class RestoreService: ObservableObject {
    @Published public private(set) var isRestoring: Bool = false

    private let database: DatabaseService
    private let encryptionService: EncryptionService
    private let driveClient: any GoogleDriveClientProtocol
    private let groupRepo: HuiGroupRepository
    private let memberRepo: MemberRepository
    private let settingsRepo: SettingsRepository

    public init(
        database: DatabaseService,
        encryptionService: EncryptionService,
        driveClient: any GoogleDriveClientProtocol,
        groupRepo: HuiGroupRepository,
        memberRepo: MemberRepository,
        settingsRepo: SettingsRepository
    ) {
        self.database = database
        self.encryptionService = encryptionService
        self.driveClient = driveClient
        self.groupRepo = groupRepo
        self.memberRepo = memberRepo
        self.settingsRepo = settingsRepo
    }

    public func hasLocalDataConflict() -> Bool {
        let groupCount = (try? groupRepo.fetchAll(includeDeleted: true).count) ?? 0
        let memberCount = (try? memberRepo.fetchAll(includeDeleted: true).count) ?? 0
        return groupCount > 0 || memberCount > 0
    }

    public func listDriveBackups() async throws -> [DriveRemoteFile] {
        let structure = try await driveClient.ensureFolderStructure()
        let files = try await driveClient.listBackupFiles(inFolder: structure.backupFolderId)
        return files.filter { $0.name.hasSuffix(".backup") }
    }

    public func downloadAndInspectDriveBackup(_ remoteFile: DriveRemoteFile) async throws -> RestoreBackupPreview {
        let data = try await driveClient.downloadFile(fileId: remoteFile.id)
        let metadata = try encryptionService.inspectMetadata(from: data)
        return RestoreBackupPreview(
            id: remoteFile.id,
            sourceName: remoteFile.name,
            remoteFile: remoteFile,
            encryptedData: data,
            metadata: metadata
        )
    }

    public func inspectLocalBackupFile(at url: URL) throws -> RestoreBackupPreview {
        let data = try Data(contentsOf: url)
        let metadata = try encryptionService.inspectMetadata(from: data)
        return RestoreBackupPreview(
            sourceName: url.lastPathComponent,
            localFileURL: url,
            encryptedData: data,
            metadata: metadata
        )
    }

    /// Thực thi khôi phục. Nếu thiết bị hiện có dữ liệu và `allowOverwriteLocalData == false` sẽ chặn lại để hỏi xác nhận.
    /// Trả về URL bản sao lưu an toàn của dữ liệu trước khi thay thế (nếu có).
    @discardableResult
    public func restore(
        preview: RestoreBackupPreview,
        password: String,
        allowOverwriteLocalData: Bool
    ) async throws -> URL? {
        if hasLocalDataConflict() && !allowOverwriteLocalData {
            throw RestoreServiceError.localDataConflictRequiresConfirmation
        }

        isRestoring = true
        defer { isRestoring = false }

        let encService = self.encryptionService
        let decrypted = try await Task.detached(priority: .userInitiated) {
            try encService.decrypt(encryptedData: preview.encryptedData, password: password)
        }.value

        // Tạo bản sao lưu an toàn của dữ liệu local hiện tại trước khi ghi đè
        var safetySnapshotURL: URL?
        if hasLocalDataConflict() {
            let safetyDir = FileManager.default.temporaryDirectory.appendingPathComponent("SoHuiSafetySnapshots", isDirectory: true)
            try FileManager.default.createDirectory(at: safetyDir, withIntermediateDirectories: true)
            let target = SafeFileNamer.uniqueFileURL(in: safetyDir, fileName: "truoc_khoi_phuc.sqlite")
            try database.createConsistentSnapshot(to: target)
            safetySnapshotURL = target
        }

        let tempRestoreDir = FileManager.default.temporaryDirectory.appendingPathComponent("SoHuiRestore_\(UUID().uuidString)", isDirectory: true)
        let tempDBURL = tempRestoreDir.appendingPathComponent("restore.sqlite")
        defer { try? FileManager.default.removeItem(at: tempRestoreDir) }

        try FileManager.default.createDirectory(at: tempRestoreDir, withIntermediateDirectories: true)
        try decrypted.databaseData.write(to: tempDBURL, options: .atomic)

        try database.restoreFromSnapshot(at: tempDBURL)
        try? settingsRepo.setBool(false, forKey: AppSettingKey.hasPendingBackup)
        return safetySnapshotURL
    }
}
