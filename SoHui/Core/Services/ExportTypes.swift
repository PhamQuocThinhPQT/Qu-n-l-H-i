import Foundation
import CoreGraphics

public enum ExportFormat: String, CaseIterable, Identifiable, Sendable {
    case excel = "xlsx"
    case pdf = "pdf"
    case png = "png"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .excel: return "Excel (.xlsx)"
        case .pdf: return "PDF (Vector)"
        case .png: return "Ảnh PNG"
        }
    }
}

public enum ExportPaperSize: String, CaseIterable, Identifiable, Sendable {
    case auto = "auto"
    case a4Landscape = "a4"
    case a3Landscape = "a3"
    case singlePageFit = "single_page"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: return "Tự động (A4 / A3 ngang)"
        case .a4Landscape: return "A4 ngang"
        case .a3Landscape: return "A3 ngang"
        case .singlePageFit: return "Toàn bộ trên 1 trang (nếu vừa)"
        }
    }

    public var pageSizePoints: CGSize {
        switch self {
        case .a4Landscape, .auto:
            return CGSize(width: 841.89, height: 595.28) // A4 ngang 297x210mm
        case .a3Landscape, .singlePageFit:
            return CGSize(width: 1190.55, height: 841.89) // A3 ngang 420x297mm
        }
    }
}

public enum PNGResolutionPreset: Equatable, Hashable, Identifiable, Sendable {
    case standard
    case hd
    case high
    case ultra4K
    case custom(widthPx: Int)

    public var id: String {
        switch self {
        case .standard: return "standard"
        case .hd: return "hd"
        case .high: return "high"
        case .ultra4K: return "4k"
        case .custom(let w): return "custom_\(w)"
        }
    }

    public var displayName: String {
        switch self {
        case .standard: return "Tiêu chuẩn (1280px)"
        case .hd: return "HD (1920px)"
        case .high: return "Chất lượng cao (2560px)"
        case .ultra4K: return "4K (3840px)"
        case .custom(let w): return "Tùy chỉnh (\(w)px)"
        }
    }

    public var targetMinWidthPx: Int {
        switch self {
        case .standard: return 1280
        case .hd: return 1920
        case .high: return 2560
        case .ultra4K: return 3840
        case .custom(let w): return max(800, min(8192, w))
        }
    }
}

public enum PNGSliceMode: Equatable, Hashable, Sendable {
    case singleFullImage
    case byYear
    case every12Periods
    case customRange(startPeriod: Int, endPeriod: Int)
}

public struct ExportOptions: Sendable {
    public var format: ExportFormat
    public var periodRange: ClosedRange<Int>?
    public var includeDrawData: Bool
    public var amountStyle: AmountDisplayStyle
    public var paperSize: ExportPaperSize
    public var pngResolution: PNGResolutionPreset
    public var pngSliceMode: PNGSliceMode
    public var exportAllGroups: Bool

    public init(
        format: ExportFormat = .excel,
        periodRange: ClosedRange<Int>? = nil,
        includeDrawData: Bool = true,
        amountStyle: AmountDisplayStyle = .compact,
        paperSize: ExportPaperSize = .auto,
        pngResolution: PNGResolutionPreset = .high,
        pngSliceMode: PNGSliceMode = .singleFullImage,
        exportAllGroups: Bool = false
    ) {
        self.format = format
        self.periodRange = periodRange
        self.includeDrawData = includeDrawData
        self.amountStyle = amountStyle
        self.paperSize = paperSize
        self.pngResolution = pngResolution
        self.pngSliceMode = pngSliceMode
        self.exportAllGroups = exportAllGroups
    }
}

public struct ExportOutputFile: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public let format: ExportFormat
    public let fileURLs: [URL]
    public let primaryFileName: String
    public let summaryText: String

    public init(format: ExportFormat, fileURLs: [URL], primaryFileName: String, summaryText: String) {
        self.format = format
        self.fileURLs = fileURLs
        self.primaryFileName = primaryFileName
        self.summaryText = summaryText
    }
}

public enum ExportServiceError: LocalizedError {
    case emptyData
    case writeFailed(String)
    case imageRenderFailed

    public var errorDescription: String? {
        switch self {
        case .emptyData:
            return "Không có dữ liệu bảng để xuất."
        case .writeFailed(let msg):
            return "Lỗi ghi tệp xuất: \(msg)"
        case .imageRenderFailed:
            return "Không thể kết xuất ảnh PNG cho kích thước này."
        }
    }
}
