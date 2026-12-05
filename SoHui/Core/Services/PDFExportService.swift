import Foundation
import CoreGraphics
import UIKit

/// Xuất PDF vector sắc nét theo đúng bố cục bảng Excel & PNG:
/// - Hỗ trợ A4 ngang, A3 ngang, Tự động, hoặc vừa 1 trang nếu không làm chữ quá nhỏ.
/// - Tự động chia trang ngang và dọc khi bảng lớn; lặp lại 3 hàng tiêu đề trên mỗi trang và lặp lại 2 cột Thứ tự/Tên khi chia ngang.
public final class PDFExportService: Sendable {
    public init() {}

    public func export(
        report: HuiGridReportModel,
        options: ExportOptions,
        outputDirectory: URL? = nil
    ) async throws -> ExportOutputFile {
        try await Task.detached(priority: .userInitiated) {
            try self.exportSynchronously(report: report, options: options, outputDirectory: outputDirectory)
        }.value
    }

    public func exportSynchronously(
        report: HuiGridReportModel,
        options: ExportOptions,
        outputDirectory: URL? = nil
    ) throws -> ExportOutputFile {
        let prepared = report.sliced(periodNumberRange: options.periodRange, includeDrawData: options.includeDrawData)
        guard !prepared.periods.isEmpty else {
            throw ExportServiceError.emptyData
        }

        let targetDir = outputDirectory ?? FileManager.default.temporaryDirectory.appendingPathComponent("SoHuiExports", isDirectory: true)
        try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)

        let fileName = SafeFileNamer.makeExportFileName(amount: prepared.group.amount, fileExtension: "pdf")
        let destURL = SafeFileNamer.uniqueFileURL(in: targetDir, fileName: fileName)

        let metrics = ReportTableRenderer.Metrics(report: prepared, amountStyle: options.amountStyle)
        let fullTableWidth = metrics.frozenLeftWidth + CGFloat(prepared.periods.count) * metrics.periodColWidth
        let fullTableHeight = metrics.frozenTopHeight + CGFloat(prepared.rows.count) * metrics.dataRowHeight

        let resolvedPaper: ExportPaperSize
        switch options.paperSize {
        case .auto:
            resolvedPaper = (prepared.periods.count > 12 || prepared.rows.count > 18) ? .a3Landscape : .a4Landscape
        default:
            resolvedPaper = options.paperSize
        }

        let pageSize = resolvedPaper.pageSizePoints
        let printableWidth = pageSize.width - metrics.marginX * 2
        let printableHeight = pageSize.height - metrics.marginTop - metrics.marginBottom - (metrics.titleHeight + metrics.subtitleHeight + metrics.headerGap) - 18

        // Nếu chọn vừa 1 trang hoặc bảng vừa đủ rộng/cao mà không cần thu nhỏ quá 0.72x
        let fitScale = min(printableWidth / max(1, fullTableWidth), printableHeight / max(1, fullTableHeight))
        let canFitOnSinglePage = (options.paperSize == .singlePageFit && fitScale >= 0.72) || (fullTableWidth <= printableWidth && fullTableHeight <= printableHeight)

        let pdfRenderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize))
        var pageCount = 0

        let pdfData = pdfRenderer.pdfData { ctx in
            if canFitOnSinglePage {
                pageCount = 1
                ctx.beginPage()
                UIColor.white.setFill()
                ctx.fill(CGRect(origin: .zero, size: pageSize))

                let scale = min(1.0, fitScale)
                ctx.cgContext.saveGState()
                ctx.cgContext.translateBy(x: metrics.marginX, y: metrics.marginTop)
                ctx.cgContext.scaleBy(x: scale, y: scale)
                ReportTableRenderer.drawTable(
                    in: ctx.cgContext,
                    report: prepared,
                    rowRange: 0..<prepared.rows.count,
                    periodRange: 0..<prepared.periods.count,
                    amountStyle: options.amountStyle,
                    origin: .zero,
                    metrics: metrics,
                    includeDocumentTitle: true
                )
                ctx.cgContext.restoreGState()
            } else {
                // Chia theo trang ngang & dọc mà vẫn giữ kích thước chữ rõ nét (100% scale, không bóp chữ)
                let colsPerPage = max(1, Int(floor((printableWidth - metrics.frozenLeftWidth) / metrics.periodColWidth)))
                let rowsPerPage = max(1, Int(floor((printableHeight - metrics.frozenTopHeight) / metrics.dataRowHeight)))

                let periodChunks = makeRanges(total: prepared.periods.count, chunkSize: colsPerPage)
                let rowChunks = makeRanges(total: prepared.rows.count, chunkSize: rowsPerPage)
                let totalPages = periodChunks.count * rowChunks.count

                for rRange in rowChunks {
                    for pRange in periodChunks {
                        pageCount += 1
                        ctx.beginPage()
                        UIColor.white.setFill()
                        ctx.fill(CGRect(origin: .zero, size: pageSize))

                        ReportTableRenderer.drawTable(
                            in: ctx.cgContext,
                            report: prepared,
                            rowRange: rRange,
                            periodRange: pRange,
                            amountStyle: options.amountStyle,
                            origin: CGPoint(x: metrics.marginX, y: metrics.marginTop),
                            metrics: metrics,
                            includeDocumentTitle: true
                        )

                        // Đánh số trang gọn ở góc dưới bên phải
                        let footer = "Trang \(pageCount)/\(totalPages)" as NSString
                        let footerAttrs: [NSAttributedString.Key: Any] = [
                            .font: ReportTableRenderer.timesNewRomanFont(size: 9.5, bold: false),
                            .foregroundColor: UIColor.darkGray
                        ]
                        let fSize = footer.size(withAttributes: footerAttrs)
                        footer.draw(
                            at: CGPoint(x: pageSize.width - metrics.marginX - fSize.width, y: pageSize.height - 20),
                            withAttributes: footerAttrs
                        )
                    }
                }
            }
        }

        try pdfData.write(to: destURL, options: .atomic)
        return ExportOutputFile(
            format: .pdf,
            fileURLs: [destURL],
            primaryFileName: destURL.lastPathComponent,
            summaryText: "\(pageCount) trang • Vector PDF"
        )
    }

    private func makeRanges(total: Int, chunkSize: Int) -> [Range<Int>] {
        guard total > 0 else { return [0..<0] }
        var ranges: [Range<Int>] = []
        var start = 0
        while start < total {
            let end = min(total, start + chunkSize)
            ranges.append(start..<end)
            start = end
        }
        return ranges
    }
}
