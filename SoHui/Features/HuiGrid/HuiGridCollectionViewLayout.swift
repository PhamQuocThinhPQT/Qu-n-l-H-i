import UIKit

/// Layout lưới cho Bảng theo dõi hụi:
/// - Cố định 3 hàng tiêu đề trên cùng: Năm (gộp cột) -> Số kỳ -> Ngày khui.
/// - Cố định 2 cột bên trái: Thứ tự -> Tên hụi viên.
/// - Tối ưu hiển thị cho bảng lớn (30x30, 50x50, 100x100) bằng cách chỉ sinh attributes cho vùng nhìn thấy.
public final class HuiGridCollectionViewLayout: UICollectionViewLayout {
    public enum Section: Int, CaseIterable {
        case topLeftCorner = 0   // 5 ô góc cố định (x, y)
        case yearHeaders = 1     // Hàng 0: Năm (gộp nhiều kỳ)
        case periodHeaders = 2   // Hàng 1: Số thứ tự kỳ
        case dateHeaders = 3     // Hàng 2: Ngày khui
        case orderColumn = 4     // Cột 0: Thứ tự phần
        case nameColumn = 5      // Cột 1: Tên hụi viên
        case dataCells = 6       // Thân bảng: row x period
    }

    public var report: HuiGridReportModel? {
        didSet { invalidateLayout() }
    }

    public var zoomScale: CGFloat = 1.0 {
        didSet {
            let clamped = min(max(zoomScale, 0.65), 1.8)
            if clamped != zoomScale { zoomScale = clamped }
            invalidateLayout()
        }
    }

    // Kích thước gốc trước khi nhân zoomScale
    private let baseOrderWidth: CGFloat = 48
    private let baseNameWidth: CGFloat = 132
    private let basePeriodWidth: CGFloat = 86
    private let baseYearRowHeight: CGFloat = 28
    private let basePeriodRowHeight: CGFloat = 28
    private let baseDateRowHeight: CGFloat = 28
    private let baseDataRowHeight: CGFloat = 38

    public var orderWidth: CGFloat { (baseOrderWidth * zoomScale).rounded() }
    public var nameWidth: CGFloat { (baseNameWidth * zoomScale).rounded() }
    public var periodWidth: CGFloat { (basePeriodWidth * zoomScale).rounded() }
    public var yearRowHeight: CGFloat { (baseYearRowHeight * zoomScale).rounded() }
    public var periodRowHeight: CGFloat { (basePeriodRowHeight * zoomScale).rounded() }
    public var dateRowHeight: CGFloat { (baseDateRowHeight * zoomScale).rounded() }
    public var dataRowHeight: CGFloat { (baseDataRowHeight * zoomScale).rounded() }

    public var frozenLeftWidth: CGFloat { orderWidth + nameWidth }
    public var frozenTopHeight: CGFloat { yearRowHeight + periodRowHeight + dateRowHeight }

    private var totalContentSize: CGSize = .zero

    public override var collectionViewContentSize: CGSize {
        totalContentSize
    }

