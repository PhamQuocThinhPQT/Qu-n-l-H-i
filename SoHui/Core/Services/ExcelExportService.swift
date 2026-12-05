import Foundation
import ZIPFoundation

/// Xuất file Excel thật định dạng `.xlsx` (ECMA-376 OOXML) đóng gói bằng `ZIPFoundation`:
/// - Font Times New Roman, chữ đen, nền trắng, viền ngoài đậm, viền trong mảnh.
/// - Merge tiêu đề chính, dòng ngày bắt đầu/kết thúc, góc Năm và từng ô Năm YYYY.
/// - Freeze Panes 2 cột đầu + 5 dòng đầu (`xSplit="2" ySplit="5"`).
/// - Ô ăn hụi lưu số nguyên `Int64` thật kèm custom number format để chỉnh sửa/tính toán trong Excel/Numbers.
/// - Hỗ trợ 1 dây, nhiều dây, toàn bộ dây (mỗi dây 1 sheet), lọc khoảng kỳ và xuất bảng trống.
public final class ExcelExportService: Sendable {
    public init() {}

    public func export(
        reports: [HuiGridReportModel],
        options: ExportOptions,
        outputDirectory: URL? = nil
    ) async throws -> ExportOutputFile {
        try await Task.detached(priority: .userInitiated) {
            try self.exportSynchronously(reports: reports, options: options, outputDirectory: outputDirectory)
        }.value
    }

    public func exportSynchronously(
        reports: [HuiGridReportModel],
        options: ExportOptions,
        outputDirectory: URL? = nil
    ) throws -> ExportOutputFile {
        let preparedReports = reports.map {
            $0.sliced(periodNumberRange: options.periodRange, includeDrawData: options.includeDrawData)
        }.filter { !$0.periods.isEmpty }

        guard let first = preparedReports.first else {
            throw ExportServiceError.emptyData
        }

        let targetDir = outputDirectory ?? FileManager.default.temporaryDirectory.appendingPathComponent("SoHuiExports", isDirectory: true)
        try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)

        let rawName = SafeFileNamer.makeExportFileName(
            amount: first.group.amount,
            fileExtension: "xlsx",
            suffix: preparedReports.count > 1 ? "TatCa" : nil
        )
        let destURL = SafeFileNamer.uniqueFileURL(in: targetDir, fileName: rawName)

        let archive: Archive
        do {
            archive = try Archive(url: destURL, accessMode: .create)
        } catch {
            throw ExportServiceError.writeFailed(error.localizedDescription)
        }

        let sheetNames = makeUniqueSheetNames(for: preparedReports)
        try addEntry(path: "[Content_Types].xml", content: buildContentTypesXML(sheetCount: preparedReports.count), to: archive)
        try addEntry(path: "_rels/.rels", content: buildRootRelsXML(), to: archive)
        try addEntry(path: "xl/workbook.xml", content: buildWorkbookXML(sheetNames: sheetNames), to: archive)
        try addEntry(path: "xl/_rels/workbook.xml.rels", content: buildWorkbookRelsXML(sheetCount: preparedReports.count), to: archive)
        try addEntry(path: "xl/styles.xml", content: buildStylesXML(), to: archive)

        for (index, report) in preparedReports.enumerated() {
            let xml = buildWorksheetXML(report: report, options: options)
            try addEntry(path: "xl/worksheets/sheet\(index + 1).xml", content: xml, to: archive)
        }

