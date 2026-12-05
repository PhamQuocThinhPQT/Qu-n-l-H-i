import Foundation
import GRDB

public final class HuiDrawRepository: @unchecked Sendable {
    private let db: DatabaseService

    public init(db: DatabaseService) {
        self.db = db
    }

    public func fetchDraws(groupId: String, includeDeleted: Bool = false) throws -> [HuiDraw] {
        try db.read { dbConn in
            var query = HuiDraw.filter(Column("group_id") == groupId)
            if !includeDeleted {
                query = query.filter(Column("deleted_at") == nil)
            }
            return try query.order(Column("created_at").asc).fetchAll(dbConn)
        }
    }

    public func fetchActiveDrawsForShare(groupId: String, shareId: String, in dbConn: Database) throws -> [HuiDraw] {
        try HuiDraw
            .filter(Column("group_id") == groupId)
            .filter(Column("share_id") == shareId)
            .filter(Column("deleted_at") == nil)
            .fetchAll(dbConn)
    }

    public func fetchActiveDrawsForPeriod(groupId: String, periodId: String, in dbConn: Database) throws -> [HuiDraw] {
        try HuiDraw
            .filter(Column("group_id") == groupId)
            .filter(Column("period_id") == periodId)
            .filter(Column("deleted_at") == nil)
            .fetchAll(dbConn)
    }

    public func fetchById(_ id: String) throws -> HuiDraw? {
        try db.read { dbConn in
            try HuiDraw.fetchOne(dbConn, key: id)
        }
    }

    public func insertBatch(_ draws: [HuiDraw], in dbConn: Database? = nil) throws {
        let block: (Database) throws -> Void = { conn in
            for draw in draws {
                try draw.insert(conn)
            }
        }
        if let dbConn {
            try block(dbConn)
        } else {
            try db.write(block)
        }
    }
}
