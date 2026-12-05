import Foundation
import GRDB

/// Bộ dữ liệu mẫu theo Mục 17:
/// - Dây: "Hụi tháng 1 triệu", 1.000.000 đồng, 30 phần, 30 kỳ (20/10/2026 – 20/03/2029), hằng tháng.
/// - Đúng 30 phần theo danh sách yêu cầu và 8 kỳ ăn hụi mẫu không trùng phần.
/// - Không tự động thêm vào dữ liệu thật nếu người dùng không yêu cầu.
public final class DemoDataSeeder: @unchecked Sendable {
    public static let demoGroupId = "DEMO_GROUP_THANG_1TR"

    public static let demoShareNames: [String] = [
        "Bé Yến",      // 1
        "Bé Yến",      // 2
        "Bé Yến",      // 3
        "Bé Yến",      // 4
        "Chị Hồng",    // 5
        "Chị Hồng",    // 6
        "Chị Đàm",     // 7
        "Chị Linh",    // 8
        "Lan Đại",     // 9
        "Em Hiền",     // 10
        "Em Hiền",     // 11
        "Chị Hạnh",    // 12
        "Chị Hạnh",    // 13
        "Chị Hạnh",    // 14
        "Chị Hạnh",    // 15
        "Chị Hạnh",    // 16
        "Chị Hạnh",    // 17
        "Chị Hạnh",    // 18
        "Chị Hạnh",    // 19
        "Chị Phượng",  // 20
        "Chị Phượng",  // 21
        "Chị Phượng",  // 22
        "Chị Phượng",  // 23
        "Trí Phúc",    // 24
        "Chị Nô",      // 25
        "Chị Hồng Cháo", // 26
        "Nhung",       // 27
        "Anh Tâm",     // 28
        "Chị Mai",     // 29
        "Cô Dung"      // 30
    ]

    /// 8 kỳ ăn hụi mẫu đầu tiên: (shareNumber, periodNumber, receivedAmountVND)
    public static let sampleDraws: [(shareNumber: Int, periodNumber: Int, amount: Int64)] = [
        (9, 1, 800_000),   // Lan Đại - Kỳ 1
        (1, 2, 820_000),   // Bé Yến (phần 1) - Kỳ 2
        (7, 3, 900_000),   // Chị Đàm - Kỳ 3
        (5, 4, 850_000),   // Chị Hồng (phần 1) - Kỳ 4
        (8, 5, 920_000),   // Chị Linh - Kỳ 5
        (10, 6, 860_000),  // Em Hiền (phần 1) - Kỳ 6
        (20, 7, 880_000),  // Chị Phượng (phần 1) - Kỳ 7
        (12, 8, 850_000)   // Chị Hạnh (phần 1) - Kỳ 8
    ]

    private let db: DatabaseService
    private let scheduleService: HuiScheduleService
    private let settingsRepo: SettingsRepository

    public init(db: DatabaseService, scheduleService: HuiScheduleService, settingsRepo: SettingsRepository) {
        self.db = db
        self.scheduleService = scheduleService
        self.settingsRepo = settingsRepo
    }

    public func isDemoDataPresent() throws -> Bool {
        try db.read { dbConn in
            let count = try HuiGroup
                .filter(Column("id") == Self.demoGroupId)
                .filter(Column("deleted_at") == nil)
                .fetchCount(dbConn)
            return count > 0
        }
    }

