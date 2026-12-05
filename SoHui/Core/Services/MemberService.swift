import Foundation
import GRDB
import ZIPFoundation

public enum MemberServiceError: LocalizedError {
    case emptyName
    case importFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptyName:
            return "Vui lòng nhập họ tên hụi viên."
        case .importFailed(let reason):
            return "Không thể nhập danh sách: \(reason)"
        }
    }
}

public struct ParsedShareImportRow: Equatable, Identifiable, Sendable {
    public let id = UUID()
    public var memberName: String
    public var shareCount: Int
    public var phone: String?

    public init(memberName: String, shareCount: Int = 1, phone: String? = nil) {
        self.memberName = memberName
        self.shareCount = max(1, shareCount)
        self.phone = phone
    }
}

public struct GroupShareDetail: Equatable, Identifiable, Sendable {
    public let share: HuiShare
    public let member: Member

    public var id: String { share.id }
}

public final class MemberService: @unchecked Sendable {
    private let db: DatabaseService
    private let memberRepo: MemberRepository
    private let shareRepo: HuiShareRepository
    private let auditRepo: AuditLogRepository

    public init(
        db: DatabaseService,
        memberRepo: MemberRepository,
        shareRepo: HuiShareRepository,
        auditRepo: AuditLogRepository
    ) {
        self.db = db
        self.memberRepo = memberRepo
        self.shareRepo = shareRepo
        self.auditRepo = auditRepo
    }

    @discardableResult
    public func createMember(
        name: String,
        nickname: String? = nil,
        phone: String? = nil,
        notes: String? = nil
    ) throws -> Member {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw MemberServiceError.emptyName }

        let cleanNickname = nickname?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPhone = phone?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNotes = notes?.trimmingCharacters(in: .whitespacesAndNewlines)

