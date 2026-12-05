import Foundation

/// Định dạng và phân tích số tiền VNĐ bằng Int64, tuyệt đối không dùng Float/Double.
public enum CurrencyFormatter {
    private static let dotGroupingFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "vi_VN")
        f.groupingSeparator = "."
        f.decimalSeparator = ","
        f.maximumFractionDigits = 0
        return f
    }()

    /// Định dạng chỉ gồm chữ số có phân cách hàng nghìn: "1.000.000"
    public static func formatNumberOnly(_ amount: Int64) -> String {
        dotGroupingFormatter.string(from: NSNumber(value: amount)) ?? "\(amount)"
    }

    /// Định dạng đầy đủ: "850.000 đồng"
    public static func formatFull(_ amount: Int64) -> String {
        "\(formatNumberOnly(amount)) đồng"
    }

    /// Định dạng rút gọn: "850k" hoặc "1.000k".
    /// Nếu không chia hết cho 1.000 thì giữ nguyên chính xác dạng "850.500đ" để không làm sai lệch số tiền.
    public static func formatCompact(_ amount: Int64) -> String {
        if amount == 0 { return "0 đồng" }
        if amount % 1_000 == 0 {
            let thousands = amount / 1_000
            return "\(formatNumberOnly(thousands))k"
        }
        return "\(formatNumberOnly(amount))đ"
    }

    public static func format(_ amount: Int64, style: AmountDisplayStyle) -> String {
        switch style {
        case .compact:
            return formatCompact(amount)
        case .full:
            return formatFull(amount)
        }
    }

    /// Hiển thị trong ô bảng theo dõi hụi: "✓ 850k" hoặc "✓ 850.000 đồng"
    public static func formatGridCell(_ amount: Int64, style: AmountDisplayStyle) -> String {
        "✓ \(format(amount, style: style))"
    }

    /// Phân tích chuỗi người dùng nhập ("850.000", "850000", "850 000") thành Int64 VNĐ.
    public static func parseVND(_ text: String) -> Int64? {
        let digitsOnly = text.filter { $0.isNumber }
        guard !digitsOnly.isEmpty else { return nil }
        return Int64(digitsOnly)
    }
}
