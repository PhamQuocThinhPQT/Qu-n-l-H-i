import Foundation
import GRDB

public enum DrawConflict: Equatable, Identifiable, Sendable {
    case shareAlreadyDrew(existingDraw: HuiDraw, otherPeriodNumber: Int, otherOpeningDate: String)
    case periodAlreadyHasWinner(existingDraw: HuiDraw, otherShareOrder: Int, otherMemberName: String)

    public var id: String {
        switch self {
        case .shareAlreadyDrew(let d, _, _): return "share_\(d.id)"
        case .periodAlreadyHasWinner(let d, _, _): return "period_\(d.id)"
        }
    }

    public var message: String {
        switch self {
        case .shareAlreadyDrew(let draw, let periodNumber, let dateISO):
            let dateStr = VietnamCalendar.formatFullSlash(dateISO)
            let amtStr = CurrencyFormatter.formatFull(draw.receivedAmount)
            return "Phần hụi này đã ăn ở Kỳ \(periodNumber) (\(dateStr)) với số tiền \(amtStr)."
        case .periodAlreadyHasWinner(let draw, let shareOrder, let memberName):
            let amtStr = CurrencyFormatter.formatFull(draw.receivedAmount)
            return "Kỳ này đã có Phần \(shareOrder) (\(memberName)) ăn \(amtStr)."
        }
    }
}

public enum HuiDrawServiceError: LocalizedError {
    case invalidAmount
    case groupNotFound
    case drawNotFound
    case conflictDetected([DrawConflict])
    case cannotUndo(String)

    public var errorDescription: String? {
        switch self {
        case .invalidAmount:
            return "Số tiền ăn hụi phải lớn hơn 0 đồng."
        case .groupNotFound:
            return "Không tìm thấy dây hụi."
        case .drawNotFound:
            return "Không tìm thấy dữ liệu ăn hụi."
        case .conflictDetected(let conflicts):
            return conflicts.map(\.message).joined(separator: "\n")
        case .cannotUndo(let msg):
            return "Không thể hoàn tác: \(msg)"
        }
    }
}

public struct DrawAuditSnapshot: Codable, Sendable {
    public let draw: HuiDraw
    public let memberName: String
    public let shareOrder: Int
    public let periodNumber: Int
    public let openingDate: String
}

public struct DrawAuditDisplayItem: Identifiable, Equatable, Sendable {
    public let log: AuditLog
    public let summary: String
    public let canUndo: Bool

    public var id: String { log.id }
}

/// Quản lý ghi nhận, sửa, xóa dấu ăn hụi, kiểm tra nghiệp vụ trùng phần/kỳ và lịch sử hoàn tác.
public final class HuiDrawService: @unchecked Sendable {
    private let db: DatabaseService
    private let groupRepo: HuiGroupRepository
    private let shareRepo: HuiShareRepository
    private let periodRepo: HuiPeriodRepository
    private let drawRepo: HuiDrawRepository
    private let memberRepo: MemberRepository
    private let auditRepo: AuditLogRepository

    public init(
        db: DatabaseService,
        groupRepo: HuiGroupRepository,
        shareRepo: HuiShareRepository,
        periodRepo: HuiPeriodRepository,
        drawRepo: HuiDrawRepository,
        memberRepo: MemberRepository,
        auditRepo: AuditLogRepository
    ) {
        self.db = db
        self.groupRepo = groupRepo
        self.shareRepo = shareRepo
        self.periodRepo = periodRepo
        self.drawRepo = drawRepo
        self.memberRepo = memberRepo
        self.auditRepo = auditRepo
    }

    public func validateConflicts(
        groupId: String,
        shareId: String,
        periodId: String,
        editingDrawId: String? = nil
    ) throws -> [DrawConflict] {
        guard let group = try groupRepo.fetchById(groupId) else {
            throw HuiDrawServiceError.groupNotFound
        }

        return try db.read { dbConn in
            try Self.findConflicts(
                in: dbConn,
                group: group,
                shareId: shareId,
                periodId: periodId,
                editingDrawId: editingDrawId
            )
        }
    }

