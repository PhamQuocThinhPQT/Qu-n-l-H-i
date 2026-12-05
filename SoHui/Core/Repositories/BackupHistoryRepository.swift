import Foundation
import GRDB

public final class BackupHistoryRepository: @unchecked Sendable {
    private let db: DatabaseService

    public init(db: DatabaseService) {
        self.db = db
    }

    public func fetchAll(limit: Int = 100) throws -> [BackupHistoryRecord] {
        try db.read { dbConn in
            try BackupHistoryRecord
                .order(Column("created_at").desc)
                .limit(limit)
                .fetchAll(dbConn)
        }
    }

    public func fetchLatestSuccessful() throws -> BackupHistoryRecord? {
        try db.read { dbConn in
            try BackupHistoryRecord
                .filter(Column("status") == BackupStatus.success.rawValue)
                .order(Column("uploaded_at").desc, Column("created_at").desc)
                .fetchOne(dbConn)
        }
    }

    public func save(_ record: BackupHistoryRecord) throws {
        try db.write(notifyBackup: false) { dbConn in
            try record.save(dbConn)
        }
    }
}