    public func enableDemoData() throws {
        if try isDemoDataPresent() {
            try settingsRepo.setBool(true, forKey: AppSettingKey.demoDataEnabled)
            return
        }

        let startDate = "2026-10-20"
        let totalPeriods = 30
        let openingDates = scheduleService.generateOpeningDates(
            startDateISO: startDate,
            frequencyType: .monthly,
            frequencyValue: 1,
            totalPeriods: totalPeriods
        )
        let endDate = openingDates.last ?? "2029-03-20"
        let now = VietnamCalendar.nowISOTimestamp()

        try db.write(notifyBackup: false) { dbConn in
            // Xóa tàn dư cũ nếu từng soft-delete
            try dbConn.execute(sql: "DELETE FROM hui_groups WHERE id = ?", arguments: [Self.demoGroupId])

            let group = HuiGroup(
                id: Self.demoGroupId,
                name: "Hụi tháng 1 triệu",
                amount: 1_000_000,
                frequencyType: .monthly,
                frequencyValue: 1,
                startDate: startDate,
                endDate: endDate,
                totalShares: Self.demoShareNames.count,
                totalPeriods: totalPeriods,
                status: .active,
                allowMultipleDrawsPerShare: false,
                allowMultipleDrawsPerPeriod: false,
                reminderEnabled: true,
                reminderDaysBefore: 1,
                notes: "Dữ liệu mẫu kiểm thử 30 phần × 30 kỳ",
                createdAt: now,
                updatedAt: now
            )
            try group.insert(dbConn)

            // Tạo hoặc tái sử dụng hụi viên theo tên duy nhất
            var membersByName: [String: Member] = [:]
            for uniqueName in Self.demoShareNames where membersByName[uniqueName] == nil {
                if let existing = try Member
                    .filter(Column("deleted_at") == nil)
                    .filter(Column("name") == uniqueName)
                    .fetchOne(dbConn) {
                    membersByName[uniqueName] = existing
                } else {
                    let memberId = "DEMO_MEMBER_\(SafeFileNamer.sanitizeComponent(uniqueName))"
                    let member = Member(
                        id: memberId,
                        name: uniqueName,
                        nickname: nil,
                        phone: nil,
                        notes: "Thành viên dữ liệu mẫu",
                        createdAt: now,
                        updatedAt: now
                    )
                    try member.save(dbConn)
                    membersByName[uniqueName] = member
                }
            }

            // Tạo 30 phần hụi
            var sharesByNumber: [Int: HuiShare] = [:]
            for (idx, name) in Self.demoShareNames.enumerated() {
                let shareNumber = idx + 1
                guard let member = membersByName[name] else { continue }
                let share = HuiShare(
                    id: "DEMO_SHARE_\(shareNumber)",
                    groupId: Self.demoGroupId,
                    memberId: member.id,
                    shareNumber: shareNumber,
                    displayOrder: shareNumber,
                    createdAt: now,
                    updatedAt: now
                )
                try share.insert(dbConn)
                sharesByNumber[shareNumber] = share
            }

            // Tạo 30 kỳ khui
            var periodsByNumber: [Int: HuiPeriod] = [:]
            for (idx, dateISO) in openingDates.enumerated() {
                let periodNumber = idx + 1
                let period = HuiPeriod(
                    id: "DEMO_PERIOD_\(periodNumber)",
                    groupId: Self.demoGroupId,
                    periodNumber: periodNumber,
                    openingDate: dateISO,
                    status: periodNumber <= 8 ? .completed : .upcoming,
                    createdAt: now,
                    updatedAt: now
                )
                try period.insert(dbConn)
                periodsByNumber[periodNumber] = period
            }

            // Tạo 8 kỳ ăn hụi mẫu
            for sample in Self.sampleDraws {
                guard let share = sharesByNumber[sample.shareNumber],
                      let period = periodsByNumber[sample.periodNumber] else { continue }
                let draw = HuiDraw(
                    id: "DEMO_DRAW_\(sample.periodNumber)",
                    groupId: Self.demoGroupId,
                    shareId: share.id,
                    periodId: period.id,
                    receivedAmount: sample.amount,
                    notes: "Dữ liệu mẫu kỳ \(sample.periodNumber)",
                    createdAt: now,
                    updatedAt: now
                )
                try draw.insert(dbConn)
            }
        }

        try settingsRepo.setBool(true, forKey: AppSettingKey.demoDataEnabled)
    }

    public func disableDemoData() throws {
        try db.write(notifyBackup: false) { dbConn in
            try dbConn.execute(sql: "DELETE FROM hui_groups WHERE id = ?", arguments: [Self.demoGroupId])
            // Chỉ xóa member mẫu nếu không còn tham gia dây hụi thật nào khác
            try dbConn.execute(sql: """
                DELETE FROM members
                WHERE id LIKE 'DEMO_MEMBER_%'
                  AND id NOT IN (SELECT DISTINCT member_id FROM hui_shares)
                """)
        }
        try settingsRepo.setBool(false, forKey: AppSettingKey.demoDataEnabled)
    }
}
