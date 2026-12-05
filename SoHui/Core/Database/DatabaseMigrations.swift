import Foundation
import GRDB

/// Quản lý toàn bộ schema và nâng cấp phiên bản SQLite an toàn, không làm mất dữ liệu cũ.
public enum DatabaseMigrations {
    public static let currentSchemaVersion = 1

    public static func makeMigrator() -> DatabaseMigrator {
        var migrator = DatabaseMigrator()

        #if DEBUG
        // Không tự xóa DB khi schema thay đổi để kiểm chứng đường dẫn migration thật
        migrator.eraseDatabaseOnSchemaChange = false
        #endif

        migrator.registerMigration("v1_initial_schema") { db in
            // 1. Bảng members
            try db.create(table: "members") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("nickname", .text)
                t.column("phone", .text)
                t.column("notes", .text)
                t.column("created_at", .text).notNull()
                t.column("updated_at", .text).notNull()
                t.column("deleted_at", .text)
            }
            try db.create(index: "idx_members_name", on: "members", columns: ["name"])
            try db.create(index: "idx_members_deleted_at", on: "members", columns: ["deleted_at"])

            // 2. Bảng hui_groups
            try db.create(table: "hui_groups") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("amount", .integer).notNull()
                t.column("frequency_type", .text).notNull()
                t.column("frequency_value", .integer).notNull().defaults(to: 1)
                t.column("start_date", .text).notNull()
                t.column("end_date", .text).notNull()
                t.column("total_shares", .integer).notNull()
                t.column("total_periods", .integer).notNull()
                t.column("status", .text).notNull().defaults(to: HuiGroupStatus.active.rawValue)
                t.column("allow_multiple_draws_per_share", .boolean).notNull().defaults(to: false)
                t.column("allow_multiple_draws_per_period", .boolean).notNull().defaults(to: false)
                t.column("reminder_enabled", .boolean).notNull().defaults(to: true)
                t.column("reminder_days_before", .integer).notNull().defaults(to: 1)
                t.column("notes", .text)
                t.column("created_at", .text).notNull()
                t.column("updated_at", .text).notNull()
                t.column("deleted_at", .text)
            }
            try db.create(index: "idx_hui_groups_status", on: "hui_groups", columns: ["status"])
            try db.create(index: "idx_hui_groups_deleted_at", on: "hui_groups", columns: ["deleted_at"])
            try db.create(index: "idx_hui_groups_updated_at", on: "hui_groups", columns: ["updated_at"])

            // 3. Bảng hui_shares
            try db.create(table: "hui_shares") { t in
                t.column("id", .text).primaryKey()
                t.column("group_id", .text).notNull().references("hui_groups", onDelete: .cascade)
                t.column("member_id", .text).notNull().references("members", onDelete: .restrict)
                t.column("share_number", .integer).notNull()
                t.column("display_order", .integer).notNull()
                t.column("notes", .text)
                t.column("created_at", .text).notNull()
                t.column("updated_at", .text).notNull()
                t.uniqueKey(["group_id", "share_number"])
            }
            try db.create(index: "idx_hui_shares_group_order", on: "hui_shares", columns: ["group_id", "display_order"])
            try db.create(index: "idx_hui_shares_member", on: "hui_shares", columns: ["member_id"])

            // 4. Bảng hui_periods
            try db.create(table: "hui_periods") { t in
                t.column("id", .text).primaryKey()
                t.column("group_id", .text).notNull().references("hui_groups", onDelete: .cascade)
                t.column("period_number", .integer).notNull()
                t.column("opening_date", .text).notNull()
                t.column("status", .text).notNull().defaults(to: HuiPeriodStatus.upcoming.rawValue)
                t.column("notes", .text)
                t.column("created_at", .text).notNull()
                t.column("updated_at", .text).notNull()
                t.uniqueKey(["group_id", "period_number"])
            }
            try db.create(index: "idx_hui_periods_group_num", on: "hui_periods", columns: ["group_id", "period_number"])
            try db.create(index: "idx_hui_periods_opening_date", on: "hui_periods", columns: ["opening_date"])

            // 5. Bảng hui_draws
            try db.create(table: "hui_draws") { t in
                t.column("id", .text).primaryKey()
                t.column("group_id", .text).notNull().references("hui_groups", onDelete: .cascade)
                t.column("share_id", .text).notNull().references("hui_shares", onDelete: .cascade)
                t.column("period_id", .text).notNull().references("hui_periods", onDelete: .cascade)
                t.column("received_amount", .integer).notNull()
                t.column("notes", .text)
                t.column("created_at", .text).notNull()
                t.column("updated_at", .text).notNull()
                t.column("deleted_at", .text)
            }
            try db.create(index: "idx_hui_draws_group_deleted", on: "hui_draws", columns: ["group_id", "deleted_at"])
            try db.create(index: "idx_hui_draws_share", on: "hui_draws", columns: ["share_id"])
            try db.create(index: "idx_hui_draws_period", on: "hui_draws", columns: ["period_id"])
            // Không cho phép hai bản ghi chưa xóa nằm cùng 1 ô (share_id, period_id)
            try db.execute(sql: """
                CREATE UNIQUE INDEX idx_hui_draws_unique_active_cell
                ON hui_draws (group_id, share_id, period_id)
                WHERE deleted_at IS NULL
                """)

            // 6. Bảng backup_history
            try db.create(table: "backup_history") { t in
                t.column("id", .text).primaryKey()
                t.column("backup_filename", .text).notNull()
                t.column("google_drive_file_id", .text)
                t.column("created_at", .text).notNull()
                t.column("uploaded_at", .text)
                t.column("file_size", .integer).notNull().defaults(to: 0)
                t.column("checksum", .text).notNull()
                t.column("schema_version", .integer).notNull()
                t.column("status", .text).notNull()
                t.column("error_message", .text)
            }
            try db.create(index: "idx_backup_history_created", on: "backup_history", columns: ["created_at"])

            // 7. Bảng app_settings
            try db.create(table: "app_settings") { t in
                t.column("key", .text).primaryKey()
                t.column("value", .text).notNull()
                t.column("updated_at", .text).notNull()
            }

            // 8. Bảng audit_logs
            try db.create(table: "audit_logs") { t in
                t.column("id", .text).primaryKey()
                t.column("entity_type", .text).notNull()
                t.column("entity_id", .text).notNull()
                t.column("action", .text).notNull()
                t.column("old_value", .text)
                t.column("new_value", .text)
                t.column("created_at", .text).notNull()
            }
            try db.create(index: "idx_audit_logs_entity", on: "audit_logs", columns: ["entity_type", "entity_id"])
            try db.create(index: "idx_audit_logs_created", on: "audit_logs", columns: ["created_at"])
        }

        return migrator
    }
}