    public override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        true
    }

    public override func prepare() {
        super.prepare()
        guard let report else {
            totalContentSize = .zero
            return
        }
        let width = frozenLeftWidth + CGFloat(report.periods.count) * periodWidth
        let height = frozenTopHeight + CGFloat(report.rows.count) * dataRowHeight
        totalContentSize = CGSize(width: width, height: height)
    }

    public override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        guard let collectionView, let report else { return nil }
        var attributes: [UICollectionViewLayoutAttributes] = []

        let offsetX = max(0, collectionView.contentOffset.x)
        let offsetY = max(0, collectionView.contentOffset.y)

        // 1. Góc cố định (Section 0): 5 ô
        for item in 0..<5 {
            if let attr = layoutAttributesForItem(at: IndexPath(item: item, section: Section.topLeftCorner.rawValue)) {
                attributes.append(attr)
            }
        }

        let periodCount = report.periods.count
        let rowCount = report.rows.count

        // Tính dải cột kỳ đang hiển thị
        let minPeriodCol: Int
        let maxPeriodCol: Int
        if periodCount > 0 {
            let visibleMinX = max(0, rect.minX - frozenLeftWidth)
            let visibleMaxX = max(0, rect.maxX - frozenLeftWidth)
            minPeriodCol = max(0, Int(floor(visibleMinX / periodWidth)) - 1)
            maxPeriodCol = min(periodCount - 1, Int(ceil(visibleMaxX / periodWidth)) + 1)
        } else {
            minPeriodCol = 0
            maxPeriodCol = -1
        }

        // Tính dải hàng đang hiển thị
        let minRow: Int
        let maxRow: Int
        if rowCount > 0 {
            let visibleMinY = max(0, rect.minY - frozenTopHeight)
            let visibleMaxY = max(0, rect.maxY - frozenTopHeight)
            minRow = max(0, Int(floor(visibleMinY / dataRowHeight)) - 1)
            maxRow = min(rowCount - 1, Int(ceil(visibleMaxY / dataRowHeight)) + 1)
        } else {
            minRow = 0
            maxRow = -1
        }

        // 2. Hàng Năm (Section 1) - gộp cột theo YearSpan
        for (spanIdx, span) in report.yearSpans.enumerated() {
            let startX = frozenLeftWidth + CGFloat(span.startColumnIndex) * periodWidth
            let spanW = CGFloat(span.periodCount) * periodWidth
            if startX + spanW >= rect.minX && startX <= rect.maxX {
                let attr = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: spanIdx, section: Section.yearHeaders.rawValue))
                attr.frame = CGRect(x: startX, y: offsetY, width: spanW, height: yearRowHeight)
                attr.zIndex = 20
                attributes.append(attr)
            }
        }

        // 3. Hàng Kỳ & Ngày khui (Section 2 & 3)
        if minPeriodCol <= maxPeriodCol {
            for col in minPeriodCol...maxPeriodCol {
                let x = frozenLeftWidth + CGFloat(col) * periodWidth

                let pAttr = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: col, section: Section.periodHeaders.rawValue))
                pAttr.frame = CGRect(x: x, y: offsetY + yearRowHeight, width: periodWidth, height: periodRowHeight)
                pAttr.zIndex = 20
                attributes.append(pAttr)

                let dAttr = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: col, section: Section.dateHeaders.rawValue))
                dAttr.frame = CGRect(x: x, y: offsetY + yearRowHeight + periodRowHeight, width: periodWidth, height: dateRowHeight)
                dAttr.zIndex = 20
                attributes.append(dAttr)
            }
        }

        // 4. Cột cố định trái: Thứ tự & Tên (Section 4 & 5)
        if minRow <= maxRow {
            for row in minRow...maxRow {
                let y = frozenTopHeight + CGFloat(row) * dataRowHeight

                let oAttr = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: row, section: Section.orderColumn.rawValue))
                oAttr.frame = CGRect(x: offsetX, y: y, width: orderWidth, height: dataRowHeight)
                oAttr.zIndex = 10
                attributes.append(oAttr)

                let nAttr = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: row, section: Section.nameColumn.rawValue))
                nAttr.frame = CGRect(x: offsetX + orderWidth, y: y, width: nameWidth, height: dataRowHeight)
                nAttr.zIndex = 10
                attributes.append(nAttr)
            }
        }

        // 5. Ô dữ liệu thân bảng (Section 6)
        if minRow <= maxRow && minPeriodCol <= maxPeriodCol {
            for row in minRow...maxRow {
                let y = frozenTopHeight + CGFloat(row) * dataRowHeight
                for col in minPeriodCol...maxPeriodCol {
                    let x = frozenLeftWidth + CGFloat(col) * periodWidth
                    let itemIdx = row * periodCount + col
                    let attr = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: itemIdx, section: Section.dataCells.rawValue))
                    attr.frame = CGRect(x: x, y: y, width: periodWidth, height: dataRowHeight)
                    attr.zIndex = 0
                    attributes.append(attr)
                }
            }
        }

        return attributes
    }

    public override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard let collectionView, let report,
              let section = Section(rawValue: indexPath.section) else { return nil }

        let offsetX = max(0, collectionView.contentOffset.x)
        let offsetY = max(0, collectionView.contentOffset.y)
        let attr = UICollectionViewLayoutAttributes(forCellWith: indexPath)

        switch section {
        case .topLeftCorner:
            attr.zIndex = 30
            switch indexPath.item {
            case 0: // Ô "Năm" gộp 2 cột trên-trái
                attr.frame = CGRect(x: offsetX, y: offsetY, width: frozenLeftWidth, height: yearRowHeight)
            case 1: // Ô "Thứ tự"
                attr.frame = CGRect(x: offsetX, y: offsetY + yearRowHeight, width: orderWidth, height: periodRowHeight)
            case 2: // Ô "Tên"
                attr.frame = CGRect(x: offsetX + orderWidth, y: offsetY + yearRowHeight, width: nameWidth, height: periodRowHeight)
            case 3: // Ô trống dưới "Thứ tự"
                attr.frame = CGRect(x: offsetX, y: offsetY + yearRowHeight + periodRowHeight, width: orderWidth, height: dateRowHeight)
            default: // Ô "Ngày khui"
                attr.frame = CGRect(x: offsetX + orderWidth, y: offsetY + yearRowHeight + periodRowHeight, width: nameWidth, height: dateRowHeight)
            }
        case .yearHeaders:
            guard indexPath.item < report.yearSpans.count else { return nil }
            let span = report.yearSpans[indexPath.item]
            let x = frozenLeftWidth + CGFloat(span.startColumnIndex) * periodWidth
            attr.frame = CGRect(x: x, y: offsetY, width: CGFloat(span.periodCount) * periodWidth, height: yearRowHeight)
            attr.zIndex = 20
        case .periodHeaders:
            let x = frozenLeftWidth + CGFloat(indexPath.item) * periodWidth
            attr.frame = CGRect(x: x, y: offsetY + yearRowHeight, width: periodWidth, height: periodRowHeight)
            attr.zIndex = 20
        case .dateHeaders:
            let x = frozenLeftWidth + CGFloat(indexPath.item) * periodWidth
            attr.frame = CGRect(x: x, y: offsetY + yearRowHeight + periodRowHeight, width: periodWidth, height: dateRowHeight)
            attr.zIndex = 20
        case .orderColumn:
            let y = frozenTopHeight + CGFloat(indexPath.item) * dataRowHeight
            attr.frame = CGRect(x: offsetX, y: y, width: orderWidth, height: dataRowHeight)
            attr.zIndex = 10
        case .nameColumn:
            let y = frozenTopHeight + CGFloat(indexPath.item) * dataRowHeight
            attr.frame = CGRect(x: offsetX + orderWidth, y: y, width: nameWidth, height: dataRowHeight)
            attr.zIndex = 10
        case .dataCells:
            let periodCount = max(1, report.periods.count)
            let row = indexPath.item / periodCount
            let col = indexPath.item % periodCount
            let x = frozenLeftWidth + CGFloat(col) * periodWidth
            let y = frozenTopHeight + CGFloat(row) * dataRowHeight
            attr.frame = CGRect(x: x, y: y, width: periodWidth, height: dataRowHeight)
            attr.zIndex = 0
        }
        return attr
    }

    public func contentOffsetForPeriodColumn(_ columnIndex: Int, in collectionView: UICollectionView) -> CGPoint {
        let targetX = max(0, CGFloat(columnIndex) * periodWidth - periodWidth)
        let maxX = max(0, totalContentSize.width - collectionView.bounds.width)
        return CGPoint(x: min(targetX, maxX), y: collectionView.contentOffset.y)
    }

    public func contentOffsetForRow(_ rowIndex: Int, in collectionView: UICollectionView) -> CGPoint {
        let targetY = max(0, CGFloat(rowIndex) * dataRowHeight - dataRowHeight)
        let maxY = max(0, totalContentSize.height - collectionView.bounds.height)
        return CGPoint(x: collectionView.contentOffset.x, y: min(targetY, maxY))
    }
}
