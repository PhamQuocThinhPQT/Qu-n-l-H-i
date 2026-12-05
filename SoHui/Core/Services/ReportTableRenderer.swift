import Foundation
import CoreGraphics
import UIKit

/// Renderer dùng chung cho PNG và PDF vector: giữ đúng bố cục bảng Excel đen trắng, font Times New Roman.
public enum ReportTableRenderer {
    public struct Metrics {
        public let marginX: CGFloat = 28
        public let marginTop: CGFloat = 24
        public let marginBottom: CGFloat = 24
        public let titleHeight: CGFloat = 28
        public let subtitleHeight: CGFloat = 22
        public let headerGap: CGFloat = 10
        public let yearRowHeight: CGFloat = 24
        public let periodRowHeight: CGFloat = 24
        public let dateRowHeight: CGFloat = 24
        public let dataRowHeight: CGFloat = 26
        public let orderColWidth: CGFloat = 44
        public let nameColWidth: CGFloat
        public let periodColWidth: CGFloat

        public init(report: HuiGridReportModel, amountStyle: AmountDisplayStyle) {
            let maxNameChars = report.rows.map { $0.memberDisplayName.count }.max() ?? 12
            self.nameColWidth = min(210, max(122, CGFloat(maxNameChars) * 7.4 + 20))
            self.periodColWidth = (amountStyle == .full) ? 106 : 74
        }

        public var frozenTopHeight: CGFloat {
            yearRowHeight + periodRowHeight + dateRowHeight
        }

        public var frozenLeftWidth: CGFloat {
            orderColWidth + nameColWidth
        }
    }

    public static func timesNewRomanFont(size: CGFloat, bold: Bool = false) -> UIFont {
        if bold {
            return UIFont(name: "TimesNewRomanPS-BoldMT", size: size)
                ?? UIFont(name: "Georgia-Bold", size: size)
                ?? UIFont.boldSystemFont(ofSize: size)
        } else {
            return UIFont(name: "TimesNewRomanPSMT", size: size)
                ?? UIFont(name: "Georgia", size: size)
                ?? UIFont.systemFont(ofSize: size)
        }
    }