        let fileSize = (try? FileManager.default.attributesOfItem(atPath: destURL.path)[.size] as? Int64) ?? 0
        let sizeKB = max(1, fileSize / 1024)
        return ExportOutputFile(
            format: .excel,
            fileURLs: [destURL],
            primaryFileName: destURL.lastPathComponent,
            summaryText: "\(preparedReports.count) sheet • \(sizeKB) KB"
        )
    }

    // MARK: - XML Builders

    private func addEntry(path: String, content: String, to archive: Archive) throws {
        guard let data = content.data(using: .utf8) else {
            throw ExportServiceError.writeFailed("UTF-8 encoding failed for \(path)")
        }
        try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count), provider: { position, size in
            let start = Int(position)
            let end = min(data.count, start + size)
            return data.subdata(in: start..<end)
        })
    }

    private func makeUniqueSheetNames(for reports: [HuiGridReportModel]) -> [String] {
        var used = Set<String>()
        return reports.enumerated().map { idx, report in
            let forbidden = CharacterSet(charactersIn: "[]:*?/\\")
            let cleaned = String(report.group.name.unicodeScalars.map { forbidden.contains($0) ? " " : Character($0) })
                .trimmingCharacters(in: .whitespacesAndNewlines)
            var base = String((cleaned.isEmpty ? "Day_\(idx + 1)" : cleaned).prefix(28))
            if used.contains(base) {
                var suffix = 2
                while used.contains("\(base)_\(suffix)") { suffix += 1 }
                base = String(base.prefix(25)) + "_\(suffix)"
            }
            used.insert(base)
            return base
        }
    }

    private func buildContentTypesXML(sheetCount: Int) -> String {
        let overrides = (1...sheetCount).map {
            "<Override PartName=\"/xl/worksheets/sheet\($0).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>"
        }.joined(separator: "\n  ")

        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="xml" ContentType="application/xml"/>
          <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
          <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
          \(overrides)
        </Types>
        """
    }

    private func buildRootRelsXML() -> String {
        """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
        </Relationships>
        """
    }

    private func buildWorkbookXML(sheetNames: [String]) -> String {
        let sheets = sheetNames.enumerated().map { idx, name in
            "<sheet name=\"\(xmlEscape(name))\" sheetId=\"\(idx + 1)\" r:id=\"rId\(idx + 1)\"/>"
        }.joined(separator: "\n    ")

        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
          <sheets>
            \(sheets)
          </sheets>
        </workbook>
        """
    }

    private func buildWorkbookRelsXML(sheetCount: Int) -> String {
        var rels = (1...sheetCount).map {
            "<Relationship Id=\"rId\($0)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet\($0).xml\"/>"
        }
        rels.append("<Relationship Id=\"rId\(sheetCount + 1)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/>")

        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          \(rels.joined(separator: "\n  "))
        </Relationships>
        """
    }

    /// Style table (font Times New Roman, chữ đen, nền trắng, viền mảnh & viền ngoài đậm):
    /// - Style 0: Normal (no border)
    /// - Style 1: Tiêu đề chính (14pt Bold, center)
    /// - Style 2: Phụ đề ngày bắt đầu/kết thúc (11pt, center)
    /// - Style 3: Header bảng (11pt Bold, center, thin border)
    /// - Style 4: Cột Thứ tự (11pt, center, thin border)
    /// - Style 5: Cột Tên hụi viên (11pt, left, thin border)
    /// - Style 6: Ô trống thân bảng (11pt, center, thin border)
    /// - Style 7: Ô số tiền rút gọn (11pt Bold, center, thin border, numFmt `"✓ "#,##0,"k"`)
    /// - Style 8: Ô số tiền đầy đủ (11pt Bold, center, thin border, numFmt `"✓ "#,##0" đồng"`)
    /// - Style 9: Ô số tiền lẻ không tròn nghìn (11pt Bold, center, thin border, numFmt `"✓ "#,##0"đ"`)
    /// - Style 10..15: Phiên bản có viền ngoài đậm (`medium`) cho cạnh trên/dưới/trái/phải tương ứng.
    ///   Để giữ XML gọn và chuẩn với mọi phần mềm Excel/Numbers, ta định nghĩa tổ hợp border theo vị trí cạnh.
    private func buildStylesXML() -> String {
        // 16 borders (tổ hợp 4 cạnh none/thin/medium cho viền bảng ngoài đậm hơn bên trong)
        var borderDefs: [String] = []
        let edges: [(String, String, String, String)] = [
            ("none", "none", "none", "none"),       // 0: no border
            ("thin", "thin", "thin", "thin"),       // 1: inner cell
            ("thin", "thin", "medium", "thin"),     // 2: top edge
            ("thin", "thin", "thin", "medium"),     // 3: bottom edge
            ("medium", "thin", "thin", "thin"),     // 4: left edge
            ("thin", "medium", "thin", "thin"),     // 5: right edge
            ("medium", "thin", "medium", "thin"),   // 6: top-left corner
            ("thin", "medium", "medium", "thin"),   // 7: top-right corner
            ("medium", "thin", "thin", "medium"),   // 8: bottom-left corner
            ("thin", "medium", "thin", "medium"),   // 9: bottom-right corner
            ("medium", "medium", "medium", "thin"), // 10: top spanning left+right (if single col)
            ("medium", "thin", "medium", "medium"), // 11: left+top+bottom
            ("thin", "medium", "medium", "medium"), // 12: right+top+bottom
            ("medium", "medium", "thin", "thin"),   // 13: left+right
            ("medium", "medium", "thin", "medium"), // 14: left+right+bottom
            ("medium", "medium", "medium", "medium")// 15: all medium
        ]
        for (l, r, t, b) in edges {
            func side(_ name: String, _ style: String) -> String {
                style == "none" ? "<\(name)/>" : "<\(name) style=\"\(style)\"><color rgb=\"FF000000\"/></\(name)>"
            }
            borderDefs.append("<border>\(side("left", l))\(side("right", r))\(side("top", t))\(side("bottom", b))<diagonal/></border>")
        }

        // Các cellXfs cơ bản + biến thể border index
        // Để index tra cứu O(1): ta map (baseStyle, borderIdx) thành xfId động trong buildStylesXML?
        // Tốt hơn: tạo bảng cố định cho từng cặp (fontId, numFmtId, hAlign, borderIdx)
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <numFmts count="3">
            <numFmt numFmtId="164" formatCode="&quot;✓ &quot;#,##0,&quot;k&quot;"/>
            <numFmt numFmtId="165" formatCode="&quot;✓ &quot;#,##0&quot; đồng&quot;"/>
            <numFmt numFmtId="166" formatCode="&quot;✓ &quot;#,##0&quot;đ&quot;"/>
          </numFmts>
          <fonts count="4">
            <font><sz val="11"/><color rgb="FF000000"/><name val="Times New Roman"/></font>
            <font><b/><sz val="14"/><color rgb="FF000000"/><name val="Times New Roman"/></font>
            <font><b/><sz val="11"/><color rgb="FF000000"/><name val="Times New Roman"/></font>
            <font><i/><sz val="11"/><color rgb="FF000000"/><name val="Times New Roman"/></font>
          </fonts>
          <fills count="2">
            <fill><patternFill patternType="none"/></fill>
            <fill><patternFill patternType="solid"><fgColor rgb="FFFFFFFF"/><bgColor indexed="64"/></patternFill></fill>
          </fills>
          <borders count="\(borderDefs.count)">
            \(borderDefs.joined(separator: "\n    "))
          </borders>
          <cellStyleXfs count="1">
            <xf numFmtId="0" fontId="0" fillId="0" borderId="0"/>
          </cellStyleXfs>
          <cellXfs count="\(StyleCatalog.allSpecs.count)">
            \(StyleCatalog.allSpecs.map { $0.xml }.joined(separator: "\n    "))
          </cellXfs>
        </styleSheet>
        """
    }

    private func buildWorksheetXML(report: HuiGridReportModel, options: ExportOptions) -> String {
        let totalCols = 2 + report.periods.count
        let lastColLetter = columnLetter(forOneBased: totalCols)

        // 1. Chiều rộng cột tự động theo nội dung
        let maxNameLen = max(14, report.rows.map { $0.memberDisplayName.count }.max() ?? 14)
        let nameColWidth = Double(min(36, maxNameLen + 4))
        let dataColWidth: Double = (options.amountStyle == .full) ? 16.0 : 11.5

        var colsXML = """
        <cols>
          <col min="1" max="1" width="8.5" customWidth="1"/>
          <col min="2" max="2" width="\(String(format: "%.1f", nameColWidth))" customWidth="1"/>
        """
        if !report.periods.isEmpty {
            colsXML += "\n  <col min=\"3\" max=\"\(totalCols)\" width=\"\(String(format: "%.1f", dataColWidth))\" customWidth=\"1\"/>"
        }
        colsXML += "\n</cols>"

        // 2. Các hàng XML
        var rowsXML: [String] = []
        var merges: [String] = []

        // Row 1: Tiêu đề chính
        rowsXML.append(makeRowXML(rowNumber: 1, height: 26, cells: [
            makeStringCell(col: 1, row: 1, text: report.titleText, styleId: StyleCatalog.titleStyle)
        ]))
        if totalCols > 1 {
            merges.append("<mergeCell ref=\"A1:\(lastColLetter)1\"/>")
        }

        // Row 2: Ngày bắt đầu – Ngày kết thúc
        rowsXML.append(makeRowXML(rowNumber: 2, height: 20, cells: [
            makeStringCell(col: 1, row: 2, text: report.subtitleDateRange, styleId: StyleCatalog.subtitleStyle)
        ]))
        if totalCols > 1 {
            merges.append("<mergeCell ref=\"A2:\(lastColLetter)2\"/>")
        }

        // Row 3: Dòng Năm (A3:B3 để trống viền trên-trái, sau đó gộp theo YearSpan)
        var row3Cells: [String] = [
            makeEmptyCell(col: 1, row: 3, styleId: StyleCatalog.style(kind: .headerBoldCenter, border: 6)),
            makeEmptyCell(col: 2, row: 3, styleId: StyleCatalog.style(kind: .headerBoldCenter, border: 2))
        ]
        merges.append("<mergeCell ref=\"A3:B3\"/>")

        for (spanIdx, span) in report.yearSpans.enumerated() {
            let startCol = 3 + span.startColumnIndex
            let endCol = startCol + span.periodCount - 1
            let isLastSpan = (spanIdx == report.yearSpans.count - 1)
            for col in startCol...endCol {
                let border: Int
                if isLastSpan && col == endCol {
                    border = 7 // top + right medium
                } else {
                    border = 2 // top medium
                }
                if col == startCol {
                    row3Cells.append(makeStringCell(col: col, row: 3, text: span.title, styleId: StyleCatalog.style(kind: .headerBoldCenter, border: border)))
                } else {
                    row3Cells.append(makeEmptyCell(col: col, row: 3, styleId: StyleCatalog.style(kind: .headerBoldCenter, border: border)))
                }
            }
            if endCol > startCol {
                merges.append("<mergeCell ref=\"\(columnLetter(forOneBased: startCol))3:\(columnLetter(forOneBased: endCol))3\"/>")
            }
        }
        rowsXML.append(makeRowXML(rowNumber: 3, height: 22, cells: row3Cells))

        // Row 4: Thứ tự | Tên | Số thứ tự kỳ 1..N
        var row4Cells: [String] = [
            makeStringCell(col: 1, row: 4, text: "Thứ tự", styleId: StyleCatalog.style(kind: .headerBoldCenter, border: 4)),
            makeStringCell(col: 2, row: 4, text: "Tên", styleId: StyleCatalog.style(kind: .headerBoldLeft, border: 1))
        ]
        for (idx, colItem) in report.periods.enumerated() {
            let col = 3 + idx
            let border = (idx == report.periods.count - 1) ? 5 : 1
            row4Cells.append(makeNumberCell(col: col, row: 4, value: Int64(colItem.periodNumber), styleId: StyleCatalog.style(kind: .headerBoldCenter, border: border)))
        }
        rowsXML.append(makeRowXML(rowNumber: 4, height: 22, cells: row4Cells))

        // Row 5: (trống) | Ngày khui | dd/MM...
        var row5Cells: [String] = [
            makeEmptyCell(col: 1, row: 5, styleId: StyleCatalog.style(kind: .headerBoldCenter, border: 4)),
            makeStringCell(col: 2, row: 5, text: "Ngày khui", styleId: StyleCatalog.style(kind: .headerBoldCenter, border: 1))
        ]
        for (idx, colItem) in report.periods.enumerated() {
            let col = 3 + idx
            let border = (idx == report.periods.count - 1) ? 5 : 1
            row5Cells.append(makeStringCell(col: col, row: 5, text: colItem.dayMonthLabel, styleId: StyleCatalog.style(kind: .headerBoldCenter, border: border)))
        }
        rowsXML.append(makeRowXML(rowNumber: 5, height: 22, cells: row5Cells))

        // Rows 6+: Các phần hụi
        let rowCount = report.rows.count
        for (rIdx, shareRow) in report.rows.enumerated() {
            let excelRow = 6 + rIdx
            let isBottomRow = (rIdx == rowCount - 1)
            let orderBorder = isBottomRow ? 8 : 4
            let nameBorder = isBottomRow ? 3 : 1

            var rowCells: [String] = [
                makeNumberCell(col: 1, row: excelRow, value: Int64(shareRow.orderNumber), styleId: StyleCatalog.style(kind: .bodyCenter, border: orderBorder)),
                makeStringCell(col: 2, row: excelRow, text: shareRow.memberDisplayName, styleId: StyleCatalog.style(kind: .bodyLeft, border: nameBorder))
            ]

            for (cIdx, periodCol) in report.periods.enumerated() {
                let col = 3 + cIdx
                let isRightEdge = (cIdx == report.periods.count - 1)
                let border: Int
                if isBottomRow && isRightEdge { border = 9 }
                else if isBottomRow { border = 3 }
                else if isRightEdge { border = 5 }
                else { border = 1 }

                let draws = shareRow.allDraws(forPeriodId: periodCol.periodId)
                if draws.isEmpty {
                    rowCells.append(makeEmptyCell(col: col, row: excelRow, styleId: StyleCatalog.style(kind: .bodyCenter, border: border)))
                } else if draws.count == 1 {
                    let amt = draws[0].receivedAmount
                    let kind: StyleCatalog.Kind
                    if options.amountStyle == .full {
                        kind = .amountFull
                    } else if amt % 1_000 == 0 {
                        kind = .amountCompactK
                    } else {
                        kind = .amountExactDong
                    }
                    // Lưu số nguyên VNĐ thật trong <v> để người dùng Excel sửa/tính toán trực tiếp
                    rowCells.append(makeNumberCell(col: col, row: excelRow, value: amt, styleId: StyleCatalog.style(kind: kind, border: border)))
                } else {
                    // Trường hợp ngoại lệ 1 phần ăn nhiều lần trong cùng kỳ: nối nhiều dòng
                    let joined = draws.map { CurrencyFormatter.formatGridCell($0.receivedAmount, style: options.amountStyle) }.joined(separator: "\n")
                    rowCells.append(makeStringCell(col: col, row: excelRow, text: joined, styleId: StyleCatalog.style(kind: .bodyBoldCenter, border: border)))
                }
            }
            let rowHeight: Double = shareRow.drawsByPeriodId.values.contains(where: { $0.count > 1 }) ? 34 : 22
            rowsXML.append(makeRowXML(rowNumber: excelRow, height: rowHeight, cells: rowCells))
        }

        // Khổ giấy in ngang: A3 (8) hoặc A4 (9)
        let paperCode: Int
        switch options.paperSize {
        case .a3Landscape, .singlePageFit:
            paperCode = 8
        case .a4Landscape:
            paperCode = 9
        case .auto:
            paperCode = (report.periods.count > 18 || report.rows.count > 25) ? 8 : 9
        }

        let mergeSection = merges.isEmpty ? "" : "<mergeCells count=\"\(merges.count)\">\n    \(merges.joined(separator: "\n    "))\n  </mergeCells>"

        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
          <sheetViews>
            <sheetView workbookViewId="0">
              <pane xSplit="2" ySplit="5" topLeftCell="C6" activePane="bottomRight" state="frozen"/>
            </sheetView>
          </sheetViews>
          <sheetFormatPr defaultRowHeight="22"/>
          \(colsXML)
          <sheetData>
            \(rowsXML.joined(separator: "\n    "))
          </sheetData>
          \(mergeSection)
          <printOptions horizontalCentered="1"/>
          <pageMargins left="0.35" right="0.35" top="0.4" bottom="0.4" header="0.2" footer="0.2"/>
          <pageSetup paperSize="\(paperCode)" orientation="landscape" fitToWidth="1" fitToHeight="0" useFirstPageNumber="1"/>
        </worksheet>
        """
    }

    private func makeRowXML(rowNumber: Int, height: Double, cells: [String]) -> String {
        "<row r=\"\(rowNumber)\" ht=\"\(String(format: "%.1f", height))\" customHeight=\"1\">\(cells.joined())</row>"
    }

    private func makeStringCell(col: Int, row: Int, text: String, styleId: Int) -> String {
        let ref = "\(columnLetter(forOneBased: col))\(row)"
        return "<c r=\"\(ref)\" t=\"inlineStr\" s=\"\(styleId)\"><is><t xml:space=\"preserve\">\(xmlEscape(text))</t></is></c>"
    }

    private func makeNumberCell(col: Int, row: Int, value: Int64, styleId: Int) -> String {
        let ref = "\(columnLetter(forOneBased: col))\(row)"
        return "<c r=\"\(ref)\" s=\"\(styleId)\"><v>\(value)</v></c>"
    }

    private func makeEmptyCell(col: Int, row: Int, styleId: Int) -> String {
        let ref = "\(columnLetter(forOneBased: col))\(row)"
        return "<c r=\"\(ref)\" s=\"\(styleId)\"/>"
    }

    private func columnLetter(forOneBased col: Int) -> String {
        var n = col
        var result = ""
        while n > 0 {
            let rem = (n - 1) % 26
            result = String(UnicodeScalar(65 + rem)!) + result
            n = (n - 1) / 26
        }
        return result
    }

    private func xmlEscape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}

private enum StyleCatalog {
    enum Kind: CaseIterable {
        case headerBoldCenter
        case headerBoldLeft
        case bodyCenter
        case bodyLeft
        case bodyBoldCenter
        case amountCompactK
        case amountExactDong
        case amountFull
    }

    struct Spec {
        let xml: String
    }

    static let titleStyle = 1
    static let subtitleStyle = 2

    private static let borderChoices: [Int] = [1, 2, 3, 4, 5, 6, 7, 8, 9]

    static let allSpecs: [Spec] = {
        var list: [Spec] = [
            // 0: Normal
            Spec(xml: "<xf numFmtId=\"0\" fontId=\"0\" fillId=\"1\" borderId=\"0\" xfId=\"0\"/>"),
            // 1: Title (14pt Bold, center)
            Spec(xml: "<xf numFmtId=\"0\" fontId=\"1\" fillId=\"1\" borderId=\"0\" xfId=\"0\" applyFont=\"1\" applyFill=\"1\" applyAlignment=\"1\"><alignment horizontal=\"center\" vertical=\"center\"/></xf>"),
            // 2: Subtitle (11pt, center)
            Spec(xml: "<xf numFmtId=\"0\" fontId=\"0\" fillId=\"1\" borderId=\"0\" xfId=\"0\" applyFont=\"1\" applyFill=\"1\" applyAlignment=\"1\"><alignment horizontal=\"center\" vertical=\"center\"/></xf>")
        ]
        for kind in Kind.allCases {
            for borderId in borderChoices {
                list.append(makeSpec(kind: kind, borderId: borderId))
            }
        }
        return list
    }()

    static func style(kind: Kind, border: Int) -> Int {
        let kindIdx = Kind.allCases.firstIndex(of: kind) ?? 0
        let borderIdx = borderChoices.firstIndex(of: border) ?? 0
        return 3 + kindIdx * borderChoices.count + borderIdx
    }

    private static func makeSpec(kind: Kind, borderId: Int) -> Spec {
        let fontId: Int
        let numFmtId: Int
        let hAlign: String

        switch kind {
        case .headerBoldCenter:
            fontId = 2; numFmtId = 0; hAlign = "center"
        case .headerBoldLeft:
            fontId = 2; numFmtId = 0; hAlign = "left"
        case .bodyCenter:
            fontId = 0; numFmtId = 0; hAlign = "center"
        case .bodyLeft:
            fontId = 0; numFmtId = 0; hAlign = "left"
        case .bodyBoldCenter:
            fontId = 2; numFmtId = 0; hAlign = "center"
        case .amountCompactK:
            fontId = 2; numFmtId = 164; hAlign = "center"
        case .amountExactDong:
            fontId = 2; numFmtId = 166; hAlign = "center"
        case .amountFull:
            fontId = 2; numFmtId = 165; hAlign = "center"
        }

        let applyFmt = numFmtId > 0 ? " applyNumberFormat=\"1\"" : ""
        return Spec(xml: "<xf numFmtId=\"\(numFmtId)\" fontId=\"\(fontId)\" fillId=\"1\" borderId=\"\(borderId)\" xfId=\"0\"\(applyFmt) applyFont=\"1\" applyFill=\"1\" applyBorder=\"1\" applyAlignment=\"1\"><alignment horizontal=\"\(hAlign)\" vertical=\"center\" wrapText=\"1\"/></xf>")
    }
}