    /// Ghi nhận hoặc sửa dấu ăn hụi.
    /// - Parameter replaceConflicts: `false` -> ném `.conflictDetected` nếu vi phạm quy tắc mặc định;
    ///   `true` (sau khi người dùng xác nhận) -> xóa mềm các bản ghi xung đột cũ rồi lưu bản ghi mới.
    @discardableResult
    public func saveDraw(
        groupId: String,
        shareId: String,
        periodId: String,
        receivedAmount: Int64,
        notes: String?,
        editingDrawId: String? = nil,
        replaceConflicts: Bool = false
    ) throws -> HuiDraw {
        guard receivedAmount > 0 else {
            throw HuiDrawServiceError.invalidAmount
        }
        guard let group = try groupRepo.fetchById(groupId) else {
            throw HuiDrawServiceError.groupNotFound
        }

        let cleanNotes = notes?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedNotes = cleanNotes?.isEmpty == true ? nil : cleanNotes
        let now = VietnamCalendar.nowISOTimestamp()

        return try db.write { dbConn in
            let conflicts = try Self.findConflicts(
                in: dbConn,
                group: group,
                shareId: shareId,
                periodId: periodId,
                editingDrawId: editingDrawId
            )

            if !conflicts.isEmpty && !replaceConflicts {
                throw HuiDrawServiceError.conflictDetected(conflicts)
            }

            // Nếu người dùng đã xác nhận ghi đè dữ liệu cũ xung đột, xóa mềm chúng và lưu snapshot để hoàn tác
            if replaceConflicts && !conflicts.isEmpty {
                var replacedIds = Set<String>()
                for conflict in conflicts {
                    let targetDraw: HuiDraw
                    switch conflict {
                    case .shareAlreadyDrew(let d, _, _): targetDraw = d
                    case .periodAlreadyHasWinner(let d, _, _): targetDraw = d
                    }
                    guard !replacedIds.contains(targetDraw.id) else { continue }
                    replacedIds.insert(targetDraw.id)

                    let oldSnapshot = try Self.makeSnapshot(draw: targetDraw, in: dbConn)
                    try dbConn.execute(
                        sql: "UPDATE hui_draws SET deleted_at = ?, updated_at = ? WHERE id = ?",
                        arguments: [now, now, targetDraw.id]
                    )
                    try Self.refreshPeriodStatus(periodId: targetDraw.periodId, in: dbConn, now: now)
                    try Self.insertAudit(
                        dbConn: dbConn,
                        entityId: targetDraw.id,
                        action: .delete,
                        oldSnapshot: oldSnapshot,
                        newSnapshot: nil
                    )
                }
            }

            let savedDraw: HuiDraw
            if let editingId = editingDrawId,
               var existing = try HuiDraw.fetchOne(dbConn, key: editingId),
               existing.deletedAt == nil {
                let oldSnapshot = try Self.makeSnapshot(draw: existing, in: dbConn)
                let oldPeriodId = existing.periodId

                existing.shareId = shareId
                existing.periodId = periodId
                existing.receivedAmount = receivedAmount
                existing.notes = normalizedNotes
                existing.updatedAt = now
                try existing.update(dbConn)

                if oldPeriodId != periodId {
                    try Self.refreshPeriodStatus(periodId: oldPeriodId, in: dbConn, now: now)
                }
                try Self.refreshPeriodStatus(periodId: periodId, in: dbConn, now: now)

                let newSnapshot = try Self.makeSnapshot(draw: existing, in: dbConn)
                try Self.insertAudit(
                    dbConn: dbConn,
                    entityId: existing.id,
                    action: .update,
                    oldSnapshot: oldSnapshot,
                    newSnapshot: newSnapshot
                )
                savedDraw = existing
            } else {
                // Nếu tồn tại bản ghi khác cùng ô (shareId, periodId) khi cho phép ăn nhiều lần hoặc trùng sau sửa
                let newDraw = HuiDraw(
                    groupId: groupId,
                    shareId: shareId,
                    periodId: periodId,
                    receivedAmount: receivedAmount,
                    notes: normalizedNotes,
                    createdAt: now,
                    updatedAt: now
                )
                try newDraw.insert(dbConn)
                try Self.refreshPeriodStatus(periodId: periodId, in: dbConn, now: now)

                let newSnapshot = try Self.makeSnapshot(draw: newDraw, in: dbConn)
                try Self.insertAudit(
                    dbConn: dbConn,
                    entityId: newDraw.id,
                    action: .create,
                    oldSnapshot: nil,
                    newSnapshot: newSnapshot
                )
                savedDraw = newDraw
            }

            try dbConn.execute(
                sql: "UPDATE hui_groups SET updated_at = ? WHERE id = ?",
                arguments: [now, groupId]
            )
            return savedDraw
        }
    }