    /// Vẽ một lát cắt báo cáo (toàn bộ bảng hoặc một trang của PDF/PNG) vào `CGContext` hiện hành.
    public static func drawTable(
        in cgContext: CGContext,
        report: HuiGridReportModel,
        rowRange: Range<Int>,
        periodRange: Range<Int>,
        amountStyle: AmountDisplayStyle,
        origin: CGPoint,
        metrics: Metrics,
        includeDocumentTitle: Bool
    ) {
        UIGraphicsPushContext(cgContext)
        defer { UIGraphicsPopContext() }

        let slicedPeriods = Array(report.periods[periodRange])
        let slicedRows = Array(report.rows[rowRange])
        let tableWidth = metrics.frozenLeftWidth + CGFloat(slicedPeriods.count) * metrics.periodColWidth
        let titleBlockHeight = includeDocumentTitle ? (metrics.titleHeight + metrics.subtitleHeight + metrics.headerGap) : 0
        let tableTopY = origin.y + titleBlockHeight
        let tableHeight = metrics.frozenTopHeight + CGFloat(slicedRows.count) * metrics.dataRowHeight

        // 1. Tiêu đề chính & Ngày bắt đầu - kết thúc
        if includeDocumentTitle {
            drawCenteredText(
                report.titleText,
                in: CGRect(x: origin.x, y: origin.y, width: tableWidth, height: metrics.titleHeight),
                font: timesNewRomanFont(size: 16, bold: true)
            )
            drawCenteredText(
                report.subtitleDateRange,
                in: CGRect(x: origin.x, y: origin.y + metrics.titleHeight, width: tableWidth, height: metrics.subtitleHeight),
                font: timesNewRomanFont(size: 12, bold: false)
            )
        }

        // 2. Đường kẻ dọc & ngang bên trong (mảnh 0.6pt)
        cgContext.setStrokeColor(UIColor.black.cgColor)
        cgContext.setLineWidth(0.6)

        let yYearBottom = tableTopY + metrics.yearRowHeight
        let yPeriodBottom = yYearBottom + metrics.periodRowHeight
        let yDateBottom = yPeriodBottom + metrics.dateRowHeight
        let tableBottomY = tableTopY + tableHeight

        // Hàng ngang tiêu đề & các dòng dữ liệu
        drawLine(cgContext, from: CGPoint(x: origin.x, y: yYearBottom), to: CGPoint(x: origin.x + tableWidth, y: yYearBottom))
        drawLine(cgContext, from: CGPoint(x: origin.x, y: yPeriodBottom), to: CGPoint(x: origin.x + tableWidth, y: yPeriodBottom))
        drawLine(cgContext, from: CGPoint(x: origin.x, y: yDateBottom), to: CGPoint(x: origin.x + tableWidth, y: yDateBottom))

        for i in 1..<slicedRows.count {
            let y = yDateBottom + CGFloat(i) * metrics.dataRowHeight
            drawLine(cgContext, from: CGPoint(x: origin.x, y: y), to: CGPoint(x: origin.x + tableWidth, y: y))
        }

        // Cột dọc: giữa Thứ tự và Tên (từ hàng Kỳ xuống đáy bảng, bỏ qua hàng Năm để gộp A3:B3)
        let xNameLeft = origin.x + metrics.orderColWidth
        drawLine(cgContext, from: CGPoint(x: xNameLeft, y: yYearBottom), to: CGPoint(x: xNameLeft, y: tableBottomY))

        let xDataLeft = origin.x + metrics.frozenLeftWidth
        drawLine(cgContext, from: CGPoint(x: xDataLeft, y: tableTopY), to: CGPoint(x: xDataLeft, y: tableBottomY))

        // Đường dọc ngăn giữa các kỳ (từ hàng Kỳ xuống đáy bảng)
        for colIdx in 1..<slicedPeriods.count {
            let x = xDataLeft + CGFloat(colIdx) * metrics.periodColWidth
            drawLine(cgContext, from: CGPoint(x: x, y: yYearBottom), to: CGPoint(x: x, y: tableBottomY))
        }

        // Nhóm Năm trên lát cắt kỳ hiện tại
        let localSpans = HuiGridReportModel.computeYearSpans(for: slicedPeriods)
        for span in localSpans {
            let spanStartX = xDataLeft + CGFloat(span.startColumnIndex) * metrics.periodColWidth
            let spanWidth = CGFloat(span.periodCount) * metrics.periodColWidth
            if span.startColumnIndex > 0 {
                drawLine(cgContext, from: CGPoint(x: spanStartX, y: tableTopY), to: CGPoint(x: spanStartX, y: yYearBottom))
            }
            drawCenteredText(
                span.title,
                in: CGRect(x: spanStartX, y: tableTopY, width: spanWidth, height: metrics.yearRowHeight),
                font: timesNewRomanFont(size: 11, bold: true)
            )
        }

        // Tiêu đề Thứ tự | Tên | Ngày khui
        let headerFont = timesNewRomanFont(size: 11, bold: true)
        drawCenteredText("Thứ tự", in: CGRect(x: origin.x, y: yYearBottom, width: metrics.orderColWidth, height: metrics.periodRowHeight), font: headerFont)
        drawLeftText("Tên", in: CGRect(x: xNameLeft + 6, y: yYearBottom, width: metrics.nameColWidth - 10, height: metrics.periodRowHeight), font: headerFont)
        drawCenteredText("Ngày khui", in: CGRect(x: xNameLeft, y: yPeriodBottom, width: metrics.nameColWidth, height: metrics.dateRowHeight), font: headerFont)

        for (idx, col) in slicedPeriods.enumerated() {
            let x = xDataLeft + CGFloat(idx) * metrics.periodColWidth
            drawCenteredText("\(col.periodNumber)", in: CGRect(x: x, y: yYearBottom, width: metrics.periodColWidth, height: metrics.periodRowHeight), font: headerFont)
            drawCenteredText(col.dayMonthLabel, in: CGRect(x: x, y: yPeriodBottom, width: metrics.periodColWidth, height: metrics.dateRowHeight), font: headerFont)
        }

        // Các dòng phần hụi
        let bodyFont = timesNewRomanFont(size: 11, bold: false)
        let drawFont = timesNewRomanFont(size: amountStyle == .full ? 9.5 : 10.5, bold: true)
        for (rIdx, row) in slicedRows.enumerated() {
            let y = yDateBottom + CGFloat(rIdx) * metrics.dataRowHeight
            drawCenteredText("\(row.orderNumber)", in: CGRect(x: origin.x, y: y, width: metrics.orderColWidth, height: metrics.dataRowHeight), font: bodyFont)
            drawLeftText(row.memberDisplayName, in: CGRect(x: xNameLeft + 6, y: y, width: metrics.nameColWidth - 10, height: metrics.dataRowHeight), font: bodyFont)

            for (cIdx, col) in slicedPeriods.enumerated() {
                let draws = row.allDraws(forPeriodId: col.periodId)
                guard !draws.isEmpty else { continue }
                let text = draws.map { CurrencyFormatter.formatGridCell($0.receivedAmount, style: amountStyle) }.joined(separator: "\n")
                let x = xDataLeft + CGFloat(cIdx) * metrics.periodColWidth
                drawCenteredText(text, in: CGRect(x: x + 2, y: y, width: metrics.periodColWidth - 4, height: metrics.dataRowHeight), font: drawFont)
            }
        }

        // 3. Viền ngoài bảng đậm hơn viền trong (1.8pt)
        cgContext.setStrokeColor(UIColor.black.cgColor)
        cgContext.setLineWidth(1.8)
        cgContext.stroke(CGRect(x: origin.x, y: tableTopY, width: tableWidth, height: tableHeight))
    }

    private static func drawLine(_ ctx: CGContext, from: CGPoint, to: CGPoint) {
        ctx.move(to: from)
        ctx.addLine(to: to)
        ctx.strokePath()
    }

    private static func drawCenteredText(_ text: String, in rect: CGRect, font: UIFont) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: UIColor.black,
            .paragraphStyle: paragraph
        ]
        let ns = text as NSString
        let size = ns.size(withAttributes: attrs)
        let yOffset = max(0, (rect.height - size.height) / 2.0)
        let drawRect = CGRect(x: rect.minX, y: rect.minY + yOffset, width: rect.width, height: rect.height - yOffset)
        ns.draw(in: drawRect, withAttributes: attrs)
    }

    private static func drawLeftText(_ text: String, in rect: CGRect, font: UIFont) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .left
        paragraph.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: UIColor.black,
            .paragraphStyle: paragraph
        ]
        let ns = text as NSString
        let size = ns.size(withAttributes: attrs)
        let yOffset = max(0, (rect.height - size.height) / 2.0)
        let drawRect = CGRect(x: rect.minX, y: rect.minY + yOffset, width: rect.width, height: rect.height - yOffset)
        ns.draw(in: drawRect, withAttributes: attrs)
    }
}
