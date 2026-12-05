import Foundation

/// Mô hình báo cáo bất biến dùng chung cho cả Bảng theo dõi UI, Excel (.xlsx), PDF và PNG.
/// Đảm bảo mọi định dạng xuất và hiển thị trên màn hình có cùng nội dung, thứ tự phần, ngày tháng và số tiền.
public struct HuiGridReportModel: Equatable, Sendable {
    public struct YearSpan: Equatable, Identifiable, Sendable {
        public let year: Int
        public let startColumnIndex: Int
        public let periodCount: Int

        public var id: Int { year }
        public var title: String { "Năm \(year)" }
    }

    public struct ReportPeriodColumn: Equatable, Identifiable, Sendable {
        public let periodId: String
        public let periodNumber: Int
        public let openingDateISO: String
        public let dayMonthLabel: String
        public let year: Int
        public let status: HuiPeriodStatus

        public var id: String { periodId }
    }

    public struct ReportDrawCell: Equatable, Identifiable, Sendable {
        public let drawId: String
        public let shareId: String
        public let periodId: String
        public let receivedAmount: Int64
        public let notes: String?

        public var id: String { drawId }
    }

    public struct ReportShareRow: Equatable, Identifiable, Sendable {
        public let shareId: String
        public let memberId: String
        public let orderNumber: Int
        public let shareNumber: Int
        public let memberDisplayName: String
        public let drawsByPeriodId: [String: [ReportDrawCell]]

        public var id: String { shareId }

        public func primaryDraw(forPeriodId periodId: String) -> ReportDrawCell? {
            drawsByPeriodId[periodId]?.first
        }

        public func allDraws(forPeriodId periodId: String) -> [ReportDrawCell] {
            drawsByPeriodId[periodId] ?? []
        }

        public var hasAnyDraw: Bool {
            drawsByPeriodId.values.contains { !$0.isEmpty }
        }
    }

    public let group: HuiGroup
    public let titleText: String
    public let subtitleDateRange: String
    public let yearSpans: [YearSpan]
    public let periods: [ReportPeriodColumn]
    public let rows: [ReportShareRow]
    public let currentPeriodId: String?

    public init(
        group: HuiGroup,
        titleText: String,
        subtitleDateRange: String,
        yearSpans: [YearSpan],
        periods: [ReportPeriodColumn],
        rows: [ReportShareRow],
        currentPeriodId: String?
    ) {
        self.group = group
        self.titleText = titleText
        self.subtitleDateRange = subtitleDateRange
        self.yearSpans = yearSpans
        self.periods = periods
        self.rows = rows
        self.currentPeriodId = currentPeriodId
    }

    /// Xây dựng báo cáo chuẩn từ dữ liệu gốc SQLite.
    public static func build(
        group: HuiGroup,
        shares: [HuiShare],
        membersById: [String: Member],
        periods: [HuiPeriod],
        draws: [HuiDraw],
        todayISO: String = VietnamCalendar.todayISODate()
    ) -> HuiGridReportModel {
        let sortedPeriods = periods.sorted { $0.periodNumber < $1.periodNumber }
        let periodColumns: [ReportPeriodColumn] = sortedPeriods.map { period in
            let year = VietnamCalendar.year(ofISODate: period.openingDate)
            return ReportPeriodColumn(
                periodId: period.id,
                periodNumber: period.periodNumber,
                openingDateISO: period.openingDate,
                dayMonthLabel: VietnamCalendar.formatDayMonth(period.openingDate),
                year: year,
                status: period.status
            )
        }

        let yearSpans = computeYearSpans(for: periodColumns)

        // Nhóm các lần ăn hụi còn hiệu lực theo (shareId, periodId)
        var drawLookup: [String: [String: [ReportDrawCell]]] = [:]
        for draw in draws where draw.deletedAt == nil {
            let cell = ReportDrawCell(
                drawId: draw.id,
                shareId: draw.shareId,
                periodId: draw.periodId,
                receivedAmount: draw.receivedAmount,
                notes: draw.notes
            )
            drawLookup[draw.shareId, default: [:]][draw.periodId, default: []].append(cell)
        }

        let sortedShares = shares.sorted {
            if $0.displayOrder != $1.displayOrder {
                return $0.displayOrder < $1.displayOrder
            }
            return $0.shareNumber < $1.shareNumber
        }

        let rows: [ReportShareRow] = sortedShares.enumerated().map { index, share in
            let memberName = membersById[share.memberId]?.displayName ?? "Không rõ"
            return ReportShareRow(
                shareId: share.id,
                memberId: share.memberId,
                orderNumber: index + 1,
                shareNumber: share.shareNumber,
                memberDisplayName: memberName,
                drawsByPeriodId: drawLookup[share.id] ?? [:]
            )
        }

        let currentPeriodId = Self.resolveCurrentPeriodId(columns: periodColumns, todayISO: todayISO)

        let titlePrefix: String
        switch group.frequencyType {
        case .daily: titlePrefix = "BẢNG THEO DÕI HỤI NGÀY"
        case .weekly: titlePrefix = "BẢNG THEO DÕI HỤI TUẦN"
        case .biweekly: titlePrefix = "BẢNG THEO DÕI HỤI NỬA THÁNG"
        case .monthly: titlePrefix = "BẢNG THEO DÕI HỤI THÁNG"
        case .custom: titlePrefix = "BẢNG THEO DÕI HỤI"
        }

        let amountUpper = CurrencyFormatter.formatFull(group.amount).uppercased(with: Locale(identifier: "vi_VN"))
        let titleText = "\(titlePrefix) \(amountUpper)"
        let startLong = VietnamCalendar.formatVietnameseLong(group.startDate)
        let endLong = VietnamCalendar.formatVietnameseLong(group.endDate)
        let subtitleDateRange = "Ngày bắt đầu: \(startLong) – Ngày kết thúc: \(endLong)"

        return HuiGridReportModel(
            group: group,
            titleText: titleText,
            subtitleDateRange: subtitleDateRange,
            yearSpans: yearSpans,
            periods: periodColumns,
            rows: rows,
            currentPeriodId: currentPeriodId
        )
    }

