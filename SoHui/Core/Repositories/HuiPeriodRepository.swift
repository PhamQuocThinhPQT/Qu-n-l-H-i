import Foundation
import GRDB

public final class HuiPeriodRepository: @unchecked Sendable {
    private let db: DatabaseService

    public init(db: DatabaseService) {
        self.db = db
    }

    public func fetchPeriods(groupId: String) throws -> [HuiPeriod] {
        try db.read { dbConn in
            try HuiPeriod
                .filter(Column("group_id") == groupId)
                .order(Column("period_number").asc)
                .fetchAll(dbConn)
        }
    }

    public func fetchPeriod(id: String) throws -> HuiPeriod? {
        try db.read { dbConn in
            try HuiPeriod.fetchOne(dbConn, key: id)
        }
    }

    public func insertBatch(_ periods: [HuiPeriod], in dbConn: Database? = nil) throws {
        let block: (Database) throws -> Void = { conn in
            for period in periods {
                try period.insert(conn)
            }
        }
        if let dbConn {
            try block(dbConn)
        } else {
            try db.write(block)
        }
    }

    public func replaceAll(groupId: String, periods: [HuiPeriod], in dbConn: Database) throws {
        try dbConn.execute(sql: "DELETE FROM hui_periods WHERE group_id = ?", arguments: [groupId])
        for period in periods {
            try period.insert(dbConn)
        }
    }

    public func updateOpeningDate(periodId: String, newOpeningDateISO: String) throws {
        let now = VietnamCalendar.nowISOTimestamp()
        try db.write { dbConn in
            guard let period = try HuiPeriod.fetchOne(dbConn, key: periodId) else { return }
            try dbConn.execute(
                sql: "UPDATE hui_periods SET opening_date = ?, updated_at = ? WHERE id = ?",
                arguments: [newOpeningDateISO, now, periodId]
            )
            // Nếu là kỳ cuối hoặc ngày kết thúc thay đổi thì cập nhật lại end_date của dây hụi
            if let maxDate = try String.fetchOne(
                dbConn,
                sql: "SELECT MAX(opening_date) FROM hui_periods WHERE group_id = ?",
                arguments: [period.groupId]
            ) {
                try dbConn.execute(
                    sql: "UPDATE hui_groups SET end_date = ?, updated_at = ? WHERE id = ?",
                    arguments: [maxDate, now, period.groupId]
                )
            }
        }
    }

    public func fetchNextOpeningPeriod(groupId: String, fromISODate todayISO: String) throws -> HuiPeriod? {
        try db.read { dbConn in
            try HuiPeriod
                .filter(Column("group_id") == groupId)
                .filter(Column("opening_date") >= todayISO)
                .order(Column("opening_date").asc, Column("period_number").asc)
                .fetchOne(dbConn)
        }
    }

    public func fetchAllUpcomingPeriodsAcrossActiveGroups(fromISODate todayISO: String, limit: Int = 60) throws -> [(HuiGroup, HuiPeriod)] {
        try db.read { dbConn in
            let rows = try Row.fetchAll(dbConn, sql: """
                SELECT g.*, p.id AS p_id, p.group_id AS p_group_id, p.period_number AS p_period_number,
                       p.opening_date AS p_opening_date, p.status AS p_status, p.notes AS p_notes,
                       p.created_at AS p_created_at, p.updated_at AS p_updated_at
                FROM hui_periods p
                INNER JOIN hui_groups g ON g.id = p.group_id
                WHERE g.deleted_at IS NULL
                  AND g.status = ?
                  AND g.reminder_enabled = 1
                  AND p.opening_date >= ?
                ORDER BY p.opening_date ASC, p.period_number ASC
                LIMIT ?
                """, arguments: [HuiGroupStatus.active.rawValue, todayISO, limit])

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
                return (group, period)
            }
        }
    }
}