    public func deleteDraw(drawId: String) throws {
        let now = VietnamCalendar.nowISOTimestamp()
        try db.write { dbConn in
            guard let existing = try HuiDraw.fetchOne(dbConn, key: drawId),
                  existing.deletedAt == nil else {
                throw HuiDrawServiceError.drawNotFound
            }

            let oldSnapshot = try Self.makeSnapshot(draw: existing, in: dbConn)
            try dbConn.execute(
                sql: "UPDATE hui_draws SET deleted_at = ?, updated_at = ? WHERE id = ?",
                arguments: [now, now, drawId]
            )
            try Self.refreshPeriodStatus(periodId: existing.periodId, in: dbConn, now: now)
            try dbConn.execute(
                sql: "UPDATE hui_groups SET updated_at = ? WHERE id = ?",
                arguments: [now, existing.groupId]
            )
            try Self.insertAudit(
                dbConn: dbConn,
                entityId: existing.id,
                action: .delete,
                oldSnapshot: oldSnapshot,
                newSnapshot: nil
            )
        }
    }

    public func fetchAuditHistory(groupId: String, limit: Int = 80) throws -> [DrawAuditDisplayItem] {
        try db.read { dbConn in
            let logs = try AuditLog
                .filter(Column("entity_type") == "hui_draw")
                .order(Column("created_at").desc)
                .limit(limit * 2)
                .fetchAll(dbConn)

            let decoder = JSONDecoder()
            var items: [DrawAuditDisplayItem] = []

            for log in logs {
                let oldSnap = log.oldValue.flatMap { try? decoder.decode(DrawAuditSnapshot.self, from: Data($0.utf8)) }
                let newSnap = log.newValue.flatMap { try? decoder.decode(DrawAuditSnapshot.self, from: Data($0.utf8)) }

                let belongsToGroup = (oldSnap?.draw.groupId == groupId) || (newSnap?.draw.groupId == groupId)
                guard belongsToGroup else { continue }

                let summary: String
                switch log.action {
                case .create:
                    if let n = newSnap {
                        summary = "Nhập ăn hụi: \(n.memberName) (Phần \(n.shareOrder)) – Kỳ \(n.periodNumber): \(CurrencyFormatter.formatFull(n.draw.receivedAmount))"
                    } else {
                        summary = "Nhập ăn hụi mới"
                    }
                case .update:
                    if let o = oldSnap, let n = newSnap {
                        summary = "Sửa ăn hụi: \(n.memberName) (Phần \(n.shareOrder)) – Kỳ \(n.periodNumber) từ \(CurrencyFormatter.formatCompact(o.draw.receivedAmount)) thành \(CurrencyFormatter.formatCompact(n.draw.receivedAmount))"
                    } else {
                        summary = "Cập nhật dấu ăn hụi"
                    }
                case .delete:
                    if let o = oldSnap {
                        summary = "Xóa dấu ăn hụi: \(o.memberName) (Phần \(o.shareOrder)) – Kỳ \(o.periodNumber) (\(CurrencyFormatter.formatCompact(o.draw.receivedAmount)))"
                    } else {
                        summary = "Xóa dấu ăn hụi"
                    }
                case .restore:
                    if let n = newSnap {
                        summary = "Hoàn tác / Khôi phục: \(n.memberName) (Phần \(n.shareOrder)) – Kỳ \(n.periodNumber)"
                    } else {
                        summary = "Khôi phục dấu ăn hụi"
                    }
                }

                let canUndo = (oldSnap != nil || newSnap != nil) && log.action != .restore
                items.append(DrawAuditDisplayItem(log: log, summary: summary, canUndo: canUndo))
                if items.count >= limit { break }
            }

            return items
        }
    }

