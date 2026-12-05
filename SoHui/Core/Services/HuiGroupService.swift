import Foundation
import GRDB

public enum HuiGroupServiceError: LocalizedError {
    case invalidName
    case invalidAmount
    case invalidPeriodCount
    case groupNotFound

    public var errorDescription: String? {
        switch self {
        case .invalidName: return "Vui lòng nhập tên dây hụi."
        case .invalidAmount: return "Số tiền một phần hụi phải lớn hơn 0 đồng."
        case .invalidPeriodCount: return "Số kỳ hụi phải lớn hơn hoặc bằng 1."
        case .groupNotFound: return "Không tìm thấy dây hụi."
        }
    }
}

public struct CreateHuiGroupInput: Sendable {
    public var name: String
    public var amount: Int64
    public var frequencyType: HuiFrequencyType
    public var frequencyValue: Int
    public var startDateISO: String
    public var totalPeriods: Int
    public var allowMultipleDrawsPerShare: Bool
    public var allowMultipleDrawsPerPeriod: Bool
    public var reminderEnabled: Bool
    public var reminderDaysBefore: Int
    public var notes: String?
    public var initialShares: [ShareCreationEntry]

    public init(
        name: String,
        amount: Int64,
        frequencyType: HuiFrequencyType,
        frequencyValue: Int = 1,
        startDateISO: String,
        totalPeriods: Int,
        allowMultipleDrawsPerShare: Bool = false,
        allowMultipleDrawsPerPeriod: Bool = false,
        reminderEnabled: Bool = true,
        reminderDaysBefore: Int = 1,
        notes: String? = nil,
        initialShares: [ShareCreationEntry] = []
    ) {
        self.name = name
        self.amount = amount
        self.frequencyType = frequencyType
        self.frequencyValue = frequencyValue
        self.startDateISO = startDateISO
        self.totalPeriods = totalPeriods
        self.allowMultipleDrawsPerShare = allowMultipleDrawsPerShare
        self.allowMultipleDrawsPerPeriod = allowMultipleDrawsPerPeriod
        self.reminderEnabled = reminderEnabled
        self.reminderDaysBefore = reminderDaysBefore
        self.notes = notes
        self.initialShares = initialShares
    }
}

public struct ShareCreationEntry: Sendable {
    public var existingMemberId: String?
    public var memberName: String
    public var shareCount: Int

    public init(existingMemberId: String? = nil, memberName: String, shareCount: Int = 1) {
        self.existingMemberId = existingMemberId
        self.memberName = memberName
        self.shareCount = max(1, shareCount)
    }
}

public final class HuiGroupService: @unchecked Sendable {
    private let db: DatabaseService
    private let groupRepo: HuiGroupRepository
    private let shareRepo: HuiShareRepository
    private let periodRepo: HuiPeriodRepository
    private let drawRepo: HuiDrawRepository
    private let memberRepo: MemberRepository
    private let auditRepo: AuditLogRepository
    private let scheduleService: HuiScheduleService

    public init(
        db: DatabaseService,
        groupRepo: HuiGroupRepository,
        shareRepo: HuiShareRepository,
        periodRepo: HuiPeriodRepository,
        drawRepo: HuiDrawRepository,
        memberRepo: MemberRepository,
        auditRepo: AuditLogRepository,
        scheduleService: HuiScheduleService
    ) {
        self.db = db
        self.groupRepo = groupRepo
        self.shareRepo = shareRepo
        self.periodRepo = periodRepo
        self.drawRepo = drawRepo
        self.memberRepo = memberRepo
        self.auditRepo = auditRepo
        self.scheduleService = scheduleService
    }

