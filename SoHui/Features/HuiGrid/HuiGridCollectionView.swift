import SwiftUI
import UIKit

public struct HuiGridScrollRequest: Equatable {
    public let token = UUID()
    public let targetRowIndex: Int?
    public let targetPeriodIndex: Int?

    public init(targetRowIndex: Int? = nil, targetPeriodIndex: Int? = nil) {
        self.targetRowIndex = targetRowIndex
        self.targetPeriodIndex = targetPeriodIndex
    }
}

/// Bảng theo dõi hụi native UIKit (`UICollectionView`) bọc cho SwiftUI:
/// - Cố định đồng bộ 3 hàng tiêu đề + 2 cột bên trái.
/// - Phóng to/thu nhỏ bằng hai ngón tay (pinch) hoặc nút +/-.
/// - Cuộn mượt mà với 30x30, 50x50, 100x100 ô.
public struct HuiGridCollectionView: UIViewRepresentable {
    public let report: HuiGridReportModel
    public let amountStyle: AmountDisplayStyle
    @Binding public var zoomScale: CGFloat
    public let highlightedShareId: String?
    public let scrollRequest: HuiGridScrollRequest?
    public let onSelectCell: (_ rowIndex: Int, _ periodIndex: Int) -> Void

    public init(
        report: HuiGridReportModel,
        amountStyle: AmountDisplayStyle,
        zoomScale: Binding<CGFloat>,
        highlightedShareId: String?,
        scrollRequest: HuiGridScrollRequest?,
        onSelectCell: @escaping (_ rowIndex: Int, _ periodIndex: Int) -> Void
    ) {
        self.report = report
        self.amountStyle = amountStyle
        self._zoomScale = zoomScale
        self.highlightedShareId = highlightedShareId
        self.scrollRequest = scrollRequest
        self.onSelectCell = onSelectCell
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeUIView(context: Context) -> UICollectionView {
        let layout = HuiGridCollectionViewLayout()
        layout.report = report
        layout.zoomScale = zoomScale

        let collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .systemBackground
        collectionView.bounces = true
        collectionView.alwaysBounceHorizontal = true
        collectionView.alwaysBounceVertical = true
        collectionView.isDirectionalLockEnabled = false
        collectionView.showsHorizontalScrollIndicator = true
        collectionView.showsVerticalScrollIndicator = true
        collectionView.dataSource = context.coordinator
        collectionView.delegate = context.coordinator
        collectionView.register(HuiGridCell.self, forCellWithReuseIdentifier: HuiGridCell.reuseIdentifier)

        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        collectionView.addGestureRecognizer(pinch)
        context.coordinator.collectionView = collectionView

        return collectionView
    }

    public func updateUIView(_ uiView: UICollectionView, context: Context) {
        context.coordinator.parent = self
        if let layout = uiView.collectionViewLayout as? HuiGridCollectionViewLayout {
            let scaleChanged = abs(layout.zoomScale - zoomScale) > 0.001
            let reportChanged = layout.report != report
            layout.report = report
            layout.zoomScale = zoomScale
            if scaleChanged || reportChanged || context.coordinator.lastAmountStyle != amountStyle || context.coordinator.lastHighlightedShareId != highlightedShareId {
                context.coordinator.lastAmountStyle = amountStyle
                context.coordinator.lastHighlightedShareId = highlightedShareId
                uiView.reloadData()
            }

            if let req = scrollRequest, req.token != context.coordinator.lastScrollToken {
                context.coordinator.lastScrollToken = req.token
                uiView.layoutIfNeeded()
                var targetOffset = uiView.contentOffset
                if let col = req.targetPeriodIndex {
                    targetOffset.x = layout.contentOffsetForPeriodColumn(col, in: uiView).x
                }
                if let row = req.targetRowIndex {
                    targetOffset.y = layout.contentOffsetForRow(row, in: uiView).y
                }
                uiView.setContentOffset(targetOffset, animated: true)
            }
        }
    }

    public final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegate {
        var parent: HuiGridCollectionView
        weak var collectionView: UICollectionView?
        var lastAmountStyle: AmountDisplayStyle
        var lastHighlightedShareId: String?
        var lastScrollToken: UUID?
        private var pinchStartScale: CGFloat = 1.0

        init(parent: HuiGridCollectionView) {
            self.parent = parent
            self.lastAmountStyle = parent.amountStyle
            self.lastHighlightedShareId = parent.highlightedShareId
        }

        @objc func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
            switch recognizer.state {
            case .began:
                pinchStartScale = parent.zoomScale
            case .changed:
                let nextScale = min(max(pinchStartScale * recognizer.scale, 0.65), 1.8)
                if abs(nextScale - parent.zoomScale) > 0.01 {
                    parent.zoomScale = nextScale
                }
            default:
                break
            }
        }

        public func numberOfSections(in collectionView: UICollectionView) -> Int {
            HuiGridCollectionViewLayout.Section.allCases.count
        }

        public func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
            guard let sec = HuiGridCollectionViewLayout.Section(rawValue: section) else { return 0 }
            let report = parent.report
            switch sec {
            case .topLeftCorner: return 5
            case .yearHeaders: return report.yearSpans.count
            case .periodHeaders, .dateHeaders: return report.periods.count
            case .orderColumn, .nameColumn: return report.rows.count
            case .dataCells: return report.rows.count * report.periods.count
            }
        }