        let member = Member(
            name: trimmed,
            nickname: cleanNickname?.isEmpty == true ? nil : cleanNickname,
            phone: cleanPhone?.isEmpty == true ? nil : cleanPhone,
            notes: cleanNotes?.isEmpty == true ? nil : cleanNotes
        )
        try memberRepo.insert(member)
        try auditRepo.record(entityType: "member", entityId: member.id, action: .create, newValue: member.displayName)
        return member
    }

    public func updateMember(_ member: Member) throws {
        let trimmed = member.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw MemberServiceError.emptyName }
        var updated = member
        updated.name = trimmed
        try memberRepo.update(updated)
        try auditRepo.record(entityType: "member", entityId: member.id, action: .update, newValue: updated.displayName)
    }

    public func softDeleteMember(id: String) throws {
        try memberRepo.softDelete(id: id)
        try auditRepo.record(entityType: "member", entityId: id, action: .delete)
    }

    public func restoreMember(id: String) throws {
        try memberRepo.restore(id: id)
        try auditRepo.record(entityType: "member", entityId: id, action: .restore)
    }

    public func fetchGroupSharesWithMembers(groupId: String) throws -> [GroupShareDetail] {
        let shares = try shareRepo.fetchShares(groupId: groupId)
        let members = try memberRepo.fetchAll(includeDeleted: true)
        let byId = Dictionary(uniqueKeysWithValues: members.map { ($0.id, $0) })
        return shares.compactMap { share in
            guard let member = byId[share.memberId] else { return nil }
            return GroupShareDetail(share: share, member: member)
        }
    }

    /// Thêm một hoặc nhiều phần hụi cho một hụi viên sẵn có vào dây hụi.
    public func addShares(groupId: String, memberId: String, count: Int) throws {
        let totalToAdd = max(1, count)
        let now = VietnamCalendar.nowISOTimestamp()
        try db.write { dbConn in
            var nextNum = try shareRepo.nextShareNumber(groupId: groupId, in: dbConn)
            var nextOrder = try shareRepo.nextDisplayOrder(groupId: groupId, in: dbConn)
            var created: [HuiShare] = []

            for _ in 0..<totalToAdd {
                created.append(
                    HuiShare(
                        groupId: groupId,
                        memberId: memberId,
                        shareNumber: nextNum,
                        displayOrder: nextOrder,
                        createdAt: now,
                        updatedAt: now
                    )
                )
                nextNum += 1
                nextOrder += 1
            }

            try shareRepo.insertBatch(created, in: dbConn)
            let newCount = try HuiShare.filter(Column("group_id") == groupId).fetchCount(dbConn)
            try dbConn.execute(
                sql: "UPDATE hui_groups SET total_shares = ?, updated_at = ? WHERE id = ?",
                arguments: [newCount, now, groupId]
            )
        }
    }

    /// Thêm nhanh hàng loạt dòng từ danh sách đã parse (tự tái sử dụng hụi viên trùng tên hoặc tạo mới).
    public func addParsedRows(groupId: String, rows: [ParsedShareImportRow]) throws {
        let validRows = rows.filter { !$0.memberName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !validRows.isEmpty else { return }
        let now = VietnamCalendar.nowISOTimestamp()

        try db.write { dbConn in
            var nextNum = try shareRepo.nextShareNumber(groupId: groupId, in: dbConn)
            var nextOrder = try shareRepo.nextDisplayOrder(groupId: groupId, in: dbConn)
            var cacheByLowerName: [String: String] = [:]
            var sharesToInsert: [HuiShare] = []

            for row in validRows {
                let cleanName = row.memberName.trimmingCharacters(in: .whitespacesAndNewlines)
                let key = cleanName.lowercased()
                let memberId: String

                if let cached = cacheByLowerName[key] {
                    memberId = cached
                } else if let existing = try memberRepo.findByExactDisplayName(cleanName, in: dbConn) {
                    memberId = existing.id
                    cacheByLowerName[key] = existing.id
                } else {
                    let member = Member(
                        name: cleanName,
                        phone: row.phone,
                        createdAt: now,
                        updatedAt: now
                    )
                    try memberRepo.insert(member, in: dbConn)
                    memberId = member.id
                    cacheByLowerName[key] = member.id
                }

                for _ in 0..<max(1, row.shareCount) {
                    sharesToInsert.append(
                        HuiShare(
                            groupId: groupId,
                            memberId: memberId,
                            shareNumber: nextNum,
                            displayOrder: nextOrder,
                            createdAt: now,
                            updatedAt: now
                        )
                    )
                    nextNum += 1
                    nextOrder += 1
                }
            }

            try shareRepo.insertBatch(sharesToInsert, in: dbConn)
            let newCount = try HuiShare.filter(Column("group_id") == groupId).fetchCount(dbConn)
            try dbConn.execute(
                sql: "UPDATE hui_groups SET total_shares = ?, updated_at = ? WHERE id = ?",
                arguments: [newCount, now, groupId]
            )
        }
    }

    public func removeShare(shareId: String) throws {
        try shareRepo.delete(id: shareId)
    }

    public func reorderShares(groupId: String, orderedShareIds: [String]) throws {
        try shareRepo.reorder(groupId: groupId, orderedShareIds: orderedShareIds)
    }

    // MARK: - Parse dán nhiều dòng, CSV & Excel (.xlsx)

    /// Phân tích danh sách dán nhiều dòng hỗ trợ các dạng:
    /// - "Bé Yến" (mỗi dòng 1 phần; trùng tên 4 dòng -> 4 phần)
    /// - "Bé Yến - 4", "Bé Yến x4", "Bé Yến (4)", "Bé Yến, 4", "Bé Yến\t4"
    public func parseMultilineText(_ rawText: String) -> [ParsedShareImportRow] {
        let lines = rawText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var rows: [ParsedShareImportRow] = []
        for var line in lines {
            // Loại bỏ số thứ tự đầu dòng dạng "1. Bé Yến" hoặc "1) Bé Yến"
            if let sttRange = line.range(of: #"^\d+[\.\)\-:]\s*"#, options: .regularExpression) {
                line.removeSubrange(sttRange)
                line = line.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard !line.isEmpty else { continue }

            // Kiểm tra mẫu tách số phần ở cuối dòng: "Tên - 4", "Tên x 4", "Tên (4)", "Tên, 4", "Tên\t4"
            if let match = extractTrailingCount(from: line) {
                rows.append(ParsedShareImportRow(memberName: match.name, shareCount: match.count))
            } else {
                rows.append(ParsedShareImportRow(memberName: line, shareCount: 1))
            }
        }
        return rows
    }

    private func extractTrailingCount(from line: String) -> (name: String, count: Int)? {
        let patterns = [
            #"^(.+?)\s*[xX×]\s*(\d+)\s*(?:phần)?$"#,
            #"^(.+?)\s*[\-\,\t\|;]\s*(\d+)\s*(?:phần)?$"#,
            #"^(.+?)\s*\(\s*(\d+)\s*(?:phần)?\s*\)$"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let m = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               m.numberOfRanges == 3,
               let nameRange = Range(m.range(at: 1), in: line),
               let countRange = Range(m.range(at: 2), in: line),
               let count = Int(line[countRange]),
               count >= 1 && count <= 500 {
                let name = String(line[nameRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty {
                    return (name, count)
                }
            }
        }
        return nil
    }

    /// Đọc file CSV hoặc XLSX do người dùng chọn từ ứng dụng Tệp.
    public func parseImportFile(at url: URL) throws -> [ParsedShareImportRow] {
        let ext = url.pathExtension.lowercased()
        if ext == "xlsx" {
            return try parseXLSX(at: url)
        } else {
            return try parseCSV(at: url)
        }
    }

    public func parseCSV(at url: URL) throws -> [ParsedShareImportRow] {
        let data = try Data(contentsOf: url)
        guard let content = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else {
            throw MemberServiceError.importFailed("Không đọc được bảng mã tệp CSV.")
        }
        let lines = content
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var rows: [ParsedShareImportRow] = []
        for (idx, line) in lines.enumerated() {
            let delimiter: Character = line.contains(";") ? ";" : (line.contains("\t") ? "\t" : ",")
            let cols = splitCSVLine(line, delimiter: delimiter)
            guard !cols.isEmpty else { continue }

            // Bỏ qua dòng tiêu đề nếu nhận diện được
            let firstLower = cols[0].lowercased()
            if idx == 0 && (firstLower.contains("tên") || firstLower == "ten" || firstLower == "stt" || firstLower == "thứ tự") {
                continue
            }

            // Nếu cột 1 là STT số, lấy cột 2 làm tên
            var nameColIndex = 0
            if Int(cols[0].trimmingCharacters(in: .whitespaces)) != nil && cols.count >= 2 {
                nameColIndex = 1
            }

            let name = cols[nameColIndex].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }

            var shareCount = 1
            if cols.count > nameColIndex + 1,
               let parsedCount = Int(cols[nameColIndex + 1].trimmingCharacters(in: .whitespacesAndNewlines)),
               parsedCount >= 1 && parsedCount <= 500 {
                shareCount = parsedCount
            }

            let phone = cols.count > nameColIndex + 2 ? cols[nameColIndex + 2].trimmingCharacters(in: .whitespacesAndNewlines) : nil
            rows.append(ParsedShareImportRow(
                memberName: name,
                shareCount: shareCount,
                phone: phone?.isEmpty == true ? nil : phone
            ))
        }
        return rows
    }

    private func splitCSVLine(_ line: String, delimiter: Character) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        for char in line {
            if char == "\"" {
                inQuotes.toggle()
            } else if char == delimiter && !inQuotes {
                result.append(current)
                current = ""
            } else {
                current.append(char)
            }
        }
        result.append(current)
        return result
    }

    /// Đọc file `.xlsx` thật bằng ZIPFoundation + XMLParser (hỗ trợ `xl/sharedStrings.xml` và sheet đầu tiên).
    public func parseXLSX(at url: URL) throws -> [ParsedShareImportRow] {
        let archive: Archive
        do {
            archive = try Archive(url: url, accessMode: .read)
        } catch {
            throw MemberServiceError.importFailed("Tệp Excel không hợp lệ hoặc bị hỏng.")
        }

        var sharedStrings: [String] = []
        if let ssEntry = archive["xl/sharedStrings.xml"] {
            var ssData = Data()
            _ = try archive.extract(ssEntry) { ssData.append($0) }
            sharedStrings = XLSXSharedStringsParser.parse(data: ssData)
        }

        let sheetPath = archive["xl/worksheets/sheet1.xml"] != nil
            ? "xl/worksheets/sheet1.xml"
            : archive.first(where: { $0.path.hasPrefix("xl/worksheets/sheet") && $0.path.hasSuffix(".xml") })?.path

        guard let targetSheetPath = sheetPath, let sheetEntry = archive[targetSheetPath] else {
            throw MemberServiceError.importFailed("Không tìm thấy trang tính trong tệp Excel.")
        }

        var sheetData = Data()
        _ = try archive.extract(sheetEntry) { sheetData.append($0) }
        let matrix = XLSXWorksheetParser.parse(data: sheetData, sharedStrings: sharedStrings)

        var parsedRows: [ParsedShareImportRow] = []
        for (rowIdx, cells) in matrix.enumerated() {
            let nonEmpty = cells.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if nonEmpty.allSatisfy({ $0.isEmpty }) { continue }

            // Bỏ qua các dòng tiêu đề phổ biến ở đầu bảng
            let joinedLower = nonEmpty.joined(separator: " ").lowercased()
            if rowIdx <= 4 && (joinedLower.contains("bảng theo dõi") || joinedLower.contains("ngày bắt đầu")) {
                continue
            }
            if joinedLower.contains("thứ tự") && joinedLower.contains("tên") {
                continue
            }

            var nameIdx = 0
            if nonEmpty.count >= 2 && Int(nonEmpty[0]) != nil {
                nameIdx = 1
            }
            let name = nameIdx < nonEmpty.count ? nonEmpty[nameIdx] : ""
            guard !name.isEmpty else { continue }

            var count = 1
            if nameIdx + 1 < nonEmpty.count,
               let parsed = Int(nonEmpty[nameIdx + 1]),
               parsed >= 1 && parsed <= 500 {
                count = parsed
            }
            parsedRows.append(ParsedShareImportRow(memberName: name, shareCount: count))
        }

        return parsedRows
    }
}

// MARK: - Lightweight XLSX XML Parsers

private final class XLSXSharedStringsParser: NSObject, XMLParserDelegate {
    private var strings: [String] = []
    private var currentText = ""
    private var insideSI = false
    private var insideT = false

    static func parse(data: Data) -> [String] {
        let delegate = XLSXSharedStringsParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.strings
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        if elementName == "si" {
            insideSI = true
            currentText = ""
        } else if elementName == "t" && insideSI {
            insideT = true
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if insideT {
            currentText.append(string)
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "t" {
            insideT = false
        } else if elementName == "si" {
            insideSI = false
            strings.append(currentText)
        }
    }
}

private final class XLSXWorksheetParser: NSObject, XMLParserDelegate {
    private let sharedStrings: [String]
    private var rows: [[String]] = []
    private var currentRow: [Int: String] = [:]
    private var currentColIndex = 0
    private var currentCellType = ""
    private var currentValue = ""
    private var insideValue = false
    private var insideInlineText = false

    private init(sharedStrings: [String]) {
        self.sharedStrings = sharedStrings
    }

    static func parse(data: Data, sharedStrings: [String]) -> [[String]] {
        let delegate = XLSXWorksheetParser(sharedStrings: sharedStrings)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.rows
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        switch elementName {
        case "row":
            currentRow = [:]
        case "c":
            currentCellType = attributeDict["t"] ?? ""
            currentValue = ""
            if let ref = attributeDict["r"] {
                currentColIndex = Self.columnIndex(fromCellReference: ref)
            } else {
                currentColIndex = (currentRow.keys.max() ?? -1) + 1
            }
        case "v":
            insideValue = true
            currentValue = ""
        case "t":
            insideInlineText = true
            currentValue = ""
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if insideValue || insideInlineText {
            currentValue.append(string)
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        switch elementName {
        case "v":
            insideValue = false
        case "t":
            insideInlineText = false
        case "c":
            let resolved: String
            if currentCellType == "s", let idx = Int(currentValue), idx >= 0 && idx < sharedStrings.count {
                resolved = sharedStrings[idx]
            } else {
                resolved = currentValue
            }
            if !resolved.isEmpty {
                currentRow[currentColIndex] = resolved
            }
        case "row":
            let maxCol = currentRow.keys.max() ?? -1
            if maxCol >= 0 {
                let array = (0...maxCol).map { currentRow[$0] ?? "" }
                rows.append(array)
            }
        default:
            break
        }
    }

    private static func columnIndex(fromCellReference ref: String) -> Int {
        var col = 0
        for scalar in ref.unicodeScalars {
            if scalar.value >= 65 && scalar.value <= 90 {
                col = col * 26 + Int(scalar.value - 64)
            } else if scalar.value >= 97 && scalar.value <= 122 {
                col = col * 26 + Int(scalar.value - 96)
            } else {
                break
            }
        }
        return max(0, col - 1)
    }
}
