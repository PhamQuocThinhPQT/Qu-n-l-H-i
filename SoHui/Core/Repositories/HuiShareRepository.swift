import Foundation
import GRDB

public final class HuiShareRepository: @unchecked Sendable {
    private let db: DatabaseService

    public init(db: DatabaseService) {
        self.db = db
    }

    public func fetchShares(groupId: String) throws -> [HuiShare] {
        try db.read { dbConn in
            try HuiShare
                .filter(Column("group_id") == groupId)
                .order(Column("display_order").asc, Column("share_number").asc)
                .fetchAll(dbConn)
        }
    }

    public func fetchShare(id: String) throws -> HuiShare? {
        try db.read { dbConn in
            try HuiShare.fetchOne(dbConn, key: id)
        }
    }

    public func insertBatch(_ shares: [HuiShare], in dbConn: Database? = nil) throws {
        let block: (Database) throws -> Void = { conn in
            for share in shares {
                try share.insert(conn)
            }
        }
        if let dbConn {
            try block(dbConn)
        } else {
            try db.write(block)
        }
    }

    public func delete(id: String) throws {
        try db.write { dbConn in
            guard let existing = try HuiShare.fetchOne(dbConn, key: id) else { return }
            try HuiShare.deleteOne(dbConn, key: id)
            let count = try HuiShare.filter(Column("group_id") == existing.groupId).fetchCount(dbConn)
            try dbConn.execute(
                sql: "UPDATE hui_groups SET total_shares = ?, updated_at = ? WHERE id = ?",
                arguments: [count, VietnamCalendar.nowISOTimestamp(), existing.groupId]
            )
        }
    }

    public func reorder(groupId: String, orderedShareIds: [String]) throws {
        let now = VietnamCalendar.nowISOTimestamp()
        try db.write { dbConn in
            for (index, shareId) in orderedShareIds.enumerated() {
                try dbConn.execute(
                    sql: "UPDATE hui_shares SET display_order = ?, updated_at = ? WHERE id = ? AND group_id = ?",
                    arguments: [index + 1, now, shareId, groupId]
                )
            }
            try dbConn.execute(
                sql: "UPDATE hui_groups SET updated_at = ? WHERE id = ?",
                arguments: [now, groupId]
            )
        }
    }

    public func nextShareNumber(groupId: String, in dbConn: Database) throws -> Int {
        let maxNum = try Int.fetchOne(
            dbConn,
            sql: "SELECT COALESCE(MAX(share_number), 0) FROM hui_shares WHERE group_id = ?",
            arguments: [groupId]
        ) ?? 0
        return maxNum + 1
    }

    public func nextDisplayOrder(groupId: String, in dbConn: Database) throws -> Int {
        let maxOrder = try Int.fetchOne(
            dbConn,
            sql: "SELECT COALESCE(MAX(display_order), 0) FROM hui_shares WHERE group_id = ?",
            arguments: [groupId]
        ) ?? 0
        return maxOrder + 1
    }
}
