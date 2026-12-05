import Foundation
import GRDB

public struct UpcomingOpeningItem: Equatable, Identifiable, Sendable {
    public let group: HuiGroup
    public let nextPeriod: HuiPeriod

    public var id: String { "\(group.id)_\(nextPeriod.id)" }
}

public final class HuiGroupRepository: @unchecked Sendable {
    private let db: DatabaseService

    public init(db: DatabaseService) {
        self.db = db
    }

    public func fetchAll(status: HuiGroupStatus? = nil, includeDeleted: Bool = false) throws -> [HuiGroup] {
        try db.read { dbConn in
            var query = HuiGroup.order(Column("updated_at").desc)
            if !includeDeleted {
                query = query.filter(Column("deleted_at") == nil)
            }
            if let status {
                query = query.filter(Column("status") == status.rawValue)
            }
            return try query.fetchAll(dbConn)
        }
    }

    public func fetchDeleted() throws -> [HuiGroup] {
        try db.read { dbConn in
            try HuiGroup
                .filter(Column("deleted_at") != nil)
                .order(Column("deleted_at").desc)
                .fetchAll(dbConn)
        }
    }

    public func fetchById(_ id: String) throws -> HuiGroup? {
        try db.read { dbConn in
            try HuiGroup.fetchOne(dbConn, key: id)
        }
    }

    public func count(status: HuiGroupStatus) throws -> Int {
        try db.read { dbConn in
            try HuiGroup
                .filter(Column("deleted_at") == nil)
                .filter(Column("status") == status.rawValue)
                .fetchCount(dbConn)
        }
    }

    public func fetchRecent(limit: Int = 5) throws -> [HuiGroup] {
        try db.read { dbConn in
            try HuiGroup
                .filter(Column("deleted_at") == nil)
                .order(Column("updated_at").desc)
                .limit(limit)
                .fetchAll(dbConn)
        }
    }

    /// Danh sách các dây đang hoạt động có ngày khui gần nhất tính từ `todayISO`.
    public func fetchUpcomingOpenings(fromISODate todayISO: String, limit: Int = 6) throws -> [UpcomingOpeningItem] {
        try db.read { dbConn in
            let rows = try Row.fetchAll(dbConn, sql: """
                SELECT g.*, p.id AS p_id, p.group_id AS p_group_id, p.period_number AS p_period_number,
                       p.opening_date AS p_opening_date, p.status AS p_status, p.notes AS p_notes,
                       p.created_at AS p_created_at, p.updated_at AS p_updated_at
                FROM hui_groups g
                INNER JOIN hui_periods p ON p.group_id = g.id
                WHERE g.deleted_at IS NULL
                  AND g.status = ?
                  AND p.opening_date >= ?
                  AND p.id = (
                      SELECT p2.id FROM hui_periods p2
                      WHERE p2.group_id = g.id AND p2.opening_date >= ?
                      ORDER BY p2.opening_date ASC, p2.period_number ASC
                      LIMIT 1
                  )
                ORDER BY p.opening_date ASC
                LIMIT ?
                """, arguments: [HuiGroupStatus.active.rawValue, todayISO, todayISO, limit])

            return try rows.map { row in
                let group = try HuiGroup(row: row)
                let period = HuiPeriod(
                    id: row["p_id"],
                    groupId: row["p_group_id"],
                    periodNumber: row["p_period_number"],
                    openingDate: row["p_opening_date"],
                    status: HuiPeriodStatus(rawValue: row["p_status"]) ?? .upcoming,
                    notes: row["p_notes"],
                    createdAt: row["p_created_at"],
                    updatedAt: row["p_updated_at"]
                )
                return UpcomingOpeningItem(group: group, nextPeriod: period)
            }
        }
    }

    public func insert(_ group: HuiGroup, in dbConn: Database? = nil) throws {
        if let dbConn {
            try group.insert(dbConn)
        } else {
            try db.write { dbConn in
                try group.insert(dbConn)
            }
        }
    }

    public func update(_ group: HuiGroup, in dbConn: Database? = nil) throws {
        var updated = group
        updated.updatedAt = VietnamCalendar.nowISOTimestamp()
        if let dbConn {
            try updated.update(dbConn)
        } else {
            try db.write { dbConn in
                try updated.update(dbConn)
            }
        }
    }

    public func softDelete(id: String) throws {
        let now = VietnamCalendar.nowISOTimestamp()
        try db.write { dbConn in
            try dbConn.execute(
                sql: "UPDATE hui_groups SET deleted_at = ?, updated_at = ? WHERE id = ?",
                arguments: [now, now, id]
            )
        }
    }

    public func restore(id: String) throws {
        let now = VietnamCalendar.nowISOTimestamp()
        try db.write { dbConn in
            try dbConn.execute(
                sql: "UPDATE hui_groups SET deleted_at = NULL, updated_at = ? WHERE id = ?",
                arguments: [now, id]
            )
        }
    }

    public func permanentlyDelete(id: String) throws {
        try db.write { dbConn in
            try HuiGroup.deleteOne(dbConn, key: id)
        }
    }
}
