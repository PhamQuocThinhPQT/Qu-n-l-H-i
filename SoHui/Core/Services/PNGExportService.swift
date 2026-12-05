import Foundation
import CoreGraphics
import UIKit

/// Xuất toàn bộ bảng theo dõi hụi thành ảnh PNG chất lượng cao bằng Core Graphics từ dữ liệu gốc:
/// - Không chụp màn hình ScrollView.
/// - Không thanh công cụ, không watermark, không quảng cáo, không bảng thống kê thu chi.
/// - Hỗ trợ 1 ảnh toàn bộ, chia theo năm, chia 12 kỳ, hoặc khoảng kỳ tùy chọn (luôn lặp lại Thứ tự & Tên).
public final class PNGExportService: Sendable {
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
        let baseReport = report.sliced(periodNumberRange: options.periodRange, includeDrawData: options.includeDrawData)
        guard !baseReport.periods.isEmpty else {
            throw ExportServiceError.emptyData
        }

        let slices: [HuiGridReportModel]
        switch options.pngSliceMode {
        case .singleFullImage:
            slices = [baseReport]
        case .byYear:
            slices = baseReport.slicedByYear(includeDrawData: options.includeDrawData)
        case .every12Periods:
            slices = baseReport.sliced(chunkSize: 12, includeDrawData: options.includeDrawData)
        case .customRange(let startP, let endP):
            let clamped = max(1, startP)...max(startP, endP)
            slices = [baseReport.sliced(periodNumberRange: clamped, includeDrawData: options.includeDrawData)]
        }

        let validSlices = slices.filter { !$0.periods.isEmpty }
        guard !validSlices.isEmpty else {
            throw ExportServiceError.emptyData
        }

        let targetDir = outputDirectory ?? FileManager.default.temporaryDirectory.appendingPathComponent("SoHuiExports", isDirectory: true)
        try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)

        var outputURLs: [URL] = []
        for (index, slice) in validSlices.enumerated() {
            let suffix = validSlices.count > 1 ? "Phan\(index + 1)" : nil
            let fileName = SafeFileNamer.makeExportFileName(
                amount: slice.group.amount,
                fileExtension: "png",
                suffix: suffix
            )
            let destURL = SafeFileNamer.uniqueFileURL(in: targetDir, fileName: fileName)
            try renderPNG(slice: slice, options: options, destinationURL: destURL)
            outputURLs.append(destURL)
        }

        let primaryName = outputURLs.first?.lastPathComponent ?? "SoHui.png"
        return ExportOutputFile(
            format: .png,
            fileURLs: outputURLs,
            primaryFileName: primaryName,
            summaryText: "\(outputURLs.count) ảnh PNG • \(options.pngResolution.displayName)"
        )
    }

    private func renderPNG(slice: HuiGridReportModel, options: ExportOptions, destinationURL: URL) throws {
        try autoreleasepool {
            let metrics = ReportTableRenderer.Metrics(report: slice, amountStyle: options.amountStyle)
            let tableWidth = metrics.frozenLeftWidth + CGFloat(slice.periods.count) * metrics.periodColWidth
            let tableHeight = metrics.frozenTopHeight + CGFloat(slice.rows.count) * metrics.dataRowHeight
            let logicalWidth = metrics.marginX * 2 + tableWidth
            let logicalHeight = metrics.marginTop + metrics.titleHeight + metrics.subtitleHeight + metrics.headerGap + tableHeight + metrics.marginBottom

            // Tính scale đảm bảo đạt chiều rộng độ phân giải yêu cầu nhưng giữ ngưỡng bộ nhớ an toàn trên iPhone
            let desiredScale = CGFloat(options.pngResolution.targetMinWidthPx) / max(1, logicalWidth)
            let maxSafePixelsPerAxis: CGFloat = 10_000
            let safeMaxScaleByWidth = maxSafePixelsPerAxis / max(1, logicalWidth)
            let safeMaxScaleByHeight = maxSafePixelsPerAxis / max(1, logicalHeight)
            let renderScale = max(1.0, min(max(desiredScale, 2.0), min(safeMaxScaleByWidth, safeMaxScaleByHeight)))

            let format = UIGraphicsImageRendererFormat()
            format.scale = renderScale
            format.opaque = true

            let renderer = UIGraphicsImageRenderer(size: CGSize(width: logicalWidth, height: logicalHeight), format: format)
            let pngData = renderer.pngData { ctx in
                UIColor.white.setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: logicalWidth, height: logicalHeight))

                ReportTableRenderer.drawTable(
                    in: ctx.cgContext,
                    report: slice,
                    rowRange: 0..<slice.rows.count,
                    periodRange: 0..<slice.periods.count,
                    amountStyle: options.amountStyle,
                    origin: CGPoint(x: metrics.marginX, y: metrics.marginTop),
                    metrics: metrics,
                    includeDocumentTitle: true
                )
            }

            try pngData.write(to: destinationURL, options: .atomic)
        }
    }
}
