import SwiftUI

/// Ô nhập số tiền VNĐ dùng bàn phím số và tự động phân cách hàng nghìn khi nhập.
public struct VNDTextField: View {
    private let title: String
    @Binding private var amount: Int64
    @State private var textValue: String = ""
    @FocusState private var isFocused: Bool

    public init(_ title: String, amount: Binding<Int64>) {
        self.title = title
        self._amount = amount
    }

    public var body: some View {
        HStack(spacing: 8) {
            TextField(title, text: $textValue)
                .keyboardType(.numberPad)
                .focused($isFocused)
                .onChange(of: textValue) { newValue in
                    let digits = newValue.filter { $0.isNumber }
                    if let parsed = Int64(digits) {
                        if amount != parsed {
                            amount = parsed
                        }
                        let formatted = CurrencyFormatter.formatNumberOnly(parsed)
                        if textValue != formatted {
                            textValue = formatted
                        }
                    } else {
                        amount = 0
                        if !textValue.isEmpty {
                            textValue = ""
                        }
                    }
                }
                .onAppear {
                    textValue = amount > 0 ? CurrencyFormatter.formatNumberOnly(amount) : ""
                }
                .onChange(of: amount) { newAmount in
                    let expected = newAmount > 0 ? CurrencyFormatter.formatNumberOnly(newAmount) : ""
                    if textValue != expected && !isFocused {
                        textValue = expected
                    }
                }

            Text("đồng")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
    }
}
