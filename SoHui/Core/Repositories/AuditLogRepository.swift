import Foundation
import GRDB

public final class AuditLogRepository: @unchecked Sendable {
    private let db: DatabaseService

    public init(db: DatabaseService) {
        self.db = db
    }

    public func record(
        entityType: String,
        entityId: String,
        action: AuditAction,
        oldValue: String? = nil,
        newValue: String? = nil,
        in dbConn: Database? = nil
    ) throws {
        let log = AuditLog(
            entityType: entityType,
            entityId: entityId,
            action: action,
            oldValue: oldValue,
            newValue: newValue
        )
        if let dbConn {
            try log.insert(dbConn)
        } else {
            try db.write(notifyBackup: false) { conn in
                try log.insert(conn)
            }
        }
    }

    public func fetchRecent(limit: Int = 100) throws -> [AuditLog] {
        try db.read { dbConn in
            try AuditLog
                .order(Column("created_at").desc)
                .limit(limit)
                .fetchAll(dbConn)
        }
    }

    public func fetchLogs(forGroupId groupId: String, limit: Int = 100) throws -> [AuditLog] {
        try db.read { dbConn in
            try AuditLog
                .filter(
                    Column("entity_id") == groupId ||
                    Column("old_value").like("%\(groupId)%") ||
                    Column("new_value").like("%\(groupId)%")
                )
                .order(Column("created_at").desc)
                .limit(limit)
                .fetchAll(dbConn)
        }
    }
}