        public func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: HuiGridCell.reuseIdentifier, for: indexPath) as! HuiGridCell
            let report = parent.report
            let scale = parent.zoomScale
            guard let sec = HuiGridCollectionViewLayout.Section(rawValue: indexPath.section) else { return cell }

            switch sec {
            case .topLeftCorner:
                let text: String
                let align: NSTextAlignment
                switch indexPath.item {
                case 0: text = ""; align = .center
                case 1: text = "Thứ tự"; align = .center
                case 2: text = "Tên"; align = .left
                case 3: text = ""; align = .center
                default: text = "Ngày khui"; align = .center
                }
                cell.configure(
                    text: text,
                    style: .header,
                    alignment: align,
                    zoomScale: scale,
                    isCurrentPeriod: false,
                    isHighlightedRow: false
                )

            case .yearHeaders:
                let span = report.yearSpans[indexPath.item]
                cell.configure(
                    text: span.title,
                    style: .header,
                    alignment: .center,
                    zoomScale: scale,
                    isCurrentPeriod: false,
                    isHighlightedRow: false
                )

            case .periodHeaders:
                let col = report.periods[indexPath.item]
                let isCurrent = col.periodId == report.currentPeriodId
                cell.configure(
                    text: "\(col.periodNumber)",
                    style: .header,
                    alignment: .center,
                    zoomScale: scale,
                    isCurrentPeriod: isCurrent,
                    isHighlightedRow: false
                )

            case .dateHeaders:
                let col = report.periods[indexPath.item]
                let isCurrent = col.periodId == report.currentPeriodId
                cell.configure(
                    text: col.dayMonthLabel,
                    style: .subHeader,
                    alignment: .center,
                    zoomScale: scale,
                    isCurrentPeriod: isCurrent,
                    isHighlightedRow: false
                )

            case .orderColumn:
                let row = report.rows[indexPath.item]
                let isHighlighted = row.shareId == parent.highlightedShareId
                cell.configure(
                    text: "\(row.orderNumber)",
                    style: .frozenColumn,
                    alignment: .center,
                    zoomScale: scale,
                    isCurrentPeriod: false,
                    isHighlightedRow: isHighlighted
                )

            case .nameColumn:
                let row = report.rows[indexPath.item]
                let isHighlighted = row.shareId == parent.highlightedShareId
                cell.configure(
                    text: row.memberDisplayName,
                    style: .frozenColumnBold,
                    alignment: .left,
                    zoomScale: scale,
                    isCurrentPeriod: false,
                    isHighlightedRow: isHighlighted
                )

            case .dataCells:
                let periodCount = max(1, report.periods.count)
                let rowIndex = indexPath.item / periodCount
                let colIndex = indexPath.item % periodCount
                let row = report.rows[rowIndex]
                let col = report.periods[colIndex]
                let isCurrent = col.periodId == report.currentPeriodId
                let isHighlighted = row.shareId == parent.highlightedShareId
                let draws = row.allDraws(forPeriodId: col.periodId)
                let text = draws
                    .map { CurrencyFormatter.formatGridCell($0.receivedAmount, style: parent.amountStyle) }
                    .joined(separator: "\n")

                cell.configure(
                    text: text,
                    style: draws.isEmpty ? .dataEmpty : .dataDrawn,
                    alignment: .center,
                    zoomScale: scale,
                    isCurrentPeriod: isCurrent,
                    isHighlightedRow: isHighlighted
                )
            }

            return cell
        }

        public func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
            guard indexPath.section == HuiGridCollectionViewLayout.Section.dataCells.rawValue else { return }
            let periodCount = max(1, parent.report.periods.count)
            let rowIndex = indexPath.item / periodCount
            let colIndex = indexPath.item % periodCount
            guard rowIndex < parent.report.rows.count, colIndex < parent.report.periods.count else { return }
            parent.onSelectCell(rowIndex, colIndex)
        }
    }
}

