import XCTest
import PDFKit
import ZIPFoundation
@testable import SoHui

@MainActor
final class Phase3And4Tests: XCTestCase {
    private var deps: AppDependencies!
    private var tempExportDir: URL!

    override func setUp() async throws {
        deps = AppDependencies.makeInMemoryForTesting()
        tempExportDir = FileManager.default.temporaryDirectory.appendingPathComponent("SoHuiExportTests_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempExportDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempExportDir)
        deps = nil
    }

    // MARK: - Giai đoạn 3: HuiDrawService & Audit Undo

    func testSaveDrawPreventsDuplicateShareAndPeriodByDefault() throws {
        let group = try deps.huiGroupService.createGroup(
            CreateHuiGroupInput(
                name: "Hụi kiểm tra",
                amount: 1_000_000,
                frequencyType: .monthly,
                startDateISO: "2026-10-20",
                totalPeriods: 4,
                initialShares: [
                    ShareCreationEntry(memberName: "Bé Yến", shareCount: 2),
                    ShareCreationEntry(memberName: "Chị Hồng", shareCount: 1)
                ]
            )
        )

        let shares = try deps.huiShareRepository.fetchShares(groupId: group.id)
        let periods = try deps.huiPeriodRepository.fetchPeriods(groupId: group.id)

        // Lần 1: Phần 1 ăn Kỳ 1 -> Thành công
        let firstDraw = try deps.huiDrawService.saveDraw(
            groupId: group.id,
            shareId: shares[0].id,
            periodId: periods[0].id,
            receivedAmount: 850_000,
            notes: "Kỳ 1"
        )
        XCTAssertEqual(firstDraw.receivedAmount, 850_000)

        // Lần 2: Cùng Phần 1 ăn thêm Kỳ 2 -> Phải chặn vì mặc định 1 phần ăn 1 lần
        XCTAssertThrowsError(
            try deps.huiDrawService.saveDraw(
                groupId: group.id,
                shareId: shares[0].id,
                periodId: periods[1].id,
                receivedAmount: 900_000,
                notes: nil
            )
        ) { error in
            guard case HuiDrawServiceError.conflictDetected(let conflicts) = error else {
                return XCTFail("Expected conflictDetected, got \(error)")
            }
            XCTAssertEqual(conflicts.count, 1)
        }

        // Lần 3: Phần 2 ăn cùng Kỳ 1 -> Phải chặn vì mặc định 1 kỳ 1 phần ăn
        XCTAssertThrowsError(
            try deps.huiDrawService.saveDraw(
                groupId: group.id,
                shareId: shares[1].id,
                periodId: periods[0].id,
                receivedAmount: 870_000,
                notes: nil
            )
        ) { error in
            guard case HuiDrawServiceError.conflictDetected(let conflicts) = error else {
                return XCTFail("Expected conflictDetected, got \(error)")
            }
            XCTAssertEqual(conflicts.count, 1)
        }

        // Cho phép ghi đè sau khi người dùng xác nhận
        let replaced = try deps.huiDrawService.saveDraw(
            groupId: group.id,
            shareId: shares[1].id,
            periodId: periods[0].id,
            receivedAmount: 870_000,
            notes: "Thay thế",
            replaceConflicts: true
        )
        XCTAssertEqual(replaced.shareId, shares[1].id)

        let activeDraws = try deps.huiDrawRepository.fetchDraws(groupId: group.id)
        XCTAssertEqual(activeDraws.count, 1)
        XCTAssertEqual(activeDraws[0].receivedAmount, 870_000)
    }

    func testDrawExceptionConfigAllowsMultipleDrawsAndUndoWorks() throws {
        let group = try deps.huiGroupService.createGroup(
            CreateHuiGroupInput(
                name: "Hụi ngoại lệ",
                amount: 2_000_000,
                frequencyType: .monthly,
                startDateISO: "2026-10-20",
                totalPeriods: 3,
                allowMultipleDrawsPerShare: true,
                allowMultipleDrawsPerPeriod: true,
                initialShares: [
                    ShareCreationEntry(memberName: "Chị Hạnh", shareCount: 2)
                ]
            )
        )
        let shares = try deps.huiShareRepository.fetchShares(groupId: group.id)
        let periods = try deps.huiPeriodRepository.fetchPeriods(groupId: group.id)

        let d1 = try deps.huiDrawService.saveDraw(
            groupId: group.id,
            shareId: shares[0].id,
            periodId: periods[0].id,
            receivedAmount: 1_850_000,
            notes: nil
        )
        _ = try deps.huiDrawService.saveDraw(
            groupId: group.id,
            shareId: shares[0].id,
            periodId: periods[1].id,
            receivedAmount: 1_900_000,
            notes: nil
        )

        // Kiểm tra sửa số tiền và hoàn tác
        _ = try deps.huiDrawService.saveDraw(
            groupId: group.id,
            shareId: shares[0].id,
            periodId: periods[0].id,
            receivedAmount: 1_750_000,
            notes: "Sửa nhầm",
            editingDrawId: d1.id
        )
        XCTAssertEqual(try deps.huiDrawRepository.fetchById(d1.id)?.receivedAmount, 1_750_000)

        let history = try deps.huiDrawService.fetchAuditHistory(groupId: group.id)
        guard let latestUpdate = history.first(where: { $0.log.action == .update }) else {
            return XCTFail("Missing update audit log")
        }
        try deps.huiDrawService.undoAuditLog(logId: latestUpdate.log.id)
        XCTAssertEqual(try deps.huiDrawRepository.fetchById(d1.id)?.receivedAmount, 1_850_000)
    }

    // MARK: - Giai đoạn 4: Excel, PNG, PDF Export

    func testExcelExportProducesRealOOXMLWithTimesNewRomanAndNumericValues() throws {
        try deps.demoDataSeeder.enableDemoData()
        let report = try deps.huiGroupService.buildReportModel(groupId: DemoDataSeeder.demoGroupId)

        let output = try deps.excelExportService.exportSynchronously(
            reports: [report],
            options: ExportOptions(format: .excel, includeDrawData: true, amountStyle: .compact),
            outputDirectory: tempExportDir
        )

        XCTAssertEqual(output.fileURLs.count, 1)
        let xlsxURL = output.fileURLs[0]
        XCTAssertTrue(xlsxURL.lastPathComponent.hasPrefix("SoHui_1000000_"))
        XCTAssertTrue(xlsxURL.pathExtension == "xlsx")

        let archive = try Archive(url: xlsxURL, accessMode: .read)
        XCTAssertNotNil(archive["[Content_Types].xml"])
        XCTAssertNotNil(archive["xl/workbook.xml"])
        XCTAssertNotNil(archive["xl/styles.xml"])
        XCTAssertNotNil(archive["xl/worksheets/sheet1.xml"])

        var stylesData = Data()
        _ = try archive.extract(archive["xl/styles.xml"]!) { stylesData.append($0) }
        let stylesXML = String(data: stylesData, encoding: .utf8) ?? ""
        XCTAssertTrue(stylesXML.contains("Times New Roman"))

        var sheetData = Data()
        _ = try archive.extract(archive["xl/worksheets/sheet1.xml"]!) { sheetData.append($0) }
        let sheetXML = String(data: sheetData, encoding: .utf8) ?? ""
        XCTAssertTrue(sheetXML.contains("BẢNG THEO DÕI HỤI THÁNG 1.000.000 ĐỒNG"))
        XCTAssertTrue(sheetXML.contains("xSplit=\"2\" ySplit=\"5\""))
        XCTAssertTrue(sheetXML.contains("<mergeCell"))
        XCTAssertTrue(sheetXML.contains("orientation=\"landscape\""))
        XCTAssertTrue(sheetXML.contains("<v>800000</v>"))
    }

    func testPNGExportFullAndSlicedByYear() throws {
        try deps.demoDataSeeder.enableDemoData()
        let report = try deps.huiGroupService.buildReportModel(groupId: DemoDataSeeder.demoGroupId)

        let fullOutput = try deps.pngExportService.exportSynchronously(
            report: report,
            options: ExportOptions(format: .png, includeDrawData: true, amountStyle: .compact, pngResolution: .hd, pngSliceMode: .singleFullImage),
            outputDirectory: tempExportDir
        )
        XCTAssertEqual(fullOutput.fileURLs.count, 1)
        XCTAssertNotNil(UIImage(contentsOfFile: fullOutput.fileURLs[0].path))

        let yearlyOutput = try deps.pngExportService.exportSynchronously(
            report: report,
            options: ExportOptions(format: .png, includeDrawData: true, amountStyle: .compact, pngResolution: .standard, pngSliceMode: .byYear),
            outputDirectory: tempExportDir
        )
        // Demo data 2026..2029 => 4 ảnh theo năm
        XCTAssertEqual(yearlyOutput.fileURLs.count, 4)
    }

    func testPDFExportVectorMultiPageForLargeGrid() throws {
        try deps.demoDataSeeder.enableDemoData()
        let report = try deps.huiGroupService.buildReportModel(groupId: DemoDataSeeder.demoGroupId)

        let output = try deps.pdfExportService.exportSynchronously(
            report: report,
            options: ExportOptions(format: .pdf, includeDrawData: true, amountStyle: .compact, paperSize: .a4Landscape),
            outputDirectory: tempExportDir
        )
        XCTAssertEqual(output.fileURLs.count, 1)
        let pdfDoc = PDFDocument(url: output.fileURLs[0])
        XCTAssertNotNil(pdfDoc)
        XCTAssertGreaterThanOrEqual(pdfDoc?.pageCount ?? 0, 2)
    }
}