    /// Hoàn tác một thao tác tạo/sửa/xóa ăn hụi dựa trên snapshot trong `audit_logs`.
    public func undoAuditLog(logId: String) throws {
        let now = VietnamCalendar.nowISOTimestamp()
        let decoder = JSONDecoder()

        try db.write { dbConn in
            guard let log = try AuditLog.fetchOne(dbConn, key: logId), log.entityType == "hui_draw" else {
                throw HuiDrawServiceError.cannotUndo("Không tìm thấy lịch sử thao tác.")
            }

            let oldSnap = log.oldValue.flatMap { try? decoder.decode(DrawAuditSnapshot.self, from: Data($0.utf8)) }
            let newSnap = log.newValue.flatMap { try? decoder.decode(DrawAuditSnapshot.self, from: Data($0.utf8)) }

            switch log.action {
            case .create:
                guard let created = newSnap?.draw else {
                    throw HuiDrawServiceError.cannotUndo("Thiếu dữ liệu bản ghi.")
                }
                try dbConn.execute(
                    sql: "UPDATE hui_draws SET deleted_at = ?, updated_at = ? WHERE id = ?",
                    arguments: [now, now, created.id]
                )
                try Self.refreshPeriodStatus(periodId: created.periodId, in: dbConn, now: now)
                try Self.insertAudit(
                    dbConn: dbConn,
                    entityId: created.id,
                    action: .restore,
                    oldSnapshot: newSnap,
                    newSnapshot: nil
                )

            case .update:
                guard let oldDraw = oldSnap?.draw, let newDraw = newSnap?.draw else {
                    throw HuiDrawServiceError.cannotUndo("Thiếu dữ liệu trước khi sửa.")
                }
                var reverted = oldDraw
                reverted.deletedAt = nil
                reverted.updatedAt = now
                try reverted.save(dbConn)
                if oldDraw.periodId != newDraw.periodId {
                    try Self.refreshPeriodStatus(periodId: newDraw.periodId, in: dbConn, now: now)
                }
                try Self.refreshPeriodStatus(periodId: oldDraw.periodId, in: dbConn, now: now)
                try Self.insertAudit(
                    dbConn: dbConn,
                    entityId: reverted.id,
                    action: .restore,
                    oldSnapshot: newSnap,
                    newSnapshot: oldSnap
                )

            case .delete:
                guard let deletedDraw = oldSnap?.draw else {
                    throw HuiDrawServiceError.cannotUndo("Thiếu dữ liệu trước khi xóa.")
                }
                // Đảm bảo không có ô trùng đang hoạt động tại (share_id, period_id)
                let duplicateCellExists = try Bool.fetchOne(dbConn, sql: """
                    SELECT EXISTS(
                        SELECT 1 FROM hui_draws
                        WHERE group_id = ? AND share_id = ? AND period_id = ? AND deleted_at IS NULL AND id != ?
                    )
                    """, arguments: [deletedDraw.groupId, deletedDraw.shareId, deletedDraw.periodId, deletedDraw.id]) ?? false

                if duplicateCellExists {
                    throw HuiDrawServiceError.cannotUndo("Ô này hiện đã có dữ liệu mới, vui lòng xóa dữ liệu mới trước khi hoàn tác.")
                }

                var restored = deletedDraw
                restored.deletedAt = nil
                restored.updatedAt = now
                try restored.save(dbConn)
                try Self.refreshPeriodStatus(periodId: restored.periodId, in: dbConn, now: now)
                try Self.insertAudit(
                    dbConn: dbConn,
                    entityId: restored.id,
                    action: .restore,
                    oldSnapshot: nil,
                    newSnapshot: oldSnap
                )

            case .restore:
                throw HuiDrawServiceError.cannotUndo("Thao tác này đã là hoàn tác.")
            }
        }
    }

