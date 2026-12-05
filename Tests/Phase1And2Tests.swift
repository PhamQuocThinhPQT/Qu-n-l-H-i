import XCTest
@testable import SoHui

@MainActor
final class Phase1And2Tests: XCTestCase {
    private var deps: AppDependencies!

    override func setUp() async throws {
        deps = AppDependencies.makeInMemoryForTesting()
    }

    override func tearDown() async throws {
        deps = nil
    }

    func testScheduleMonthlyHandlesShortMonthsAndLeapYear() {
        // Bắt đầu 31/01/2024 (năm nhuận) -> 29/02 -> 31/03 -> 30/04 -> 31/05 -> 28/02/2025
        let dates = deps.scheduleService.generateOpeningDates(
            startDateISO: "2024-01-31",
            frequencyType: .monthly,
            frequencyValue: 1,
            totalPeriods: 14
        )
        XCTAssertEqual(dates.count, 14)
        XCTAssertEqual(dates[0], "2024-01-31")
        XCTAssertEqual(dates[1], "2024-02-29")
        XCTAssertEqual(dates[2], "2024-03-31")
        XCTAssertEqual(dates[3], "2024-04-30")
        XCTAssertEqual(dates[4], "2024-05-31")
        XCTAssertEqual(dates[13], "2025-02-28")
    }

    func testScheduleDemoDateRange2026To2029() {
        let dates = deps.scheduleService.generateOpeningDates(
            startDateISO: "2026-10-20",
            frequencyType: .monthly,
            frequencyValue: 1,
            totalPeriods: 30
        )
        XCTAssertEqual(dates.first, "2026-10-20")
        XCTAssertEqual(dates.last, "2029-03-20")

        let report = HuiGridReportModel.computeYearSpans(
            for: dates.enumerated().map { idx, iso in
                HuiGridReportModel.ReportPeriodColumn(
                    periodId: "p\(idx + 1)",
                    periodNumber: idx + 1,
                    openingDateISO: iso,
                    dayMonthLabel: VietnamCalendar.formatDayMonth(iso),
                    year: VietnamCalendar.year(ofISODate: iso),
                    status: .upcoming
                )
            }
        )
        XCTAssertEqual(report.map(\.year), [2026, 2027, 2028, 2029])
        XCTAssertEqual(report.map(\.periodCount), [3, 12, 12, 3])
    }

    func testCurrencyFormatterInt64Precision() {
        XCTAssertEqual(CurrencyFormatter.formatFull(850_000), "850.000 đồng")
        XCTAssertEqual(CurrencyFormatter.formatCompact(850_000), "850k")
        XCTAssertEqual(CurrencyFormatter.formatCompact(1_000_000), "1.000k")
        XCTAssertEqual(CurrencyFormatter.formatCompact(850_500), "850.500đ")
        XCTAssertEqual(CurrencyFormatter.formatGridCell(850_000, style: .compact), "✓ 850k")
        XCTAssertEqual(CurrencyFormatter.parseVND("1.250.000"), 1_250_000)
    }

    func testCreateGroupDuplicateMembersAndReorderShares() throws {
        let group = try deps.huiGroupService.createGroup(
            CreateHuiGroupInput(
                name: "Hụi test",
                amount: 1_000_000,
                frequencyType: .monthly,
                startDateISO: "2026-10-20",
                totalPeriods: 10,
                initialShares: [
                    ShareCreationEntry(memberName: "Bé Yến", shareCount: 4),
                    ShareCreationEntry(memberName: "Chị Hồng", shareCount: 2)
                ]
            )
        )
        XCTAssertEqual(group.totalShares, 6)
        XCTAssertEqual(group.totalPeriods, 10)

        let shares = try deps.huiShareRepository.fetchShares(groupId: group.id)
        XCTAssertEqual(shares.count, 6)

        // Kéo thả đảo ngược thứ tự
        let reversedIds = shares.map(\.id).reversed().map { $0 }
        try deps.memberService.reorderShares(groupId: group.id, orderedShareIds: reversedIds)
        let reordered = try deps.huiShareRepository.fetchShares(groupId: group.id)
        XCTAssertEqual(reordered.map(\.id), reversedIds)
    }

    func testParseMultilineShareInput() {
        let input = """
        1. Bé Yến - 4
        Chị Hồng x2
        Chị Đàm
        Chị Đàm
        """
        let rows = deps.memberService.parseMultilineText(input)
        XCTAssertEqual(rows.count, 4)
        XCTAssertEqual(rows[0].memberName, "Bé Yến")
        XCTAssertEqual(rows[0].shareCount, 4)
        XCTAssertEqual(rows[1].memberName, "Chị Hồng")
        XCTAssertEqual(rows[1].shareCount, 2)
    }

    func testDemoDataSeederEnableAndDisable() throws {
        XCTAssertFalse(try deps.demoDataSeeder.isDemoDataPresent())
        try deps.demoDataSeeder.enableDemoData()
        XCTAssertTrue(try deps.demoDataSeeder.isDemoDataPresent())

        let report = try deps.huiGroupService.buildReportModel(groupId: DemoDataSeeder.demoGroupId)
        XCTAssertEqual(report.rows.count, 30)
        XCTAssertEqual(report.periods.count, 30)
        XCTAssertEqual(report.yearSpans.map(\.year), [2026, 2027, 2028, 2029])

        let drawCount = try deps.huiDrawRepository.fetchDraws(groupId: DemoDataSeeder.demoGroupId).count
        XCTAssertEqual(drawCount, 8)

        try deps.demoDataSeeder.disableDemoData()
        XCTAssertFalse(try deps.demoDataSeeder.isDemoDataPresent())
    }

    func testSQLiteConsistentBackupAndRestore() throws {
        try deps.demoDataSeeder.enableDemoData()
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let snapshotURL = tempDir.appendingPathComponent("snapshot.sqlite")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        try deps.database.createConsistentSnapshot(to: snapshotURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: snapshotURL.path))

        try deps.database.wipeAllUserData()
        XCTAssertEqual(try deps.huiGroupRepository.count(status: .active), 0)

        try deps.database.restoreFromSnapshot(at: snapshotURL)
        XCTAssertEqual(try deps.huiGroupRepository.count(status: .active), 1)
    }
}