    /// Trả về bản cắt theo khoảng kỳ hoặc bảng trống (khi xuất mẫu trắng).
    public func sliced(periodNumberRange: ClosedRange<Int>? = nil, includeDrawData: Bool = true) -> HuiGridReportModel {
        let filteredPeriods: [ReportPeriodColumn]
        if let range = periodNumberRange {
            filteredPeriods = periods.filter { range.contains($0.periodNumber) }
        } else {
            filteredPeriods = periods
        }

        let allowedPeriodIds = Set(filteredPeriods.map(\.periodId))
        let slicedRows: [ReportShareRow] = rows.map { row in
            let filteredDraws: [String: [ReportDrawCell]]
            if includeDrawData {
                filteredDraws = row.drawsByPeriodId.filter { allowedPeriodIds.contains($0.key) }
            } else {
                filteredDraws = [:]
            }
            return ReportShareRow(
                shareId: row.shareId,
                memberId: row.memberId,
                orderNumber: row.orderNumber,
                shareNumber: row.shareNumber,
                memberDisplayName: row.memberDisplayName,
                drawsByPeriodId: filteredDraws
            )
        }

        return HuiGridReportModel(
            group: group,
            titleText: titleText,
            subtitleDateRange: subtitleDateRange,
            yearSpans: Self.computeYearSpans(for: filteredPeriods),
            periods: filteredPeriods,
            rows: slicedRows,
            currentPeriodId: allowedPeriodIds.contains(currentPeriodId ?? "") ? currentPeriodId : nil
        )
    }

    public func slicedByYear(includeDrawData: Bool = true) -> [HuiGridReportModel] {
        var ranges: [ClosedRange<Int>] = []
        for span in yearSpans {
            let startIdx = span.startColumnIndex
            let endIdx = min(periods.count - 1, startIdx + span.periodCount - 1)
            if startIdx <= endIdx {
                ranges.append(periods[startIdx].periodNumber...periods[endIdx].periodNumber)
            }
        }
        return ranges.map { sliced(periodNumberRange: $0, includeDrawData: includeDrawData) }
    }

    public func sliced(chunkSize: Int, includeDrawData: Bool = true) -> [HuiGridReportModel] {
        guard chunkSize > 0, !periods.isEmpty else {
            return [sliced(periodNumberRange: nil, includeDrawData: includeDrawData)]
        }
        var result: [HuiGridReportModel] = []
        var idx = 0
        while idx < periods.count {
            let endIdx = min(periods.count - 1, idx + chunkSize - 1)
            let range = periods[idx].periodNumber...periods[endIdx].periodNumber
            result.append(sliced(periodNumberRange: range, includeDrawData: includeDrawData))
            idx += chunkSize
        }
        return result
    }

    public static func computeYearSpans(for columns: [ReportPeriodColumn]) -> [YearSpan] {
        guard !columns.isEmpty else { return [] }
        var spans: [YearSpan] = []
        var currentYear = columns[0].year
        var startIndex = 0
        var count = 0

        for (index, col) in columns.enumerated() {
            if col.year == currentYear {
                count += 1
            } else {
                spans.append(YearSpan(year: currentYear, startColumnIndex: startIndex, periodCount: count))
                currentYear = col.year
                startIndex = index
                count = 1
            }
        }
        spans.append(YearSpan(year: currentYear, startColumnIndex: startIndex, periodCount: count))
        return spans
    }

    private static func resolveCurrentPeriodId(columns: [ReportPeriodColumn], todayISO: String) -> String? {
        if let exact = columns.first(where: { $0.openingDateISO == todayISO }) {
            return exact.periodId
        }
        if let nextUpcoming = columns.first(where: { $0.openingDateISO > todayISO }) {
            return nextUpcoming.periodId
        }
        return columns.last?.periodId
    }
}