    // MARK: - Private Helpers

    private static func findConflicts(
        in dbConn: Database,
        group: HuiGroup,
        shareId: String,
        periodId: String,
        editingDrawId: String?
    ) throws -> [DrawConflict] {
        var conflicts: [DrawConflict] = []

        // 1. Kiểm tra một phần hụi chỉ được ăn một lần (nếu chưa bật ngoại lệ)
        if !group.allowMultipleDrawsPerShare {
            let shareDraws = try HuiDraw
                .filter(Column("group_id") == group.id)
                .filter(Column("share_id") == shareId)
                .filter(Column("deleted_at") == nil)
                .fetchAll(dbConn)

            for draw in shareDraws where draw.id != editingDrawId {
                let otherPeriod = try HuiPeriod.fetchOne(dbConn, key: draw.periodId)
                conflicts.append(.shareAlreadyDrew(
                    existingDraw: draw,
                    otherPeriodNumber: otherPeriod?.periodNumber ?? 0,
                    otherOpeningDate: otherPeriod?.openingDate ?? ""
                ))
            }
        }

        // 2. Kiểm tra một kỳ chỉ có một phần ăn (nếu chưa bật ngoại lệ)
        if !group.allowMultipleDrawsPerPeriod {
            let periodDraws = try HuiDraw
                .filter(Column("group_id") == group.id)
                .filter(Column("period_id") == periodId)
                .filter(Column("deleted_at") == nil)
                .fetchAll(dbConn)

            for draw in periodDraws where draw.id != editingDrawId {
                let otherShare = try HuiShare.fetchOne(dbConn, key: draw.shareId)
                let member = try otherShare.flatMap { try Member.fetchOne(dbConn, key: $0.memberId) }
                conflicts.append(.periodAlreadyHasWinner(
                    existingDraw: draw,
                    otherShareOrder: otherShare?.displayOrder ?? otherShare?.shareNumber ?? 0,
                    otherMemberName: member?.displayName ?? "Hụi viên"
                ))
            }
        }

        return conflicts
    }

    private static func refreshPeriodStatus(periodId: String, in dbConn: Database, now: String) throws {
        let activeCount = try HuiDraw
            .filter(Column("period_id") == periodId)
            .filter(Column("deleted_at") == nil)
            .fetchCount(dbConn)
        let status = activeCount > 0 ? HuiPeriodStatus.completed.rawValue : HuiPeriodStatus.upcoming.rawValue
        try dbConn.execute(
            sql: "UPDATE hui_periods SET status = ?, updated_at = ? WHERE id = ?",
            arguments: [status, now, periodId]
        )
    }

    private static func makeSnapshot(draw: HuiDraw, in dbConn: Database) throws -> DrawAuditSnapshot {
        let share = try HuiShare.fetchOne(dbConn, key: draw.shareId)
        let member = try share.flatMap { try Member.fetchOne(dbConn, key: $0.memberId) }
        let period = try HuiPeriod.fetchOne(dbConn, key: draw.periodId)
        return DrawAuditSnapshot(
            draw: draw,
            memberName: member?.displayName ?? "Không rõ",
            shareOrder: share?.displayOrder ?? share?.shareNumber ?? 0,
            periodNumber: period?.periodNumber ?? 0,
            openingDate: period?.openingDate ?? ""
        )
    }

    private static func insertAudit(
        dbConn: Database,
        entityId: String,
        action: AuditAction,
        oldSnapshot: DrawAuditSnapshot?,
        newSnapshot: DrawAuditSnapshot?
    ) throws {
        let encoder = JSONEncoder()
        let oldStr = oldSnapshot.flatMap { try? encoder.encode($0) }.flatMap { String(data: $0, encoding: .utf8) }
        let newStr = newSnapshot.flatMap { try? encoder.encode($0) }.flatMap { String(data: $0, encoding: .utf8) }
        let log = AuditLog(
            entityType: "hui_draw",
            entityId: entityId,
            action: action,
            oldValue: oldStr,
            newValue: newStr
        )
        try log.insert(dbConn)
    }
}