private final class HuiGridCell: UICollectionViewCell {
    static let reuseIdentifier = "HuiGridCell"

    enum CellStyle {
        case header
        case subHeader
        case frozenColumn
        case frozenColumnBold
        case dataEmpty
        case dataDrawn
    }

    private let label = UILabel()
    private let rightBorder = CALayer()
    private let bottomBorder = CALayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.numberOfLines = 2
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.72
        contentView.addSubview(label)

        rightBorder.backgroundColor = UIColor.separator.cgColor
        bottomBorder.backgroundColor = UIColor.separator.cgColor
        contentView.layer.addSublayer(rightBorder)
        contentView.layer.addSublayer(bottomBorder)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let padX: CGFloat = 5
        label.frame = contentView.bounds.insetBy(dx: padX, dy: 2)
        let hairline: CGFloat = 1.0 / UIScreen.main.scale
        rightBorder.frame = CGRect(x: bounds.width - hairline, y: 0, width: hairline, height: bounds.height)
        bottomBorder.frame = CGRect(x: 0, y: bounds.height - hairline, width: bounds.width, height: hairline)
    }

    func configure(
        text: String,
        style: CellStyle,
        alignment: NSTextAlignment,
        zoomScale: CGFloat,
        isCurrentPeriod: Bool,
        isHighlightedRow: Bool
    ) {
        label.text = text
        label.textAlignment = alignment

        let baseSize: CGFloat = 12.5 * zoomScale
        switch style {
        case .header:
            label.font = .systemFont(ofSize: baseSize, weight: .bold)
            label.textColor = .label
            contentView.backgroundColor = isCurrentPeriod
                ? UIColor.systemGreen.withAlphaComponent(0.18)
                : UIColor.secondarySystemBackground
        case .subHeader:
            label.font = .systemFont(ofSize: max(10, baseSize - 1), weight: .semibold)
            label.textColor = .secondaryLabel
            contentView.backgroundColor = isCurrentPeriod
                ? UIColor.systemGreen.withAlphaComponent(0.14)
                : UIColor.secondarySystemBackground
        case .frozenColumn:
            label.font = .systemFont(ofSize: baseSize, weight: .regular)
            label.textColor = .secondaryLabel
            contentView.backgroundColor = isHighlightedRow
                ? UIColor.systemGreen.withAlphaComponent(0.18)
                : UIColor.systemBackground
        case .frozenColumnBold:
            label.font = .systemFont(ofSize: baseSize, weight: .medium)
            label.textColor = .label
            contentView.backgroundColor = isHighlightedRow
                ? UIColor.systemGreen.withAlphaComponent(0.18)
                : UIColor.systemBackground
        case .dataEmpty:
            label.font = .systemFont(ofSize: baseSize, weight: .regular)
            label.textColor = .label
            if isHighlightedRow {
                contentView.backgroundColor = UIColor.systemGreen.withAlphaComponent(0.12)
            } else if isCurrentPeriod {
                contentView.backgroundColor = UIColor.systemGreen.withAlphaComponent(0.07)
            } else {
                contentView.backgroundColor = UIColor.systemBackground
            }
        case .dataDrawn:
            label.font = .systemFont(ofSize: baseSize, weight: .semibold)
            label.textColor = UIColor { trait in
                trait.userInterfaceStyle == .dark
                    ? UIColor(red: 0.25, green: 0.85, blue: 0.50, alpha: 1.0)
                    : UIColor(red: 0.08, green: 0.35, blue: 0.20, alpha: 1.0)
            }
            if isHighlightedRow {
                contentView.backgroundColor = UIColor.systemGreen.withAlphaComponent(0.16)
            } else if isCurrentPeriod {
                contentView.backgroundColor = UIColor.systemGreen.withAlphaComponent(0.10)
            } else {
                contentView.backgroundColor = UIColor.systemBackground
            }
        }
    }
}
