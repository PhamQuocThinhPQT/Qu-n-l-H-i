import Foundation
import SwiftUI

@MainActor
public final class HuiGridViewModel: ObservableObject {
    @Published public var report: HuiGridReportModel?
    @Published public var zoomScale: CGFloat = 1.0
    @Published public var isFullscreen: Bool = false
    @Published public var searchMemberQuery: String = ""
    @Published public var highlightedShareId: String?
    @Published public var scrollRequest: HuiGridScrollRequest?
    @Published public var selectedCellContext: DrawCellSelectionContext?
    @Published public var errorMessage: String?

    public let groupId: String
    private let dependencies: AppDependencies

    public init(dependencies: AppDependencies, groupId: String) {
        self.dependencies = dependencies
        self.groupId = groupId
    }

    public func reload() {
        do {
            report = try dependencies.huiGroupService.buildReportModel(groupId: groupId)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func zoomIn() {
        zoomScale = min(1.8, zoomScale + 0.15)
    }

    public func zoomOut() {
        zoomScale = max(0.65, zoomScale - 0.15)
    }

    public func resetZoom() {
        zoomScale = 1.0
    }

    public func jumpToCurrentPeriod() {
        guard let report, let currentId = report.currentPeriodId,
              let colIndex = report.periods.firstIndex(where: { $0.periodId == currentId }) else {
            return
        }
        scrollRequest = HuiGridScrollRequest(targetRowIndex: nil, targetPeriodIndex: colIndex)
    }

    public func searchAndScrollToMember() {
        guard let report else { return }
        let q = searchMemberQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            highlightedShareId = nil
            return
        }
        if let rowIndex = report.rows.firstIndex(where: { $0.memberDisplayName.localizedCaseInsensitiveContains(q) }) {
            highlightedShareId = report.rows[rowIndex].shareId
            scrollRequest = HuiGridScrollRequest(targetRowIndex: rowIndex, targetPeriodIndex: nil)
        } else {
            highlightedShareId = nil
            dependencies.preferences.showToast("Không tìm thấy hụi viên \"\(q)\"", style: .info)
        }
    }

    public func selectCell(rowIndex: Int, periodIndex: Int) {
        guard let report,
              rowIndex >= 0 && rowIndex < report.rows.count,
              periodIndex >= 0 && periodIndex < report.periods.count else {
            return
        }
        let row = report.rows[rowIndex]
        let period = report.periods[periodIndex]
        selectedCellContext = DrawCellSelectionContext(
            group: report.group,
            row: row,
            period: period,
            existingDraw: row.primaryDraw(forPeriodId: period.periodId)
        )
    }
}