    @discardableResult
    public func createGroup(_ input: CreateHuiGroupInput) throws -> HuiGroup {
        let trimmedName = input.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { throw HuiGroupServiceError.invalidName }
        guard input.amount > 0 else { throw HuiGroupServiceError.invalidAmount }
        guard input.totalPeriods >= 1 else { throw HuiGroupServiceError.invalidPeriodCount }

        let freqValue = max(1, input.frequencyValue)
        let openingDates = scheduleService.generateOpeningDates(
            startDateISO: input.startDateISO,
            frequencyType: input.frequencyType,
            frequencyValue: freqValue,
            totalPeriods: input.totalPeriods
        )
        let endDate = openingDates.last ?? input.startDateISO
        let now = VietnamCalendar.nowISOTimestamp()
        let totalInitialShares = input.initialShares.reduce(0) { $0 + max(1, $1.shareCount) }

        let group = HuiGroup(
            name: trimmedName,
            amount: input.amount,
            frequencyType: input.frequencyType,
            frequencyValue: freqValue,
            startDate: input.startDateISO,
            endDate: endDate,
            totalShares: totalInitialShares,
            totalPeriods: input.totalPeriods,
            status: .active,
            allowMultipleDrawsPerShare: input.allowMultipleDrawsPerShare,
            allowMultipleDrawsPerPeriod: input.allowMultipleDrawsPerPeriod,
            reminderEnabled: input.reminderEnabled,
            reminderDaysBefore: input.reminderDaysBefore,
            notes: input.notes?.trimmingCharacters(in: .whitespacesAndNewlines),
            createdAt: now,
            updatedAt: now
        )

        try db.write { dbConn in
            try groupRepo.insert(group, in: dbConn)

            let periods: [HuiPeriod] = openingDates.enumerated().map { idx, dateISO in
                HuiPeriod(
                    groupId: group.id,
                    periodNumber: idx + 1,
                    openingDate: dateISO,
                    status: .upcoming,
                    createdAt: now,
                    updatedAt: now
                )
            }
            try periodRepo.insertBatch(periods, in: dbConn)

            var shareNum = 1
            var sharesToInsert: [HuiShare] = []
            for entry in input.initialShares {
                let cleanMemberName = entry.memberName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleanMemberName.isEmpty else { continue }

                let memberId: String
                if let existingId = entry.existingMemberId {
                    memberId = existingId
                } else if let matched = try memberRepo.findByExactDisplayName(cleanMemberName, in: dbConn) {
                    memberId = matched.id
                } else {
                    let newMember = Member(name: cleanMemberName, createdAt: now, updatedAt: now)
                    try memberRepo.insert(newMember, in: dbConn)
                    memberId = newMember.id
                }

                for _ in 0..<max(1, entry.shareCount) {
                    sharesToInsert.append(
                        HuiShare(
                            groupId: group.id,
                            memberId: memberId,
                            shareNumber: shareNum,
                            displayOrder: shareNum,
                            createdAt: now,
                            updatedAt: now
                        )
                    )
                    shareNum += 1
                }
            }

            if !sharesToInsert.isEmpty {
                try shareRepo.insertBatch(sharesToInsert, in: dbConn)
                var updatedGroup = group
                updatedGroup.totalShares = sharesToInsert.count
                try updatedGroup.update(dbConn)
            }

            try auditRepo.record(
                entityType: "hui_group",
                entityId: group.id,
                action: .create,
                newValue: "\(group.name) (\(group.totalPeriods) kỳ)",
                in: dbConn
            )
        }

        return try groupRepo.fetchById(group.id) ?? group
    }

    /// Cập nhật thông tin dây hụi. Nếu thay đổi chu kỳ, ngày bắt đầu hoặc số kỳ thì tự đồng bộ lại bảng `hui_periods`
    /// (giữ nguyên dữ liệu ăn hụi của các kỳ còn tồn tại).
    public func updateGroup(
        _ group: HuiGroup,
        regenerateScheduleIfChanged: Bool = true
    ) throws -> HuiGroup {
        let trimmedName = group.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { throw HuiGroupServiceError.invalidName }
        guard group.amount > 0 else { throw HuiGroupServiceError.invalidAmount }
        guard group.totalPeriods >= 1 else { throw HuiGroupServiceError.invalidPeriodCount }

        guard let existing = try groupRepo.fetchById(group.id) else {
            throw HuiGroupServiceError.groupNotFound
        }

        var updated = group
        updated.name = trimmedName
        updated.frequencyValue = max(1, group.frequencyValue)
        updated.updatedAt = VietnamCalendar.nowISOTimestamp()

        let scheduleInputsChanged =
            existing.startDate != updated.startDate ||
            existing.frequencyType != updated.frequencyType ||
            existing.frequencyValue != updated.frequencyValue ||
            existing.totalPeriods != updated.totalPeriods

        try db.write { dbConn in
            if regenerateScheduleIfChanged && scheduleInputsChanged {
                let existingPeriods = try HuiPeriod
                    .filter(Column("group_id") == updated.id)
                    .order(Column("period_number").asc)
                    .fetchAll(dbConn)
                let existingByNumber = Dictionary(uniqueKeysWithValues: existingPeriods.map { ($0.periodNumber, $0) })

                let dates = scheduleService.generateOpeningDates(
                    startDateISO: updated.startDate,
                    frequencyType: updated.frequencyType,
                    frequencyValue: updated.frequencyValue,
                    totalPeriods: updated.totalPeriods
                )

                // Xóa các kỳ vượt quá tổng số kỳ mới (nếu thu hẹp số kỳ)
                if updated.totalPeriods < existingPeriods.count {
                    try dbConn.execute(
                        sql: "DELETE FROM hui_periods WHERE group_id = ? AND period_number > ?",
                        arguments: [updated.id, updated.totalPeriods]
                    )
                }

                for (index, dateISO) in dates.enumerated() {
                    let num = index + 1
                    if var current = existingByNumber[num] {
                        current.openingDate = dateISO
                        current.updatedAt = updated.updatedAt
                        try current.update(dbConn)
                    } else {
                        let newPeriod = HuiPeriod(
                            groupId: updated.id,
                            periodNumber: num,
                            openingDate: dateISO,
                            status: .upcoming,
                            createdAt: updated.updatedAt,
                            updatedAt: updated.updatedAt
                        )
                        try newPeriod.insert(dbConn)
                    }
                }
                updated.endDate = dates.last ?? updated.startDate
            }

            try updated.update(dbConn)
            try auditRepo.record(
                entityType: "hui_group",
                entityId: updated.id,
                action: .update,
                oldValue: existing.name,
                newValue: updated.name,
                in: dbConn
            )
        }

        return updated
    }

