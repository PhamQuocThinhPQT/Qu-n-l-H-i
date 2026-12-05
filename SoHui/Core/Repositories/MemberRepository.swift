import Foundation
import GRDB

public struct MemberGroupSummary: Equatable, Identifiable, Sendable {
    public let group: HuiGroup
    public let shareCount: Int

    public var id: String { group.id }
}

public struct MemberDrawHistoryItem: Equatable, Identifiable, Sendable {
    public let draw: HuiDraw
    public let groupName: String
    public let periodNumber: Int
    public let openingDate: String
    public let shareNumber: Int

    public var id: String { draw.id }
}

public final class MemberRepository: @unchecked Sendable {
    private let db: DatabaseService

    public init(db: DatabaseService) {
        self.db = db
    }

    public func fetchAll(includeDeleted: Bool = false) throws -> [Member] {
        try db.read { db in
            var query = Member.order(Column("name").collating(.localizedCaseInsensitiveCompare))
            if !includeDeleted {
                query = query.filter(Column("deleted_at") == nil)
            }
            return try query.fetchAll(db)
        }
    }

    public func fetchDeleted() throws -> [Member] {
        try db.read { db in
            try Member
                .filter(Column("deleted_at") != nil)
                .order(Column("deleted_at").desc)
                .fetchAll(db)
        }
    }

    public func fetchById(_ id: String) throws -> Member? {
        try db.read { db in
            try Member.fetchOne(db, key: id)
        }
    }

    public func search(query: String) throws -> [Member] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return try fetchAll()
        }
        let pattern = "%\(trimmed)%"
        return try db.read { db in
            try Member
                .filter(Column("deleted_at") == nil)
                .filter(
                    Column("name").like(pattern) ||
                    Column("nickname").like(pattern) ||
                    Column("phone").like(pattern)
                )
                .order(Column("name").collating(.localizedCaseInsensitiveCompare))
                .fetchAll(db)
        }
    }

    public func findByExactDisplayName(_ name: String, in dbConn: Database) throws -> Member? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return try Member
            .filter(Column("deleted_at") == nil)
            .filter(
                sql: "LOWER(TRIM(COALESCE(nickname, name))) = LOWER(?) OR LOWER(TRIM(name)) = LOWER(?)",
                arguments: [trimmed, trimmed]
            )
            .fetchOne(dbConn)
    }

    public func insert(_ member: Member, in dbConn: Database? = nil) throws {
        if let dbConn {
            try member.insert(dbConn)
        } else {
            try db.write { dbConn in
                try member.insert(dbConn)
            }
        }
    }

    public func update(_ member: Member) throws {
        var updated = member
        updated.updatedAt = VietnamCalendar.nowISOTimestamp()
        try db.write { dbConn in
            try updated.update(dbConn)
        }
    }

    public func softDelete(id: String) throws {
        let now = VietnamCalendar.nowISOTimestamp()
        try db.write { dbConn in
            try dbConn.execute(
                sql: "UPDATE members SET deleted_at = ?, updated_at = ? WHERE id = ?",
                arguments: [now, now, id]
            )
        }
    }

    public func restore(id: String) throws {
        let now = VietnamCalendar.nowISOTimestamp()
        try db.write { dbConn in
            try dbConn.execute(
                sql: "UPDATE members SET deleted_at = NULL, updated_at = ? WHERE id = ?",
                arguments: [now, id]
            )
        }
    }

    public func permanentlyDelete(id: String) throws {
        try db.write { dbConn in
            try Member.deleteOne(dbConn, key: id)
        }
    }

    public func countActive() throws -> Int {
        try db.read { dbConn in
            try Member.filter(Column("deleted_at") == nil).fetchCount(dbConn)
        }
    }

    /// Tổng hợp các dây hụi mà hụi viên đang tham gia kèm số phần trong mỗi dây.
    public func fetchGroupSummaries(forMemberId memberId: String) throws -> [MemberGroupSummary] {
        try db.read { dbConn in
            let rows = try Row.fetchAll(dbConn, sql: """
                SELECT g.*, COUNT(s.id) AS share_count
                FROM hui_groups g
                INNER JOIN hui_shares s ON s.group_id = g.id
                WHERE s.member_id = ? AND g.deleted_at IS NULL
                GROUP BY g.id
                ORDER BY g.updated_at DESC
                """, arguments: [memberId])

            return try rows.map { row in
                let group = try HuiGroup(row: row)
                let count: Int = row["share_count"]
                return MemberGroupSummary(group: group, shareCount: count)
            }
        }
    }

    /// Lịch sử ăn hụi của một hụi viên across tất cả dây hụi.
    public func fetchDrawHistory(forMemberId memberId: String) throws -> [MemberDrawHistoryItem] {
        try db.read { dbConn in
            let rows = try Row.fetchAll(dbConn, sql: """
                SELECT d.*, g.name AS group_name, p.period_number, p.opening_date, s.share_number
                FROM hui_draws d
                INNER JOIN hui_shares s ON s.id = d.share_id
                INNER JOIN hui_groups g ON g.id = d.group_id
                INNER JOIN hui_periods p ON p.id = d.period_id
                WHERE s.member_id = ? AND d.deleted_at IS NULL AND g.deleted_at IS NULL
                ORDER BY p.opening_date DESC, d.created_at DESC
                """, arguments: [memberId])

            return try rows.map { row in
                let draw = try HuiDraw(row: row)
                return MemberDrawHistoryItem(
                    draw: draw,
                    groupName: row["group_name"],
                    periodNumber: row["period_number"],
                    openingDate: row["opening_date"],
                    shareNumber: row["share_number"]
                )
            }
        }
    }
}
