import Foundation
import GRDB

public struct BackupHistoryRecord: Codable, Identifiable, Equatable, Hashable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "backup_history"

    public var id: String
    public var backupFilename: String
    public var googleDriveFileId: String?
    public var createdAt: String
    public var uploadedAt: String?
    public var fileSize: Int64
    public var checksum: String
    public var schemaVersion: Int
    public var status: BackupStatus
    public var errorMessage: String?

    public init(
        id: String = UUID().uuidString,
        backupFilename: String,
        googleDriveFileId: String? = nil,
        createdAt: String = VietnamCalendar.nowISOTimestamp(),
        uploadedAt: String? = nil,
        fileSize: Int64 = 0,
        checksum: String,
        schemaVersion: Int,
        status: BackupStatus,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.backupFilename = backupFilename
        self.googleDriveFileId = googleDriveFileId
        self.createdAt = createdAt
        self.uploadedAt = uploadedAt
        self.fileSize = fileSize
        self.checksum = checksum
        self.schemaVersion = schemaVersion
        self.status = status
        self.errorMessage = errorMessage
    }

    public enum CodingKeys: String, CodingKey {
        case id
        case backupFilename = "backup_filename"
        case googleDriveFileId = "google_drive_file_id"
        case createdAt = "created_at"
        case uploadedAt = "uploaded_at"
        case fileSize = "file_size"
        case checksum
        case schemaVersion = "schema_version"
        case status
        case errorMessage = "error_message"
    }
}