    /// Sao chép dây hụi sang một dây mới: giữ nguyên cấu hình, danh sách hụi viên và thứ tự phần hụi;
    /// tự sinh lịch khui mới từ ngày bắt đầu mới (mặc định hôm nay), không mang dữ liệu ăn hụi cũ.
    @discardableResult
    public func duplicateGroup(
        sourceGroupId: String,
        newName: String? = nil,
        newStartDateISO: String = VietnamCalendar.todayISODate()
    ) throws -> HuiGroup {
        guard let source = try groupRepo.fetchById(sourceGroupId) else {
            throw HuiGroupServiceError.groupNotFound
        }
        let sourceShares = try shareRepo.fetchShares(groupId: sourceGroupId)
        let members = try memberRepo.fetchAll(includeDeleted: true)
        let membersById = Dictionary(uniqueKeysWithValues: members.map { ($0.id, $0) })

        let entries: [ShareCreationEntry] = sourceShares.map { share in
            let name = membersById[share.memberId]?.displayName ?? "Hụi viên"
            return ShareCreationEntry(existingMemberId: share.memberId, memberName: name, shareCount: 1)
        }

        let targetName = (newName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? newName!.trimmingCharacters(in: .whitespacesAndNewlines)
            : "\(source.name) (Bản sao)"

        return try createGroup(
            CreateHuiGroupInput(
                name: targetName,
                amount: source.amount,
                frequencyType: source.frequencyType,
                frequencyValue: source.frequencyValue,
                startDateISO: newStartDateISO,
                totalPeriods: source.totalPeriods,
                allowMultipleDrawsPerShare: source.allowMultipleDrawsPerShare,
                allowMultipleDrawsPerPeriod: source.allowMultipleDrawsPerPeriod,
                reminderEnabled: source.reminderEnabled,
                reminderDaysBefore: source.reminderDaysBefore,
                notes: source.notes,
                initialShares: entries
            )
        )
    }

    public func updateGroupStatus(groupId: String, status: HuiGroupStatus) throws {
        guard var group = try groupRepo.fetchById(groupId) else {
            throw HuiGroupServiceError.groupNotFound
        }
        let oldStatus = group.status
        group.status = status
        try db.write { dbConn in
            try groupRepo.update(group, in: dbConn)
            try auditRepo.record(
                entityType: "hui_group",
                entityId: groupId,
                action: .update,
                oldValue: oldStatus.rawValue,
                newValue: status.rawValue,
                in: dbConn
            )
        }
    }

    public func softDeleteGroup(groupId: String) throws {
        try groupRepo.softDelete(id: groupId)
        try auditRepo.record(entityType: "hui_group", entityId: groupId, action: .delete)
    }

    public func restoreGroup(groupId: String) throws {
        try groupRepo.restore(id: groupId)
        try auditRepo.record(entityType: "hui_group", entityId: groupId, action: .restore)
    }

    public func permanentlyDeleteGroup(groupId: String) throws {
        try groupRepo.permanentlyDelete(id: groupId)
    }

    public func updatePeriodOpeningDate(periodId: String, newDateISO: String) throws {
        try periodRepo.updateOpeningDate(periodId: periodId, newOpeningDateISO: newDateISO)
    }

    /// Tạo mô hình báo cáo dùng chung cho cả Grid UI, Excel (.xlsx), PDF và PNG.
    public func buildReportModel(groupId: String) throws -> HuiGridReportModel {
        guard let group = try groupRepo.fetchById(groupId) else {
            throw HuiGroupServiceError.groupNotFound
        }
        let shares = try shareRepo.fetchShares(groupId: groupId)
        let periods = try periodRepo.fetchPeriods(groupId: groupId)
        let draws = try drawRepo.fetchDraws(groupId: groupId, includeDeleted: false)
        let members = try memberRepo.fetchAll(includeDeleted: true)
        let membersById = Dictionary(uniqueKeysWithValues: members.map { ($0.id, $0) })

        return HuiGridReportModel.build(
            group: group,
            shares: shares,
            membersById: membersById,
            periods: periods,
            draws: draws
        )
    }
}
